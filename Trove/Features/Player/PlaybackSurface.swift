import SwiftUI
import AetherEngineKit
#if os(tvOS)
import UIKit
#endif

/// Custom transport chrome over AetherEngine's video surface: scrub bar with
/// buffered range, play/pause, ±10s skip, auto-hiding after a few seconds,
/// and an audio/subtitle track picker. AetherEngine exposes no AVPlayer to
/// hand to AVPlayerViewController, so this is deliberately hand-rolled
/// rather than a system wrapper.
///
/// Focus model: every transport control is bound to the `Focus` enum so focus
/// is always known, top and bottom bars are separate focus sections, and
/// `moveFocus` only redirects focus that would land nowhere -- it never yanks
/// focus off a control the user is already on. Left/right seeks from the
/// scrub bar and from the hidden-state catcher, so the remote can always
/// move through the video without focusing anything.
struct PlaybackSurface: View {
    let engine: AetherEngine
    let title: String
    let onPlaybackFailed: () -> Void
    /// Reports (currentTime, duration) once, right before teardown, so the
    /// caller can turn it into a taste signal without this view needing to
    /// know anything about TasteModel.
    var onFinalProgress: (Double, Double) -> Void = { _, _ in }
    var onShowSources: () -> Void = {}
    /// Every poll tick: (currentTime, duration) -- drives the "Up next" card.
    var onProgress: (Double, Double) -> Void = { _, _ in }
    var onEnded: () -> Void = {}
    /// Hide the transport controls while another overlay (Up next) owns the bottom of the screen.
    var suppressOverlay = false
    /// Set for series with a following episode: shows a "Next episode" button.
    var onNext: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var pollTask: Task<Void, Never>?
    @State private var currentTime: Double = 0
    @State private var bufferedTime: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = false
    @State private var showTrackPicker = false
    @State private var wasInErrorState = false
    @State private var hasStarted = false
    @State private var isBuffering = true
    @State private var endedFired = false
    @State private var pollTick = 0
    @State private var appearedAt = Date()
    /// Skippable stretches (opening titles, recap) read from the file's own chapters, and the one on screen now.
    @State private var markers: [SkipMarker] = []
    @State private var skip: SkipMarker?
    @State private var skipped: Set<Int> = []
    /// The chapter list the markers were built from, so a new file replaces them.
    @State private var chapterStamp = ""
    /// Whether the scrub pad owns focus (drives its ring/thumb visuals).
    @State private var scrubFocused = false
    /// A light position readout shown while seeking with the controls hidden, so Left/Right can scrub the
    /// video without summoning (and stealing focus into) the full transport. Self-dismisses after a beat.
    @State private var seekHUDVisible = false
    @State private var seekHUDTask: Task<Void, Never>?
    /// Where the last press aimed, held until the engine's clock actually lands there. Rapid presses must
    /// compound from this pending target, not from `engine.clock.currentTime`: an async seek hasn't moved the
    /// clock yet when the next press fires, so reading the clock each time would collapse Right×3 into +10.
    @State private var seekTarget: Double?

    private enum Focus: Hashable { case catcher, scrub, play, rewind, ffwd, next, sources, captions, skip }
    /// Where remote focus is: on the transport while the controls show, on an invisible catcher while they don't.
    @FocusState private var focus: Focus?

    private var overlayShown: Bool { controlsVisible && !isBuffering && !suppressOverlay }

    var body: some View {
        ZStack {
            AetherPlayerSurface(engine: engine)
                .ignoresSafeArea()

            SubtitleOverlay(engine: engine, lifted: controlsVisible && !isBuffering && !suppressOverlay)
                .ignoresSafeArea()


            // The spinner yields to the seek HUD during a mid-playback seek (`.seeking` sets isBuffering):
            // a rapid Right-Right-Right should show the moving position, not a "Buffering…" spinner. It still
            // shows on the initial load and on a genuine stall once the HUD has faded (~2 s).
            if isBuffering && !(seekHUDVisible && hasStarted) {
                loadingOverlay.transition(.opacity)
            }
            if let skip, !isBuffering {
                skipButton(skip)
            }
            if overlayShown {
                overlay.transition(.opacity)
            } else if !suppressOverlay {
                // A sibling (never the container) that owns focus while the controls are hidden, so Up/Down
                // reveal them. Left/right seek WITHOUT revealing (`reveal: false`): the whole point is to
                // forward/back repeatedly without the transport popping up and parking focus on a button,
                // which stopped the next Left/Right from seeking. A light HUD (below) shows the new position
                // instead. Presses go through UIKit (RemotePad): SwiftUI's onMoveCommand drops the first
                // press after a view loads / on direction changes (tvOS 18+, still on 27).
                RemotePad(mode: .catcher, onSeek: { seekRelative($0, reveal: false) }, onReveal: revealControls)
                    .focused($focus, equals: .catcher)
                    .ignoresSafeArea()
            }

            // Hidden-state scrub readout. Not gated on `overlayShown` (that would tear down the catcher and
            // move focus); it is a passive, non-focusable layer that fades itself out.
            if seekHUDVisible && !overlayShown && !suppressOverlay {
                seekHUD.transition(.opacity)
            }
        }
        .onAppear {
            appearedAt = Date()
            #if DEBUG
            if ProcessInfo.processInfo.environment["TROVE_DEBUG_SHOW"] == "tracks" {
                Task { try? await Task.sleep(for: .seconds(75)); showTrackPicker = true }
            }
            #endif
            startPolling()
            scheduleAutoHide()
            moveFocus(overlayShown)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            pollTask?.cancel()
            hideTask?.cancel()
            seekHUDTask?.cancel()
            onFinalProgress(currentTime, duration)
            engine.stop(resetDisplayCriteria: true, finalTeardown: true)
            UIApplication.shared.isIdleTimerDisabled = false
        }
        // When the Up Next card closes its buttons disappear and tvOS leaves focus nowhere, so remote
        // input would be dead. Re-showing the transport controls hands focus to their buttons.
        .onChange(of: suppressOverlay) { _, now in
            if !now { revealControls() }
        }
        .onChange(of: overlayShown) { _, shown in moveFocus(shown) }
        .onChange(of: focus) { _, f in
            Log.player.info("focus -> \(String(describing: f), privacy: .public)")
            if f != nil, controlsVisible { scheduleAutoHide() }
        }
        .onPlayPauseCommand {
            engine.togglePlayPause()
            revealControls()
        }
        .onExitCommand {
            // Menu tucks the controls away first; a second press leaves the player.
            // Keyed on `overlayShown`, not `controlsVisible`: during buffering the controls are
            // marked visible but nothing is drawn, so Back there would otherwise appear to do nothing.
            // `.onExitCommand` fully owns Menu, so the else branch must dismiss or there is no way out.
            if overlayShown {
                hideTask?.cancel()
                withAnimation { controlsVisible = false }
            } else {
                dismiss()
            }
        }
        .fullScreenCover(isPresented: $showTrackPicker) {
            SourcePanel(onDismiss: { showTrackPicker = false }) {
                TrackPickerView(engine: engine, onDismiss: { showTrackPicker = false })
            }
            .presentationBackground(.clear)
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 28) {
                TroveLoader(size: 96)
                Text(hasStarted ? "Buffering…" : "Starting playback…")
                    .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                Text(title).font(Theme.Font.ui(21)).foregroundStyle(Theme.ash)
            }
        }
        .allowsHitTesting(false)
    }

    private var overlay: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(Theme.Font.display(42)).foregroundStyle(Theme.bone)
                    .lineLimit(1).minimumScaleFactor(0.6).truncationMode(.tail)
                    .shadow(color: .black.opacity(0.6), radius: 12)
                    .layoutPriority(0)
                Spacer(minLength: 24)
                HStack(spacing: 16) {
                    if let onNext {
                        Button { onNext() } label: { Label("Next episode", systemImage: "forward.end.fill").font(Theme.Font.ui(24, .semibold)).lineLimit(1).fixedSize() }
                            .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                            .focused($focus, equals: .next)
                    }
                    Button { onShowSources() } label: { Label("Sources", systemImage: "list.bullet").font(Theme.Font.ui(24, .semibold)).lineLimit(1).fixedSize() }
                        .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                        .focused($focus, equals: .sources)
                    Button { showTrackPicker = true } label: { Image(systemName: "captions.bubble") }
                        .buttonStyle(PlayerButtonStyle()).focusEffectDisabled().accessibilityLabel("Audio and subtitles")
                        .focused($focus, equals: .captions)
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 26).padding(.bottom, 60)
            .background(LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.26), .clear], startPoint: .top, endPoint: .bottom))
            .focusSection()   // lets Up from anywhere reach the top buttons; Down from it is
            // engine-handled through the bottom bar's focusSection (no `.onMoveCommand` here:
            // tvOS 18 eats presses through these handlers, which swallows sideways movement).

            Spacer()

            VStack(spacing: 26) {
                scrubBar
                ZStack {
                    HStack {
                        Text(formatted(currentTime)).lineLimit(1).fixedSize()
                        Spacer()
                        Text("-" + formatted(max(0, duration - currentTime))).lineLimit(1).fixedSize()
                    }
                    .font(Theme.Font.ui(25, .semibold)).monospacedDigit().foregroundStyle(Theme.bone)
                    .shadow(color: .black.opacity(0.6), radius: 8)
                    HStack(spacing: 28) {
                        Button { seekRelative(-10) } label: { Image(systemName: "gobackward.10") }
                            .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                            .focused($focus, equals: .rewind)
                        Button { engine.togglePlayPause(); revealControls() } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(PlayerButtonStyle(prominent: true)).focusEffectDisabled()
                        .focused($focus, equals: .play)
                        Button { seekRelative(10) } label: { Image(systemName: "goforward.10") }
                            .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                            .focused($focus, equals: .ffwd)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 60).padding(.bottom, 14)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.36), .black.opacity(0.68)], startPoint: .top, endPoint: .bottom))
            .focusSection()   // entering from the top (or re-entering) restores the last transport control
        }
    }

    /// The scrub bar is a first-class focus target: focus it and left/right step through the video
    /// (holding a direction repeats, so it scans). Nothing sits beside it horizontally, so focus
    /// stays put while the pad consumes the presses. Select toggles play/pause, Down reaches the
    /// buttons, Up the top bar. Presses go through UIKit (RemotePad) because SwiftUI's
    /// onMoveCommand drops directional presses on tvOS 18+.
    private var scrubBar: some View {
        ZStack {
            GeometryReader { geo in
                let w = geo.size.width
                let f = scrubFocused
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(f ? 0.42 : 0.28))
                        .frame(height: f ? 14 : 10)
                    Capsule().fill(Color.white.opacity(0.5))
                        .frame(width: w * fraction(bufferedTime), height: f ? 14 : 10)
                    Capsule().fill(Theme.accent)
                        .frame(width: w * fraction(currentTime), height: f ? 14 : 10)
                        .shadow(color: Theme.accent.opacity(f ? 0.55 : 0), radius: 10)
                    Circle().fill(Theme.accent).frame(width: 20, height: 20)
                        .overlay(Circle().stroke(Theme.pitch, lineWidth: 2))
                        .offset(x: max(0, min(w - 20, w * fraction(currentTime) - 10)))
                        .scaleEffect(f ? 1 : 0.001)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.Motion.focus, value: f)
            }
            RemotePad(mode: .scrub,
                      onSeek: { seekRelative($0) },
                      onSelect: { engine.togglePlayPause(); revealControls() },
                      onFocusChange: { scrubFocused = $0 })
                .focused($focus, equals: .scrub)
        }
        .frame(height: 44)   // a generous target: one Down from the play cluster and the bar is easy to land on
        .accessibilityLabel("Scrub")
        .accessibilityValue("\(formatted(currentTime)) of \(formatted(duration))")
    }

    private func fraction(_ value: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(value / duration, 0), 1))
    }

    /// Redirect focus that would land nowhere -- never steal it from a control the user is on.
    /// Defer one tick so the target view exists before it is asked to take focus. When the
    /// controls hide, the focused control is being removed, so always re-seat focus (catcher,
    /// skip button, or nothing while another overlay owns the screen).
    private func moveFocus(_ controlsShown: Bool) {
        Task { @MainActor in
            if controlsShown {
                if let focus, focus != .catcher { return }
                focus = skip != nil ? .skip : .play
            } else if skip != nil {
                focus = .skip
            } else {
                focus = suppressOverlay ? nil : .catcher
            }
        }
    }

    /// "Skip intro" / "Skip recap", bottom right over the picture. It takes focus while the transport
    /// controls are hidden, so one press of Select skips; any other press goes back to the controls.
    private func skipButton(_ marker: SkipMarker) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    skipped.insert(marker.id)
                    withAnimation(.easeOut(duration: 0.2)) { skip = nil }
                    Task { await engine.seek(to: marker.end, exact: true) }
                } label: {
                    Label(marker.label, systemImage: "forward.end.alt.fill")
                        .font(Theme.Font.ui(25, .semibold)).lineLimit(1).fixedSize()
                }
                .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                .focused($focus, equals: .skip)
            }
        }
        .padding(.trailing, Theme.Spacing.edgePadding)
        .padding(.bottom, overlayShown ? 230 : 96)
        .animation(.easeOut(duration: 0.25), value: overlayShown)
        .focusSection()
        .transition(.opacity.combined(with: .offset(y: 16)))
    }

    /// Works out whether a skippable stretch is on screen right now. Driven from the existing poll,
    /// so it costs nothing extra and needs no observation of the engine.
    private func refreshSkip() {
        // Keyed on the chapters themselves. Keying it on the title missed a source switch (same
        // title, new file) and fired too early on the next episode, when the engine was still
        // publishing the previous file's chapters: the old episode's markers carried over.
        if engine.duration > 0 {
            let stamp = engine.mediaChapters.map { "\($0.id)@\(Int($0.startSeconds))" }.joined(separator: ",")
            if stamp != chapterStamp {
                chapterStamp = stamp
                markers = SkipMarker.markers(from: engine.mediaChapters, duration: engine.duration)
                skipped = []; skip = nil
                if !markers.isEmpty { Log.player.info("skip markers: \(markers.map(\.label).joined(separator: ","), privacy: .public)") }
            }
        }
        let active = markers.first { !skipped.contains($0.id) && $0.covers(currentTime) }
        guard active?.id != skip?.id else { return }
        withAnimation(.easeOut(duration: 0.25)) { skip = active }
        moveFocus(overlayShown)
    }

    private func revealControls() {
        withAnimation { controlsVisible = true }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        #if DEBUG
        // Remote scripting through the simulator is slower than the 4 s hide timer.
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_NOHIDE"] != nil { return }
        #endif
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation { controlsVisible = false }
        }
    }

    /// Polls rather than binds to engine Combine publishers directly: keeps
    /// this view decoupled from the exact publisher property names, at the
    /// cost of ~2Hz rather than push-exact progress updates. Keeps running
    /// through an error -- a fallback load reuses this same engine/surface,
    /// so stopping here would freeze the UI even after a fallback succeeds.
    private func startPolling() {
        pollTask = Task {
            while !Task.isCancelled {
                currentTime = engine.clock.currentTime
                bufferedTime = engine.clock.bufferedPosition
                duration = engine.duration
                // Drop the pending seek target once the clock has caught up to it, so the readout and the next
                // compounding press go back to the live position.
                if let t = seekTarget, abs(currentTime - t) < 1.5 { seekTarget = nil }
                if case .playing = engine.state {
                    isPlaying = true
                } else {
                    isPlaying = false
                }
                if case .playing = engine.state, currentTime > 0.05 {
                    if !hasStarted { Log.player.info("first frame after \(Int(Date().timeIntervalSince(appearedAt)), privacy: .public)s") }
                    hasStarted = true
                }
                onProgress(currentTime, duration)
                refreshSkip()
                #if DEBUG
                pollTick += 1
                if pollTick % 30 == 0 {   // every ~15 s
                    let now = engine.sourceTime
                    let activeCues = engine.subtitleCues.filter { $0.startTime <= now && now < $0.endTime }
                    Log.subs.info("cues=\(engine.subtitleCues.count, privacy: .public) active=\(String(describing: engine.activeSubtitleTrackIndex), privacy: .public) activeNow=\(activeCues.count, privacy: .public) srcT=\(Int(now), privacy: .public)")
                }
                #endif
                if case .ended = engine.state {
                    if !endedFired { endedFired = true; onEnded() }
                } else { endedFired = false }
                var busy = !hasStarted
                switch engine.state { case .loading, .seeking: busy = true; default: break }
                if busy != isBuffering { withAnimation(.easeOut(duration: 0.25)) { isBuffering = busy } }
                if case .error = engine.state {
                    if !wasInErrorState {
                        wasInErrorState = true
                        onPlaybackFailed()
                    }
                } else {
                    wasInErrorState = false
                }
                // 2 Hz while something on screen reads the clock, 1 Hz otherwise. Every tick writes
                // four @State values and re-runs this view, and most of a film is watched with the
                // controls hidden, where nothing finer than a second is read from them. The Up next
                // card counts: it hides the transport (suppressOverlay) but shows the seconds left.
                let readingTheClock = overlayShown || suppressOverlay || skip != nil || seekHUDVisible
                try? await Task.sleep(for: .milliseconds(readingTheClock ? 500 : 1000))
            }
        }
    }

    /// Seek by `delta` seconds. `reveal` true (scrub bar, ±10 buttons) shows the full transport; false
    /// (the hidden-state catcher) keeps the controls hidden and shows only the light position HUD, so the
    /// remote can forward/back repeatedly without the transport grabbing focus.
    private func seekRelative(_ delta: Double, reveal: Bool = true) {
        if reveal { revealControls() } else { flashSeekHUD() }
        // Compound from the pending target when there is one (presses faster than the seek lands), otherwise
        // from the live clock (the polled `currentTime` can be a second stale). Clamp to the known duration so
        // a burst of forwards can't overshoot the end.
        let base = seekTarget ?? engine.clock.currentTime
        let dur = engine.duration
        var target = max(0, base + delta)
        if dur > 0 { target = min(target, dur) }
        seekTarget = target
        Log.player.info("seek to \(Int(target), privacy: .public)s (\(delta > 0 ? "+" : "")\(Int(delta)))")
        Task { try? await engine.seek(to: target) }
    }

    /// The position to show while scrubbing: the pending seek target if one is in flight, else the live clock.
    private var displayTime: Double { seekTarget ?? currentTime }

    /// Show the hidden-state position readout and arm its self-dismiss. Re-armed on every seek, so holding
    /// a direction keeps it up and it fades a couple of seconds after the last press.
    private func flashSeekHUD() {
        if !seekHUDVisible { withAnimation(.easeOut(duration: 0.2)) { seekHUDVisible = true } }
        seekHUDTask?.cancel()
        seekHUDTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.4)) { seekHUDVisible = false }
        }
    }

    /// A compact, non-focusable scrub readout: current time, remaining, and a thin progress line.
    private var seekHUD: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                HStack {
                    Text(formatted(displayTime)).lineLimit(1).fixedSize()
                    Spacer()
                    Text("-" + formatted(max(0, duration - displayTime))).lineLimit(1).fixedSize()
                }
                .font(Theme.Font.ui(24, .semibold)).monospacedDigit().foregroundStyle(Theme.bone)
                .shadow(color: .black.opacity(0.7), radius: 8)
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.28)).frame(height: 8)
                        Capsule().fill(Theme.accent).frame(width: w * fraction(displayTime), height: 8)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(height: 8)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.bottom, 56)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.4), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

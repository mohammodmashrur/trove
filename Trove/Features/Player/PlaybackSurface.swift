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
    private enum Focus: Hashable { case catcher, play }
    /// Where remote focus is: on the play button while the controls show, on an invisible catcher while they don't.
    @FocusState private var focus: Focus?

    private var overlayShown: Bool { controlsVisible && !isBuffering && !suppressOverlay }

    var body: some View {
        ZStack {
            AetherPlayerSurface(engine: engine)
                .ignoresSafeArea()

            SubtitleOverlay(engine: engine, lifted: controlsVisible && !isBuffering && !suppressOverlay)
                .ignoresSafeArea()

            if isBuffering {
                loadingOverlay.transition(.opacity)
            }
            if overlayShown {
                overlay.transition(.opacity)
            } else if !suppressOverlay {
                // A sibling (never the container) that owns focus while the controls are hidden, so any
                // remote input reveals them. The container itself must not be focusable or it swallows moves.
                Color.clear.contentShape(Rectangle()).focusable()
                    .focused($focus, equals: .catcher)
                    .onMoveCommand { _ in revealControls() }
                    .onTapGesture { revealControls() }
                    .ignoresSafeArea()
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
        .onChange(of: focus) { _, f in Log.player.info("focus -> \(String(describing: f), privacy: .public)") }
        .onMoveCommand { _ in if controlsVisible { scheduleAutoHide() } }
        .onPlayPauseCommand {
            engine.togglePlayPause()
            revealControls()
        }
        .onExitCommand {
            // First Menu press surfaces the controls (if hidden); a second
            // backs all the way out. `.onExitCommand` fully owns Menu, so if
            // this doesn't call dismiss() there is no way to leave the player.
            if controlsVisible {
                dismiss()
            } else {
                revealControls()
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
                    }
                    Button { onShowSources() } label: { Label("Sources", systemImage: "list.bullet").font(Theme.Font.ui(24, .semibold)).lineLimit(1).fixedSize() }
                        .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                    Button { showTrackPicker = true } label: { Image(systemName: "captions.bubble") }
                        .buttonStyle(PlayerButtonStyle()).focusEffectDisabled().accessibilityLabel("Audio and subtitles")
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 26).padding(.bottom, 60)
            .background(LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.26), .clear], startPoint: .top, endPoint: .bottom))
            .focusSection()   // lets Up from anywhere reach the top buttons

            Spacer()

            VStack(spacing: 22) {
                ProgressBar(current: currentTime, buffered: bufferedTime, duration: duration)
                    .frame(height: 10)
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
                        Button { engine.togglePlayPause(); revealControls() } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(PlayerButtonStyle(prominent: true)).focusEffectDisabled()
                        .focused($focus, equals: .play)
                        Button { seekRelative(10) } label: { Image(systemName: "goforward.10") }
                            .buttonStyle(PlayerButtonStyle()).focusEffectDisabled()
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 60).padding(.bottom, 14)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.36), .black.opacity(0.68)], startPoint: .top, endPoint: .bottom))
        }
    }

    /// Defer one tick so the target view exists before it is asked to take focus.
    private func moveFocus(_ controlsShown: Bool) {
        Task { @MainActor in focus = controlsShown ? .play : (suppressOverlay ? nil : .catcher) }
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
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func seekRelative(_ delta: Double) {
        revealControls()
        let target = max(0, currentTime + delta)
        Task { try? await engine.seek(to: target) }
    }

    private func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

private struct ProgressBar: View {
    let current: Double
    let buffered: Double
    let duration: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28))
                Capsule().fill(Color.white.opacity(0.5)).frame(width: geo.size.width * fraction(buffered))
                Capsule().fill(Theme.accent).frame(width: geo.size.width * fraction(current))
            }
        }
    }

    private func fraction(_ value: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(value / duration, 0), 1))
    }
}

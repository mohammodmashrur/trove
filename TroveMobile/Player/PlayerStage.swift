import SwiftUI
import AetherEngineKit

/// The picture and its touch controls: tap to show or hide them, double-tap either side to skip 10 seconds,
/// drag the bar to scrub.
struct PlayerStage: View {
    @ObservedObject var engine: AetherEngine
    let title: String
    let subtitle: String?
    let candidates: [StreamItem]
    let currentId: String
    let lastUsed: LastSourceRecord?
    /// The "Up next" card owns the bottom of the screen.
    let suppressControls: Bool
    let onClose: () -> Void
    let onPickSource: (StreamItem) -> Void
    let onNext: (() -> Void)?
    let onPlaybackFailed: () -> Void
    let onProgress: (Double, Double) -> Void
    let onEnded: () -> Void
    /// Reports (currentTime, duration) once, right before teardown.
    let onFinalProgress: (Double, Double) -> Void

    enum Panel { case sources, tracks }

    @State private var controlsVisible = true
    @State private var panel: Panel?
    @State private var currentTime: Double = 0
    @State private var bufferedTime: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = false
    @State private var isBuffering = true
    @State private var hasStarted = false
    @State private var wasInErrorState = false
    @State private var endedFired = false
    /// Where the last skip aimed, held until the clock gets there, so quick double-taps add up.
    @State private var seekTarget: Double?
    /// Non-nil while a finger is on the bar.
    @State private var scrubTime: Double?
    @State private var skipFlash: (forward: Bool, id: Int)?
    @State private var hideTask: Task<Void, Never>?
    @State private var flashTask: Task<Void, Never>?
    @State private var markers: [SkipMarker] = []
    @State private var skip: SkipMarker?
    @State private var skipped: Set<Int> = []
    @State private var chapterStamp = ""

    private var controlsShown: Bool { (controlsVisible || !hasStarted) && !suppressControls && panel == nil }

    var body: some View {
        ZStack {
            AetherPlayerSurface(engine: engine).ignoresSafeArea()
            SubtitleOverlay(engine: engine, lifted: controlsShown && hasStarted).ignoresSafeArea()
            touchLayer
            if isBuffering {
                TroveLoader(size: 64).allowsHitTesting(false)
            }
            if controlsShown {
                PlayerControls(title: title, subtitle: subtitle,
                               currentTime: scrubTime ?? seekTarget ?? currentTime, bufferedTime: bufferedTime, duration: duration,
                               isPlaying: isPlaying, showsTransport: hasStarted && !isBuffering,
                               canScrub: duration > 0,
                               onClose: onClose,
                               onTracks: { open(.tracks) },
                               onSources: candidates.count > 1 ? { open(.sources) } : nil,
                               onNext: onNext,
                               onTogglePlay: { engine.togglePlayPause(); reveal() },
                               onSkip: { seekRelative($0) },
                               onScrub: scrub,
                               onScrubEnd: endScrub)
                    .transition(.opacity)
            }
            if let flash = skipFlash {
                Label("10 seconds", systemImage: flash.forward ? "goforward.10" : "gobackward.10")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                    .padding(20).background(.ultraThinMaterial, in: Circle())
                    .frame(maxWidth: .infinity, alignment: flash.forward ? .trailing : .leading)
                    .padding(.horizontal, 64)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            if let skip, !isBuffering, panel == nil, !suppressControls {
                skipButton(skip)
            }
            if let panel {
                PlayerPanel(engine: engine, panel: panel, title: subtitle ?? title, candidates: candidates, currentId: currentId,
                            lastUsed: lastUsed,
                            onPickSource: { onPickSource($0); close() },
                            onClose: close)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: controlsShown)
        .sensoryFeedback(.impact(weight: .light), trigger: skipFlash?.id)
        .task { await poll() }
        .onAppear { scheduleHide() }
        .onDisappear {
            hideTask?.cancel(); flashTask?.cancel()
            onFinalProgress(currentTime, duration)
            engine.stop(resetDisplayCriteria: true, finalTeardown: true)
        }
    }

    // MARK: Touch

    private var touchLayer: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2)
                        .onEnded { tap in
                            let forward = tap.location.x > geo.size.width / 2
                            seekRelative(forward ? 10 : -10, reveal: false)
                            flash(forward: forward)
                        }
                        .exclusively(before: TapGesture().onEnded {
                            withAnimation { controlsVisible.toggle() }
                            scheduleHide()
                        })
                )
        }
        .ignoresSafeArea()
        .accessibilityLabel("Video")
        .accessibilityHint("Shows or hides the controls")
        .accessibilityAddTraits(.isButton)
    }

    private func open(_ p: Panel) {
        hideTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { panel = p }
    }

    private func close() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { panel = nil }
        reveal()
    }

    private func reveal() {
        withAnimation { controlsVisible = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        // VoiceOver users need the controls to stay put.
        guard !UIAccessibility.isVoiceOverRunning else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, isPlaying, scrubTime == nil else { return }
            withAnimation { controlsVisible = false }
        }
    }

    private func flash(forward: Bool) {
        withAnimation(.easeOut(duration: 0.15)) { skipFlash = (forward, (skipFlash?.id ?? 0) + 1) }
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { skipFlash = nil }
        }
    }

    private func seekRelative(_ delta: Double, reveal show: Bool = true) {
        if show { reveal() }
        // Compound from the pending target (taps faster than the seek lands), else from the live clock.
        var target = max(0, (seekTarget ?? engine.clock.currentTime) + delta)
        if engine.duration > 0 { target = min(target, engine.duration) }
        seek(to: target)
    }

    private func seek(to target: Double) {
        seekTarget = target
        Task { _ = try? await engine.seek(to: target) }
    }

    private func scrub(to time: Double) {
        hideTask?.cancel()
        scrubTime = time
    }

    private func endScrub() {
        if let target = scrubTime { seek(to: target) }
        scrubTime = nil
        scheduleHide()
    }

    // MARK: Skip intro

    private func skipButton(_ marker: SkipMarker) -> some View {
        Button {
            skipped.insert(marker.id)
            withAnimation(.easeOut(duration: 0.2)) { skip = nil }
            Task { _ = await engine.seek(to: marker.end, exact: true) }
        } label: {
            Label(marker.label, systemImage: "forward.end.alt.fill")
                .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone)
                .padding(.horizontal, 16).frame(height: 44)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 16).padding(.bottom, controlsShown ? 112 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    /// Reads chapters from the file itself; a new file replaces the old markers.
    private func refreshSkip() {
        if engine.duration > 0 {
            let stamp = engine.mediaChapters.map { "\($0.id)@\(Int($0.startSeconds))" }.joined(separator: ",")
            if stamp != chapterStamp {
                chapterStamp = stamp
                markers = SkipMarker.markers(from: engine.mediaChapters, duration: engine.duration)
                skipped = []; skip = nil
            }
        }
        let active = markers.first { !skipped.contains($0.id) && $0.covers(currentTime) }
        if active?.id != skip?.id { withAnimation(.easeOut(duration: 0.25)) { skip = active } }
    }

    // MARK: Clock

    /// Polls rather than binds, like the TV player. Keeps running through an error: a fallback reuses this engine.
    private func poll() async {
        while !Task.isCancelled {
            currentTime = engine.clock.currentTime
            bufferedTime = engine.clock.bufferedPosition
            duration = engine.duration
            if let t = seekTarget, abs(currentTime - t) < 1.5 { seekTarget = nil }
            if case .playing = engine.state {
                isPlaying = true
                if currentTime > 0.05 && !hasStarted {
                    hasStarted = true
                    scheduleHide()
                }
            } else {
                isPlaying = false
            }
            onProgress(currentTime, duration)
            refreshSkip()
            if case .ended = engine.state {
                if !endedFired { endedFired = true; onEnded() }
            } else { endedFired = false }
            var busy = !hasStarted
            switch engine.state {
            case .loading, .seeking: busy = true
            case .error: busy = false
            default: break
            }
            if busy != isBuffering { withAnimation(.easeOut(duration: 0.25)) { isBuffering = busy } }
            if case .error = engine.state {
                if !wasInErrorState {
                    wasInErrorState = true
                    onPlaybackFailed()
                }
            } else {
                wasInErrorState = false
            }
            try? await Task.sleep(for: .milliseconds(controlsShown || suppressControls || skip != nil ? 500 : 1000))
        }
    }
}

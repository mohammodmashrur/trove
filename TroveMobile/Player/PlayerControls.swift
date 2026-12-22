import SwiftUI

struct PlayerControls: View {
    let title: String
    let subtitle: String?
    let currentTime: Double
    let bufferedTime: Double
    let duration: Double
    let isPlaying: Bool
    /// Hidden while starting or buffering, so the spinner has the middle of the screen.
    let showsTransport: Bool
    let canScrub: Bool
    let onClose: () -> Void
    let onTracks: () -> Void
    let onSources: (() -> Void)?
    let onNext: (() -> Void)?
    let onTogglePlay: () -> Void
    let onSkip: (Double) -> Void
    let onScrub: (Double) -> Void
    let onScrubEnd: () -> Void

    var body: some View {
        ZStack {
            // Darkens the picture enough to read against, without swallowing taps.
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0),
                                   .init(color: .black.opacity(0.25), location: 0.35),
                                   .init(color: .black.opacity(0.25), location: 0.6),
                                   .init(color: .black.opacity(0.85), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
            if showsTransport { transport }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            GlassCircleButton(systemName: "xmark", label: "Close player", size: 44, iconSize: 17, action: onClose)
            VStack(spacing: 2) {
                Text(title).font(Theme.Font.ui(15, .bold)).foregroundStyle(Theme.bone).lineLimit(1)
                if let subtitle { Text(subtitle).font(Theme.Font.ui(12)).foregroundStyle(Theme.mist).lineLimit(1) }
            }
            .frame(maxWidth: .infinity)
            GlassCircleButton(systemName: "captions.bubble", label: "Audio and subtitles", size: 44, iconSize: 17, action: onTracks)
        }
    }

    private var transport: some View {
        HStack(spacing: 56) {
            GlassCircleButton(systemName: "gobackward.10", label: "Back 10 seconds", size: 60, iconSize: 24) { onSkip(-10) }
            GlassCircleButton(systemName: isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? "Pause" : "Play",
                              size: 80, iconSize: 32, action: onTogglePlay)
            GlassCircleButton(systemName: "goforward.10", label: "Forward 10 seconds", size: 60, iconSize: 24) { onSkip(10) }
        }
        // Skip back is always on the left, whatever the reading direction.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var bottomBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Spacer()
                if let onSources { pill("Sources", "square.stack.3d.up", onSources) }
                if let onNext { pill("Next episode", "forward.end.fill", onNext) }
            }
            ScrubBar(currentTime: currentTime, bufferedTime: bufferedTime, duration: duration,
                     enabled: canScrub, onScrub: onScrub, onScrubEnd: onScrubEnd)
            HStack {
                Text(Self.clock(currentTime))
                Spacer()
                Text("-" + Self.clock(max(0, duration - currentTime)))
            }
            .font(Theme.Font.ui(12, .semibold)).monospacedDigit().foregroundStyle(Theme.mist)
            .accessibilityHidden(true)
        }
    }

    private func pill(_ text: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(Theme.Font.ui(13, .semibold)).foregroundStyle(Theme.bone)
                .padding(.horizontal, 16).frame(height: 32)
                .background(.ultraThinMaterial, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// Drag anywhere on the bar to scrub; the seek happens when the finger lifts.
private struct ScrubBar: View {
    let currentTime: Double
    let bufferedTime: Double
    let duration: Double
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onScrubEnd: () -> Void

    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height: CGFloat = dragging ? 10 : 6
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28)).frame(height: height)
                Capsule().fill(Color.white.opacity(0.4)).frame(width: width * fraction(bufferedTime), height: height)
                Capsule().fill(Theme.ember).frame(width: width * fraction(currentTime), height: height)
                Circle().fill(.white)
                    .frame(width: dragging ? 20 : 14, height: dragging ? 20 : 14)
                    .offset(x: width * fraction(currentTime) - (dragging ? 10 : 7))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled, width > 0 else { return }
                        dragging = true
                        onScrub(duration * Double(min(max(value.location.x / width, 0), 1)))
                    }
                    .onEnded { _ in
                        dragging = false
                        onScrubEnd()
                    }
            )
            .animation(.easeOut(duration: 0.15), value: dragging)
        }
        .frame(height: 32)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(PlayerControls.clock(currentTime)) of \(PlayerControls.clock(duration))")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            onScrub(min(max(currentTime + (direction == .increment ? 30 : -30), 0), duration))
            onScrubEnd()
        }
    }

    private func fraction(_ value: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(value / duration, 0), 1))
    }
}

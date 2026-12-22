import SwiftUI
import AetherEngineKit

/// Draws the engine's active subtitle cues. The engine decodes and times them but does not paint
/// them; the host does (cues are stamped in source PTS, so we compare against `sourceTime`).
struct SubtitleOverlay: View {
    @ObservedObject var engine: AetherEngine
    /// Raise the captions while the transport controls are on screen so they never overlap.
    var lifted: Bool

    #if os(tvOS)
    private static let fontSize: CGFloat = 46, restPadding: CGFloat = 68, liftedPadding: CGFloat = 210, maxWidth: CGFloat = 1500, sidePadding: CGFloat = 60
    #else
    private static let fontSize: CGFloat = 19, restPadding: CGFloat = 24, liftedPadding: CGFloat = 96, maxWidth: CGFloat = 640, sidePadding: CGFloat = 24
    #endif

    var body: some View {
        // ~10 Hz is plenty for caption timing and cheap.
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let t = engine.sourceTime
            let active = engine.subtitleCues.filter { $0.startTime <= t && t < $0.endTime }
            GeometryReader { geo in
                VStack(spacing: 8) {   // simultaneous cues stack instead of overprinting
                    ForEach(active) { cue in
                        switch cue.body {
                        case .text(let s): caption(Text(Self.clean(s)))
                        case .richText(let runs): caption(Self.styled(runs))
                        case .image(let img): bitmap(img, in: geo.size)
                        }
                    }
                }
                // The lift must come BEFORE the full-screen frame: applied after it, the padding only extended the view past the
                // bottom of the screen and the captions never moved (which is why every earlier change did nothing).
                .padding(.bottom, lifted ? Self.liftedPadding : Self.restPadding)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                .animation(.easeOut(duration: 0.25), value: lifted)
            }
            .allowsHitTesting(false)
        }
    }

    private func caption(_ text: Text) -> some View {
        text
            .font(Theme.Font.ui(Self.fontSize, .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .shadow(color: .black, radius: 2, x: 0, y: 2)
            .shadow(color: .black.opacity(0.9), radius: 8, x: 0, y: 3)
            .frame(maxWidth: Self.maxWidth)
            .padding(.horizontal, Self.sidePadding)
    }

    /// PGS / DVB bitmaps: placed where the disc authored them, scaled to the screen.
    private func bitmap(_ img: SubtitleImage, in size: CGSize) -> some View {
        let p = img.position
        return Image(decorative: img.cgImage, scale: 1)
            .resizable()
            .frame(width: p.width * size.width, height: p.height * size.height)
            .position(x: (p.minX + p.width / 2) * size.width, y: (p.minY + p.height / 2) * size.height)
            .frame(width: size.width, height: size.height)
    }

    /// Strip ASS override blocks and turn \N into real line breaks.
    private static func clean(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n")
        while let open = out.firstIndex(of: "{"), let close = out[open...].firstIndex(of: "}") {
            out.removeSubrange(open...close)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func styled(_ runs: [SubtitleTextRun]) -> Text {
        runs.reduce(Text("")) { acc, run in
            var t = Text(clean(run.text))
            if run.isItalic { t = t.italic() }
            if run.isBold { t = t.bold() }
            if run.isUnderlined { t = t.underline() }
            return acc + t
        }
    }
}

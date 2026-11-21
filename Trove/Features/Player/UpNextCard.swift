import SwiftUI

/// Netflix-style "Up next" card: episode art, title, countdown bar, Play now / Cancel.
/// Sits bottom-right; Play now takes focus as soon as it appears.
struct UpNextCard: View {
    let label: String
    let title: String
    var thumbnail: String?
    let secondsLeft: Int
    let total: Int
    let onPlay: () -> Void
    let onCancel: () -> Void

    @FocusState private var playFocused: Bool
    private var fraction: CGFloat { total > 0 ? CGFloat(total - secondsLeft) / CGFloat(total) : 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 22) {
                CachedImage(url: thumbnail.flatMap(URL.init(string:)), smartFit: true) { Theme.surface }
                    .frame(width: 220, height: 124).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.hair, lineWidth: 1))
                VStack(alignment: .leading, spacing: 6) {
                    Text("UP NEXT").font(Theme.Font.ui(17, .bold)).tracking(3.4).foregroundStyle(Theme.emberText)
                    Text(title).font(Theme.Font.display(30)).foregroundStyle(Theme.bone).lineLimit(2)
                    Text("\(label)  ·  in \(secondsLeft)s").font(Theme.Font.ui(20)).monospacedDigit().foregroundStyle(Theme.ash)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 22).padding(.top, 22)

            HStack(spacing: 12) {
                Button(action: onPlay) { Label("Play now", systemImage: "play.fill") }
                    .buttonStyle(CardPill(primary: true)).focusEffectDisabled()
                    .focused($playFocused)
                Button("Cancel", action: onCancel)
                    .buttonStyle(CardPill(primary: false)).focusEffectDisabled()
            }
            .padding(.horizontal, 22).padding(.vertical, 18)

            // Countdown bar: fills across the wait so the auto-play is visible and predictable.
            GeometryReader { g in
                Rectangle().fill(Theme.ember).frame(width: g.size.width * fraction)
                    .animation(.linear(duration: 1), value: secondsLeft)
            }
            .frame(height: 5).background(Color.white.opacity(0.14))
        }
        .frame(width: 640)
        .background(Color(hex: 0x0E0E12, opacity: 0.97))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sheet))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.sheet).stroke(Theme.hair, lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 36, y: 12)
        .onAppear { playFocused = true }
    }
}

/// Compact text pill sized for the card (PlayerButtonStyle is for round icon buttons).
private struct CardPill: ButtonStyle {
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label
                .font(Theme.Font.ui(23, .semibold))
                .foregroundStyle(primary ? Theme.pitch : Theme.bone)
                .padding(.horizontal, 28).frame(height: 58)
                .background(Capsule().fill(primary ? Theme.bone : Color.white.opacity(f ? 0.26 : 0.14)))
                .overlay(Capsule().inset(by: -3).stroke(Theme.ember, lineWidth: f ? 4 : 0))
                .scaleEffect(f ? 1.04 : 1)
                .animation(.easeOut(duration: 0.15), value: f)
        }
    }
}

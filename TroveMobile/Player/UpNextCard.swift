import SwiftUI

struct UpNextCard: View {
    let label: String
    let title: String
    let thumbnail: String?
    let secondsLeft: Int
    let total: Int
    let onPlay: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let url = thumbnail.flatMap(URL.init(string:)) {
                    Color.clear.frame(width: 96, height: 56)
                        .overlay { CachedImage(url: url, maxPixel: 400) { Theme.surface }.scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Up next in \(secondsLeft)s").font(Theme.Font.ui(12, .semibold)).foregroundStyle(Theme.ash).monospacedDigit()
                    Text("\(label) · \(title)").font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(2)
                }
            }
            ProgressLine(fraction: 1 - Double(secondsLeft) / Double(max(total, 1)))
            HStack(spacing: 8) {
                Button("Keep watching", action: onCancel)
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(Theme.glass))
                Button("Play now", action: onPlay)
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.pitch)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(Theme.bone))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width: 320)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}

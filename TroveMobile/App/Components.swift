import SwiftUI

/// Shared layout numbers: an 8-point grid with 20-point screen margins.
enum Layout {
    static let margin: CGFloat = 20
    static let gap: CGFloat = 12
    static let radius: CGFloat = 14
}

struct PosterCard: View {
    let item: MetaItem
    /// nil fills the grid column.
    var width: CGFloat? = 118
    var watched = false

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                CachedImage(url: item.poster.flatMap(URL.init(string:)), fallback: item.landscapeArt.flatMap(URL.init(string:)),
                            maxPixel: 600, metaId: item.id, smartFit: true) { ShimmerBlock() }
            }
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius))
            .overlay(RoundedRectangle(cornerRadius: Layout.radius).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if watched {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.signal, Theme.pitch.opacity(0.8))
                        .padding(6)
                }
            }
            .frame(width: width)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.name + (watched ? ", watched" : ""))
    }
}

/// A widescreen card with a progress line, for "Continue watching" and new episodes.
struct ContinueCard: View {
    let title: String
    let subtitle: String
    let art: String?
    let fallback: String?
    let metaId: String
    /// nil hides the progress line.
    var progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedImage(url: art.flatMap(URL.init(string:)), fallback: fallback.flatMap(URL.init(string:)),
                        maxPixel: 700, metaId: metaId, smartFit: true) { ShimmerBlock() }
                .frame(width: 232, height: 132)
                .overlay(alignment: .bottom) {
                    if let progress { ProgressLine(fraction: progress).padding(.horizontal, 12).padding(.bottom, 10) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
                Text(subtitle).font(Theme.Font.ui(13)).foregroundStyle(Theme.ash).lineLimit(1)
            }
        }
        .frame(width: 232, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ProgressLine: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.35))
                Capsule().fill(Theme.ember).frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct SectionHeader: View {
    let title: String
    var showsMore = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.Font.display(20)).foregroundStyle(Theme.bone)
            Spacer()
            if showsMore { Text("See all").font(Theme.Font.ui(13)).foregroundStyle(Theme.ash) }
        }
        .padding(.horizontal, Layout.margin)
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }
}

/// The main action on a screen. `accent` fills it with the artwork's colour, otherwise bone.
struct CapsuleButtonStyle: ButtonStyle {
    var accent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Font.ui(16, .semibold))
            .foregroundStyle(Theme.pitch)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(accent ? AnyShapeStyle(Theme.ember.richFill) : AnyShapeStyle(Theme.bone)))
            .shadow(color: accent ? Theme.ember.opacity(0.4) : .clear, radius: 14, y: 4)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Theme.Motion.focus, value: configuration.isPressed)
    }
}

struct GlassCircleButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 52
    var iconSize: CGFloat = 20
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(Theme.bone)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct Chip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(Theme.Font.ui(13, .semibold))
                .foregroundStyle(selected ? Theme.pitch : Theme.bone)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Capsule().fill(selected ? Theme.bone : Theme.glass))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.slate)
            Text(title).font(Theme.Font.display(22)).foregroundStyle(Theme.bone).multilineTextAlignment(.center)
            if let message {
                Text(message).font(Theme.Font.ui(14)).foregroundStyle(Theme.ash).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(CapsuleButtonStyle()).frame(width: 200).padding(.top, 8)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

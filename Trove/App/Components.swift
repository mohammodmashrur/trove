import SwiftUI

/// Reads focus from inside a Button's label (ButtonStyle itself can't see it reliably).
struct FocusLabel<Content: View>: View {
    @Environment(\.isFocused) private var focused
    let content: (Bool) -> Content
    var body: some View { content(focused) }
}

struct EmberPill: ButtonStyle {
    @Environment(\.accent) private var accent
    @Environment(\.heroInk) private var ink
    /// On bright artwork the accent is deepened and given white text, so the button never melts into the picture.
    private var base: Color { ink.bright ? accent.mix(with: .black, by: 0.12) : accent }
    private var label: Color { base.luma > 0.55 ? Theme.pitch : .white }
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label.font(Theme.Font.ui(27, .semibold)).foregroundStyle(label)
                .padding(.horizontal, 38).frame(height: 74)
                .background(Capsule().fill(f ? base.mix(with: .white, by: 0.12) : base))
                .overlay(Capsule().stroke(ink.bright ? Color.white.opacity(0.35) : Color.white.opacity(0.22), lineWidth: 1.5))
                .shadow(color: Color.black.opacity(0.35), radius: 14, y: 6)
                .shadow(color: accent.opacity(f ? 0.6 : 0), radius: f ? 30 : 0, y: f ? 8 : 0)
                .scaleEffect(f ? 1.07 : 1).animation(Theme.Motion.focusPop, value: f)
        }
    }
}

struct GlassPill: ButtonStyle {
    @Environment(\.heroInk) private var ink
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label.font(Theme.Font.ui(27, .semibold)).foregroundStyle(ink.ink)
                .padding(.horizontal, 38).frame(height: 74)
                // Frosted so it reads on any artwork, then tinted to suit the text colour.
                .background(.ultraThinMaterial, in: Capsule())
                .background(Capsule().fill(f ? (ink.bright ? Color.white.opacity(0.85) : Theme.glassLift) : (ink.bright ? Color.white.opacity(0.55) : Color.black.opacity(0.28))))
                .overlay(Capsule().stroke(ink.bright ? Color.black.opacity(0.10) : Color.white.opacity(0.14), lineWidth: 1).opacity(f ? 0 : 1))
                .scaleEffect(f ? 1.06 : 1).animation(Theme.Motion.focus, value: f)
        }
    }
}

/// Top-bar icon button: always light-on-dark frosted glass, independent of the artwork (the corner of an image
/// can be very different from the area where the text sits, so it must not depend on it).
struct IconButton: ButtonStyle {
    @Environment(\.accent) private var accent
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label.font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.bone)
                .frame(width: 60, height: 60)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.icon))
                .background(RoundedRectangle(cornerRadius: Theme.Radius.icon).fill(Color.black.opacity(f ? 0.62 : 0.46)))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.icon).stroke(Color.white.opacity(0.16), lineWidth: 1).opacity(f ? 0 : 1))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.icon).inset(by: -3).stroke(accent, lineWidth: f ? 4 : 0))
                .scaleEffect(f ? 1.08 : 1).animation(Theme.Motion.focusPop, value: f)
        }
    }
}

/// Small filter chip (resolution etc.).
struct ChipStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label.font(Theme.Font.ui(23, .semibold))
                .foregroundStyle(selected ? Theme.pitch : Theme.bone)
                .padding(.horizontal, 26).frame(height: 54)
                .background(Capsule().fill(selected ? Theme.bone : (f ? Theme.glassLift : Theme.glass)))
                .overlay(Capsule().stroke(accent, lineWidth: f ? 3 : 0))
                .scaleEffect(f ? 1.04 : 1)
                .animation(Theme.Motion.focusPop, value: f)   // chips snapped with no transition at all
        }
    }
}

/// A focusable row for panels: own glass fill + inset ember ring, never the system
/// white plate. Corner radius is concentric with its container (inner = outer - padding).
struct PanelRow<Content: View>: View {
    @Environment(\.accent) private var accent
    let action: () -> Void
    @ViewBuilder var content: () -> Content
    var body: some View {
        Button(action: action) {
            FocusLabel { f in
                content()
                    .padding(.horizontal, 24).padding(.vertical, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(f ? Theme.glassLift : Theme.glass.opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2)
                        .stroke(accent, lineWidth: f ? 4 : 0))
                    .animation(Theme.Motion.focus, value: f)
            }
        }
        .buttonStyle(BareStyle())
        .focusEffectDisabled()
    }
}

/// Capsule badge used for quality / capability tags.
struct Badge: View {
    @Environment(\.accent) private var accent
    let text: String
    var hot = false
    var body: some View {
        Text(text).font(Theme.Font.ui(19, .bold))
            .foregroundStyle(hot ? Theme.pitch : Theme.mist)
            .padding(.horizontal, 12).frame(height: 32)
            .background(Capsule().fill(hot ? accent.mix(with: .white, by: 0.12) : Color.white.opacity(0.10)))
    }
}

/// Label-only style. On tvOS `.plain` still draws the system's white focus platter;
/// a custom style doesn't, so our own ring/fill is the only focus feedback.
struct BareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Player transport buttons: solid dark glass with full-strength bone icons so they
/// stay legible over any frame (the stock translucent style washes out on bright scenes).
struct PlayerButtonStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label
                .font(.system(size: prominent ? 38 : 28, weight: .semibold))
                .foregroundStyle(prominent ? Theme.pitch : Theme.bone)
                .frame(minWidth: prominent ? 104 : 76, minHeight: prominent ? 104 : 76)
                .padding(.horizontal, prominent ? 0 : 22)   // room around text labels, so "Next episode" never touches its edges
                .background(Capsule().fill(prominent ? Theme.bone : Color(hex: 0x0D0D11, opacity: 0.78)))
                .overlay(Capsule().stroke(Color.white.opacity(prominent ? 0 : 0.14), lineWidth: 1).opacity(f ? 0 : 1))
                .overlay(Capsule().inset(by: -3).stroke(accent, lineWidth: f ? 4 : 0))
                .scaleEffect(f ? 1.05 : 1)
                .animation(Theme.Motion.focus, value: f)
        }
    }
}

/// Text field for tvOS. The system draws its own focus platter on tvOS text fields, so we
/// don't layer a second well on top (that looked doubled); we only supply font, icon and keyboard traits.
struct TroveField: View {
    let placeholder: String
    @Binding var text: String
    var icon: String?
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 18) {
            if let icon { Image(systemName: icon).font(.system(size: 30, weight: .semibold)).foregroundStyle(Theme.slate) }
            TextField(placeholder, text: $text)
                .font(Theme.Font.ui(30))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(onSubmit)
        }
    }
}

/// Poster + title with our ember focus ring. Use inside a Button / NavigationLink with BareStyle.
struct PosterTileLabel: View {
    @Environment(\.accent) private var accent
    let poster: String?
    let background: String?
    let title: String

    var body: some View {
        FocusLabel { f in
            VStack(alignment: .leading, spacing: 12) {
                CachedImage(url: (poster ?? background).flatMap(URL.init(string:)),
                            fallback: background.flatMap(URL.init(string:))) { Theme.surface }
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Theme.Metrics.posterSize.width, height: Theme.Metrics.posterSize.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Color.white.opacity(0.10), lineWidth: 1).opacity(f ? 0 : 1))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2).stroke(accent, lineWidth: f ? 4 : 0))
                Text(title).font(Theme.Font.ui(21, .semibold)).foregroundStyle(f ? Theme.bone : Theme.ash).lineLimit(1)
                    .frame(width: Theme.Metrics.posterSize.width, alignment: .leading)
            }
            .animation(Theme.Motion.focus, value: f)
        }
    }
}

/// Centered empty / message state used across screens.
struct EmptyMessage: View {
    let icon: String
    let title: String
    var message: String?
    @State private var bob = false
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 60, weight: .light)).foregroundStyle(Theme.slate)
                .offset(y: bob ? -9 : 9)   // a slow idle float
                .onAppear { withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { bob = true } }
            Text(title).font(Theme.Font.display(38)).foregroundStyle(Theme.bone)
            if let message {
                Text(message).font(Theme.Font.ui(24)).foregroundStyle(Theme.ash).multilineTextAlignment(.center).frame(maxWidth: 760)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Category tab: text with an ember underline when selected, ember ring-free so it stays quiet.
struct TabStyle: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        FocusLabel { f in
            configuration.label.font(Theme.Font.ui(26, .semibold))
                .foregroundStyle(selected || f ? Theme.bone : Theme.bone.opacity(0.72))
                .shadow(color: .black.opacity(0.55), radius: 6)
                .padding(.horizontal, 6).padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(f && !selected ? Theme.bone.opacity(0.6) : .clear).frame(height: 3)   // the selected underline slides (see HomeView)
                }
                .scaleEffect(f ? 1.05 : 1).animation(Theme.Motion.focus, value: f)
        }
    }
}

/// Landscape artwork tile with just the title beneath (no provider names), ember ring on focus.
struct LandscapeTile: View {
    @Environment(\.accent) private var accent
    let image: String?
    let fallback: String?
    let title: String
    var metaId: String? = nil
    /// Release year, shown beside the title.
    var year: String? = nil
    /// Finished: shows a tick in the corner.
    var watched = false
    /// A small tag on the tile's corner (for example NEW).
    var badge: String? = nil
    var progress: Double?
    var width: CGFloat = 292
    /// Position in its shelf: drives the staggered entrance.
    var index: Int = 0
    /// Called when the tile gains focus (a shelf uses it to slide itself under the selector).
    var onFocus: (() -> Void)? = nil
    @State private var grown = false

    var body: some View {
        FocusLabel { f in
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .bottom) {
                    CachedImage(url: image.flatMap(URL.init(string:)), fallback: fallback.flatMap(URL.init(string:)), maxPixel: 700, metaId: metaId, smartFit: true) { ShimmerBlock() }
                        .frame(width: width, height: width * 9 / 16).clipped()
                        .overlay(alignment: .topLeading) {
                            if let badge {
                                Text(badge).font(Theme.Font.ui(16, .bold)).tracking(1.5).foregroundStyle(Theme.pitch)
                                    .padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(accent)).padding(10)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if watched {
                                Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                                    .frame(width: 32, height: 32).background(Circle().fill(Color.black.opacity(0.55)))
                                    .background(.ultraThinMaterial, in: Circle()).padding(10)
                                    .accessibilityLabel("Watched")
                            }
                        }
                    if let progress {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.25))
                                Rectangle().fill(accent).frame(width: g.size.width * (grown ? progress : 0))
                            }
                        }.frame(height: 6)
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Color.white.opacity(0.10), lineWidth: 1).opacity(f ? 0 : 1))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2).stroke(accent, lineWidth: f ? 4 : 0))
                .shadow(color: accent.opacity(f ? 0.45 : 0), radius: f ? 26 : 0, y: f ? 10 : 0)
                HStack(spacing: 10) {
                    Text(title).font(Theme.Font.ui(22, .semibold)).foregroundStyle(f ? Theme.bone : Theme.mist).lineLimit(1)
                    if let year { Text(year).font(Theme.Font.ui(20)).foregroundStyle(Theme.ash).monospacedDigit().fixedSize() }   // always whole, even when the title is cut
                }
                .frame(width: width, alignment: .leading)
            }
            // A little lift and a playful tilt on focus.
            .scaleEffect(f ? 1.06 : 1)
            .rotationEffect(.degrees(f ? -0.9 : 0))
            .animation(Theme.Motion.focusPop, value: f)
            .onChange(of: f) { _, now in if now { onFocus?() } }
        }
        .entrance(index)
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.25)) { grown = true } }
    }
}


extension View {
    /// A shelf that ends at the page margin: tiles fade out before the right edge instead of running off the screen.
    func shelfEdgeFade() -> some View {
        mask {
            GeometryReader { g in
                let edge = Theme.Spacing.edgePadding
                let w = max(g.size.width, 1)
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: max(0, (w - edge - 90) / w)),
                                       .init(color: .clear, location: max(0, (w - edge + 4) / w))],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}

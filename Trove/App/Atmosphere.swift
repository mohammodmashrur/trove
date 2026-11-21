import SwiftUI
import UIKit

/// Warm gold and ember light that drifts slowly behind content, strongest along the bottom edge
/// (the "glow of treasure"). Purely decorative: not focusable, hidden from accessibility, and
/// still when Reduce Motion is on.
struct TreasureGlow: View {
    var intensity: Double = 0.5
    @State private var a = false
    @State private var b = false
    @State private var c = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                blob(accent.mix(with: .white, by: 0.4).opacity(0.95), accent.mix(with: .black, by: 0.2).opacity(0.5),
                     size: CGSize(width: w * 0.78, height: w * 0.5),
                     at: CGPoint(x: w * 0.28 + (a ? 110 : 0), y: h * 1.04 + (a ? -60 : 0)))
                blob(accent.shifted(hue: 0.025).mix(with: .white, by: 0.2).opacity(0.85), accent.shifted(hue: 0.04).mix(with: .black, by: 0.3).opacity(0.42),
                     size: CGSize(width: w * 0.56, height: w * 0.4),
                     at: CGPoint(x: w * 0.86 + (b ? -100 : 0), y: h * 1.02 + (b ? -70 : 0)))
                blob(accent.mix(with: .white, by: 0.55).opacity(0.5), accent.opacity(0.22),
                     size: CGSize(width: w * 0.4, height: w * 0.32),
                     at: CGPoint(x: w * 0.36 + (c ? 130 : 0), y: h * 0.08 + (c ? 90 : 0)))
                blob(accent.shifted(hue: -0.025).opacity(0.46), accent.shifted(hue: -0.04).mix(with: .black, by: 0.25).opacity(0.2),
                     size: CGSize(width: w * 0.32, height: w * 0.32),
                     at: CGPoint(x: w * 0.82 + (a ? -90 : 0), y: h * 0.4 + (b ? 100 : 0)))
            }
            // No blur: each blob is already a feathered radial gradient, and a full-screen blur re-run every frame
            // behind an endlessly drifting glow was the biggest cost on the TV. The blend is one cheap layer.
            .blendMode(.screen)
            .opacity(intensity * 0.6)   // a real TV is much brighter than a monitor: keep the glow gentle
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) { a = true }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { b = true }
            withAnimation(.easeInOut(duration: 17).repeatForever(autoreverses: true)) { c = true }
        }
    }

    private func blob(_ inner: Color, _ outer: Color, size: CGSize, at: CGPoint) -> some View {
        // Rasterised once into a texture; drifting it is then just moving that texture on the GPU.
        // A Gaussian-style falloff (many eased stops) melts into its neighbours; a 3-stop gradient reads as a dome.
        let stops: [Gradient.Stop] = (0...10).map { i in
            let t = Double(i) / 10
            let fade = i == 10 ? 0 : exp(-3.4 * t * t)
            return .init(color: (t < 0.5 ? inner : outer).opacity(fade), location: t)
        }
        // Drawn at a quarter of the size, softened there (cheap: 1/16 of the pixels), rasterised, then scaled up:
        // the bilinear upscale is itself a smoothing step, which removes banding rings and keeps the glow a melt, not domes.
        let k: CGFloat = 4
        return Ellipse()
            .fill(RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: size.width * 1.35 / 2 / k))
            .frame(width: size.width * 1.35 / k, height: size.height * 1.35 / k)
            .blur(radius: 7)
            .drawingGroup()
            .scaleEffect(k)
            .position(at)
    }
}

/// Dark-to-clear fade for a screen header. Replaces hairlines and solid bars.
struct TopFade: View {
    var height: CGFloat = 220
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.pitch.opacity(0.97), location: 0),
                               .init(color: Theme.pitch.opacity(0.72), location: 0.55),
                               .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The shared screen ground: pitch black with the drifting glow.
    func troveAtmosphere(_ glow: Double = 0.4) -> some View {
        background {
            ZStack { Theme.pitch; TreasureGlow(intensity: glow) }.ignoresSafeArea()
        }
    }
}

/// Text and control colours that suit the artwork behind them: dark ink on bright art, light on dark.
struct HeroInk: Equatable {
    var bright: Bool
    var ink: Color
    var soft: Color
    var accent: Color
    var glass: Color
    var tick: Color
    var scrim: Color

    static let light = HeroInk(bright: false, ink: Theme.bone, soft: Theme.mist, accent: Theme.emberText,
                               glass: Color.white.opacity(0.13), tick: Color(hex: 0x55535C), scrim: Theme.pitch)
    static let dark = HeroInk(bright: true, ink: Color(hex: 0x111115), soft: Color(hex: 0x111115, opacity: 0.80),
                              accent: Color(hex: 0xA8205A), glass: Color(hex: 0x111115, opacity: 0.10),
                              tick: Color(hex: 0x111115, opacity: 0.30), scrim: Color(hex: 0xF4F1EA))

    /// `leftLuma` is the brightness (0...1) of the artwork where the copy sits.
    static func forArt(leftLuma: Double) -> HeroInk { leftLuma > 0.46 ? .dark : .light }
}

private struct HeroInkKey: EnvironmentKey { static let defaultValue = HeroInk.light }
private struct AccentKey: EnvironmentKey { static let defaultValue = Theme.rose }
extension EnvironmentValues {
    /// The action colour: the house rose by default, the artwork's own colour on Home.
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
    var heroInk: HeroInk {
        get { self[HeroInkKey.self] }
        set { self[HeroInkKey.self] = newValue }
    }
}

extension Color {
    /// Perceived brightness 0...1.
    var luma: Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Double(0.2126 * r + 0.7152 * g + 0.0722 * b)
    }
    /// The same colour with its hue rotated by `hue` (a fraction of the colour wheel): analogous tones for the glow.
    func shifted(hue delta: Double) -> Color {
        var h: CGFloat = 0, sa: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &sa, brightness: &b, alpha: &a)
        var nh = Double(h) + delta; nh -= floor(nh)
        return Color(UIColor(hue: CGFloat(nh), saturation: sa, brightness: b, alpha: a))
    }
}

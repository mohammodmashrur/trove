import SwiftUI

/// A set of flat, graphic profile avatars drawn in code (no image assets): a gradient ground with a
/// bold shape motif. Each is drawn on a 100x100 grid and clipped to a circle by `AvatarArtView`.
enum AvatarArt {
    static let names = ["Ember", "Orbit", "Prism", "Wave", "Bloom", "Sunset", "Peaks", "Pixel", "Eyes", "Spark"]
    static var count: Int { names.count }

    /// Draws avatar `index` into `size`.
    static func draw(_ index: Int, in ctx: inout GraphicsContext, size: CGSize) {
        let s = size.width / 100
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
        func ground(_ a: UInt32, _ b: UInt32, from: CGPoint = CGPoint(x: 0, y: 0), to: CGPoint? = nil) {
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(hex: a), Color(hex: b)]), startPoint: from, endPoint: to ?? CGPoint(x: size.width, y: size.height)))
        }
        func circle(_ cx: Double, _ cy: Double, _ r: Double, _ c: Color) {
            ctx.fill(Path(ellipseIn: rect(cx - r, cy - r, r * 2, r * 2)), with: .color(c))
        }
        func poly(_ pts: [(Double, Double)], _ c: Color) {
            var path = Path(); path.move(to: p(pts[0].0, pts[0].1)); for q in pts.dropFirst() { path.addLine(to: p(q.0, q.1)) }; path.closeSubpath()
            ctx.fill(path, with: .color(c))
        }

        switch index % count {
        case 0: // Ember: the Trove disc with its play-triangle counter
            ground(0xFF7BA6, 0xDE2F66)
            var disc = Path(ellipseIn: rect(24, 24, 52, 52))
            disc.move(to: p(43, 38)); disc.addLine(to: p(43, 62)); disc.addLine(to: p(64, 50)); disc.closeSubpath()
            ctx.fill(disc, with: .color(Color(hex: 0xFFF6EC)), style: FillStyle(eoFill: true))
        case 1: // Orbit: ringed planet and a moon
            ground(0x2B1B6B, 0x0B0A2A, from: p(0, 0), to: p(100, 100))
            for (x, y) in [(18.0, 22.0), (82, 16), (74, 84), (12, 76)] { circle(x, y, 1.6, .white.opacity(0.8)) }
            circle(50, 52, 24, Color(hex: 0xFF9A5C))
            ctx.fill(Path(ellipseIn: rect(26, 40, 48, 22)).strokedPath(StrokeStyle(lineWidth: 5 * s)), with: .color(Color(hex: 0xFFE3C2).opacity(0.9)))
            circle(78, 26, 7, Color(hex: 0xC9B8FF))
        case 2: // Prism: overlapping triangles
            ground(0x00C2B8, 0x2552E8)
            poly([(50, 14), (88, 80), (12, 80)], .white.opacity(0.28))
            poly([(50, 30), (76, 74), (24, 74)], Color(hex: 0xFFE14D).opacity(0.9))
            poly([(50, 46), (64, 70), (36, 70)], Color(hex: 0xFF4D8D))
        case 3: // Wave: layered bands
            ground(0xFFB34D, 0xFF4D6D, from: p(50, 0), to: p(50, 100))
            circle(50, 38, 14, Color(hex: 0xFFF1D6))
            for (i, c) in [0x7A3CFF, 0x4A1FD6, 0x2A0F9E].enumerated() {
                var w = Path(); let y0 = 52.0 + Double(i) * 14
                w.move(to: p(0, y0))
                for x in stride(from: 0.0, through: 100.0, by: 4) { w.addLine(to: p(x, y0 + 5 * sin((x / 100 * 2 * .pi) + Double(i) * 1.3))) }
                w.addLine(to: p(100, 100)); w.addLine(to: p(0, 100)); w.closeSubpath()
                ctx.fill(w, with: .color(Color(hex: UInt32(c))))
            }
        case 4: // Bloom: petals
            ground(0xFF5FA2, 0x6A2BD9)
            for k in 0..<6 {
                let a = Double(k) / 6 * 2 * .pi
                circle(50 + 17 * cos(a), 50 + 17 * sin(a), 17, .white.opacity(0.32))
            }
            circle(50, 50, 10, Color(hex: 0xFFE14D))
        case 5: // Sunset: retro striped sun
            ground(0x3B0F6E, 0xFF5E7E, from: p(50, 0), to: p(50, 100))
            circle(50, 54, 28, Color(hex: 0xFFC84D))
            for i in 0..<5 { ctx.fill(Path(rect(0, 56 + Double(i) * 8, 100, 2.5 + Double(i) * 1.1)), with: .color(Color(hex: 0x3B0F6E).opacity(0.92))) }
            ctx.fill(Path(rect(0, 92, 100, 8)), with: .color(Color(hex: 0x240A45)))
        case 6: // Peaks: mountains under a moon
            ground(0x0F2A6B, 0x58B6D6, from: p(50, 0), to: p(50, 100))
            circle(72, 28, 10, Color(hex: 0xFFF6D6))
            poly([(-5, 100), (34, 36), (74, 100)], Color(hex: 0x1A3F8C))
            poly([(30, 100), (66, 46), (105, 100)], Color(hex: 0x0E2560))
            poly([(34, 36), (27, 50), (41, 50)], .white.opacity(0.9))
        case 7: // Pixel: mirrored identicon
            ground(0x14102B, 0x2A1E5C)
            let on: [[Int]] = [[1, 0, 1], [1, 1, 0], [0, 1, 1], [1, 1, 1], [1, 0, 0]]
            let cell = 13.0, ox = 50 - cell * 2.5, oy = 50 - cell * 2.5
            for (r, row) in on.enumerated() {
                for (c, v) in row.enumerated() where v == 1 {
                    for cc in [c, 4 - c] { ctx.fill(Path(roundedRect: rect(ox + Double(cc) * cell + 0.6, oy + Double(r) * cell + 0.6, cell - 1.2, cell - 1.2), cornerRadius: 2 * s),
                                                     with: .color(Color(hex: r % 2 == 0 ? 0x4DF3C8 : 0xFF6FB5))) }
                }
            }
        case 8: // Eyes: a friendly face
            ground(0xB6F24D, 0x1FB86B)
            circle(36, 46, 13, .white); circle(64, 46, 13, .white)
            circle(39, 48, 6, Color(hex: 0x10261A)); circle(67, 48, 6, Color(hex: 0x10261A))
            var smile = Path(); smile.addArc(center: p(50, 56), radius: 18 * s, startAngle: .degrees(25), endAngle: .degrees(155), clockwise: false)
            ctx.stroke(smile, with: .color(Color(hex: 0x10261A)), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round))
        default: // Spark: starburst
            ground(0xFF3D9A, 0xFF9F2E)
            var star = Path()
            for k in 0..<16 {
                let a = Double(k) / 16 * 2 * .pi - .pi / 2, r = k % 2 == 0 ? 36.0 : 15.0
                let pt = p(50 + r * cos(a), 50 + r * sin(a)); k == 0 ? star.move(to: pt) : star.addLine(to: pt)
            }
            star.closeSubpath()
            ctx.fill(star, with: .color(Color(hex: 0xFFF6C9)))
            circle(50, 50, 8, Color(hex: 0xFF3D9A))
        }
    }
}

/// A circular avatar: one of the drawn graphics.
struct AvatarArtView: View {
    let index: Int
    var size: CGFloat = 56
    var body: some View {
        Canvas { ctx, sz in AvatarArt.draw(index, in: &ctx, size: sz) }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: max(1, size / 60)))
            .accessibilityLabel("Profile avatar")
    }
}

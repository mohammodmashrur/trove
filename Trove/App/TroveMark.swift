import SwiftUI

/// The wordmark's "o": a disc whose counter is a play triangle, punched out
/// (even-odd) so it shows whatever is behind it. Spec §5.
struct OShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.addEllipse(in: CGRect(x: rect.minX, y: rect.minY, width: 100 * s, height: 100 * s))
        path.move(to: p(32, 22)); path.addLine(to: p(32, 78)); path.addLine(to: p(80, 50)); path.closeSubpath()
        return path
    }
}

struct OTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(32, 22)); path.addLine(to: p(32, 78)); path.addLine(to: p(80, 50)); path.closeSubpath()
        return path
    }
}

/// Spacing around the drawn "o", as fractions of the type size. The negative tracking on "tr" also pulls its trailing
/// edge in (so the o sat tight against the r while the v had room); the left value pays that back, and the right is
/// a touch smaller because the v's open diagonal looks further away than its box says.
enum WordmarkSpacing {
    static let left: CGFloat = 0.060
    static let right: CGFloat = 0.066
}

/// `trove`, lowercase, Bricolage 800, −0.035em, with the drawn o.
struct TroveWordmark: View {
    var size: CGFloat = 60
    var color: Color = Theme.bone

    var body: some View {
        HStack(spacing: 0) {
            Text("tr")
            OShape().fill(color, style: FillStyle(eoFill: true))
                .frame(width: size * 0.555, height: size * 0.555)
                .padding(.leading, size * WordmarkSpacing.left).padding(.trailing, size * WordmarkSpacing.right)
            Text("ve")
        }
        .font(Theme.Font.display(size))
        .tracking(-0.035 * size)
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("trove")
    }
}

/// Boot sequence (spec §5): ember triangle, bone disc closes around it, `tr`/`ve`
/// slide in, ember bloom rises, then hand off. Plays once, ~2.3 s.
struct LaunchAnimationView: View {
    let onFinished: () -> Void
    private let size: CGFloat = 180

    @State private var triScale: CGFloat = 1.55
    @State private var triOpacity = 0.0
    @State private var discScale: CGFloat = 1.5
    @State private var discOpacity = 0.0
    @State private var trOffset: CGFloat = -78
    @State private var veOffset: CGFloat = 78
    @State private var lettersOpacity = 0.0
    @State private var bloom = 0.0
    @State private var handoff = false

    var body: some View {
        ZStack {
            Theme.pitch.ignoresSafeArea()
            RadialGradient(colors: [Theme.ember.opacity(0.22), Theme.ember.opacity(0.05), .clear],
                           center: UnitPoint(x: 0.5, y: 0.54), startRadius: 0, endRadius: 520)
                .drawingGroup().opacity(bloom).ignoresSafeArea()

            HStack(spacing: 0) {
                Text("tr").offset(x: trOffset).opacity(lettersOpacity)
                ZStack {
                    OTriangle().fill(Theme.ember).scaleEffect(handoff ? 3.1 : triScale).opacity(handoff ? 0 : triOpacity)
                    OShape().fill(Theme.bone, style: FillStyle(eoFill: true))
                        .scaleEffect(discScale).opacity(handoff ? 0 : discOpacity)
                }
                .frame(width: size * 0.555, height: size * 0.555)
                .padding(.leading, size * WordmarkSpacing.left).padding(.trailing, size * WordmarkSpacing.right)
                Text("ve").offset(x: veOffset).opacity(lettersOpacity)
            }
            .font(Theme.Font.display(size))
            .tracking(-0.035 * size)
            .foregroundStyle(Theme.bone)
            // Flattened to one GPU texture: the slides, scales and fades then only move a texture each frame
            // instead of re-laying-out text and re-filling paths (that is what stuttered on the TV).
            .drawingGroup()
        }
        .opacity(handoff ? 0 : 1)
        .task { await run() }
    }

    private func run() async {
        let ease = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.65)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { triScale = 1; triOpacity = 1 }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(ease) { discScale = 1; discOpacity = 1 }
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.65)) { trOffset = 0; veOffset = 0; lettersOpacity = 1 }
        try? await Task.sleep(for: .milliseconds(650))
        withAnimation(.easeOut(duration: 0.7)) { bloom = 1 }
        try? await Task.sleep(for: .milliseconds(550))
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { handoff = true }
        try? await Task.sleep(for: .milliseconds(500))
        onFinished()
    }
}

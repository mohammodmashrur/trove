import SwiftUI

/// The brand loader: the Trove disc's play triangle, pulsing inside a spinning ember arc.
struct TroveLoader: View {
    var size: CGFloat = 72
    @State private var spin = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Theme.bone.opacity(0.12), lineWidth: size * 0.07)
            Circle().trim(from: 0, to: 0.32)
                .stroke(AngularGradient(colors: [Theme.ember.opacity(0), Theme.ember], center: .center, startAngle: .degrees(0), endAngle: .degrees(115)),
                        style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                .rotationEffect(.degrees(spin ? 360 : 0))
            OTriangle().fill(Theme.ember).frame(width: size * 0.4, height: size * 0.4)
                .scaleEffect(pulse ? 1.12 : 0.88).offset(x: size * 0.02)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityLabel("Loading")
    }
}

/// A placeholder block with a soft highlight sweeping across it, shown while artwork loads.
struct ShimmerBlock: View {
    @State private var sweep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            Rectangle().fill(Theme.surface)
                .overlay {
                    LinearGradient(colors: [.clear, Color.white.opacity(0.09), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.6)
                        .offset(x: sweep ? g.size.width : -g.size.width * 0.6)
                }
                .clipped()
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { sweep = true }
        }
    }
}

/// Fade-and-rise entrance, staggered by position so a shelf fills in left to right.
struct Entrance: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(x: shown || reduceMotion ? 0 : 70, y: shown || reduceMotion ? 0 : 18)
            .rotationEffect(.degrees(shown || reduceMotion ? 0 : 5), anchor: .bottomLeading)   // dealt in like a card
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            .onAppear {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.7).delay(Double(min(index, 9)) * 0.06)) { shown = true }
            }
    }
}
extension View {
    func entrance(_ index: Int = 0) -> some View { modifier(Entrance(index: index)) }
}

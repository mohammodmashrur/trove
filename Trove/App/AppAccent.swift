import SwiftUI

/// The app-wide accent: the colour of the title currently on screen. Home sets it from the hero, the title page
/// from its artwork, the player from what is playing. Reading it inside a view body keeps that view up to date.
@Observable final class AppAccent: @unchecked Sendable {
    static let shared = AppAccent()
    var color: Color { claims.last { $0.color != nil }?.color ?? base }

    /// The colour when no screen has claimed one: Home's hero.
    private var base: Color = Theme.rose
    /// Screens showing a single title (iPhone), newest last. While one is up, a colour arriving late from a
    /// screen underneath cannot repaint it.
    private var claims: [(id: UUID, color: Color?)] = []

    /// Switches the shared colour.
    /// Instant on purpose: the hero fades its own colours, and animating this would re-run every screen's body each frame.
    @MainActor func set(_ c: Color) {
        guard c != base else { return }
        instantly { base = c }
    }

    @MainActor func claim(_ id: UUID) {
        guard claims.last?.id != id else { return }
        instantly {
            let held = claims.first { $0.id == id }?.color
            claims.removeAll { $0.id == id }
            claims.append((id, held))
        }
    }

    /// Ignored once the screen has gone, so a slow artwork download changes nothing.
    @MainActor func set(_ c: Color, for id: UUID) {
        guard let i = claims.firstIndex(where: { $0.id == id }), claims[i].color != c else { return }
        instantly { claims[i].color = c }
    }

    @MainActor func release(_ id: UUID) {
        instantly { claims.removeAll { $0.id == id } }
    }

    @MainActor private func instantly(_ change: () -> Void) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t, change)
    }
}

/// Colours this screen from one title's artwork for as long as it is on screen.
private struct TitleAccent: ViewModifier {
    let artwork: URL?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { AppAccent.shared.claim(id) }
            .onDisappear { AppAccent.shared.release(id) }
            .task(id: artwork) {
                guard let artwork else { return }
                let tint = await TintExtractor.shared.tint(for: artwork)
                guard !Task.isCancelled else { return }
                AppAccent.shared.claim(id)
                AppAccent.shared.set(tint.accent, for: id)
            }
    }
}

extension View {
    func titleAccent(_ artwork: URL?) -> some View { modifier(TitleAccent(artwork: artwork)) }
}

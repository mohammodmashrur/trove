import SwiftUI

/// The app-wide accent: the colour of the title currently on screen. Home sets it from the hero, the title page
/// from its artwork, the player from what is playing. Reading it inside a view body keeps that view up to date.
@Observable final class AppAccent: @unchecked Sendable {
    static let shared = AppAccent()
    var color: Color = Theme.rose

    /// Switches to a new colour.
    /// Instant on purpose: the hero fades its own colours, and animating this would re-run every screen's body each frame.
    @MainActor func set(_ c: Color) {
        guard c != color else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { color = c }
    }
}

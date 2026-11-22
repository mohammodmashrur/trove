#if os(tvOS)
import SwiftUI
import UIKit

/// A transparent, focusable pad that takes remote presses through UIKit (`pressesBegan`)
/// instead of SwiftUI's `.onMoveCommand`. Since tvOS 18 the focus engine drops the first
/// directional press routed through onMoveCommand after a view loads and whenever the
/// direction changes (Apple Developer Forums thread 764582) -- still present on the tvOS 27
/// simulator -- which made scrub seeking and control-reveal eat presses at random.
/// UIKit press delivery on the focused view does not have that failure mode.
///
/// Two modes:
/// - `catcher`: owns focus while the transport is hidden. Any directional/select press
///   reveals the controls; left/right additionally seek. Menu and Play/Pause fall through
///   to super so `.onExitCommand` / `.onPlayPauseCommand` keep working.
/// - `scrub`: the scrub bar. Left/right seek, Select toggles play/pause, Up/Down fall
///   through so focus moves to the neighbouring controls.
struct RemotePad: UIViewRepresentable {
    enum Mode { case catcher, scrub }

    let mode: Mode
    var onSeek: (Double) -> Void = { _ in }
    var onSelect: () -> Void = {}
    var onReveal: () -> Void = {}
    var onFocusChange: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> PadView {
        let v = PadView()
        v.padMode = mode
        v.handlers = self
        return v
    }

    func updateUIView(_ uiView: PadView, context: Context) {
        uiView.padMode = mode
        uiView.handlers = self
    }

    final class PadView: UIView {
        var padMode: Mode = .catcher
        var handlers: RemotePad?

        override var canBecomeFocused: Bool { true }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            if context.nextFocusedView === self {
                handlers?.onFocusChange(true)
            } else if context.previouslyFocusedView === self {
                handlers?.onFocusChange(false)
            }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses {
                switch (padMode, press.type) {
                case (_, .leftArrow):
                    handlers?.onSeek(-10)
                case (_, .rightArrow):
                    handlers?.onSeek(10)
                case (.scrub, .select):
                    handlers?.onSelect()
                case (.catcher, .select), (.catcher, .upArrow), (.catcher, .downArrow):
                    handlers?.onReveal()
                default:
                    super.pressesBegan(presses, with: event)
                    return
                }
            }
        }
    }
}
#endif

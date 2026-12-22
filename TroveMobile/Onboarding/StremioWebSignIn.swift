import AuthenticationServices
import UIKit

/// Shows Stremio's own sign-in page in the system's sign-in sheet.
///
/// Stremio's pairing flow never redirects back to an app, so the sheet is not waiting for a callback: the app
/// polls for approval (`AccountStore.beginLinkSignIn`) and calls `close()` once it has the key. The system sheet
/// keeps the password entirely on Stremio's side, and shares Safari's sign-in so Apple/Facebook sign-in works.
@MainActor
final class StremioWebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    var isOpen: Bool { session != nil }

    /// Returns false when the sheet could not be shown. `onUserClose` fires only when the viewer closes it.
    func open(_ url: URL, onUserClose: @escaping @MainActor @Sendable () -> Void) -> Bool {
        close()
        let id = UUID()
        currentId = id
        let new = ASWebAuthenticationSession(url: url, callback: .customScheme("trove")) { [weak self] _, _ in
            Task { @MainActor in
                // `close()` clears the id first, so our own cancel is never mistaken for the viewer's.
                guard let self, self.currentId == id else { return }
                self.session = nil
                self.currentId = nil
                onUserClose()
            }
        }
        new.presentationContextProvider = self
        new.prefersEphemeralWebBrowserSession = false
        session = new
        if new.start() { return true }
        session = nil
        currentId = nil
        return false
    }

    func close() {
        currentId = nil
        session?.cancel()
        session = nil
    }

    private var currentId: UUID?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap(\.keyWindow).first ?? ASPresentationAnchor()
    }
}

import Foundation
import Observation

/// Owns Stremio account sign-in state. The auth key lives in the Keychain,
/// not in addons.json or UserDefaults -- it's the one real secret this app holds.
@MainActor
@Observable
final class AccountStore {
    enum Status: Equatable {
        case signedOut
        case linking(code: String, approveURL: String)
        case signedIn(email: String?)
    }

    private(set) var status: Status = .signedOut
    private(set) var lastError: String?
    private(set) var isSyncing = false

    private let authKeyKeychainKey: String
    private var pollTask: Task<Void, Never>?
    /// Pairing codes are short-lived; stop showing a dead QR after this long.
    private static let codeLifetime: TimeInterval = 300

    init(scope: ProfileScope) {
        authKeyKeychainKey = scope.key("authKey")
        if let savedKey = Keychain.get(authKeyKeychainKey) {
            authKey = savedKey
            status = .signedIn(email: nil)
        }
    }

    private(set) var authKey: String?
    /// Email of the signed-in Stremio account (filled in by `refreshUser`).
    private(set) var userEmail: String?

    var isSignedIn: Bool { if case .signedIn = status { return true } else { return false } }

    /// Asks Stremio who is signed in. Failure is silent: the profile just keeps its default name.
    func refreshUser() async {
        guard let authKey, let user = try? await StremioAPI.user(authKey: authKey) else { return }
        userEmail = user.email
        status = .signedIn(email: user.email)
    }

    /// "jane.doe@example.com" -> "Jane Doe"
    static func displayName(fromEmail email: String?) -> String {
        guard let email, let at = email.firstIndex(of: "@"), at != email.startIndex else { return "" }
        let local = email[..<at].split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""   // drop "+tag"
        return local.split(whereSeparator: { ".-_".contains($0) })
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    /// Starts a QR/code pairing session and polls until the user approves it
    /// on their phone or computer at link.stremio.com -- no password typed
    /// on the Apple TV remote.
    func beginLinkSignIn() {
        lastError = nil
        pollTask?.cancel()
        pollTask = Task {
            do {
                let linkInfo = try await StremioAPI.createLink()
                status = .linking(code: linkInfo.code, approveURL: linkInfo.link)
                let deadline = Date().addingTimeInterval(Self.codeLifetime)
                var failures = 0
                while !Task.isCancelled {
                    if Date() > deadline {
                        lastError = "That code expired. Show a new one to try again."
                        status = .signedOut
                        return
                    }
                    do {
                        let key = try await StremioAPI.readLink(code: linkInfo.code)
                        authKey = key
                        Keychain.set(key, for: authKeyKeychainKey)
                        status = .signedIn(email: nil)
                        return
                    } catch StremioAPI.APIClientError.notReady {
                        failures = 0
                        try await Task.sleep(for: .seconds(2))
                    } catch {
                        // A network blip while waiting should not kill the pairing; give up after a few in a row.
                        failures += 1
                        if failures >= 5 {
                            lastError = "Lost connection while waiting for approval. Check your network and try again."
                            status = .signedOut
                            return
                        }
                        try await Task.sleep(for: .seconds(3))
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                lastError = "Couldn't start sign-in. Check your network connection and try again."
                status = .signedOut
            }
        }
    }

    func cancelLinkSignIn() {
        pollTask?.cancel()
        lastError = nil
        status = .signedOut
    }

    /// Lets screens surface a failure (for example a failed add-on sync) next to the account controls.
    func report(_ message: String?) { lastError = message }

    func signOut() {
        pollTask?.cancel()
        authKey = nil
        userEmail = nil
        Keychain.delete(authKeyKeychainKey)
        status = .signedOut
    }

    /// Pulls the account's synced addon collection -- the same list every
    /// signed-in Stremio app shows -- and returns it as installable Addons.
    func syncAddons() async throws -> [Addon] {
        guard let authKey else { return [] }
        isSyncing = true
        defer { isSyncing = false }
        let descriptors = try await StremioAPI.addonCollection(authKey: authKey)
        return descriptors.compactMap { descriptor in
            guard let url = URL(string: descriptor.transportUrl) else { return nil }
            return Addon(transportUrl: url, manifest: descriptor.manifest)
        }
    }
}

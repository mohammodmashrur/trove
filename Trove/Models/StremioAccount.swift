import Foundation

/// Mirrors the request/response shapes from stremio-core's own
/// src/types/api/{request,response}.rs -- the same account API the desktop
/// and mobile Stremio apps use, including the TV-friendly QR/code pairing
/// flow at link.stremio.com (so signing in here never needs a password typed
/// on the Siri Remote).
enum StremioAPI {
    static let base = URL(string: "https://api.strem.io/api")!
    /// Device-pairing (QR) lives on its own host, separate from the main API.
    static var linkBase: URL {
        #if DEBUG
        // TROVE_DEBUG_LINK_BASE=https://unreachable.invalid/api exercises the sign-in failure path.
        if let o = ProcessInfo.processInfo.environment["TROVE_DEBUG_LINK_BASE"], let u = URL(string: o) { return u }
        #endif
        return URL(string: "https://link.stremio.com/api")!
    }

    struct LinkCodeResponse: Decodable, Sendable {
        let code: String
        let link: String
        let qrcode: String
    }

    struct LinkAuthKeyResponse: Decodable, Sendable {
        let authKey: String
    }

    struct AuthResult: Decodable, Sendable {
        let authKey: String
        let user: AccountUser
    }

    struct AccountUser: Decodable, Sendable {
        let id: String?
        let email: String?
    }

    /// What addonCollectionGet/Set exchange -- same shape as the
    /// `{transportUrl, transportName, manifest}` entries Cinemeta's own
    /// addon_catalog endpoint returns.
    struct Descriptor: Codable, Sendable {
        let transportUrl: String
        let manifest: AddonManifest
    }

    struct CollectionResult: Decodable, Sendable {
        let addons: [Descriptor]
    }

    private struct Envelope<T: Decodable>: Decodable {
        let result: T?
        let error: APIError?

        func unwrap() throws -> T {
            if let error { throw APIClientError.server(error.message) }
            guard let result else { throw APIClientError.notReady }
            return result
        }
    }

    private struct APIError: Decodable { let message: String }

    enum APIClientError: Error, LocalizedError {
        case server(String)
        case notReady

        var errorDescription: String? {
            switch self {
            case .server(let message): return message
            case .notReady: return "Not approved yet"
            }
        }
    }

    /// GET link.stremio.com/api/v2/create?type=Create -- starts a pairing session; show `link`/`qrcode`
    /// to the user and poll `readLink(code:)` with the returned `code`.
    static func createLink() async throws -> LinkCodeResponse {
        var components = URLComponents(url: linkBase.appendingPathComponent("v2/create"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "type", value: "Create")]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        try ensureOK(response)
        return try JSONDecoder().decode(Envelope<LinkCodeResponse>.self, from: data).unwrap()
    }

    /// GET link.stremio.com/api/v2/read?type=Read&code=... -- returns an authKey once the user
    /// approves the code on their phone/computer; throws `.notReady` until then.
    static func readLink(code: String) async throws -> String {
        var components = URLComponents(url: linkBase.appendingPathComponent("v2/read"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "type", value: "Read"), URLQueryItem(name: "code", value: code)]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        try ensureOK(response)
        guard let result = try? JSONDecoder().decode(Envelope<LinkAuthKeyResponse>.self, from: data).unwrap() else {
            throw APIClientError.notReady
        }
        return result.authKey
    }

    /// POST /addonCollectionGet -- the account's synced addon list, the same
    /// one every signed-in Stremio app (phone, desktop, TV) shows.
    static func addonCollection(authKey: String) async throws -> [Descriptor] {
        var request = URLRequest(url: base.appendingPathComponent("addonCollectionGet"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["authKey": authKey, "update": true])
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOK(response)
        return try JSONDecoder().decode(Envelope<CollectionResult>.self, from: data).unwrap().addons
    }

    /// The account's add-on collection exactly as the server holds it (one JSON object per add-on), so pushing it back
    /// preserves everything Trove doesn't model (official flags, extra fields).
    static func addonCollectionRaw(authKey: String) async throws -> [Data] {
        var request = URLRequest(url: base.appendingPathComponent("addonCollectionGet"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["authKey": authKey, "update": true])
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOK(response)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any], let list = result["addons"] as? [[String: Any]] else {
            throw APIClientError.server("Unexpected add-on collection response")
        }
        return try list.map { try JSONSerialization.data(withJSONObject: $0) }
    }

    /// POST /addonCollectionSet -- replaces the account's add-on collection with `addons` (raw descriptors).
    static func setAddonCollection(authKey: String, addons: [Data]) async throws {
        let list = try addons.map { try JSONSerialization.jsonObject(with: $0) }
        var request = URLRequest(url: base.appendingPathComponent("addonCollectionSet"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["authKey": authKey, "addons": list])
        let (data, response) = try await URLSession.shared.data(for: request)
        try ensureOK(response)
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let err = root["error"] as? [String: Any] {
            throw APIClientError.server(err["message"] as? String ?? "Stremio rejected the add-on update")
        }
    }

    private static func ensureOK(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIClientError.server("Stremio API returned an error")
        }
    }
}

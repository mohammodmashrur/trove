import Foundation

/// Talks to a single Stremio-compatible addon over its documented HTTP protocol.
/// Endpoints: /manifest.json, /catalog/{type}/{id}(/{extra}).json,
/// /meta/{type}/{id}.json, /stream/{type}/{videoId}.json, /subtitles/{type}/{id}(/{extra}).json
/// https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/protocol.md
struct AddonClient {
    enum AddonClientError: Error, LocalizedError {
        case badManifest, badResponse(Int)
        var errorDescription: String? {
            switch self {
            case .badManifest: "That link isn't an add-on. It needs to point at a manifest.json."
            case .badResponse(let code): "The add-on's server answered with an error (\(code))."
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchManifest(from transportUrl: URL) async throws -> AddonManifest {
        let (data, response) = try await session.data(from: transportUrl)
        try Self.ensureOK(response)
        do {
            return try Self.decoder.decode(AddonManifest.self, from: data)
        } catch {
            throw AddonClientError.badManifest
        }
    }

    func catalog(for addon: Addon, type: String, catalogId: String, extra: [String: String] = [:]) async throws -> [MetaItem] {
        var path = "catalog/\(type)/\(catalogId)"
        if !extra.isEmpty {
            // Values (a free-text search query, in particular) need percent-encoding
            // before they can sit inside a URL path segment.
            let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/&="))
            let encoded = extra.map { key, value in
                let safeValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(key)=\(safeValue)"
            }.joined(separator: "&")
            path += "/\(encoded)"
        }
        let url = addon.baseURL.appendingPathComponent(path + ".json")
        let (data, response) = try await session.data(from: url)
        try Self.ensureOK(response)
        return try Self.decoder.decode(CatalogResponse.self, from: data).metas
    }

    func meta(for addon: Addon, type: String, id: String) async throws -> MetaItem {
        let url = addon.baseURL.appendingPathComponent("meta/\(type)/\(id).json")
        let (data, response) = try await session.data(from: url)
        try Self.ensureOK(response)
        return try Self.decoder.decode(MetaResponse.self, from: data).meta
    }

    func streams(for addon: Addon, type: String, videoId: String) async throws -> [StreamItem] {
        let url = addon.baseURL.appendingPathComponent("stream/\(type)/\(videoId).json")
        let (data, response) = try await session.data(from: url)
        try Self.ensureOK(response)
        return try Self.decoder.decode(StreamResponse.self, from: data).streams
    }

    /// The protocol's own example keys subtitle lookups by an OpenSubtitles
    /// file hash, but most real-world subtitle addons (OpenSubtitles v3, etc.)
    /// accept the ordinary videoId here too -- that's what we have without an
    /// extra hashing pass over the media file, so that's what we send.
    func subtitles(for addon: Addon, type: String, videoId: String, videoSize: Int? = nil) async throws -> [Subtitle] {
        var path = "subtitles/\(type)/\(videoId)"
        if let videoSize {
            path += "/videoSize=\(videoSize)"
        }
        let url = addon.baseURL.appendingPathComponent(path + ".json")
        let (data, response) = try await session.data(from: url)
        try Self.ensureOK(response)
        return try Self.decoder.decode(SubtitlesResponse.self, from: data).subtitles
    }

    private static func ensureOK(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw AddonClientError.badResponse(code)
        }
    }

    private static let decoder = JSONDecoder()
}

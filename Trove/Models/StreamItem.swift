import Foundation

/// https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/responses/stream.md
struct StreamItem: Codable, Hashable, Identifiable, Sendable {
    struct BehaviorHints: Codable, Hashable, Sendable {
        let notWebReady: Bool?
        let bingeGroup: String?
        let filename: String?
        let videoSize: Int?
        let proxyHeaders: ProxyHeaders?

        struct ProxyHeaders: Codable, Hashable, Sendable {
            let request: [String: String]?
            let response: [String: String]?
        }
    }

    // Exactly one of these identifies the underlying source.
    let url: String?
    let ytId: String?
    let infoHash: String?
    let fileIdx: Int?
    let nzbUrl: String?
    let externalUrl: String?

    let name: String?
    let title: String?
    let description: String?
    let sources: [String]?
    let behaviorHints: BehaviorHints?

    var id: String {
        url ?? infoHash.map { "\($0)#\(fileIdx ?? 0)" } ?? ytId ?? nzbUrl ?? externalUrl ?? UUID().uuidString
    }

    enum Kind {
        case direct(URL)
        case torrent(infoHash: String, fileIdx: Int?)
        case youtube(String)
        case nzb(URL)
        case external(URL)
        case unsupported
    }

    var kind: Kind {
        if let url, let u = URL(string: url) { return .direct(u) }
        if let infoHash { return .torrent(infoHash: infoHash, fileIdx: fileIdx) }
        if let ytId { return .youtube(ytId) }
        if let nzbUrl, let u = URL(string: nzbUrl) { return .nzb(u) }
        if let externalUrl, let u = URL(string: externalUrl) { return .external(u) }
        return .unsupported
    }

    var displayName: String {
        name ?? title ?? description ?? "Stream"
    }
}

struct StreamResponse: Decodable, Sendable {
    @LossyArray var streams: [StreamItem]
}

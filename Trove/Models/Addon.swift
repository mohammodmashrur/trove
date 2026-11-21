import Foundation

/// An installed addon, mirroring the `addons[]` entries Stremio stores locally
/// (see ~/Library/Application Support/stremio-core/profile.json on desktop).
struct Addon: Codable, Hashable, Identifiable, Sendable {
    var transportUrl: URL
    var manifest: AddonManifest

    var id: String { manifest.id + "|" + transportUrl.absoluteString }

    /// Base URL to build resource requests against (manifest.json's parent path).
    var baseURL: URL {
        transportUrl.deletingLastPathComponent()
    }
}

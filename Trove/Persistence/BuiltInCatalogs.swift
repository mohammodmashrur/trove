import Foundation

/// Public, key-less catalog add-ons that feed Home alongside whatever the user has installed.
/// They are never added to the user's account: they only supply browse rows and Featured picks,
/// so nothing about stream resolution changes. Failures are silent (a dead host just drops out).
enum BuiltInCatalogs {
    static let urls: [URL] = [
        "https://v3-cinemeta.strem.io/manifest.json",
        "https://tmdb.elfhosted.com/manifest.json",
        "https://1fe84bc728af-imdb-catalogs.baby-beamup.club/manifest.json",
        "https://anime-kitsu.strem.fun/manifest.json",
    ].compactMap(URL.init(string:))

    private static let cache = Cache()

    /// Manifests for every built-in source that answers; remembered for the life of the app.
    static func addons(client: AddonClient) async -> [Addon] {
        if let hit = await cache.value { return hit }
        let loaded = await withTaskGroup(of: (Int, Addon?).self) { group -> [Addon] in
            for (i, url) in urls.enumerated() {
                group.addTask {
                    guard let m = try? await client.fetchManifest(from: url) else { return (i, nil) }
                    return (i, Addon(transportUrl: url, manifest: m))
                }
            }
            var out: [(Int, Addon)] = []
            for await (i, a) in group { if let a { out.append((i, a)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        // A cancelled load may hold only some sources; don't keep that for the life of the app.
        if !loaded.isEmpty, !Task.isCancelled { await cache.set(loaded) }
        return loaded
    }

    private actor Cache {
        var value: [Addon]?
        func set(_ v: [Addon]) { value = v }
    }
}

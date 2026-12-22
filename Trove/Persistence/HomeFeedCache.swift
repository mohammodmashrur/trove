import Foundation

/// The last Home feed, saved to the Caches folder so the next launch can show it with no network wait.
/// Only a trimmed copy is kept (a few dozen titles) so decoding it is effectively instant.
struct CachedFeed: Codable {
    struct CEntry: Codable { var addon: String; var item: MetaItem; var source: String }
    struct CRow: Codable { var id: String; var title: String; var entries: [CEntry] }
    var savedAt: Date
    var addons: [String: Addon]
    var entries: [CEntry]
    var pool: [CEntry]
    var rows: [CRow]
}

enum HomeFeedCache {
    private static func url(_ scope: ProfileScope) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(scope.homeFeedFile)
    }

    @MainActor static func snapshot(entries: [BandEntry], pool: [BandEntry], rows: [BrowseRow]) -> CachedFeed {
        var addons: [String: Addon] = [:]
        func c(_ e: BandEntry) -> CachedFeed.CEntry { addons[e.addon.id] = e.addon; return .init(addon: e.addon.id, item: e.item, source: e.source) }
        return CachedFeed(savedAt: Date(), addons: [:],
                          entries: entries.prefix(30).map(c), pool: pool.prefix(400).map(c),
                          rows: rows.prefix(26).map { CachedFeed.CRow(id: $0.id, title: $0.title, entries: $0.entries.prefix(40).map(c)) })
            .withAddons(addons)
    }

    /// `scope` is whose feed this is: pass the one captured when the build began, in case the profile changed since.
    static func save(_ feed: CachedFeed, scope: ProfileScope) {
        let target = url(scope)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(feed) { try? data.write(to: target, options: .atomic) }
        }
    }

    struct Restored { let entries: [BandEntry]; let pool: [BandEntry]; let rows: [BrowseRow] }

    @MainActor static func load(maxAge: TimeInterval) -> Restored? {
        guard let data = try? Data(contentsOf: url(.current)), let feed = try? JSONDecoder().decode(CachedFeed.self, from: data),
              Date().timeIntervalSince(feed.savedAt) < maxAge, !feed.entries.isEmpty else { return nil }
        func e(_ c: CachedFeed.CEntry) -> BandEntry? { feed.addons[c.addon].map { BandEntry(addon: $0, item: c.item, source: c.source) } }
        return Restored(entries: feed.entries.compactMap(e), pool: feed.pool.compactMap(e),
                        rows: feed.rows.map { BrowseRow(id: $0.id, title: $0.title, entries: $0.entries.compactMap(e)) })
    }
}

private extension CachedFeed {
    func withAddons(_ a: [String: Addon]) -> CachedFeed { var c = self; c.addons = a; return c }
}

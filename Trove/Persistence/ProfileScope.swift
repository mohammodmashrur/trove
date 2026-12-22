import Foundation

/// Where one profile's history lives. The first profile keeps the original key names, so what was saved before
/// profiles existed stays with it; every other profile gets the same names with its id on the end.
struct ProfileScope: Hashable {
    let id: String

    static let main = ProfileScope(id: "main")
    static let activeKey = "Trove.profiles.active"

    /// The profile in use. Read by the small static helpers; stores are handed their scope when created.
    static var current: ProfileScope {
        ProfileScope(id: UserDefaults.standard.string(forKey: activeKey) ?? main.id)
    }

    var isMain: Bool { self == .main }

    func key(_ base: String) -> String { isMain ? base : "\(base).\(id)" }

    var homeFeedFile: String { isMain ? "home-feed.v3.json" : "home-feed.v3.\(id).json" }

    /// Removes everything saved for a deleted profile. The main profile can't be deleted.
    func erase() {
        guard !isMain else { return }
        let bases = ["Trove.library.v1", "Trove.resume.v1", "Trove.taste.v1", "Trove.lastSource.v1", "Trove.shown.v1",
                     "Trove.search.recent", "Trove.sync.dirty.v1", "Trove.sync.watched", "Trove.sync.declined", "Trove.subtitles.enabled",
                     "Trove.subtitles.language", "Trove.profile.name", "Trove.profile.account", "Trove.profile.avatar"]
        for base in bases { UserDefaults.standard.removeObject(forKey: key(base)) }
        Keychain.delete(key("authKey"))
        if UserDefaults.standard.string(forKey: LibrarySync.primaryKey) == id { UserDefaults.standard.removeObject(forKey: LibrarySync.primaryKey) }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appendingPathComponent(homeFeedFile))
    }
}

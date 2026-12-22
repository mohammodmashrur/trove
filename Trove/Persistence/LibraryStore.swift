import Foundation
import Observation

struct LibraryItem: Codable, Identifiable, Hashable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let genres: [String]
    let addedAt: Date

    var meta: MetaItem {
        MetaItem(id: id, type: type, name: name, poster: poster, background: background,
                 description: description, releaseInfo: releaseInfo, genres: genres)
    }
}

/// "Your Trove": titles the user saved. Stored locally; the Stremio account's own
/// library isn't synced yet (that needs its datastore API).
@MainActor
@Observable
final class LibraryStore {
    private(set) var items: [LibraryItem] = []
    /// Fires with a title's id after a local change, so account sync can queue it.
    var onChange: ((String) -> Void)?
    // UserDefaults, not files: tvOS only guarantees writes to Caches and defaults.
    private let key: String

    init(scope: ProfileScope) {
        key = scope.key("Trove.library.v1")
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([LibraryItem].self, from: data) { items = decoded }
    }

    func contains(_ id: String) -> Bool { items.contains { $0.id == id } }

    func toggle(_ m: MetaItem) {
        if let i = items.firstIndex(where: { $0.id == m.id }) {
            items.remove(at: i)
        } else {
            items.insert(LibraryItem(id: m.id, type: m.type, name: m.name, poster: m.poster, background: m.background,
                                     description: nil, releaseInfo: m.releaseInfo, genres: m.genres ?? [],
                                     addedAt: Date()), at: 0)
        }
        persist()
        onChange?(m.id)
    }

    /// Applies changes pulled from the account without echoing them back as local edits.
    func applyRemote(adds: [LibraryItem], removes: Set<String>) {
        guard !adds.isEmpty || !removes.isEmpty else { return }
        items.removeAll { removes.contains($0.id) }
        for a in adds where !items.contains(where: { $0.id == a.id }) { items.append(a) }
        items.sort { $0.addedAt > $1.addedAt }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}

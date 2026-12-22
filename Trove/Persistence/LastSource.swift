import Foundation

/// What the viewer last played for a title, so the next time (the next episode, or the film again) that source can be
/// tagged "Last used" and put first, the way Stremio does.
struct LastSourceRecord: Codable, Equatable {
    var bingeGroup: String?
    var name: String?
    var resolution: String
    var filename: String?
    var savedAt: Date
}

enum LastSource {
    private static var key: String { ProfileScope.current.key("Trove.lastSource.v1") }

    private static func all() -> [String: LastSourceRecord] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: LastSourceRecord].self, from: data) else { return [:] }
        return decoded
    }

    static func get(_ metaId: String) -> LastSourceRecord? { metaId.isEmpty ? nil : all()[metaId] }

    static func save(metaId: String, stream: StreamItem) {
        guard !metaId.isEmpty else { return }
        var map = all()
        map[metaId] = LastSourceRecord(bingeGroup: stream.behaviorHints?.bingeGroup, name: stream.name,
                                       resolution: SourceText.label(stream.quality.resolution),
                                       filename: stream.behaviorHints?.filename, savedAt: Date())
        // Keep the newest few hundred titles.
        if map.count > 300 { for (k, _) in map.sorted(by: { $0.value.savedAt < $1.value.savedAt }).prefix(map.count - 300) { map[k] = nil } }
        if let data = try? JSONEncoder().encode(map) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// The same kind of source: Stremio's own "binge group" when the add-on sets one (it ties a release across episodes),
    /// otherwise the same add-on label at the same resolution. A link is never compared: links can change every play.
    static func matches(_ s: StreamItem, _ r: LastSourceRecord) -> Bool {
        if let g = r.bingeGroup, !g.isEmpty { return s.behaviorHints?.bingeGroup == g }
        guard let name = r.name, !name.isEmpty else { return false }
        return s.name == name && SourceText.label(s.quality.resolution) == r.resolution
    }
}

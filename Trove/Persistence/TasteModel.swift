import Foundation
import Observation

/// An honest on-device "learns your taste" model: no backend, no ML service --
/// just genre affinity built from what you actually finish watching, decaying
/// over time so old binges don't dominate forever. Trove has no server, so
/// this is the only kind of "keeps learning" that's actually true.
@MainActor
@Observable
final class TasteModel {
    struct WatchEvent: Codable {
        let metaId: String
        let genres: [String]
        let completionFraction: Double
        let watchedAt: Date
    }

    private(set) var events: [WatchEvent] = []
    private let key: String  // UserDefaults: tvOS can't rely on file storage
    private static let halfLifeDays: Double = 21

    init(scope: ProfileScope) {
        key = scope.key("Trove.taste.v1")
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        events = (try? JSONDecoder().decode([WatchEvent].self, from: data)) ?? []
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(events) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Call when playback ends/is abandoned. Below 15% is treated as a bounce
    /// (didn't like it / wrong pick), not a genre signal worth recording.
    func recordWatch(metaId: String, genres: [String], completionFraction: Double) {
        guard completionFraction >= 0.15 else { return }
        events.append(WatchEvent(metaId: metaId, genres: genres, completionFraction: min(completionFraction, 1), watchedAt: Date()))
        if events.count > 500 { events.removeFirst(events.count - 500) }
        persist()
    }

    var hasEnoughSignal: Bool { events.count >= 3 }

    /// Genre -> affinity, weighted by how much of the title was watched and
    /// decayed by age (exponential half-life) so taste can actually shift.
    private var genreScores: [String: Double] {
        let now = Date()
        var scores: [String: Double] = [:]
        for event in events {
            let ageDays = now.timeIntervalSince(event.watchedAt) / 86400
            let decay = pow(0.5, ageDays / Self.halfLifeDays)
            let weight = event.completionFraction * decay
            for genre in event.genres { scores[genre, default: 0] += weight }
        }
        return scores
    }

    var watchedCount: Int { Set(events.map(\.metaId)).count }

    func topGenres(_ n: Int) -> [String] {
        genreScores.sorted { $0.value > $1.value }.prefix(n).map(\.key)
    }

    /// Scores a catalog item by how much its genres overlap with learned taste.
    func score(genres: [String]?) -> Double {
        guard let genres, !genres.isEmpty else { return 0 }
        let scores = genreScores
        return genres.reduce(0) { $0 + (scores[$1] ?? 0) }
    }

    func rank(_ items: [MetaItem]) -> [MetaItem] {
        items.sorted { score(genres: $0.genres) > score(genres: $1.genres) }
    }
}

import Foundation

/// An episode the viewer hasn't watched yet, from a show they follow.
struct NextUpItem: Identifiable, Hashable {
    let seriesId: String
    let showName: String
    let videoId: String
    let season: Int
    let episode: Int
    let episodeTitle: String?
    let thumbnail: String?
    let poster: String?
    let released: Date
    /// Came out in the last couple of weeks (a "new episode"), as opposed to simply the next one in line.
    let isNew: Bool
    var id: String { videoId }
    var label: String { "S\(season) · E\(episode)" }
}

/// Works out "new episodes": for every show the viewer is watching, has watched, or saved, an episode that came out in the
/// last few weeks and that they haven't watched. Uses local viewing, the library, and the Stremio account.
enum NextUpPlanner {
    private struct Tracked { var id: String; var name: String; var poster: String?; var last: (s: Int, e: Int)?; var lastDate: Date; var watchedAnything: Bool; var inProgress: Bool }
    private struct Episode: Sendable { let id: String; let season: Int; let episode: Int; let title: String?; let thumbnail: String?; let released: Date }

    nonisolated(unsafe) private static var metaCache: [String: (at: Date, poster: String?, episodes: [Episode])] = [:]

    private static func parts(_ videoId: String) -> (s: Int, e: Int)? {
        let p = videoId.split(separator: ":")
        guard p.count >= 3, let s = Int(p[p.count - 2]), let e = Int(p[p.count - 1]) else { return nil }
        return (s, e)
    }
    private static func later(_ a: (s: Int, e: Int)?, _ b: (s: Int, e: Int)?) -> (s: Int, e: Int)? {
        guard let a else { return b }
        guard let b else { return a }
        return (a.s, a.e) >= (b.s, b.e) ? a : b
    }

    @MainActor
    static func compute(library: LibraryStore, resume: ResumeStore, sync: LibrarySync) async -> [NextUpItem] {
        var tracked: [String: Tracked] = [:]
        func upsert(_ id: String, name: String, poster: String?, last: (s: Int, e: Int)?, date: Date, watched: Bool, inProgress: Bool = false) {
            var t = tracked[id] ?? Tracked(id: id, name: name, poster: poster, last: nil, lastDate: .distantPast, watchedAnything: false, inProgress: false)
            if t.name.isEmpty { t.name = name }
            t.poster = t.poster ?? poster
            t.last = later(t.last, last)
            t.lastDate = max(t.lastDate, date)
            t.watchedAnything = t.watchedAnything || watched
            t.inProgress = t.inProgress || inProgress
            tracked[id] = t
        }
        for item in library.items where item.type == "series" && item.id.hasPrefix("tt") {
            upsert(item.id, name: item.name, poster: item.poster, last: nil, date: item.addedAt, watched: false)
        }
        // Local viewing: the newest entry per show says where you are; an unfinished one means "continue", not "next".
        let byShow = Dictionary(grouping: resume.entries.filter { $0.type == "series" && $0.metaId.hasPrefix("tt") }, by: \.metaId)
        for (id, entries) in byShow {
            let newest = entries.max { $0.updatedAt < $1.updatedAt }!
            let furthest = entries.compactMap { parts($0.videoId) }.reduce(nil) { later($0, $1) }
            upsert(id, name: newest.name, poster: newest.artwork, last: furthest, date: newest.updatedAt, watched: true,
                   inProgress: !newest.isFinished && newest.time > 30)
        }
        for s in sync.seriesSignals where s.id.hasPrefix("tt") && (s.watched || s.saved) {
            upsert(s.id, name: s.name, poster: nil, last: s.videoId.flatMap(parts), date: s.date, watched: s.watched)
        }
        // Most recently active shows first; a bounded number so Home stays quick.
        let shows = tracked.values.sorted { $0.lastDate > $1.lastDate }.prefix(30)
        let now = Date()

        let loaded: [(Tracked, [Episode], String?)] = await withTaskGroup(of: (Tracked, [Episode], String?).self) { group in
            for t in shows {
                group.addTask {
                    let (eps, poster) = await episodes(for: t.id)
                    return (t, eps, poster)
                }
            }
            var out: [(Tracked, [Episode], String?)] = []
            for await x in group { out.append(x) }
            return out
        }

        var items: [NextUpItem] = []
        let window: TimeInterval = 21 * 86400   // "new" means released in the last three weeks
        for (t, eps, poster) in loaded {
            guard !t.inProgress else { continue }   // Continue watching already shows it
            let aired = eps.filter { $0.season > 0 && $0.released <= now }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
            // Only genuinely new releases you haven't watched: aired recently AND after the last episode you watched.
            let fresh = aired.filter { ep in
                guard now.timeIntervalSince(ep.released) < window else { return false }
                guard let last = t.last else { return true }
                return (ep.season, ep.episode) > (last.s, last.e)
            }
            guard let pick = fresh.first else { continue }   // the earliest unwatched new one, so you watch in order
            items.append(NextUpItem(seriesId: t.id, showName: t.name, videoId: pick.id, season: pick.season, episode: pick.episode,
                                    episodeTitle: pick.title, thumbnail: pick.thumbnail, poster: t.poster ?? poster, released: pick.released, isNew: true))
        }
        // Newest release first.
        return items.sorted { $0.released > $1.released }
    }

    // MARK: Episode lists

    private static func episodes(for id: String) async -> ([Episode], String?) {
        if let hit = await MainActor.run(body: { metaCache[id] }), Date().timeIntervalSince(hit.at) < 3 * 3600 { return (hit.episodes, hit.poster) }
        guard let url = URL(string: "https://v3-cinemeta.strem.io/meta/series/\(id).json"),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let meta = root["meta"] as? [String: Any] else { return ([], nil) }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        let eps: [Episode] = (meta["videos"] as? [[String: Any]] ?? []).compactMap { v in
            guard let vid = v["id"] as? String, let s = v["season"] as? Int, let e = v["episode"] as? Int,
                  let rel = (v["released"] as? String).flatMap({ iso.date(from: $0) ?? plain.date(from: $0) }) else { return nil }
            return Episode(id: vid, season: s, episode: e, title: (v["title"] as? String) ?? (v["name"] as? String), thumbnail: v["thumbnail"] as? String, released: rel)
        }
        let poster = meta["poster"] as? String
        await MainActor.run { metaCache[id] = (Date(), poster, eps) }
        return (eps, poster)
    }
}

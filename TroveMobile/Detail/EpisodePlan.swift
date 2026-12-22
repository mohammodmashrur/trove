import Foundation

/// Which season to show, which episode the main button plays, and the order the player advances through.
/// Same rules as the TV title page.
struct EpisodePlan {
    let show: MetaItem
    let resume: ResumeStore

    @MainActor var seasonNumbers: [Int] { Array(Set(show.videos.map { $0.season ?? -1 })).sorted() }

    /// The season the viewer is actually in, not always Season 1.
    @MainActor var defaultSeason: Int {
        if let entry = resume.entry(forMeta: show.id), let v = video(entry.videoId), let s = v.season { return s }
        if let last = resume.latest(forMeta: show.id), let next = last.nextId, let v = video(next), let s = v.season { return s }
        return seasonNumbers.first { $0 > 0 } ?? seasonNumbers.first ?? -1
    }

    @MainActor func episodes(in season: Int) -> [MetaItem.Video] {
        show.videos.filter { ($0.season ?? -1) == season }.sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
    }

    func video(_ id: String) -> MetaItem.Video? { show.videos.first { $0.id == id } }

    /// Where the main button goes: the episode you were partway through, else the next one, else the first.
    @MainActor var primary: (video: MetaItem.Video, resuming: Bool)? {
        if let entry = resume.entry(forMeta: show.id), let v = video(entry.videoId) { return (v, true) }
        if let last = resume.latest(forMeta: show.id), last.isFinished, let next = last.nextId, let v = video(next) { return (v, false) }
        return episodes(in: defaultSeason).first.map { ($0, false) }
    }

    /// Every real episode in watch order (specials excluded), for next-episode autoplay.
    var refs: [EpisodeRef] {
        show.videos.filter { ($0.season ?? 0) > 0 }
            .sorted { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) }
            .map { EpisodeRef(id: $0.id, label: "S\($0.season ?? 0) · E\($0.episode ?? 0)", title: $0.title ?? "Episode \($0.episode ?? 0)",
                              thumbnail: $0.thumbnail, playerTitle: playerTitle($0)) }
    }

    func playerTitle(_ v: MetaItem.Video) -> String {
        guard let s = v.season, let e = v.episode, s > 0 else { return v.title ?? show.name }
        return "\(show.name) · S\(s) E\(e)"
    }

    static func shortLabel(_ v: MetaItem.Video) -> String? {
        guard let s = v.season, let e = v.episode, s > 0 else { return nil }
        return "S\(s) · E\(e)"
    }
}

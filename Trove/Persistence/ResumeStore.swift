import Foundation
import Observation

/// Where you stopped. Powers resume-on-play and the "Continue watching" row.
/// UserDefaults-backed (tvOS can't rely on file storage).
struct ResumeEntry: Codable, Identifiable, Hashable {
    var id: String { videoId }
    let metaId: String
    let type: String
    let name: String          // show / film title
    let artwork: String?
    let videoId: String       // episode id, or the film id
    let label: String?        // "S1 · E2"
    var time: Double
    var duration: Double
    var updatedAt: Date
    /// For series: the episode after this one, so a finished episode still leads somewhere.
    var nextId: String? = nil
    var nextLabel: String? = nil

    var fraction: Double { duration > 0 ? min(time / duration, 1) : 0 }
    /// Widescreen artwork for cards. Saved entries often only hold a portrait poster (and Stremio-synced ones always do),
    /// so for IMDb titles the matching Metahub backdrop is preferred; the saved image is the fallback.
    var landscapeArt: String? {
        metaId.hasPrefix("tt") ? "https://images.metahub.space/background/medium/\(metaId)/img" : artwork
    }
    var isFinished: Bool { fraction >= 0.93 }
}

@MainActor
@Observable
final class ResumeStore {
    private(set) var entries: [ResumeEntry] = []
    /// Bumped on every change. Views key their caches on this: the entry count does not move when an
    /// existing entry is re-saved, which is exactly what happens when a film reaches the end.
    private(set) var revision = 0
    /// Fires with a title's id after a local save, so account sync can queue it.
    var onChange: ((String) -> Void)?
    private let key: String

    init(scope: ProfileScope) {
        key = scope.key("Trove.resume.v1")
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ResumeEntry].self, from: data) { entries = decoded }
    }

    /// Saved position for a video, if it's worth resuming (past the intro, not basically finished).
    func position(for videoId: String) -> Double? {
        guard let e = entries.first(where: { $0.videoId == videoId }), e.time > 30, e.fraction < 0.93 else { return nil }
        return e.time
    }

    /// The newest unfinished entry for a title (a film, or the episode you were on).
    func entry(forMeta metaId: String) -> ResumeEntry? {
        entries.filter { $0.metaId == metaId && $0.fraction < 0.93 && $0.time > 30 }
            .max { $0.updatedAt < $1.updatedAt }
    }

    func progress(forMeta metaId: String) -> Double? { entry(forMeta: metaId)?.fraction }

    /// The newest entry for a title, finished or not.
    func latest(forMeta metaId: String) -> ResumeEntry? {
        entries.filter { $0.metaId == metaId && $0.time > 30 }.max { $0.updatedAt < $1.updatedAt }
    }

    /// Continue-watching list: one entry per title, newest first. A finished episode stays in the
    /// list as "Up next" when there is a following episode; a finished film drops out.
    var continueWatching: [ResumeEntry] { split().inProgress }

    /// "Recently watched": one entry per title, newest first, including ones played to the end.
    /// Anything still in `continueWatching` is left out, so the two rows never show the same title twice.
    var recentlyWatched: [ResumeEntry] { split().done }

    /// Both rows in one pass. Home asks for them several times per body evaluation, and each used to
    /// sort the whole history for itself (recentlyWatched sorted it twice: once inside continueWatching).
    private func split() -> (inProgress: [ResumeEntry], done: [ResumeEntry]) {
        var seen = Set<String>()
        let newestFirst = entries.sorted { $0.updatedAt > $1.updatedAt }
            .filter { $0.time > 30 && seen.insert($0.metaId).inserted }
        var inProgress: [ResumeEntry] = [], done: [ResumeEntry] = []
        for e in newestFirst {
            if !e.isFinished || e.nextId != nil { inProgress.append(e) } else { done.append(e) }
        }
        return (inProgress, done)
    }

    func save(_ entry: ResumeEntry) {
        guard entry.duration > 0 else { return }
        entries.removeAll { $0.videoId == entry.videoId }
        entries.insert(entry, at: 0)
        if entries.count > 60 { entries.removeLast(entries.count - 60) }
        revision &+= 1
        persist()
        onChange?(entry.metaId)
    }

    /// Applies resume points pulled from the account without echoing them back as local edits.
    func applyRemote(_ incoming: [ResumeEntry]) {
        guard !incoming.isEmpty else { return }
        for e in incoming {
            entries.removeAll { $0.videoId == e.videoId }
            entries.append(e)
        }
        entries.sort { $0.updatedAt > $1.updatedAt }
        if entries.count > 60 { entries.removeLast(entries.count - 60) }
        revision &+= 1
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }
}

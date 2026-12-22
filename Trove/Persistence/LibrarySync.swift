import Foundation
import Observation

/// Two-way sync of "Your Trove" and watch progress with the signed-in Stremio account.
///
/// Stremio stores both in one `libraryItem` record per title, so one pass handles both. Pulls merge
/// by modification time (newer side wins per title); local changes are queued as "dirty" and pushed
/// a few seconds later in one batch. Fields Trove doesn't own (for example the watched-episodes
/// bitfield) are carried over from the last pulled copy so a push never wipes them.
@MainActor
@Observable
final class LibrarySync {
    private(set) var isSyncing = false
    private(set) var lastSynced: Date?
    private(set) var lastError: String?
    /// Titles the Stremio account says have been watched (any progress, or marked watched).
    private(set) var watchedCount: Int

    private weak var account: AccountStore?
    private var library: LibraryStore?
    private var resume: ResumeStore?
    /// Titles changed locally and not yet accepted by the account. Persisted, so a removal or a resume save
    /// survives the app being killed before the delayed push runs, and merge won't resurrect it from a pull.
    private var dirty = Set<String>()
    private let dirtyKey: String
    private let watchedKey: String
    /// The one profile whose library and progress are tied to Stremio. The account holds a single history, so no
    /// other profile may ever read it or write to it.
    nonisolated static let primaryKey = "Trove.sync.primary"
    private let scopeID: String
    private let declinedKey: String
    /// Bumped on every change so views re-read the answers below, which live in UserDefaults.
    private var historyRevision = 0

    var syncsHistory: Bool {
        _ = historyRevision
        return UserDefaults.standard.string(forKey: Self.primaryKey) == scopeID
    }

    /// True until there is a primary profile, or this one has said the history isn't theirs.
    var needsHistoryAnswer: Bool {
        _ = historyRevision
        return UserDefaults.standard.string(forKey: Self.primaryKey) == nil && !UserDefaults.standard.bool(forKey: declinedKey)
    }

    /// Makes this the primary profile (taking over from any other), or stops it being one.
    func setSyncsHistory(_ on: Bool) {
        let wasPrimary = syncsHistory
        UserDefaults.standard.set(!on, forKey: declinedKey)
        if on { UserDefaults.standard.set(scopeID, forKey: Self.primaryKey) }
        else if wasPrimary { UserDefaults.standard.removeObject(forKey: Self.primaryKey) }
        historyRevision += 1
        if !on { forgetAccountHistory() }
    }

    /// Drops what the account told us, so it stops shaping this profile's suggestions.
    private func forgetAccountHistory() {
        clearPending()
        remoteCache = [:]; watchedIds = []; watchedCount = 0; lastSynced = nil; lastError = nil
        UserDefaults.standard.set(0, forKey: watchedKey)
    }
    private var remoteCache: [String: RemoteLibraryItem] = [:]
    /// Titles the account has watched through (finished or flagged watched): they get a tick.
    private(set) var watchedIds: Set<String> = []

    /// What the Stremio account says about the viewer's taste: titles saved or watched, with a strength and a date.
    /// One show as the account sees it: where you stopped (video id), whether you've watched any of it, whether it's saved.
    struct SeriesSignal: Sendable { let id: String; let name: String; let videoId: String?; let watched: Bool; let saved: Bool; let date: Date }
    var seriesSignals: [SeriesSignal] {
        remoteCache.values.filter { $0.type == "series" && (!$0.removed || $0.temp) }.map { r in
            let watched = r.state.timeWatched > 0 || r.state.overallTimeWatched > 0 || r.state.timesWatched > 0 || r.state.flaggedWatched > 0 || (r.state.watched?.isEmpty == false)
            return SeriesSignal(id: r.id, name: r.name, videoId: (r.state.videoId?.isEmpty == false) ? r.state.videoId : nil, watched: watched,
                                saved: !r.removed && !r.temp, date: r.state.lastWatched ?? r.mtime ?? .distantPast)
        }
    }

    struct TasteSeed: Sendable { let id: String; let type: String; let name: String; let watched: Bool; let weight: Double; let date: Date }
    var tasteSeeds: [TasteSeed] {
        remoteCache.values.filter { (!$0.removed || $0.temp) && ($0.type == "movie" || $0.type == "series") }.compactMap { r -> TasteSeed? in
            let finished = r.state.timesWatched > 0 || r.state.flaggedWatched > 0
            let progress = r.state.timeWatched > 0 || r.state.overallTimeWatched > 0
            let saved = !r.removed && !r.temp
            guard saved || finished || progress else { return nil }   // a played-then-dropped title with no watch time says nothing
            return TasteSeed(id: r.id, type: r.type, name: r.name, watched: finished || progress,
                             weight: finished ? 1.0 : progress ? 0.6 : 0.5, date: r.state.lastWatched ?? r.mtime ?? r.ctime ?? .distantPast)
        }
    }
    private var pushTask: Task<Void, Never>?
    private var lastPulledKey: String?

    init(scope: ProfileScope) {
        dirtyKey = scope.key("Trove.sync.dirty.v1")
        watchedKey = scope.key("Trove.sync.watched")
        watchedCount = UserDefaults.standard.integer(forKey: watchedKey)
        scopeID = scope.id
        declinedKey = scope.key("Trove.sync.declined")
        // A profile that is no longer primary keeps nothing from the account, even across launches.
        if UserDefaults.standard.string(forKey: Self.primaryKey) != scope.id { watchedCount = 0 }
    }

    func attach(account: AccountStore, library: LibraryStore, resume: ResumeStore) {
        self.account = account
        self.library = library
        self.resume = resume
        dirty = Set(UserDefaults.standard.stringArray(forKey: dirtyKey) ?? [])
        library.onChange = { [weak self] id in self?.markDirty(id) }
        resume.onChange = { [weak self] id in self?.markDirty(id) }
    }

    private func persistDirty() { UserDefaults.standard.set(Array(dirty), forKey: dirtyKey) }

    /// Drop every pending local change. Called when write-back is turned off and on sign-out, so a pull is
    /// never held back by edits that will now never be pushed.
    func clearPending() { pushTask?.cancel(); dirty.removeAll(); persistDirty() }

    private var isSignedIn: Bool { if case .signedIn = account?.status { return true } else { return false } }

    /// Called whenever a title's library or progress changes locally.
    func markDirty(_ metaId: String) {
        guard Features.writesToStremioAccount, syncsHistory || Self.fixture != nil, isSignedIn || Self.fixture != nil else { return }
        dirty.insert(metaId)
        persistDirty()
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            await self?.pushDirty()
        }
    }

    /// Push right now (for example when the player closes).
    func flush() {
        guard Features.writesToStremioAccount else { return }
        pushTask?.cancel()
        Task { await pushDirty() }
    }

    // MARK: Pull

    /// Pulls the account's library, merges it, and queues anything the account is missing or has older.
    func syncNow() async {
        Log.sync.info("syncNow: attached=\(self.library != nil, privacy: .public) signedIn=\(self.isSignedIn, privacy: .public) fixture=\(Self.fixture?.count ?? -1, privacy: .public)")
        guard let library, let resume, !isSyncing else { return }
        guard syncsHistory || Self.fixture != nil else { forgetAccountHistory(); return }
        guard isSignedIn || Self.fixture != nil, let key = account?.authKey ?? (Self.fixture != nil ? "fixture" : nil) else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let remote: [RemoteLibraryItem]
            if let fixture = Self.fixture { remote = fixture } else { remote = try await StremioAPI.libraryItems(authKey: key) }
            guard syncsHistory || Self.fixture != nil else { return }   // switched off while the request was out
            remoteCache = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, b in (a.mtime ?? .distantPast) >= (b.mtime ?? .distantPast) ? a : b })
            // Read-only is the default, and must stay purely read-only: the pending set (which merge skips)
            // only ever holds real local edits, which `markDirty` queues solely when write-back is on. So with
            // write-back off there is nothing pending, merge never skips, and a newer account change always
            // wins. Self-heal any pending left over from an earlier on-session.
            if !Features.writesToStremioAccount, !dirty.isEmpty { dirty.removeAll(); persistDirty() }
            let result = Self.merge(remote: Array(remoteCache.values), library: library, resume: resume, pending: dirty)
            // Only when writing back: queue the titles the account has older than us, and protect them from a
            // pull clobber until they are pushed. Off: localNewer is ignored (read-only), nothing is skipped.
            if Features.writesToStremioAccount, !result.localNewer.isEmpty {
                dirty.formUnion(result.localNewer)
                persistDirty()
            }
            watchedCount = remoteCache.values.filter { Self.isWatched($0) }.count
            watchedIds = Set(remoteCache.values.filter { (!$0.removed || $0.temp) && ($0.state.timesWatched > 0 || $0.state.flaggedWatched > 0) }.map(\.id))
            UserDefaults.standard.set(watchedCount, forKey: watchedKey)
            lastSynced = Date()
            lastError = nil
            Log.sync.info("pulled \(remote.count, privacy: .public) items; \(result.added, privacy: .public) added, \(result.resumed, privacy: .public) resumed, \(result.localNewer.count, privacy: .public) to push")
            await pushDirty()
        } catch {
            lastError = "Couldn't sync your library. Check your connection and try again."
            Log.sync.error("pull failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    struct MergeResult { var added = 0; var removed = 0; var resumed = 0; var localNewer: Set<String> = [] }

    /// Pure merge step (also used by the debug fixture). Newer modification time wins per title.
    /// `pending` holds titles with local changes not yet pushed: they are skipped so a pull can't undo a
    /// local removal or overwrite a local resume point before the account has heard about it.
    static func merge(remote: [RemoteLibraryItem], library: LibraryStore, resume: ResumeStore, pending: Set<String> = []) -> MergeResult {
        var result = MergeResult()
        var libAdds: [LibraryItem] = []
        var libRemoves = Set<String>()
        var resumeApplies: [ResumeEntry] = []
        let remoteIds = Set(remote.map(\.id))

        for r in remote {
            if pending.contains(r.id) { continue }   // local change wins until it is pushed
            let mtime = r.mtime ?? .distantPast
            let localLib = library.items.first { $0.id == r.id }
            let localResume = resume.entries.filter { $0.metaId == r.id }.max { $0.updatedAt < $1.updatedAt }
            let localStamp = max(localLib?.addedAt ?? .distantPast, localResume?.updatedAt ?? .distantPast)

            // Library membership
            if r.removed {
                if let localLib, localLib.addedAt <= mtime { libRemoves.insert(r.id); result.removed += 1 }
                else if localLib != nil { result.localNewer.insert(r.id) }
            } else if !r.temp, localLib == nil {
                libAdds.append(LibraryItem(id: r.id, type: r.type, name: r.name, poster: r.poster, background: nil, description: nil,
                                           releaseInfo: nil, genres: [], addedAt: r.ctime ?? mtime))
                result.added += 1
            }

            // Watch progress (one resume point per title on Stremio's side)
            // Stremio keeps titles you only played (never added to your library) as removed + temp; they still count for
            // Continue watching, which is how films watched without saving show up there.
            if !r.removed || r.temp, r.state.timeOffset > 0, r.state.duration > 0 {
                let vid = (r.state.videoId?.isEmpty == false) ? r.state.videoId! : r.id
                let remoteStamp = r.state.lastWatched ?? mtime
                if localResume == nil || remoteStamp > (localResume?.updatedAt ?? .distantPast).addingTimeInterval(2) {
                    resumeApplies.append(ResumeEntry(metaId: r.id, type: r.type, name: r.name, artwork: r.poster, videoId: vid,
                                                    label: Self.label(for: vid), time: Double(r.state.timeOffset) / 1000,
                                                    duration: Double(r.state.duration) / 1000, updatedAt: remoteStamp))
                    result.resumed += 1
                } else if (localResume?.updatedAt ?? .distantPast) > remoteStamp.addingTimeInterval(2) {
                    result.localNewer.insert(r.id)
                }
            } else if let localResume, localResume.time > 30, localStamp > mtime { result.localNewer.insert(r.id) }
        }
        // Anything local that the account has never heard of goes up.
        for item in library.items where !remoteIds.contains(item.id) { result.localNewer.insert(item.id) }
        for e in resume.entries where !remoteIds.contains(e.metaId) && e.time > 30 { result.localNewer.insert(e.metaId) }

        library.applyRemote(adds: libAdds, removes: libRemoves)
        resume.applyRemote(resumeApplies)
        return result
    }

    /// A title counts as watched if the account shows any watch time, a finished flag, or watched episodes.
    static func isWatched(_ r: RemoteLibraryItem) -> Bool {
        guard !r.removed || r.temp else { return false }
        let s = r.state
        return s.timesWatched > 0 || s.flaggedWatched > 0 || s.timeWatched > 0 || s.overallTimeWatched > 0 || s.timeOffset > 0
            || (s.watched?.isEmpty == false)
    }

    /// "tt0903747:1:2" -> "S1 · E2"; plain film ids have no label.
    static func label(for videoId: String) -> String? {
        let p = videoId.split(separator: ":")
        guard p.count >= 3, let s = Int(p[p.count - 2]), let e = Int(p[p.count - 1]) else { return nil }
        return "S\(s) · E\(e)"
    }

    // MARK: Push

    private func pushDirty() async {
        guard Features.writesToStremioAccount, syncsHistory || Self.fixture != nil else { return }
        guard let library, let resume, !dirty.isEmpty else { return }
        let ids = dirty
        let now = Date()
        var changes: [RemoteLibraryItem] = []
        for id in ids {
            let lib = library.items.first { $0.id == id }
            let latest = resume.entries.filter { $0.metaId == id && $0.time > 5 }.max { $0.updatedAt < $1.updatedAt }
            var item = remoteCache[id] ?? RemoteLibraryItem(id: id, name: lib?.name ?? latest?.name ?? "", type: lib?.type ?? latest?.type ?? "movie",
                                                           poster: lib?.poster ?? latest?.artwork, removed: false, temp: false,
                                                           ctime: lib?.addedAt ?? now, mtime: now, state: .empty)
            if let lib { item.name = lib.name; item.type = lib.type; item.poster = lib.poster ?? item.poster; item.ctime = item.ctime ?? lib.addedAt }
            if lib != nil { item.removed = false; item.temp = false }
            else if remoteCache[id] != nil || latest == nil { item.removed = latest == nil || remoteCache[id]?.temp == false; item.temp = false }
            if lib == nil, latest != nil, remoteCache[id] == nil || remoteCache[id]?.temp == true { item.removed = false; item.temp = true }
            if let latest {
                item.name = item.name.isEmpty ? latest.name : item.name
                item.poster = item.poster ?? latest.artwork
                item.state.videoId = latest.videoId
                item.state.timeOffset = Int(latest.time * 1000)
                item.state.duration = Int(latest.duration * 1000)
                item.state.lastWatched = latest.updatedAt
                item.state.timeWatched = max(item.state.timeWatched, Int(latest.time * 1000))
                item.state.overallTimeWatched = max(item.state.overallTimeWatched, item.state.timeWatched)
                // Only a film is "watched" from finishing it. A series' watched-through state is the
                // per-episode `watched` bitfield (which Trove passes through untouched); flagging the whole
                // show watched because one episode finished is wrong -- Home's own finished check excludes
                // series for exactly this reason.
                if latest.isFinished, item.type != "series" {
                    item.state.flaggedWatched = 1; item.state.timesWatched = max(item.state.timesWatched, 1)
                }
            }
            item.mtime = now
            changes.append(item)
        }
        guard !changes.isEmpty else { dirty.subtract(ids); persistDirty(); return }
        #if DEBUG
        if Self.fixture != nil {
            if let data = try? JSONEncoder().encode(changes), let s = String(data: data, encoding: .utf8) {
                Log.sync.info("push payload (fixture, not sent): \(s, privacy: .public)")
            }
            dirty.subtract(ids)
            persistDirty()
            return
        }
        #endif
        guard let key = account?.authKey else { return }
        do {
            try await StremioAPI.putLibraryItems(authKey: key, items: changes)
            for c in changes { remoteCache[c.id] = c }
            dirty.subtract(ids)
            persistDirty()
            lastSynced = Date()
            lastError = nil
            Log.sync.info("pushed \(changes.count, privacy: .public) items")
        } catch {
            lastError = "Couldn't send your changes to Stremio. They'll retry."
            Log.sync.error("push failed: \(error.localizedDescription, privacy: .public)")
            markDirtyAgain()
        }
    }

    private func markDirtyAgain() {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            await self?.pushDirty()
        }
    }

    // MARK: Debug

    /// TROVE_DEBUG_SYNC_FIXTURE=<json file> feeds Stremio-shaped items in as if pulled, and logs (not sends) the push.
    private static var fixture: [RemoteLibraryItem]? {
        #if DEBUG
        guard let path = ProcessInfo.processInfo.environment["TROVE_DEBUG_SYNC_FIXTURE"] else { return nil }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return try JSONDecoder().decode([RemoteLibraryItem].self, from: data)
        } catch {
            Log.sync.error("fixture failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        #else
        return nil
        #endif
    }
}

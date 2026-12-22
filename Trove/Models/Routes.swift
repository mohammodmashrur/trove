import SwiftUI

// Navigation routes and feed types shared by the tvOS and iOS apps.

struct MetaRoute: Hashable {
    let addon: Addon
    let item: MetaItem
    /// Open the title page straight into its sources view (Play on a film).
    var openSources = false
    /// Open straight to the sources for this episode (a show's next unwatched episode).
    var openEpisode: String? = nil
}

/// A title in the band, remembering which addon served it.
struct BandEntry: Identifiable {
    let addon: Addon
    let item: MetaItem
    /// Catalog id it came from.
    var source = ""
    var id: String { addon.id + "|" + item.id }
}

/// Remembers which titles the banner recently led with, so suggestions rotate instead of repeating.
enum ShownHistory {
    private static var key: String { ProfileScope.current.key("Trove.shown.v1") }
    static var ids: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func record(_ new: [String]) {
        var all = ids.filter { !new.contains($0) } + new
        if all.count > 240 { all.removeFirst(all.count - 240) }   // keep the list small (tvOS defaults are tiny)
        UserDefaults.standard.set(all, forKey: key)
    }
}

/// One titled, horizontally scrolling row below the hero.
struct BrowseRow: Identifiable {
    let id: String
    let title: String
    let entries: [BandEntry]
}

/// Where a "See all" tap goes: one Home row (a genre, a category, new releases...) as a full grid.
struct BrowseRoute: Hashable {
    let rowId: String
    let title: String
}

struct PlaybackRoute: Hashable {
    let stream: StreamItem
    let title: String
    /// Other sources for the same video, so the player can fall through on
    /// failure without a round trip back to this screen.
    let candidates: [StreamItem]
    /// From every installed subtitle addon for this video -- registered with
    /// the engine once playback starts (see PlayerView.load).
    var subtitles: [Subtitle] = []
    /// For TasteModel: recorded as a watch signal when playback ends.
    var metaId: String = ""
    var genres: [String] = []
    /// Series context: lets the player find and auto-play the next episode.
    var type: String = ""
    var episodeId: String = ""
    var episodes: [EpisodeRef] = []
    var seriesName: String = ""
    var artwork: String?
}

struct EpisodeRef: Hashable, Sendable {
    let id: String
    let label: String   // "S1 · E2"
    let title: String
    var thumbnail: String? = nil
    /// Player header text, e.g. "Breaking Bad · S1 E2" (matches what the first episode shows).
    var playerTitle: String? = nil
}

/// Queries every installed addon that handles `stream` for this video, keeping install order.
enum StreamFetcher {
    /// A short timeout so one slow or dead add-on can never hold the whole list hostage.
    private static let client: AddonClient = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        return AddonClient(session: URLSession(configuration: config))
    }()

    /// Yields the merged list (in add-on order) each time another add-on answers, so sources show up as they arrive.
    @MainActor static func stream(store: AddonStore, type: String, videoId: String) -> AsyncStream<[StreamItem]> {
        let addons = store.addons(handling: "stream", type: type, id: videoId)
        #if DEBUG
        // Test hook: serve a fixture stream response (after a delay, so the loading state can be seen).
        if let path = ProcessInfo.processInfo.environment["TROVE_DEBUG_STREAMS_FILE"],
           let data = FileManager.default.contents(atPath: path),
           let fixture = try? JSONDecoder().decode([String: [StreamItem]].self, from: data)["streams"] {
            return AsyncStream { c in
                Task { try? await Task.sleep(for: .seconds(4)); c.yield(fixture); c.finish() }
            }
        }
        #endif
        return AsyncStream { continuation in
            let task = Task {
                var collected = Array<[StreamItem]?>(repeating: nil, count: addons.count)
                await withTaskGroup(of: (Int, [StreamItem]).self) { group in
                    for (index, addon) in addons.enumerated() {
                        group.addTask { (index, (try? await client.streams(for: addon, type: type, videoId: videoId)) ?? []) }
                    }
                    for await (index, streams) in group {
                        collected[index] = streams
                        continuation.yield(collected.compactMap { $0 }.flatMap { $0 })
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// All results at once (used where progressive display isn't needed, e.g. auto-advance).
    @MainActor static func fetch(store: AddonStore, type: String, videoId: String) async -> [StreamItem] {
        var last: [StreamItem] = []
        for await partial in stream(store: store, type: type, videoId: videoId) { last = partial }
        return last
    }
}

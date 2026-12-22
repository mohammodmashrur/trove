#if DEBUG
import Foundation
import SwiftUI

/// Launch shortcuts for checking screens on a simulator that can only be launched and screenshotted.
/// TROVE_DEBUG_TAB=search|library|settings, TROVE_DEBUG_OPEN=movie:tt… (title page and its sources),
/// TROVE_DEBUG_PLAY=<direct video address> (the player).
enum DebugLaunch {
    private static let env = ProcessInfo.processInfo.environment
    static var tab: String { env["TROVE_DEBUG_TAB"] ?? "home" }

    @MainActor
    static func route() async -> MetaRoute? {
        let parts = (env["TROVE_DEBUG_OPEN"] ?? "").split(separator: ":").map(String.init)
        guard parts.count == 2 else { return nil }
        let client = AddonClient()
        for addon in await BuiltInCatalogs.addons(client: client) {
            if let item = try? await client.meta(for: addon, type: parts[0], id: parts[1]) {
                return MetaRoute(addon: addon, item: item, openSources: true)
            }
        }
        return nil
    }

    static var playback: PlaybackRoute? {
        guard let address = env["TROVE_DEBUG_PLAY"],
              let data = try? JSONSerialization.data(withJSONObject: ["url": address, "name": "Test source"]),
              let stream = try? JSONDecoder().decode(StreamItem.self, from: data) else { return nil }
        return PlaybackRoute(stream: stream, title: "Sintel", candidates: [stream], subtitles: [], metaId: "", genres: [],
                             type: "movie", episodeId: "debug", episodes: [], seriesName: "Sintel",
                             artwork: "https://images.metahub.space/background/medium/tt0903747/img")
    }
}
#endif

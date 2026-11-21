import Foundation

/// Shared by every place that builds a PlaybackRoute (StreamPickerView,
/// AutoPlayView) so subtitle addons -- which the user explicitly asked to
/// be able to add, same as any other addon -- actually reach the player.
enum SubtitleFetcher {
    @MainActor
    static func fetch(store: AddonStore, type: String, videoId: String, videoSize: Int? = nil) async -> [Subtitle] {
        let client = AddonClient()
        let addons = store.addons(handling: "subtitles", type: type, id: videoId)
        guard !addons.isEmpty else { return [] }
        var collected: [Subtitle] = []
        await withTaskGroup(of: [Subtitle].self) { group in
            for addon in addons {
                group.addTask {
                    (try? await client.subtitles(for: addon, type: type, videoId: videoId, videoSize: videoSize)) ?? []
                }
            }
            for await subs in group { collected.append(contentsOf: subs) }
        }
        return collected
    }
}

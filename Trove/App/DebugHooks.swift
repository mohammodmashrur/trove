#if DEBUG
import Foundation

/// Test hooks, compiled out of Release. TROVE_DEBUG_AUTOPLAY="tt0903747:1:2" plays that episode
/// (auto-picked 1080p/direct source) so playback features can be verified from logs.
@MainActor
enum DebugHooks {
    static func autoplayRoute(store: AddonStore) async -> PlaybackRoute? {
        guard let spec = ProcessInfo.processInfo.environment["TROVE_DEBUG_AUTOPLAY"] else { return nil }
        let parts = spec.split(separator: ":").map(String.init)
        guard let seriesId = parts.first else { return nil }
        let client = AddonClient()
        var meta: MetaItem?
        for a in store.addons(handling: "meta", type: "series", id: seriesId) {
            if let m = try? await client.meta(for: a, type: "series", id: seriesId) { meta = m; break }
        }
        let videoId = spec
        let episodes = (meta?.videos ?? []).filter { ($0.season ?? 0) > 0 }
            .sorted { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) }
            .map { EpisodeRef(id: $0.id, label: "S\($0.season ?? 0) · E\($0.episode ?? 0)", title: $0.title ?? "Episode",
                              thumbnail: $0.thumbnail, playerTitle: "\(meta?.name ?? "") · S\($0.season ?? 0) E\($0.episode ?? 0)") }
        let streams = await StreamFetcher.fetch(store: store, type: "series", videoId: videoId)
        let direct = streams.filter { if case .direct = $0.kind { true } else { false } }
        // HEVC decodes in hardware; other codecs fall to the engine's software path, which the
        // simulator's Metal driver can't back (it crashes in GPUFrameConverter) -- not an app bug.
        let hevc = direct.filter { $0.displayName.uppercased().contains("HEVC") || $0.displayName.contains("x265") }
        // Smallest HEVC 1080p file starts fastest, which keeps simulator test runs short.
        func size(_ s: StreamItem) -> Int { s.behaviorHints?.videoSize ?? Int.max }
        let small1080 = hevc.filter { $0.quality.resolution == .hd1080 && size($0) > 300_000_000 }.sorted { size($0) < size($1) }
        // TROVE_DEBUG_CODEC=avc forces an H.264 pick, to test the engine's non-HEVC path.
        let avc = direct.filter { let n = $0.displayName.uppercased(); return n.contains("AVC") || n.contains("X264") || n.contains("H264") || n.contains("H.264") }
            .sorted { size($0) < size($1) }
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_CODEC"] == "avc", let a = avc.first(where: { size($0) > 300_000_000 }) ?? avc.first {
            Log.player.info("debug pick (avc): \(a.displayName.prefix(80), privacy: .public)")
            return PlaybackRoute(stream: a, title: "\(meta?.name ?? seriesId) · \(parts.dropFirst().joined(separator: ":"))",
                                 candidates: streams, subtitles: [], metaId: seriesId, genres: meta?.genres ?? [],
                                 type: "series", episodeId: videoId, episodes: episodes, seriesName: meta?.name ?? "", artwork: meta?.background)
        }
        let pick = small1080.first ?? hevc.first { $0.quality.resolution == .hd1080 } ?? hevc.first ?? direct.first
        guard let pick else { return nil }
        let subs = await SubtitleFetcher.fetch(store: store, type: "series", videoId: videoId)
        return PlaybackRoute(stream: pick, title: "\(meta?.name ?? seriesId) · \(parts.dropFirst().joined(separator: ":"))",
                             candidates: streams, subtitles: subs, metaId: seriesId, genres: meta?.genres ?? [],
                             type: "series", episodeId: videoId, episodes: episodes,
                             seriesName: meta?.name ?? "", artwork: meta?.background)
    }
}
#endif

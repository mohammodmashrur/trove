import SwiftUI

/// Queries every installed addon that declares `stream` support for this
/// type/id -- not just the addon the catalog item came from -- since
/// dedicated stream-only addons are the common case in Stremio. Results keep the user's addon install order;
/// `quality.score` only reorders the auto-pick, not the "Sources" list.
struct StreamPickerView: View {
    let store: AddonStore
    let type: String
    let videoId: String
    let title: String
    var metaId: String = ""
    var genres: [String] = []
    /// Sibling episodes (in watch order) so the player can auto-play the next one.
    var episodes: [EpisodeRef] = []
    /// For resume / Continue watching: the show's name and art.
    var seriesName: String = ""
    var artwork: String?
    /// When set, picking a source calls this instead of pushing the player (used from panels).
    var onSelect: ((PlaybackRoute) -> Void)?
    /// Shown inside the title page under its listing card: no own background or big header.
    var embedded = false

    @State private var results: [StreamItem] = []
    @State private var subtitles: [Subtitle] = []
    @State private var isLoading = true
    @State private var playRoute: PlaybackRoute?
    private let client = AddonClient()

    var body: some View {
        Group {
            if isLoading {
                if embedded {
                    // Skeleton rows under the listing card, so it's obvious sources are on their way.
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 16) {
                            TroveLoader(size: 44)
                            Text("Finding sources…").font(Theme.Font.ui(25, .semibold)).foregroundStyle(Theme.mist)
                        }
                        ForEach(0..<4, id: \.self) { i in
                            ShimmerBlock().frame(height: 100).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                                .opacity(1 - Double(i) * 0.2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                } else {
                    VStack(spacing: 22) { TroveLoader(size: 84); Text("Finding sources…").font(Theme.Font.ui(24)).foregroundStyle(Theme.ash) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if results.isEmpty {
                EmptyMessage(icon: "play.slash", title: "No sources found",
                             message: "None of your add-ons have a stream for this yet. Check back later, or add a stream add-on.")
            } else {
                SourceList(title: title, streams: results, showHeader: !embedded, lastUsed: LastSource.get(metaId)) { stream in
                    LastSource.save(metaId: metaId, stream: stream)
                    let route = PlaybackRoute(stream: stream, title: title, candidates: results,
                                              subtitles: subtitles, metaId: metaId, genres: genres,
                                              type: type, episodeId: videoId, episodes: episodes,
                                              seriesName: seriesName.isEmpty ? title : seriesName, artwork: artwork)
                    if let onSelect { onSelect(route) } else { playRoute = route }
                }
            }
        }
        .background { if !embedded { ZStack { Theme.pitch; TreasureGlow(intensity: 0.4) }.ignoresSafeArea() } }
        .navigationDestination(item: $playRoute) { PlayerView(route: $0, store: store) }
        .task {
            // Subtitles load alongside; sources appear as each add-on answers (the list never waits for the slowest one).
            async let subs = SubtitleFetcher.fetch(store: store, type: type, videoId: videoId)
            for await partial in StreamFetcher.stream(store: store, type: type, videoId: videoId) {
                results = partial
                // Keep the skeleton up until a playable source arrives or every add-on has answered.
                if partial.contains(where: { if case .direct = $0.kind { true } else { false } }) { isLoading = false }
            }
            isLoading = false
            subtitles = await subs
        }
    }
}

private struct StreamRow: View {
    let stream: StreamItem

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(stream.displayName)
                if !stream.quality.badges.isEmpty {
                    Text(stream.quality.badges.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var icon: String {
        switch stream.kind {
        case .direct: return "wifi"
        case .torrent: return "questionmark.circle"
        case .youtube: return "play.rectangle"
        case .nzb: return "doc.zipper"
        case .external: return "arrow.up.right.square"
        case .unsupported: return "questionmark"
        }
    }
}

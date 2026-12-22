import SwiftUI

/// Asks every stream add-on for this video and lists the answers as they arrive.
struct SourcesSheet: View {
    let store: AddonStore
    let target: SourceTarget
    let show: MetaItem
    let episodes: [EpisodeRef]
    /// The caller dismisses the sheet and then starts the player.
    let onPick: (PlaybackRoute) -> Void

    @State private var streams: [StreamItem] = []
    @State private var subtitles: [Subtitle] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(target.title).font(Theme.Font.display(20)).foregroundStyle(Theme.bone).lineLimit(2)
                    Text([target.subtitle, streams.isEmpty ? nil : "\(streams.count) sources"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.Font.ui(13)).foregroundStyle(Theme.ash)
                }
                if isLoading {
                    HStack(spacing: 12) {
                        TroveLoader(size: 32)
                        Text("Finding sources…").font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.mist)
                    }
                    ForEach(0..<3, id: \.self) { _ in
                        ShimmerBlock().frame(height: 64).clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                } else if streams.isEmpty {
                    EmptyState(icon: "play.slash", title: "No sources found",
                               message: "None of your add-ons have a stream for this yet. Add a stream add-on in Settings, or check back later.")
                } else {
                    SourceRows(title: target.title, streams: streams, lastUsed: LastSource.get(show.id), onPick: pick)
                }
            }
            .padding(.horizontal, Layout.margin).padding(.top, 24).padding(.bottom, 16)
        }
        .presentationDetents([.fraction(0.75), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(hex: 0x0F0F13))
        .task { await load() }
    }

    private func load() async {
        // Subtitles load alongside; the list never waits for the slowest add-on.
        async let subs = SubtitleFetcher.fetch(store: store, type: show.type, videoId: target.videoId)
        for await partial in StreamFetcher.stream(store: store, type: show.type, videoId: target.videoId) {
            streams = partial
            if partial.contains(where: { if case .direct = $0.kind { true } else { false } }) { isLoading = false }
        }
        isLoading = false
        subtitles = await subs
    }

    private func pick(_ stream: StreamItem) {
        LastSource.save(metaId: show.id, stream: stream)
        onPick(PlaybackRoute(stream: stream, title: target.title, candidates: streams, subtitles: subtitles,
                             metaId: show.id, genres: show.genres ?? [], type: show.type, episodeId: target.videoId,
                             episodes: episodes, seriesName: show.name, artwork: show.landscapeArt))
    }
}

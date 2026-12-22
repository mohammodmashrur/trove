import SwiftUI

struct SourceTarget: Identifiable, Equatable {
    let videoId: String
    let title: String
    let subtitle: String
    var id: String { videoId }
}

struct DetailScreen: View {
    let route: MetaRoute
    let store: AddonStore

    @Environment(LibraryStore.self) private var library
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @Environment(PlayerPresenter.self) private var presenter
    @State private var meta: MetaItem?
    @State private var metaLoaded = false
    @State private var season: Int?
    @State private var extras = MetaExtras()
    @State private var similar: [MetaItem] = []
    @State private var target: SourceTarget?
    /// The source picked in the sheet; played once the sheet has gone.
    @State private var pending: PlaybackRoute?
    @State private var didAutoOpen = false
    @State private var expanded = false

    private var show: MetaItem { meta ?? route.item }
    private var isSeries: Bool { !show.videos.isEmpty }
    private var plan: EpisodePlan { EpisodePlan(show: show, resume: resume) }
    private var activeSeason: Int { season ?? plan.defaultSeason }
    private var backdrop: URL? { show.landscapeArt.flatMap(URL.init(string:)) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                header
                VStack(alignment: .leading, spacing: 16) {
                    metaLine
                    playButton
                    description
                }
                .padding(.horizontal, Layout.margin)
                if isSeries {
                    episodeSection
                } else if route.item.type == "series" && !metaLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                } else if route.item.type == "series" {
                    Text("Couldn't load the episode list. Go back and try again.")
                        .font(Theme.Font.ui(14)).foregroundStyle(Theme.ash).padding(.horizontal, Layout.margin)
                }
                castSection
                factsSection
                similarSection
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top)
        .background { ZStack { Theme.pitch; TreasureGlow(intensity: 0.5) }.ignoresSafeArea() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { library.toggle(show) } label: {
                    Image(systemName: library.contains(show.id) ? "bookmark.fill" : "bookmark")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(library.contains(show.id) ? "Remove from your Trove" : "Add to your Trove")
            }
        }
        .sensoryFeedback(.impact, trigger: library.contains(show.id))
        .sheet(item: $target, onDismiss: playPending) { target in
            SourcesSheet(store: store, target: target, show: show, episodes: isSeries ? plan.refs : []) { picked in
                pending = picked
                self.target = nil
            }
        }
        .titleAccent(backdrop)
        .task { await load() }
        .task { extras = await MetaExtrasLoader.load(type: route.item.type, id: route.item.id) }
        .task(id: show.genres?.joined(separator: ",")) {
            similar = await MetaExtrasLoader.similar(type: route.item.type, genres: show.genres ?? [], people: show.people, excluding: route.item.id)
        }
    }

    // MARK: Header and actions

    private var header: some View {
        Color.clear
            .frame(height: 320)
            .overlay {
                CachedImage(url: backdrop, fallback: show.poster.flatMap(URL.init(string:)), maxPixel: 1600, metaId: show.id) { Theme.surface }
                    .scaledToFill()
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [.init(color: Theme.pitch.opacity(0.55), location: 0),
                                       .init(color: .clear, location: 0.3),
                                       .init(color: .clear, location: 0.4),
                                       .init(color: Theme.pitch.opacity(0.8), location: 0.74),
                                       .init(color: Theme.pitch, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) { TitleLogo(item: show, size: 30).padding(.horizontal, Layout.margin) }
    }

    private var metaLine: some View {
        let seasons = plan.seasonNumbers.filter { $0 > 0 }.count
        let parts = [show.releaseInfo,
                     show.genres?.prefix(2).joined(separator: " · "),
                     seasons > 0 ? "\(seasons) season\(seasons == 1 ? "" : "s")" : extras.runtime,
                     show.imdbRating.flatMap { $0.isEmpty ? nil : "★ \($0)" },
                     extras.ageRating]
        return Text(parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            .font(Theme.Font.ui(13)).foregroundStyle(Theme.mist)
            .multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var playButton: some View {
        if isSeries, let primary = plan.primary {
            Button { open(primary.video) } label: {
                Label([primary.resuming ? "Resume" : "Play", EpisodePlan.shortLabel(primary.video)].compactMap { $0 }.joined(separator: " "),
                      systemImage: "play.fill")
            }
            .buttonStyle(CapsuleButtonStyle(accent: true))
        } else if !isSeries && route.item.type != "series" {
            Button(action: openFilm) {
                Label(resume.entry(forMeta: show.id) != nil ? "Resume" : "Play", systemImage: "play.fill")
            }
            .buttonStyle(CapsuleButtonStyle(accent: true))
        }
    }

    @ViewBuilder private var description: some View {
        if let text = show.description, !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(text).font(Theme.Font.ui(14)).foregroundStyle(Theme.mist).lineSpacing(4)
                    .lineLimit(expanded ? nil : 3)
                Button(expanded ? "Less" : "More") { withAnimation(Theme.Motion.content) { expanded.toggle() } }
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.ash)
                    .frame(minHeight: 32)
            }
        }
    }

    // MARK: Episodes

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if plan.seasonNumbers.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(plan.seasonNumbers, id: \.self) { n in
                            Chip(text: n < 0 ? "Episodes" : n == 0 ? "Specials" : "Season \(n)", selected: n == activeSeason) { season = n }
                        }
                    }
                }
                .contentMargins(.horizontal, Layout.margin, for: .scrollContent)
            }
            ForEach(plan.episodes(in: activeSeason)) { video in
                Button { open(video) } label: { EpisodeRow(video: video, entry: resume.entries.first { $0.videoId == video.id }) }
                    .buttonStyle(.plain)
                    .padding(.horizontal, Layout.margin)
            }
        }
    }

    // MARK: Cast, facts, similar

    @ViewBuilder private var castSection: some View {
        if !extras.cast.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Cast")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Layout.gap) {
                        ForEach(extras.cast.prefix(18)) { CastCard(member: $0) }
                    }
                }
                .contentMargins(.horizontal, Layout.margin, for: .scrollContent)
            }
        }
    }

    private var facts: [(String, String)] {
        [("Director", extras.directors.prefix(3).joined(separator: ", ")),
         ("Writers", extras.writers.prefix(3).joined(separator: ", ")),
         ("Country", extras.country ?? ""),
         ("Awards", extras.awards ?? "")].filter { !$0.1.isEmpty }
    }

    @ViewBuilder private var factsSection: some View {
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Details")
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(facts, id: \.0) { fact in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.0).font(Theme.Font.ui(12, .semibold)).foregroundStyle(Theme.slate)
                            Text(fact.1).font(Theme.Font.ui(14)).foregroundStyle(Theme.bone)
                        }
                    }
                }
                .padding(.horizontal, Layout.margin)
            }
        }
    }

    @ViewBuilder private var similarSection: some View {
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "More like this")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Layout.gap) {
                        ForEach(similar) { item in
                            NavigationLink(value: MetaRoute(addon: route.addon, item: item)) {
                                PosterCard(item: item, watched: sync.watchedIds.contains(item.id))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .contentMargins(.horizontal, Layout.margin, for: .scrollContent)
            }
        }
    }

    // MARK: Actions

    private func open(_ video: MetaItem.Video) {
        let label = [show.name, EpisodePlan.shortLabel(video)].compactMap { $0 }.joined(separator: " · ")
        target = SourceTarget(videoId: video.id, title: plan.playerTitle(video), subtitle: label)
    }

    private func openFilm() {
        target = SourceTarget(videoId: show.id, title: show.name, subtitle: show.year ?? "")
    }

    private func playPending() {
        guard let route = pending else { return }
        pending = nil
        presenter.play(route)
    }

    private func load() async {
        defer { metaLoaded = true; autoOpen() }
        // Ask every add-on that describes this kind of title, not just the one the card came from.
        var candidates = store.addons(handling: "meta", type: route.item.type, id: route.item.id)
        if !candidates.contains(where: { $0.manifest.id == route.addon.manifest.id }),
           route.addon.manifest.supports(resource: "meta", type: route.item.type) {
            candidates.append(route.addon)
        }
        let client = AddonClient()
        for candidate in candidates {
            if let fetched = try? await client.meta(for: candidate, type: route.item.type, id: route.item.id) {
                meta = fetched
                return
            }
        }
    }

    /// "Play" and "Continue watching" go straight to the sources, once.
    private func autoOpen() {
        guard !didAutoOpen, !Task.isCancelled else { return }
        didAutoOpen = true
        if let id = route.openEpisode, let video = plan.video(id) {
            season = video.season
            open(video)
        } else if route.openSources && route.item.type != "series" {
            openFilm()
        }
    }
}

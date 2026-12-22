import SwiftUI

struct HomeScreen: View {
    let store: AddonStore

    @Environment(TasteModel.self) private var taste
    @Environment(LibraryStore.self) private var library
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @State private var feed = HomeFeed()
    @State private var nextUp: [NextUpItem] = []

    private var inputs: HomeFeed.Inputs { .init(store: store, taste: taste, library: library, resume: resume, sync: sync) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if !feed.featured.isEmpty { HeroCarousel(entries: feed.featured) }
                continueRow
                newEpisodesRow
                ForEach(feed.rows) { row in posterRow(row) }
                if feed.isEmpty { placeholder }
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.pitch.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            TroveWordmark(size: 28).shadow(color: .black.opacity(0.6), radius: 8)
                .padding(.leading, Layout.margin).padding(.top, 8)
                .allowsHitTesting(false)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: BrowseRoute.self) { route in
            BrowseScreen(title: route.title, entries: feed.rows.first { $0.id == route.rowId }?.entries ?? [])
        }
        .refreshable {
            if sync.lastSynced != nil { await sync.syncNow() }
            await feed.refresh(inputs)
        }
        .task(id: store.addons.map(\.id)) { await feed.load(inputs) }
        // New episodes: recomputed when viewing, the library or the account changes.
        .task(id: "\(resume.revision)-\(library.items.count)-\(sync.lastSynced?.timeIntervalSince1970 ?? 0)") {
            nextUp = await NextUpPlanner.compute(library: library, resume: resume, sync: sync)
        }
    }

    @ViewBuilder private var placeholder: some View {
        if feed.failed {
            EmptyState(icon: "wifi.exclamationmark", title: "Couldn't load Home",
                       message: "Check your connection and try again.", actionTitle: "Try again") {
                Task { await feed.refresh(inputs) }
            }
            .padding(.top, 160)
        } else {
            VStack(alignment: .leading, spacing: 24) {
                ShimmerBlock().frame(height: HeroCarousel.height)
                ShimmerBlock().frame(height: 176).clipShape(RoundedRectangle(cornerRadius: Layout.radius))
                    .padding(.horizontal, Layout.margin)
            }
            .accessibilityLabel("Loading")
        }
    }

    // MARK: Rows

    private func shelf<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Layout.gap) { content() }
        }
        .contentMargins(.horizontal, Layout.margin, for: .scrollContent)
    }

    @ViewBuilder private var continueRow: some View {
        let entries = resume.continueWatching
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Continue watching")
                shelf {
                    ForEach(entries) { entry in
                        if let route = route(for: entry) {
                            NavigationLink(value: route) {
                                ContinueCard(title: entry.name, subtitle: subtitle(entry), art: entry.landscapeArt, fallback: entry.artwork,
                                             metaId: entry.metaId, progress: entry.isFinished ? nil : entry.fraction)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var newEpisodesRow: some View {
        // A show already in "Continue watching" isn't listed twice.
        let inProgress = Set(resume.continueWatching.map(\.metaId))
        let items = nextUp.filter { !inProgress.contains($0.seriesId) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "New episodes")
                shelf {
                    ForEach(items) { next in
                        if let addon = store.metaAddon(type: "series", id: next.seriesId) {
                            NavigationLink(value: MetaRoute(addon: addon, item: stub(id: next.seriesId, type: "series", name: next.showName, poster: next.poster), openEpisode: next.videoId)) {
                                ContinueCard(title: next.showName, subtitle: [next.label, next.episodeTitle].compactMap { $0 }.joined(separator: " · "),
                                             art: next.thumbnail, fallback: next.poster, metaId: next.seriesId)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func posterRow(_ row: BrowseRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: BrowseRoute(rowId: row.id, title: row.title)) {
                SectionHeader(title: row.title, showsMore: true)
            }
            .buttonStyle(.plain)
            shelf {
                ForEach(row.entries) { entry in
                    NavigationLink(value: MetaRoute(addon: entry.addon, item: entry.item)) {
                        PosterCard(item: entry.item, watched: sync.watchedIds.contains(entry.item.id))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Helpers

    /// A saved entry only knows the basics; the title page fills in the rest.
    private func stub(id: String, type: String, name: String, poster: String?) -> MetaItem {
        MetaItem(id: id, type: type, name: name, poster: poster, background: nil, description: nil, releaseInfo: nil, genres: nil)
    }

    private func route(for entry: ResumeEntry) -> MetaRoute? {
        guard let addon = store.metaAddon(type: entry.type, id: entry.metaId) else { return nil }
        let item = MetaItem(id: entry.metaId, type: entry.type, name: entry.name, poster: nil, background: entry.artwork,
                            description: nil, releaseInfo: nil, genres: nil)
        guard entry.type == "series" else { return MetaRoute(addon: addon, item: item, openSources: true) }
        // A finished episode leads to the one after it.
        return MetaRoute(addon: addon, item: item, openEpisode: entry.isFinished ? entry.nextId : entry.videoId)
    }

    private func subtitle(_ entry: ResumeEntry) -> String {
        if entry.isFinished, let next = entry.nextLabel { return "Up next · \(next)" }
        let minutes = max(1, Int((entry.duration - entry.time) / 60))
        let left = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m left" : "\(minutes)m left"
        return [entry.label, left].compactMap { $0 }.joined(separator: " · ")
    }
}

import SwiftUI

/// Where a "See all" tap goes: one Home row (a genre, a category, new releases...) as a full grid.
struct BrowseRoute: Hashable {
    let rowId: String
    let title: String
}

/// Everything in one Home row, as a grid that keeps loading more as you scroll down (the same catalogs, deeper pages).
struct BrowseGridView: View {
    let route: BrowseRoute
    let store: AddonStore
    /// What the row already had, shown immediately.
    let initial: [BandEntry]

    @Environment(LibrarySync.self) private var sync
    @State private var entries: [BandEntry] = []
    /// Catalogues overlap heavily here, and page 2 of one often repeats page 1 of another.
    @State private var seen = TitleDedup()
    @State private var requests: [HomePlanner.Request] = []
    @State private var loaded: [String: Int] = [:]   // request key -> how many titles it has returned so far
    @State private var exhausted = false
    @State private var loading = false
    private let client = AddonClient()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(route.title).font(Theme.Font.display(64)).foregroundStyle(Theme.bone)
                    Text("\(entries.count) titles").font(Theme.Font.ui(24)).foregroundStyle(Theme.ash).monospacedDigit()
                }
                // Rows of four with explicit gaps (LazyVGrid's column spacing left the tiles touching).
                LazyVStack(alignment: .leading, spacing: 46) {
                    ForEach(Array(stride(from: 0, to: entries.count, by: 4)), id: \.self) { start in
                        HStack(alignment: .top, spacing: 40) {
                            ForEach(Array(entries[start..<min(start + 4, entries.count)].enumerated()), id: \.element.id) { j, e in
                                NavigationLink(value: MetaRoute(addon: e.addon, item: e.item)) {
                                    LandscapeTile(image: e.item.landscapeArt, fallback: e.item.poster, title: e.item.name, metaId: e.item.id, year: e.item.year,
                                                  watched: sync.watchedIds.contains(e.item.id), width: 396, index: min(start + j, 11))
                                }
                                .buttonStyle(BareStyle()).focusEffectDisabled()
                                .onAppear { if start + j >= entries.count - 8 { Task { await loadMore() } } }
                            }
                        }
                    }
                }
                if loading {
                    HStack { Spacer(); TroveLoader(size: 56); Spacer() }.padding(.vertical, 20)
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 60).padding(.bottom, 100)
        }
        .troveAtmosphere(0.4)
        .task {
            for e in initial where seen.insert(e.item) { entries.append(e) }
            let builtIn = await BuiltInCatalogs.addons(client: client)
            let installed = Set(store.addons.map(\.manifest.id))
            requests = HomePlanner.requests(forRowId: route.rowId, pool: store.addons + builtIn.filter { !installed.contains($0.manifest.id) })
            // Rows built from your taste have no catalog behind them: the grid is just what the row held.
            if requests.isEmpty { exhausted = true }
            await loadMore()
        }
    }

    /// Asks every catalog behind the row for its next page (skip = how many it has already given us).
    private func loadMore() async {
        guard !loading, !exhausted, !requests.isEmpty else { return }
        loading = true
        defer { loading = false }
        let client = self.client
        let ask = requests.map { r -> (HomePlanner.Request, Int) in (r, loaded[r.key] ?? 0) }
        let results: [(HomePlanner.Request, [MetaItem])] = await withTaskGroup(of: (HomePlanner.Request, [MetaItem]).self) { group in
            for (r, skip) in ask {
                group.addTask {
                    var extra = r.extra
                    if skip > 0 { extra["skip"] = String(skip) }
                    return (r, (try? await client.catalog(for: r.addon, type: r.type, catalogId: r.catalogId, extra: extra)) ?? [])
                }
            }
            var out: [(HomePlanner.Request, [MetaItem])] = []
            for await x in group { out.append(x) }
            return out
        }
        var added = 0
        // Interleave the catalogs so a grid of mixed sources reads evenly.
        let maxCount = results.map { $0.1.count }.max() ?? 0
        for i in 0..<maxCount {
            for (r, items) in results where i < items.count {
                let item = items[i]
                guard item.isPresentable, seen.insert(item) else { continue }
                entries.append(BandEntry(addon: r.addon, item: item, source: r.catalogId)); added += 1
            }
        }
        for (r, items) in results { loaded[r.key, default: 0] += items.count }
        if results.allSatisfy({ $0.1.isEmpty }) || added == 0 { exhausted = true }
    }
}

import SwiftUI

struct SearchView: View {
    @Environment(LibrarySync.self) private var sync
    let store: AddonStore
    /// When set (for example from a cast member), the search runs as soon as the screen opens.
    var initialQuery: String? = nil
    @State private var query = ""
    @State private var results: [MetaItem] = []
    @State private var resultAddon: [String: Addon] = [:]
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var lastSearched = ""
    private let client = AddonClient()

    /// Every (addon, catalog) that declares a `search` extra -- not every
    /// addon supports search, so this is a strict subset of all catalogs.
    private var searchableCatalogs: [(addon: Addon, catalog: AddonManifest.Catalog)] {
        store.addons.flatMap { addon in
            addon.manifest.catalogs
                .filter { $0.extra?.contains { $0.name == "search" } ?? false }
                .map { (addon, $0) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 28) {
                if isSearching && results.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().tint(Theme.ember).scaleEffect(1.6)
                        Text("Searching your add-ons…").font(Theme.Font.ui(24)).foregroundStyle(Theme.ash)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty && !query.isEmpty && hasSearched {
                    EmptyMessage(icon: "magnifyingglass", title: "No results for “\(query)”",
                                 message: searchableCatalogs.isEmpty ? "None of your add-ons support search." : "Try another spelling or title.")
                } else if results.isEmpty {
                    EmptyMessage(icon: "text.magnifyingglass", title: "Search everything",
                                 message: "Searches across all of your add-ons at once. Type, or hold the Siri button on the remote and say a title.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22, alignment: .top), count: 5), spacing: 32) {
                            ForEach(results) { item in
                                if let addon = resultAddon[item.id] {
                                    NavigationLink(value: MetaRoute(addon: addon, item: item)) {
                                        LandscapeTile(image: item.landscapeArt, fallback: item.poster, title: item.name, metaId: item.id, year: item.year, watched: sync.watchedIds.contains(item.id), width: 296)
                                    }
                                    .buttonStyle(BareStyle()).focusEffectDisabled()
                                }
                            }
                        }
                        .padding(.vertical, 10).padding(.horizontal, 6)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 20)
            .troveAtmosphere(0.35)
            // The system search field: the keyboard, and voice dictation by holding the Siri button on the remote.
            .searchable(text: $query, prompt: "Movies and series")
            .onSubmit(of: .search) { Task { await search() } }
            // Results as you type or speak (a short pause first, so it isn't one search per letter).
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                if q.isEmpty { results = []; hasSearched = false; lastSearched = ""; return }
                guard q != lastSearched else { return }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                await search()
            }
            .task {
                if let q = initialQuery, query.isEmpty { query = q; await search() }
            }
            #if DEBUG
            .task {
                // TROVE_DEBUG_QUERY="breaking bad" runs a search on open (typing through the simulator is unreliable).
                if let q = ProcessInfo.processInfo.environment["TROVE_DEBUG_QUERY"] { query = q; await search() }
            }
            #endif
            .navigationDestination(for: MetaRoute.self) { route in
                MetaDetailView(addon: route.addon, item: route.item, store: store)
            }
        }
    }

    private func search() async {
        guard !query.isEmpty else { return }
        lastSearched = query.trimmingCharacters(in: .whitespaces)
        isSearching = true
        hasSearched = true
        results = []; resultAddon = [:]
        defer { isSearching = false }
        var merged: [MetaItem] = []
        var owners: [String: Addon] = [:]
        // Every add-on answers the same query, so without this the same film is listed once per
        // catalogue that carries it.
        var seen = TitleDedup()
        await withTaskGroup(of: (Addon, [MetaItem]).self) { group in
            for source in searchableCatalogs {
                group.addTask {
                    let items = (try? await client.catalog(for: source.addon, type: source.catalog.type, catalogId: source.catalog.id, extra: ["search": query])) ?? []
                    return (source.addon, items)
                }
            }
            // Show each add-on's results the moment they arrive: the slowest source no longer holds the list back.
            for await (addon, items) in group {
                for item in items where owners[item.id] == nil {
                    guard seen.insert(item) else { continue }
                    owners[item.id] = addon
                    merged.append(item)
                }
                results = merged
                resultAddon = owners
            }
        }
    }
}

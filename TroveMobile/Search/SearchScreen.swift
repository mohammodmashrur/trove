import SwiftUI
import Observation

/// Films and shows from the public catalogue and every add-on with a search, merged and de-duplicated.
@MainActor
@Observable
final class SearchModel {
    struct Hit: Identifiable {
        let item: MetaItem
        let addon: Addon
        var id: String { item.titleKey }
    }

    private(set) var hits: [Hit] = []
    private(set) var isSearching = false
    /// Every catalogue failed to answer, which is different from finding nothing.
    private(set) var failed = false

    func search(_ text: String, store: AddonStore) async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { hits = []; isSearching = false; failed = false; return }
        isSearching = true
        failed = false
        // Let typing settle before asking the network.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }

        let client = AddonClient()
        let builtIn = await BuiltInCatalogs.addons(client: client)
        let installed = Set(store.addons.map(\.manifest.id))
        let addons = store.addons + builtIn.filter { !installed.contains($0.manifest.id) }
        let sources = addons.flatMap { addon in
            addon.manifest.catalogs
                .filter { $0.extra?.contains { $0.name == "search" } == true }
                .map { (addon, $0) }
        }
        let answers = await withTaskGroup(of: (Int, Addon, [MetaItem]?).self) { group in
            for (i, source) in sources.enumerated() {
                group.addTask {
                    let items = try? await client.catalog(for: source.0, type: source.1.type, catalogId: source.1.id, extra: ["search": query])
                    return (i, source.0, items)
                }
            }
            var all: [(Int, Addon, [MetaItem]?)] = []
            for await answer in group { all.append(answer) }
            return all.sorted { $0.0 < $1.0 }
        }
        guard !Task.isCancelled else { return }

        var dedup = TitleDedup()
        var merged: [Hit] = []
        // Take one from each catalogue in turn so films and series both appear near the top.
        let lists = answers.compactMap { answer in answer.2.map { (answer.1, $0) } }
        for i in 0..<(lists.map(\.1.count).max() ?? 0) {
            for (addon, items) in lists where i < items.count && merged.count < 60 {
                if dedup.insert(items[i]) { merged.append(Hit(item: items[i], addon: addon)) }
            }
        }
        hits = merged
        failed = lists.isEmpty && !sources.isEmpty
        isSearching = false
    }
}

struct SearchScreen: View {
    let store: AddonStore

    @Environment(LibrarySync.self) private var sync
    @State private var model = SearchModel()
    @State private var query = ""
    @State private var trending: [BandEntry] = []
    @AppStorage(ProfileScope.current.key("Trove.search.recent")) private var recentData = ""

    private var recent: [String] { recentData.split(separator: "\n").map(String.init) }
    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        ScrollView {
            if trimmed.count < 2 {
                idle
            } else if model.hits.isEmpty {
                if model.isSearching {
                    TroveLoader(size: 48).padding(.top, 80)
                } else if model.failed {
                    EmptyState(icon: "wifi.exclamationmark", title: "Search didn't answer",
                               message: "Check your connection and try again.").padding(.top, 60)
                } else {
                    EmptyState(icon: "magnifyingglass", title: "No matches for “\(trimmed)”",
                               message: "Try a shorter title or a different spelling.").padding(.top, 60)
                }
            } else {
                PosterGrid {
                    ForEach(model.hits) { hit in
                        NavigationLink(value: MetaRoute(addon: hit.addon, item: hit.item)) {
                            PosterCard(item: hit.item, width: nil, watched: sync.watchedIds.contains(hit.item.id))
                        }
                        .buttonStyle(.plain)
                        // Remember the search that led somewhere.
                        .simultaneousGesture(TapGesture().onEnded { remember(trimmed) })
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.pitch.ignoresSafeArea())
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Films and series")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { remember(trimmed) }
        .task(id: query) { await model.search(query, store: store) }
        .task {
            // Never a blank screen: show what's on Home.
            guard trending.isEmpty, let cached = HomeFeedCache.load(maxAge: 7 * 24 * 3600) else { return }
            trending = Array(cached.rows.first?.entries.prefix(12) ?? cached.entries.prefix(12))
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Recent").font(Theme.Font.display(20)).foregroundStyle(Theme.bone)
                        Spacer()
                        Button("Clear") { recentData = "" }
                            .font(Theme.Font.ui(14)).foregroundStyle(Theme.ash).frame(minHeight: 44)
                    }
                    ForEach(recent, id: \.self) { term in
                        Button { query = term } label: {
                            Label(term, systemImage: "clock")
                                .font(Theme.Font.ui(16)).foregroundStyle(Theme.mist)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.margin)
            }
            if !trending.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Popular right now")
                    PosterGrid {
                        ForEach(trending) { entry in
                            NavigationLink(value: MetaRoute(addon: entry.addon, item: entry.item)) {
                                PosterCard(item: entry.item, width: nil, watched: sync.watchedIds.contains(entry.item.id))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func remember(_ term: String) {
        guard term.count >= 2 else { return }
        var list = recent.filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        list.insert(term, at: 0)
        recentData = list.prefix(8).joined(separator: "\n")
    }
}

import SwiftUI

/// What you saved ("your Trove"), and what you've watched lately.
struct LibraryScreen: View {
    let store: AddonStore

    @Environment(LibraryStore.self) private var library
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @State private var tab: Tab = .saved

    private enum Tab: String, CaseIterable { case saved = "Saved", history = "History" }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Layout.margin)
                switch tab {
                case .saved: saved
                case .history: history
                }
            }
            .padding(.vertical, 12)
        }
        .background(Theme.pitch.ignoresSafeArea())
        .navigationTitle("Library")
        .refreshable { await sync.syncNow() }
        .sensoryFeedback(.impact, trigger: library.items.count)
    }

    @ViewBuilder private var saved: some View {
        if library.items.isEmpty {
            EmptyState(icon: "bookmark", title: "Your Trove is empty",
                       message: "Tap the bookmark on any title to keep it here.").padding(.top, 60)
        } else {
            PosterGrid {
                ForEach(library.items.sorted { $0.addedAt > $1.addedAt }) { saved in
                    let item = saved.meta
                    Group {
                        if let addon = store.metaAddon(type: saved.type, id: saved.id) {
                            NavigationLink(value: MetaRoute(addon: addon, item: item)) {
                                PosterCard(item: item, width: nil, watched: sync.watchedIds.contains(item.id))
                            }
                            .buttonStyle(.plain)
                        } else {
                            PosterCard(item: item, width: nil)
                        }
                    }
                    .contextMenu {
                        Button("Remove from your Trove", systemImage: "bookmark.slash", role: .destructive) { library.toggle(item) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let entries = resume.recentlyWatched
        if entries.isEmpty {
            EmptyState(icon: "clock", title: "Nothing watched yet",
                       message: "Films and episodes you play show up here.").padding(.top, 60)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(entries) { entry in
                    let item = MetaItem(id: entry.metaId, type: entry.type, name: entry.name, poster: nil,
                                        background: entry.artwork, description: nil, releaseInfo: nil, genres: nil)
                    if let addon = store.metaAddon(type: entry.type, id: entry.metaId) {
                        NavigationLink(value: MetaRoute(addon: addon, item: item)) { HistoryRow(entry: entry) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Layout.margin)
        }
    }
}

private struct HistoryRow: View {
    let entry: ResumeEntry

    var body: some View {
        HStack(spacing: Layout.gap) {
            Color.clear.frame(width: 132, height: 76)
                .overlay {
                    CachedImage(url: entry.landscapeArt.flatMap(URL.init(string:)), fallback: entry.artwork.flatMap(URL.init(string:)),
                                maxPixel: 500, metaId: entry.metaId) { Theme.surface }.scaledToFill()
                }
                .overlay(alignment: .bottom) {
                    if !entry.isFinished { ProgressLine(fraction: entry.fraction).padding(.horizontal, 8).padding(.bottom, 6) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name).font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(2)
                Text([entry.label, entry.isFinished ? "Watched" : "\(max(1, Int((entry.duration - entry.time) / 60))) min left"]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Font.ui(12)).foregroundStyle(Theme.ash).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

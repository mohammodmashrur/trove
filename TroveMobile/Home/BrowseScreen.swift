import SwiftUI

/// Three posters across, used by "See all", search and the library.
struct PosterGrid<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Layout.gap, alignment: .top), count: 3), spacing: 16) {
            content()
        }
        .padding(.horizontal, Layout.margin)
    }
}

struct BrowseScreen: View {
    let title: String
    let entries: [BandEntry]
    @Environment(LibrarySync.self) private var sync

    var body: some View {
        ScrollView {
            if entries.isEmpty {
                EmptyState(icon: "square.grid.2x2", title: "Nothing here yet").padding(.top, 120)
            } else {
                PosterGrid {
                    ForEach(entries) { entry in
                        NavigationLink(value: MetaRoute(addon: entry.addon, item: entry.item)) {
                            PosterCard(item: entry.item, width: nil, watched: sync.watchedIds.contains(entry.item.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .background(Theme.pitch.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

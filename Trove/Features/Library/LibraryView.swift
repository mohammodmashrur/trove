import SwiftUI

/// "Your Trove" -- saved titles as a left-aligned grid of art cards with type
/// filters, our own ember focus ring, and a long-press menu to remove.
struct LibraryView: View {
    let library: LibraryStore
    let onSelect: (MetaItem) -> Void
    let onDismiss: () -> Void

    private enum Filter: String, CaseIterable { case all = "All", movie = "Movies", series = "Series" }
    @State private var filter: Filter = .all

    // Three flexible columns fill the width so the grid aligns with the title.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 32, alignment: .top), count: 3)

    private func matches(_ item: LibraryItem) -> Bool {
        switch filter {
        case .all: true
        case .movie: item.type == "movie"
        case .series: item.type == "series"
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 26) {
                header
                if library.items.isEmpty {
                    emptyState
                } else {
                    if Set(library.items.map(\.type)).count > 1 { filters }
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 36) {
                            ForEach(library.items.filter(matches)) { item in card(item) }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 10)
                    }
                    .scrollClipDisabled(false)
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 54).padding(.bottom, 30)
        }
        .troveAtmosphere(0.45)
        .onExitCommand(perform: onDismiss)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Your Trove").font(Theme.Font.display(64)).foregroundStyle(Theme.bone)
            Spacer()
            Text("\(library.items.count) saved").font(Theme.Font.ui(23, .semibold))
                .monospacedDigit().foregroundStyle(Theme.slate)
        }
    }

    private var filters: some View {
        HStack(spacing: 14) {
            ForEach(Filter.allCases, id: \.self) { f in
                Button(f.rawValue) { filter = f }.buttonStyle(ChipStyle(selected: filter == f))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.stack").font(.system(size: 64, weight: .light)).foregroundStyle(Theme.slate)
            Text("Nothing saved yet").font(Theme.Font.display(40)).foregroundStyle(Theme.bone)
            Text("Choose “Add to Trove” on any title to keep it here.")
                .font(Theme.Font.ui(24)).foregroundStyle(Theme.ash)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(_ item: LibraryItem) -> some View {
        Button { onSelect(item.meta) } label: {
            FocusLabel { f in
                ZStack(alignment: .bottomLeading) {
                    CachedImage(url: (item.background ?? item.poster).flatMap(URL.init(string:))) { Theme.surface }
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity).frame(height: 230).clipped()
                    LinearGradient(colors: [.clear, Color.black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text(item.name).font(Theme.Font.ui(26, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
                            if let y = item.meta.year { Text(y).font(Theme.Font.ui(22)).foregroundStyle(Theme.mist).monospacedDigit().fixedSize() }
                        }
                        Text(subtitle(item)).font(Theme.Font.ui(20)).foregroundStyle(Theme.mist).lineLimit(1)
                    }
                    .padding(18)
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Color.white.opacity(0.10), lineWidth: 1).opacity(f ? 0 : 1))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2).stroke(Theme.ember, lineWidth: f ? 4 : 0))
                .scaleEffect(f ? 1.03 : 1)
                .animation(Theme.easing, value: f)
            }
        }
        .buttonStyle(BareStyle()).focusEffectDisabled()
        .contextMenu {
            Button("Remove from Trove", systemImage: "minus.circle", role: .destructive) {
                library.toggle(item.meta)
            }
        }
    }

    private func subtitle(_ item: LibraryItem) -> String {
        let kind = item.type == "series" ? "Series" : "Movie"
        return [kind, item.releaseInfo].compactMap { $0 }.joined(separator: " · ")
    }
}

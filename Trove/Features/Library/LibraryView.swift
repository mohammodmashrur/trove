import SwiftUI

/// "Your Trove" -- saved titles as a left-aligned grid of art cards with type
/// filters, our own ember focus ring, and a long-press menu to remove.
struct LibraryView: View {
    let library: LibraryStore
    let onSelect: (MetaItem) -> Void
    let onDismiss: () -> Void

    private enum Filter: String, CaseIterable { case all = "All", movie = "Movies", series = "Series" }

    /// How the grid is ordered. The choice is remembered between visits.
    private enum Sort: String, CaseIterable {
        case added = "Recently added", title = "A-Z", year = "Newest first"
        static let key = "Trove.library.sort"
    }

    @State private var filter: Filter = .all
    @State private var sort: Sort = Sort(rawValue: UserDefaults.standard.string(forKey: Sort.key) ?? "") ?? .added

    /// The saved titles as shown: filtered by type, then ordered. Titles with no year sort last.
    private var shown: [LibraryItem] {
        let list = library.items.filter(matches)
        switch sort {
        case .added: return list.sorted { $0.addedAt > $1.addedAt }
        case .title: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .year:
            return list.sorted {
                let a = Int($0.meta.year ?? ""), b = Int($1.meta.year ?? "")
                if a == b { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                return (a ?? Int.min) > (b ?? Int.min)
            }
        }
    }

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
                    controls
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 36) {
                            ForEach(shown) { item in card(item) }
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
            Text(shown.count == library.items.count ? "\(library.items.count) saved" : "\(shown.count) of \(library.items.count)")
                .font(Theme.Font.ui(23, .semibold))
                .monospacedDigit().foregroundStyle(Theme.slate).contentTransition(.numericText())
        }
    }

    /// Type filters on the left, ordering on the right. The type chips only appear when there is
    /// more than one kind of title to separate.
    private var controls: some View {
        HStack(spacing: 14) {
            if Set(library.items.map(\.type)).count > 1 {
                ForEach(Filter.allCases, id: \.self) { f in
                    Button(f.rawValue) { withAnimation(.easeOut(duration: 0.25)) { filter = f } }
                        .buttonStyle(ChipStyle(selected: filter == f))
                }
            }
            Spacer(minLength: 24)
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 21, weight: .semibold)).foregroundStyle(Theme.slate)
            ForEach(Sort.allCases, id: \.self) { o in
                Button(o.rawValue) {
                    withAnimation(.easeOut(duration: 0.25)) { sort = o }
                    UserDefaults.standard.set(o.rawValue, forKey: Sort.key)
                }
                .buttonStyle(ChipStyle(selected: sort == o))
            }
        }
        .focusSection()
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
                    CachedImage(url: item.meta.landscapeArt.flatMap(URL.init(string:)),
                                fallback: item.poster.flatMap(URL.init(string:)), metaId: item.id, smartFit: true) { Theme.surface }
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
                .animation(Theme.Motion.focusPop, value: f)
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

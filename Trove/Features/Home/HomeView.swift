import SwiftUI

struct MetaRoute: Hashable {
    let addon: Addon
    let item: MetaItem
    /// Open the title page straight into its sources view (Play on a film).
    var openSources = false
    /// Open straight to the sources for this episode (a show's next unwatched episode).
    var openEpisode: String? = nil
}

/// A title in the band, remembering which addon served it.
struct BandEntry: Identifiable {
    let addon: Addon
    let item: MetaItem
    /// Catalog id it came from.
    var source = ""
    var id: String { addon.id + "|" + item.id }
}

/// Remembers which titles the banner recently led with, so suggestions rotate instead of repeating.
enum ShownHistory {
    private static let key = "Trove.shown.v1"
    static var ids: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func record(_ new: [String]) {
        var all = ids.filter { !new.contains($0) } + new
        if all.count > 240 { all.removeFirst(all.count - 240) }   // keep the list small (tvOS defaults are tiny)
        UserDefaults.standard.set(all, forKey: key)
    }
}

/// One titled, horizontally scrolling row below the hero.
struct BrowseRow: Identifiable {
    let id: String
    let title: String
    let entries: [BandEntry]
}

/// Spec §1/§3: the home screen *is* the selected title. Artwork fills the frame,
/// the whole background re-tints from it, and the only list is the bottom band.
struct HomeView: View {
    let store: AddonStore
    let account: AccountStore
    @Environment(TasteModel.self) private var taste
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profile
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync

    @State private var entries: [BandEntry] = []
    @State private var rows: [BrowseRow] = []
    @State private var selectedId: String?
    @State private var focusSelectTask: Task<Void, Never>?
    @State private var nextUp: [NextUpItem] = []
    @State private var category = "Tonight"
    @Namespace private var tabNS
    /// Shuffle: the old shelves sweep away (`shuffleOut`), then new ones are dealt in (a fresh `shuffleID` rebuilds the tiles).
    @State private var shuffleOut = false
    @State private var shuffleID = UUID()
    @State private var allEntries: [BandEntry] = []
    @State private var tints: [String: TitleTint] = [:]
    /// Titles already watched through, as a set (see `isWatched`).
    @State private var finishedIds: Set<String> = []
    @State private var path = NavigationPath()
    @State private var showSources = false
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showLibrary = false
    @State private var showProfile = false
    #if DEBUG
    @State private var debugAddAddon = false
    #endif
    @FocusState private var focused: Focus?
    /// Reduce Motion turns the shelf sweep into a plain fade (see `shelf` and `rowsSection`).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Seconds each banner slide stays up before sliding to the next.
    private static let slideInterval: Duration = .seconds(9)

    private enum Focus: Hashable { case resume, trove, sources, search, settings, library, profile, details, tab(String), tile(String), rail(String) }
    private let client = AddonClient()

    /// The left navigation rail. One always-visible column of icons that expands to labels on focus, so Search,
    /// Movies, TV Shows and the rest are one press away from anywhere on Home (the old top-right chrome was a
    /// geometric dead-end from the rows). Lives as a leading overlay, so it shows only on Home and never over a
    /// pushed Detail/Player or a presented cover.
    private enum RailItem: String, CaseIterable, Identifiable {
        case home = "Home", search = "Search", movies = "Movies", shows = "TV Shows", library = "Library", settings = "Settings", profile = "Profile"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .search: return "magnifyingglass"
            case .movies: return "film.stack"
            case .shows: return "tv"
            case .library: return "square.stack"
            case .settings: return "puzzlepiece.extension"
            case .profile: return "person.crop.circle"
            }
        }
    }

    private var railExpanded: Bool { if case .rail = focused { return true } else { return false } }
    /// A full-height sidebar flush to the leading edge. Collapsed it is a slim icon column; focused it widens to
    /// show labels, and the content reserves the extra width so the expansion pushes it right instead of covering
    /// it (Apple TV / Netflix behaviour). The band is a translucent wash so the hero reads through it.
    // The icon column / expanded panel width, measured INSIDE the TV-safe area. The band itself runs from the
    // physical screen edge (through the overscan margin) to the right of this, so it is always flush left.
    private let railCollapsedCol: CGFloat = 58
    private let railExpandedCol: CGFloat = 288
    private var railCol: CGFloat { railExpanded ? railExpandedCol : railCollapsedCol }
    private let railGap: CGFloat = 36
    /// How far to pull the bar back out toward the physical edge, into the TV-safe margin, so the icons hug the
    /// left rather than floating a full safe-inset in. (The overlay's own origin is already the safe-area edge.)
    private let railEdgePull: CGFloat = 44
    /// Leading inset for the hero/rows so they sit just past the bar (content already carries safe-area padding
    /// and the house edge margin, so we only add what the bar needs beyond those).
    private var railContentInset: CGFloat { max(0, railCol + railGap - railEdgePull - Theme.Spacing.edgePadding) }

    private func openRail(_ item: RailItem) {
        switch item {
        case .home: category = "Tonight"; focused = .resume          // focusing the hero scrolls it back into view
        case .search: showSearch = true
        case .movies: category = "Movies"; focused = .tab("Movies")
        case .shows: category = "Series"; focused = .tab("Series")
        case .library: showLibrary = true
        case .settings: showSettings = true
        case .profile: showProfile = true
        }
    }

    /// The title shown in the hero. Looks in the whole pool too, because the shelf (Movies, Series, Anime...) draws from it.
    private var selected: BandEntry? { entries.first { $0.id == selectedId } ?? allEntries.first { $0.id == selectedId } ?? entries.first }
    private var tint: TitleTint { selected.flatMap { tints[$0.id] } ?? .fallback }
    private var ink: HeroInk {
        var i = HeroInk.forArt(leftLuma: tint.leftLuma)
        // Eyebrow text takes the artwork's accent: lightened on dark art, deepened on bright art.
        i.accent = i.bright ? tint.accent.mix(with: .black, by: 0.45) : tint.accent.mix(with: .white, by: 0.12)
        return i
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                let inset = geo.safeAreaInsets
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Full-bleed hero; safeAreaPadding keeps content inside the TV-safe area
                        // while the artwork and wash still extend to the screen edges.
                        hero
                            .safeAreaPadding(inset)
                            .frame(width: geo.size.width + inset.leading + inset.trailing,
                                   height: geo.size.height + inset.top + inset.bottom - peek)
                        rowsSection
                            .safeAreaPadding(.horizontal, inset.leading)
                            .padding(.leading, railContentInset)   // sit beside the bar, same as the hero
                            .frame(width: geo.size.width + inset.leading + inset.trailing)
                    }
                    // Content slides with the bar so the expansion never lands on top of the hero or a tile.
                    .animation(Theme.Motion.focus, value: railExpanded)
                }
                .ignoresSafeArea()
                // One continuous ground for the whole page: the rows sit directly on it (no separate slab).
                .background(Theme.pitch.ignoresSafeArea())
                // ONE glow for the whole page, fixed to the screen, so hero and rows share the same light (no seam).
                .overlay { TreasureGlow(intensity: 0.42).environment(\.accent, tint.accent).animation(.easeInOut(duration: 0.9), value: tint.accent).ignoresSafeArea() }
                // The navigation bar: a solid, full-height band flush to the leading screen edge.
                .overlay(alignment: .leading) { sideRail }
            }
            .navigationDestination(for: BrowseRoute.self) { route in
                BrowseGridView(route: route, store: store,
                               initial: rows.first { $0.id == route.rowId }?.entries ?? (allEntries.filter { Self.entry($0, matches: route.rowId) }))
            }
            .navigationDestination(for: MetaRoute.self) { route in
                MetaDetailView(addon: route.addon, item: route.item, store: store, openSources: route.openSources, openEpisode: route.openEpisode)
            }
            .navigationDestination(for: PlaybackRoute.self) { PlayerView(route: $0, store: store) }
            .fullScreenCover(isPresented: $showSources) {
                if let s = selected {
                    SourcePanel(onDismiss: { showSources = false }) {
                        StreamPickerView(store: store, type: s.item.type, videoId: s.item.id, title: s.item.name,
                                         metaId: s.item.id, genres: s.item.genres ?? [],
                                         seriesName: s.item.name, artwork: s.item.landscapeArt) { route in
                            showSources = false
                            path.append(route)
                        }
                    }
                    .presentationBackground(.clear)
                }
            }
            .fullScreenCover(isPresented: $showSearch) { SearchView(store: store) }
            // A shortcut: the Play/Pause button on the remote opens Search from anywhere on Home.
            .onPlayPauseCommand { if path.isEmpty { showSearch = true } }
            #if DEBUG
            .fullScreenCover(isPresented: $debugAddAddon) { AddAddonView(store: store) }
            #endif
            .fullScreenCover(isPresented: $showLibrary) {
                LibraryView(library: library, onSelect: { meta in
                    showLibrary = false
                    if let addon = store.addons(handling: "meta", type: meta.type, id: meta.id).first ?? store.addons.first {
                        path.append(MetaRoute(addon: addon, item: meta))
                    }
                }, onDismiss: { showLibrary = false })
                .presentationBackground(.clear)
            }
            .fullScreenCover(isPresented: $showProfile) {
                ProfileView(profile: profile, library: library, taste: taste, watchedCount: max(taste.watchedCount, sync.watchedCount), account: account,
                            onDismiss: { showProfile = false },
                            onOpenSettings: {
                    showProfile = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showSettings = true }
                }, onConnect: {
                    account.beginLinkSignIn()
                    showProfile = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showSettings = true }
                })
            }
            .fullScreenCover(isPresented: $showSettings) {
                SettingsView(store: store, account: account, onDismiss: { showSettings = false })
            }
        }
        .task(id: store.addons.map(\.id)) { await loadFeed() }
        // "My next watch": recomputed when your viewing, library or account changes.
        .task(id: "\(resume.revision)-\(library.items.count)-\(sync.lastSynced?.timeIntervalSince1970 ?? 0)") {
            refreshFinished()
            refreshShelf()
            nextUp = await NextUpPlanner.compute(library: library, resume: resume, sync: sync)
        }
        .task(id: entries.count) {
            // Sleeping restarts whenever the list changes; a pause just skips that tick.
            while !Task.isCancelled && entries.count > 1 {
                try? await Task.sleep(for: Self.slideInterval)
                if Task.isCancelled { return }
                advanceBanner()
            }
        }
        .onChange(of: entries.isEmpty) { _, empty in
            // Only seed focus if the user isn't already somewhere: the chrome buttons are
            // focusable while the feed loads, and this used to yank focus off them.
            if !empty, focused == nil { focused = .resume }
        }
        .onChange(of: category) { _, _ in refreshShelf() }
        .onChange(of: shuffleID) { _, _ in refreshShelf() }
        // The hero is whatever tile you're on: focus a shelf tile and the banner becomes that title (after a short settle,
        // so flicking through the row doesn't thrash the artwork).
        .onChange(of: focused) { _, now in
            guard category != "Continue", case .tile(let id)? = now, id != selectedId,
                  (entries + allEntries).contains(where: { $0.id == id }) else { return }
            focusSelectTask?.cancel()
            focusSelectTask = Task {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                selectedId = id
            }
        }
        // A title chosen from the shelf may not have its colours yet: fetch them as it's selected.
        .task(id: selectedId) {
            guard let s = selected, tints[s.id] == nil,
                  let u = (s.item.landscapeArt).flatMap(URL.init(string:)) else { return }
            tints[s.id] = await TintExtractor.shared.tint(for: u)
        }
    }

    // MARK: Layers

    private let peek: CGFloat = 76 // lets the first row's title peek above the fold
    private static let tabNames = ["Tonight", "Continue", "Movies", "Series", "Anime"]
    private var tabs: [String] { Self.tabNames.filter { $0 != "Continue" || !resume.continueWatching.isEmpty } }

    private var hero: some View {
        ZStack {
            if selected == nil {
                if store.addons.isEmpty { emptyState } else { TroveLoader(size: 96).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 0) {
                chrome
                Spacer(minLength: 0)
                if let selected {
                    copy(selected)
                        .id(selected.id)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 22)), removal: .opacity))
                    actions(selected).padding(.top, 30)
                }
                tabRow.padding(.top, 34)
                shelf.padding(.top, 18)
            }
            .padding(.bottom, 4)
            // Reserve the bar's column so the title, buttons and shelf always sit beside it, never under it.
            .padding(.leading, railContentInset)
            counter
        }
        // Artwork sits in a background so a tall poster can never inflate the hero's layout.
        .background { ZStack { Theme.pitch; if let selected { art(selected) } }.ignoresSafeArea() }
        .environment(\.heroInk, ink)
        .environment(\.accent, tint.accent)
        .animation(.easeInOut(duration: 0.7), value: tint.accent)
        .onChange(of: tint.accent) { _, c in AppAccent.shared.set(c) }
        // Warm the next slides' pictures while this one is showing, so the change never waits on a download or decode.
        .onChange(of: selectedId) { _, _ in
            let slides = Array(entries.prefix(12))
            guard let i = slides.firstIndex(where: { $0.id == selected?.id }) else { return }
            let upcoming = (1...2).map { slides[(i + $0) % max(slides.count, 1)] }
            ImageMemory.prefetch(upcoming.map { $0.item.landscapeArt.flatMap(URL.init(string:)) }, maxPixel: 1920)
        }
        .onAppear { AppAccent.shared.set(tint.accent) }
        .animation(.easeInOut(duration: 0.8), value: selectedId)
    }

    /// Full-bleed artwork that crossfades (and drifts a little) between slides, with a scrim only
    /// where text needs it. The scrim is light on bright artwork so dark text stays legible.
    private func art(_ e: BandEntry) -> some View {
        let url = (e.item.landscapeArt).flatMap(URL.init(string:))
        let scrim = ink.scrim
        return ZStack {
            Color.clear.overlay { HeroImage(url: url, fallback: e.item.poster.flatMap(URL.init(string:)), metaId: e.item.id) }.clipped()
            LinearGradient(stops: [.init(color: ink.bright ? scrim.opacity(0.94) : tint.deep.opacity(0.88), location: 0),
                                   .init(color: ink.bright ? scrim.opacity(0.72) : tint.deep.opacity(0.52), location: 0.34),
                                   .init(color: .clear, location: 0.64)],
                           startPoint: .leading, endPoint: .trailing)
            // Fully the page's own black at the very bottom edge, so the hero melts into the rows below with no seam;
            // lighter than before everywhere above it.
            LinearGradient(stops: [.init(color: Theme.pitch, location: 0.0),
                                   .init(color: Theme.pitch.opacity(0.74), location: 0.1),
                                   .init(color: Theme.pitch.opacity(0.5), location: 0.24),
                                   .init(color: Theme.pitch.opacity(0.22), location: 0.42),
                                   .init(color: .clear, location: 0.66)],
                           startPoint: .bottom, endPoint: .top)
            LinearGradient(colors: [Theme.pitch.opacity(0.78), Theme.pitch.opacity(0.34), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 230).frame(maxHeight: .infinity, alignment: .top)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func copy(_ e: BandEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(eyebrow(e)).font(Theme.Font.ui(23, .bold)).tracking(4.6).lineLimit(1)
                .foregroundStyle(ink.accent)
            Text(e.item.name)
                .shadow(color: (ink.bright ? Color.white : Color.black).opacity(0.35), radius: 14)
                .font(Theme.Font.display(Self.titleSize(e.item.name)))
                .tracking(-0.035 * 100).lineLimit(2).minimumScaleFactor(0.6)
                .foregroundStyle(ink.ink)
            if let d = e.item.description {
                Text(d).font(Theme.Font.ui(26)).foregroundStyle(ink.soft)
                    .shadow(color: (ink.bright ? Color.white : Color.black).opacity(0.4), radius: 8)
                    .lineSpacing(5).lineLimit(2).frame(maxWidth: 840, alignment: .leading)
            }
            metaRow(e)
        }
        .frame(width: 980, alignment: .leading)
        .padding(.leading, Theme.Spacing.edgePadding)
        .id(e.id)
        .transition(.opacity.combined(with: .offset(y: 16)))
    }

    /// Long names (two lines) shrink so the hero never collides with the top bar.
    private static func titleSize(_ name: String) -> CGFloat {
        name.count > 28 ? 58 : name.count > 16 ? 76 : 96
    }

    private func eyebrow(_ e: BandEntry) -> String {
        let kind = e.item.type == "series" ? "Series" : e.item.type == "movie" ? "Film" : e.item.type.capitalized
        let lead = (entries.first?.id == e.id) ? "Pick of the day" : kind
        return ([lead] + (e.item.genres ?? []).prefix(2)).joined(separator: " · ").uppercased()
    }

    private func metaRow(_ e: BandEntry) -> some View {
        HStack(spacing: 14) {
            // `imdbRating` can arrive as an empty string, which used to render as a lone star.
            let rating = e.item.imdbRating.flatMap { $0.isEmpty ? nil : "★ \($0)" }
            let parts = [e.item.releaseInfo.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-–— ")) }, rating].compactMap { $0 }.filter { !$0.isEmpty }
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("·") }
                Text(p)
            }
        }
        .font(Theme.Font.ui(24)).monospacedDigit().foregroundStyle(ink.soft)
    }

    private func actions(_ e: BandEntry) -> some View {
        HStack(spacing: 20) {
            Button {
                // A series needs an episode first: open its page instead of asking addons about the show id.
                path.append(MetaRoute(addon: e.addon, item: e.item, openSources: e.item.type != "series"))
            } label: { Label(e.item.type == "series" ? "Episodes" : "Play", systemImage: e.item.type == "series" ? "list.bullet" : "play.fill") }
                .buttonStyle(EmberPill()).focusEffectDisabled().focused($focused, equals: .resume)
            Button { library.toggle(e.item) } label: {
                Label(library.contains(e.item.id) ? "In Trove" : "Add to Trove",
                      systemImage: library.contains(e.item.id) ? "checkmark" : "plus")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: library.contains(e.item.id))   // a little hop when it flips
            }.buttonStyle(GlassPill()).focusEffectDisabled().focused($focused, equals: .trove)
            NavigationLink(value: MetaRoute(addon: e.addon, item: e.item)) {
                Label("Details", systemImage: "info.circle")
            }.buttonStyle(GlassPill()).focusEffectDisabled().focused($focused, equals: .details)
        }
        .padding(.leading, Theme.Spacing.edgePadding)
        // A focus group, like the rail and the rows: three peers (rail | hero | rows) so Left reaches the rail
        // and Right/Down return to the content without dead-ending. Search and the other destinations now live
        // in the left rail (reachable with Left), so the old Up→Search hop is gone with the top-right chrome.
        .focusSection()
    }

    // The wordmark only: Search, Your Trove, Settings and Profile moved to the side rail, which the remote
    // can always reach with Left. (The old top-right icon cluster had no geometric path from the rows and
    // needed load-bearing onMoveCommand hops; the rail removes the need for them.)
    private var chrome: some View {
        HStack {
            TroveWordmark(size: 48, color: Theme.bone).shadow(color: .black.opacity(0.5), radius: 10)
            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.edgePadding)
        .padding(.top, 54)
    }

    private var sideRail: some View {
        VStack(spacing: 10) {
            ForEach(RailItem.allCases) { item in
                Button { openRail(item) } label: {
                    FocusLabel { f in
                        HStack(spacing: 20) {
                            railIcon(item, focused: f).frame(width: 40, height: 40)
                            if railExpanded {
                                Text(item.rawValue).font(Theme.Font.ui(25, .semibold))
                                    .foregroundStyle(f ? Theme.pitch : Theme.bone).lineLimit(1).fixedSize()
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, railExpanded ? 18 : 0)
                        .frame(maxWidth: .infinity, alignment: railExpanded ? .leading : .center)
                        .frame(height: 56)
                        .background { if f { Capsule().fill(tint.accent) } }
                        .animation(Theme.Motion.focus, value: f)
                    }
                }
                .buttonStyle(BareStyle()).focusEffectDisabled()
                .accessibilityLabel(item.rawValue)
                .focused($focused, equals: .rail(item.rawValue))
            }
        }
        .padding(.trailing, railExpanded ? 18 : 0)
        .frame(width: railCol, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .center)
        .background {
            // A translucent wash carried out to the physical leading edge: darkest at the edge so the icons stay
            // legible, fading to clear on the inner side so the hero artwork reads through and the bar belongs to it.
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [Theme.pitch.opacity(railExpanded ? 0.9 : 0.5),
                                        Theme.pitch.opacity(railExpanded ? 0.55 : 0.0)],
                               startPoint: .leading, endPoint: .trailing)
                if railExpanded { Rectangle().fill(Theme.hair).frame(width: 1) }
            }
            .ignoresSafeArea()
        }
        // Pull the whole bar back toward the physical edge so the icons hug the left, not a full safe-inset in.
        .padding(.leading, -railEdgePull)
        .animation(Theme.Motion.focus, value: railExpanded)
        .focusSection()
    }

    @ViewBuilder private func railIcon(_ item: RailItem, focused f: Bool) -> some View {
        if item == .profile {
            AvatarView(profile: profile).frame(width: 42, height: 42)
                .overlay(Circle().inset(by: -4).stroke(f ? Theme.pitch : .clear, lineWidth: 3))
        } else {
            Image(systemName: item.icon).font(.system(size: 27, weight: .semibold))
                .foregroundStyle(f ? Theme.pitch : Theme.bone)
        }
    }

    /// Vertical slide counter on the left edge (current position among the banner slides).
    private var counter: some View {
        let n = min(entries.count, 12)
        let i = entries.prefix(n).firstIndex { $0.id == selected?.id } ?? 0
        return VStack(spacing: 6) {
            Text("\(i + 1)").font(Theme.Font.ui(19, .semibold)).foregroundStyle(ink.soft)
            ForEach(0..<n, id: \.self) { k in
                Capsule().fill(k == i ? tint.accent : ink.tick).frame(width: 4, height: k == i ? 34 : 12)
            }
            Text("\(n)").font(Theme.Font.ui(19, .semibold)).foregroundStyle(ink.soft)
        }
        // Trailing edge: the leading edge now belongs to the navigation rail.
        .frame(maxHeight: .infinity, alignment: .center).padding(.trailing, 38).padding(.bottom, 260)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .opacity(n > 1 ? 1 : 0)
        .animation(Theme.easing, value: selectedId)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Categories + shelf

    private var tabRow: some View {
        HStack(spacing: 34) {
            ForEach(tabs, id: \.self) { name in
                Button { withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { category = name } } label: {
                    Text(name).overlay(alignment: .bottom) {
                        if category == name {
                            Capsule().fill(tint.accent).frame(height: 3).offset(y: 12)
                                .matchedGeometryEffect(id: "tabline", in: tabNS)   // the underline glides between tabs
                        }
                    }
                }
                .buttonStyle(TabStyle(selected: category == name)).focusEffectDisabled()
                    .focused($focused, equals: .tab(name))
            }
        }
        .padding(.horizontal, Theme.Spacing.edgePadding)
        .focusSection()
    }

    /// The shelf's titles, worked out when the tab or the feed changes rather than on every body
    /// evaluation. It filters the whole pool and sorts it, and the body re-runs on every focus move.
    @State private var shelfCache: [BandEntry] = []

    private func refreshShelf() { shelfCache = shelfEntries }

    private var shelfEntries: [BandEntry] {
        var list: [BandEntry]
        switch category {
        case "Movies": list = (rows.first { $0.id == "new-movies" }?.entries ?? []) + allEntries.filter { $0.item.type == "movie" }
        case "Series": list = (rows.first { $0.id == "new-series" }?.entries ?? []) + allEntries.filter { $0.item.type == "series" }
        case "Anime": list = allEntries.filter { $0.item.type == "anime" }
        default: list = entries
        }
        var seenIds = TitleDedup()
        list = list.filter { seenIds.insert($0.item) }
        // These tabs promise "new releases first", but only the first handful came from the new-releases
        // row; the rest was the pool in whatever order it happened to be in. Order the whole tab by year.
        if category == "Movies" || category == "Series" {
            list = list.enumerated().sorted {
                let a = Int($0.element.item.year ?? "") ?? 0, b = Int($1.element.item.year ?? "") ?? 0
                return a != b ? a > b : $0.offset < $1.offset
            }.map(\.element)
        }
        return Array(list.prefix(30))
    }

    /// Which row a tab's "See all" opens.
    private var shelfBrowseTarget: String? {
        switch category {
        case "Movies": return "new-movies"
        case "Series": return "new-series"
        case "Anime": return "anime"
        case "Continue": return nil
        default: return "trending"
        }
    }

    /// Which entries belong to a row id when the row itself isn't on hand (e.g. a cached feed without it).
    private static func entry(_ e: BandEntry, matches rowId: String) -> Bool {
        switch rowId {
        case "new-movies", "popular-movies": return e.item.type == "movie"
        case "new-series", "popular-series": return e.item.type == "series"
        case "anime": return e.item.type == "anime"
        default: return true
        }
    }

    private var shelfTitle: (String, String) {
        switch category {
        case "Continue": return ("Continue watching", "pick up where you stopped")
        case "Movies": return ("Movies", "new releases first")
        case "Series": return ("Series", "new releases first")
        case "Anime": return ("Anime", "trending now")
        default: return ("Tonight", "picked for this evening")
        }
    }

    /// Watched through: the account says so, or a film was played to the end here. Held as a set because
    /// every tile asks, on every focus move; scanning the resume list per tile was O(tiles x history).
    private func isWatched(_ item: MetaItem) -> Bool { finishedIds.contains(item.id) }

    private func refreshFinished() {
        finishedIds = sync.watchedIds.union(
            resume.entries.lazy.filter { $0.type != "series" && $0.isFinished }.map(\.metaId))
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(shelfTitle.0).font(Theme.Font.display(32)).foregroundStyle(Theme.bone)
                Text(shelfTitle.1).font(Theme.Font.ui(21)).foregroundStyle(Theme.ash)
                if let target = shelfBrowseTarget {
                    Button { path.append(BrowseRoute(rowId: target, title: shelfTitle.0)) } label: { RowHeader(title: "See all", compact: true) }
                        .buttonStyle(BareStyle()).focusEffectDisabled()
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 20) {
                    if category == "Continue" {
                        ForEach(resume.continueWatching) { r in
                            Button { openFromResume(r) } label: {
                                LandscapeTile(image: r.landscapeArt, fallback: r.artwork, title: r.name, metaId: r.metaId, progress: r.isFinished ? nil : r.fraction, width: 236)
                            }
                            .buttonStyle(BareStyle()).focusEffectDisabled().focused($focused, equals: .tile(r.metaId)).id(r.metaId)
                        }
                    } else {
                        // `selected` walks two arrays; reading it per tile made the shelf quadratic.
                        let selId = selected?.id
                        ForEach(Array(shelfCache.enumerated()), id: \.element.id) { i, e in
                            Button { path.append(MetaRoute(addon: e.addon, item: e.item)) } label: {
                                LandscapeTile(image: e.item.landscapeArt, fallback: e.item.poster, title: e.item.name, metaId: e.item.id, year: e.item.year, watched: isWatched(e.item), width: 236, index: i)
                            }
                            .buttonStyle(BareStyle()).focusEffectDisabled().focused($focused, equals: .tile(e.id)).id(e.id)
                            // The tile for the title in the hero pops up a little, so you can see what's selected.
                            .scaleEffect(e.id == selId ? 1.07 : 1)
                            .offset(y: e.id == selId ? -10 : 0)
                            .shadow(color: tint.accent.opacity(e.id == selId ? 0.4 : 0), radius: 18, y: 10)
                            .animation(.spring(response: 0.42, dampingFraction: 0.62), value: selId)
                        }
                    }
                }
                // Headroom above the tiles: the selected one lifts 10pt and scales ~7pt more, and
                // without this inset the lift read as the tile's top being cropped by the row.
                .padding(.top, 18).padding(.bottom, 8)
            }
            .contentMargins(.horizontal, Theme.Spacing.edgePadding, for: .scrollContent)
            .shelfEdgeFade()
            .frame(height: 236 * 9 / 16 + 12 + 30 + 34)
            .focusSection()
            .id(shuffleID)
            .opacity(shuffleOut ? 0 : 1)
            .offset(x: shuffleOut && !reduceMotion ? -110 : 0)
            .scaleEffect(shuffleOut && !reduceMotion ? 0.93 : 1, anchor: .leading)
        }
    }

    /// True while the user is browsing the shelf or is inside another screen: the banner must not move under them.
    private var bannerPaused: Bool {
        switch focused { case .tile, .tab: return true; default: break }
        return !path.isEmpty || showSources || showSearch || showSettings || showLibrary || showProfile
    }

    /// Slides to the next banner title, wrapping around.
    private func advanceBanner() {
        let slides = Array(entries.prefix(12))
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_SLIDE"] != nil { return }
        #endif
        guard slides.count > 1, !bannerPaused else { return }
        // If the hero is on a title outside the first twelve (picked from the shelf), rotation resumes from the first.
        let next = slides.firstIndex(where: { $0.id == selected?.id }).map { ($0 + 1) % slides.count } ?? 0
        selectedId = slides[next].id
    }

    /// Straight from the resume store (not `rows`, which only rebuilds when add-ons change).
    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Continue watching").font(Theme.Font.display(40)).foregroundStyle(Theme.bone)
                .padding(.horizontal, Theme.Spacing.edgePadding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.Spacing.cardGap) {
                    ForEach(resume.continueWatching) { entry in
                        ContinueCard(entry: entry) { openFromResume(entry) }.id(entry.id)
                    }
                }
                .padding(.vertical, 14)
            }
            .contentMargins(.horizontal, Theme.Spacing.edgePadding, for: .scrollContent)
            .shelfEdgeFade()
            .frame(height: 300)   // card (203) + title block + ring padding; stops the scroll view claiming extra height
        }
    }

    /// What you watched lately, finished or not, so a title is easy to find again. Titles still part-watched
    /// live in "Continue watching" instead, so the two rows never hold the same thing.
    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Recently watched").font(Theme.Font.display(40)).foregroundStyle(Theme.bone)
                Text("back to where you've been").font(Theme.Font.ui(21)).foregroundStyle(Theme.ash)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(Array(resume.recentlyWatched.prefix(20).enumerated()), id: \.element.id) { i, r in
                        Button { openFromResume(r) } label: {
                            LandscapeTile(image: r.landscapeArt, fallback: r.artwork, title: r.name, metaId: r.metaId,
                                          watched: r.isFinished, index: i)
                        }
                        .buttonStyle(BareStyle()).focusEffectDisabled().id(r.id)
                    }
                }
                .padding(.vertical, 14)
            }
            .contentMargins(.horizontal, Theme.Spacing.edgePadding, for: .scrollContent)
            .shelfEdgeFade()
        }
    }

    /// Episodes released in the last few weeks, from the shows you watch or saved: the top of Home.
    private var nextUpRow: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("New episodes").font(Theme.Font.display(40)).foregroundStyle(Theme.bone)
                Text("just released, from shows you follow").font(Theme.Font.ui(21)).foregroundStyle(Theme.ash)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(Array(nextUp.enumerated()), id: \.element.id) { i, n in
                        Button { openNextUp(n) } label: {
                            LandscapeTile(image: n.thumbnail ?? "https://images.metahub.space/background/medium/\(n.seriesId)/img", fallback: n.poster,
                                          title: "\(n.showName) · \(n.label)", metaId: n.seriesId, badge: n.isNew ? "NEW" : nil, index: i)
                        }
                        .buttonStyle(BareStyle()).focusEffectDisabled().id(n.id)
                    }
                }
                .padding(.vertical, 14)
            }
            .contentMargins(.horizontal, Theme.Spacing.edgePadding, for: .scrollContent)
            .shelfEdgeFade()
        }
    }

    private func openNextUp(_ n: NextUpItem) {
        guard let addon = store.addons(handling: "meta", type: "series", id: n.seriesId).first ?? store.addons.first else { return }
        let meta = MetaItem(id: n.seriesId, type: "series", name: n.showName, poster: n.poster, background: nil,
                            description: nil, releaseInfo: nil, genres: nil)
        path.append(MetaRoute(addon: addon, item: meta, openEpisode: n.videoId))
    }

    private func openFromResume(_ e: ResumeEntry) {
        guard let addon = store.addons(handling: "meta", type: e.type, id: e.metaId).first ?? store.addons.first else { return }
        let meta = MetaItem(id: e.metaId, type: e.type, name: e.name, poster: nil, background: e.artwork,
                            description: nil, releaseInfo: nil, genres: nil)
        path.append(MetaRoute(addon: addon, item: meta))
    }

    private var rowsSection: some View {
        VStack(alignment: .leading, spacing: 44) {
            if !nextUp.isEmpty { nextUpRow }
            if !resume.continueWatching.isEmpty { continueRow }
            if !resume.recentlyWatched.isEmpty { recentRow }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 18) {
                    Button { path.append(BrowseRoute(rowId: row.id, title: row.title)) } label: { RowHeader(title: row.title) }
                        .buttonStyle(BareStyle()).focusEffectDisabled()
                        .padding(.horizontal, Theme.Spacing.edgePadding)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 22) {
                            ForEach(Array(row.entries.enumerated()), id: \.element.id) { i, e in
                                Button { path.append(MetaRoute(addon: e.addon, item: e.item)) } label: {
                                    LandscapeTile(image: e.item.landscapeArt, fallback: e.item.poster, title: e.item.name, metaId: e.item.id, year: e.item.year, watched: isWatched(e.item), index: i)
                                }
                                .buttonStyle(BareStyle()).focusEffectDisabled().id(e.id)
                            }
                        }
                        .padding(.vertical, 14)
                    }
                    .contentMargins(.horizontal, Theme.Spacing.edgePadding, for: .scrollContent)
                    .shelfEdgeFade()
                }
            }
        }
        .padding(.top, 36).padding(.bottom, 120)
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(shuffleID)
        .opacity(shuffleOut ? 0 : 1)
        .offset(x: shuffleOut && !reduceMotion ? -110 : 0)
    }

    private var emptyState: some View {
        EmptyMessage(icon: "puzzlepiece.extension", title: "No add-ons yet",
                     message: "Press Left for the menu, then Settings, to sign in or add a source.")
    }

    // MARK: Data

    /// Home's data. A feed saved by the previous launch (under 12 h old) is shown instantly while a fresh one
    /// is built in the background for next time; with no usable saved feed it loads and shows the fresh one.
    private func loadFeed() async {
        let started = ContinuousClock.now
        defer { Log.perf.info("feed ready in \(Int((ContinuousClock.now - started) / .milliseconds(1)), privacy: .public) ms") }
        if entries.isEmpty, let cached = HomeFeedCache.load(maxAge: 12 * 3600) {
            entries = cached.entries; allEntries = cached.pool; rows = cached.rows
            ShownHistory.record(entries.prefix(12).map(\.item.id))
            ImageMemory.prefetch(entries.prefix(3).map { ($0.item.background ?? $0.item.poster).flatMap(URL.init(string:)) }, maxPixel: 1920)
            Log.perf.info("home shown from saved feed after \(Int((ContinuousClock.now - started) / .milliseconds(1)), privacy: .public) ms")
            await presentFeed()                      // selection, debug hooks, colours: no network wait
            // Then the freshly built feed replaces it with a crossfade, unless you've already started browsing
            // (it never shuffles under your remote; in that case it is simply kept for next launch).
            if let fresh = await loadBand(applyToUI: false), !bannerPaused {
                // Start fetching the incoming artwork now, while the old shelves are still sweeping away.
                ImageMemory.prefetch(fresh.entries.prefix(12).map { ($0.item.background ?? $0.item.poster).flatMap(URL.init(string:)) }, maxPixel: 700)
                ImageMemory.prefetch(fresh.entries.prefix(2).map { ($0.item.background ?? $0.item.poster).flatMap(URL.init(string:)) }, maxPixel: 1920)
                withAnimation(.easeIn(duration: 0.3)) { shuffleOut = true }          // old shelves sweep away
                try? await Task.sleep(for: .milliseconds(650))
                var instant = Transaction(animation: nil); instant.disablesAnimations = true
                withTransaction(instant) {                                            // swap data while hidden, rebuild tiles
                    allEntries = fresh.pool; rows = fresh.rows
                    entries = fresh.entries
                    shuffleID = UUID()
                    shuffleOut = false
                }
                let keep = selectedId
                withAnimation(.easeInOut(duration: 0.8)) {                            // hero crossfades to a new pick
                    selectedId = fresh.entries.first?.id ?? keep
                }
                ShownHistory.record(fresh.entries.prefix(12).map(\.item.id))
                ImageMemory.prefetch(fresh.entries.prefix(4).map { ($0.item.background ?? $0.item.poster).flatMap(URL.init(string:)) }, maxPixel: 1920)
                await presentFeed()
            }
        } else {
            await loadBand(applyToUI: true)
        }
    }

    @discardableResult
    private func loadBand(applyToUI: Bool) async -> HomeFeedCache.Restored? {
        let startedAt = ContinuousClock.now
        // Installed add-ons plus the built-in public catalogs (deduped by add-on id), so the feed is never Cinemeta alone.
        let builtIn = await BuiltInCatalogs.addons(client: client)
        let installedIds = Set(store.addons.map(\.manifest.id))
        let pool = store.addons + builtIn.filter { !installedIds.contains($0.manifest.id) }
        // Our own planner decides what Home shows: a streaming-style structure (trending, popular, new, top rated, genres,
        // anime) filled from the add-ons, then personalised from watching, the library and the Stremio account.
        let signals = await TasteSignals.collect(taste: taste, library: library, resume: resume, sync: sync)
        let planned = await HomePlanner.build(pool: pool, signals: signals, shown: Set(ShownHistory.ids), client: client)
        Log.perf.info("planner: \(planned.rows.count, privacy: .public) rows, signals=\(signals.strength, privacy: .public)")
        guard !planned.entries.isEmpty else { return applyToUI ? nil : planned }
        HomeFeedCache.save(HomeFeedCache.snapshot(entries: planned.entries, pool: planned.pool, rows: planned.rows))   // shown at the next launch
        guard applyToUI else { return planned }
        entries = planned.entries
        allEntries = planned.pool
        rows = planned.rows
        ShownHistory.record(planned.entries.prefix(12).map(\.item.id))
        Log.perf.info("home shown from network after \(Int((ContinuousClock.now - startedAt) / .milliseconds(1)), privacy: .public) ms")
        await presentFeed()
        return nil
    }

    /// Everything that follows the feed being on screen: debug hooks, the selected slide, and per-slide colours.
    private func presentFeed() async {
        #if DEBUG
        // TROVE_DEBUG_SHOW=search|settings|addaddon|profile|library presents that screen for screenshots.
        switch ProcessInfo.processInfo.environment["TROVE_DEBUG_SHOW"] {
        case "search": showSearch = true
        case "settings": showSettings = true
        case "addaddon": debugAddAddon = true
        case "profile": showProfile = true
        case "library": showLibrary = true
        default: break
        }
        if path.isEmpty, ProcessInfo.processInfo.environment["TROVE_DEBUG_AUTOPLAY"] != nil {
            Task { if let r = await DebugHooks.autoplayRoute(store: store) { path.append(r) } }
        }
        // Test hook: TROVE_DEBUG_OPEN_SERIES=tt0903747 jumps straight to that series page.
        if path.isEmpty, let id = ProcessInfo.processInfo.environment["TROVE_DEBUG_OPEN_SERIES"], let addon = store.addons.first {
            path.append(MetaRoute(addon: addon, item: MetaItem(id: id, type: "series", name: "", poster: nil, background: nil,
                                                              description: nil, releaseInfo: nil, genres: nil)))
        }
        #endif
        refreshShelf()   // every path that applies a feed ends here, so the shelf never shows the old pool
        if selectedId == nil { selectedId = entries.first?.id }
        #if DEBUG
        // TROVE_DEBUG_SLIDE=n shows banner slide n and stops the rotation (for checking each slide).
        if let v = ProcessInfo.processInfo.environment["TROVE_DEBUG_SLIDE"], let n = Int(v), entries.indices.contains(n) { selectedId = entries[n].id }
        // TROVE_DEBUG_OPEN_FILM=<id> opens that film's page.
        if path.isEmpty, let id = ProcessInfo.processInfo.environment["TROVE_DEBUG_OPEN_FILM"], let addon = store.addons.first {
            path.append(MetaRoute(addon: addon, item: MetaItem(id: id, type: "movie", name: "Test film", poster: nil, background: nil,
                                                              description: nil, releaseInfo: nil, genres: nil)))
        }
        #endif
        // Work out where the subjects are for the upcoming slides now, quietly, so each is ready before it's shown.
        let artURLs = entries.prefix(12).compactMap { $0.item.landscapeArt.flatMap(URL.init(string:)) }
        Task.detached(priority: .utility) { for u in artURLs { _ = await SubjectFinder.shared.subject(for: u) } }
        // Colours for the first slides, all at once (the first slide is usually ready almost immediately).
        let firsts = Array(entries.prefix(12))
        await withTaskGroup(of: (String, TitleTint)?.self) { group in
            for e in firsts {
                guard let u = (e.item.landscapeArt).flatMap(URL.init(string:)) else { continue }
                group.addTask { (e.id, await TintExtractor.shared.tint(for: u)) }
            }
            for await r in group { if let r { tints[r.0] = r.1 } }
        }
    }

    /// "Popular" + type -> "Popular · Movies"; skips the suffix if the name already says it.
    private static func rowTitle(_ c: AddonManifest.Catalog) -> String {
        let kind = c.type == "movie" ? "Movies" : c.type == "series" ? "Series" : c.type.capitalized
        return c.name.localizedCaseInsensitiveContains(kind.dropLast()) ? c.name : "\(c.name) · \(kind)"
    }
}

// MARK: Components




private struct ContinueCard: View {
    @Environment(\.accent) private var accent
    let entry: ResumeEntry
    let action: () -> Void

    private var subtitle: String {
        if entry.isFinished, let next = entry.nextLabel { return "Up next · \(next)" }
        return [entry.label, remaining].compactMap { $0 }.joined(separator: " · ")
    }

    private var remaining: String {
        let mins = max(1, Int((entry.duration - entry.time) / 60))
        return mins >= 60 ? "\(mins / 60)h \(mins % 60)m left" : "\(mins)m left"
    }

    var body: some View {
        Button(action: action) {
            FocusLabel { f in
                VStack(alignment: .leading, spacing: 12) {
                    ZStack(alignment: .bottom) {
                        CachedImage(url: entry.landscapeArt.flatMap(URL.init(string:)), fallback: entry.artwork.flatMap(URL.init(string:)), metaId: entry.metaId, smartFit: true) { Theme.surface }
                            .frame(width: 360, height: 203).clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.25))
                                Rectangle().fill(accent).frame(width: g.size.width * (entry.isFinished ? 0 : entry.fraction))
                            }
                        }
                        .frame(height: 6)
                    }
                    .frame(width: 360, height: 203)   // the gradient layer would otherwise stretch the stack
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Color.white.opacity(0.10), lineWidth: 1).opacity(f ? 0 : 1))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2).stroke(accent, lineWidth: f ? 4 : 0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).font(Theme.Font.ui(22, .semibold)).foregroundStyle(f ? Theme.bone : Theme.mist).lineLimit(1)
                        Text(subtitle).font(Theme.Font.ui(19)).foregroundStyle(entry.isFinished ? accent.mix(with: .white, by: 0.12) : Theme.slate).lineLimit(1)
                    }
                    .frame(width: 360, alignment: .leading)
                }
                .animation(Theme.Motion.focus, value: f)
            }
        }
        .buttonStyle(BareStyle()).focusEffectDisabled()
        .accessibilityLabel(entry.name)
    }
}


/// One picture in the hero, with its own entrance and its own slow push-in. Each layer animates itself, so when a newer
/// picture arrives over it the old one carries on exactly where it was (sharing one zoom value between old and new made the
/// old picture jump to the end of its push the instant the next slide started).
private struct HeroLayerItem: Identifiable {
    let id = UUID()
    let image: UIImage
    var subject: CGRect?
    let entering: Bool
}

private struct HeroLayer: View {
    let item: HeroLayerItem
    let target: CGPoint
    @State private var fade: Double
    @State private var zoom: CGFloat
    @State private var shift: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(item: HeroLayerItem, target: CGPoint) {
        self.item = item; self.target = target
        _fade = State(initialValue: item.entering ? 0 : 1)
        _zoom = State(initialValue: 1)
        _shift = State(initialValue: 0)
    }

    var body: some View {
        FittedArt(image: item.image, trailing: true, subject: item.subject, target: target)
            .scaleEffect(zoom).offset(x: shift).opacity(fade)
            .task {
                // Reduce Motion: still cross-fade (a hard cut between two full-screen pictures is worse),
                // but no slow push-in.
                guard !reduceMotion else {
                    withAnimation(.easeOut(duration: 0.5)) { fade = 1 }
                    return
                }
                // The scale only ever grows, and it starts the moment the layer appears.
                //
                // It used to enter at 1.09 and ease DOWN to 1.00 over 1.3 s, then switch to a linear
                // push back UP to 1.06. So the picture zoomed out, stopped dead, and zoomed in again:
                // the reversal, and the velocity jump from a decelerating ease to a constant linear,
                // were the jerk. The old layer underneath was meanwhile still pushing in, so the two
                // pictures were moving opposite ways through the crossfade. The entrance also slid the
                // new picture 46pt leftwards while the push-in carried it right, which read as a jolt
                // from the left. Now both layers do the same monotonic push, and the change between
                // them is opacity alone.
                withAnimation(.linear(duration: 13)) { zoom = 1.06 }
                if item.entering { withAnimation(.easeOut(duration: 1.1)) { fade = 1 } }
            }
    }
}

/// Hero artwork that never shows a blank frame: the next picture is loaded and decoded first, then fades in over the
/// previous one (which stays fully opaque underneath until it is covered).
private struct HeroImage: View {
    let url: URL?
    let fallback: URL?
    var metaId: String?
    @State private var layers: [HeroLayerItem] = []
    /// The text sits on the left, so the subject is steered to the right of centre and a little above the buttons.
    private let target = CGPoint(x: 0.7, y: 0.4)

    var body: some View {
        ZStack {
            ForEach(layers) { HeroLayer(item: $0, target: target) }
        }
        .task(id: url) {
            var next = await ImageMemory.load(url ?? fallback ?? URL(fileURLWithPath: "/"), maxPixel: 1920)
            if next == nil, let fallback { next = await ImageMemory.load(fallback, maxPixel: 1920) }
            if next == nil { next = await CachedImage<EmptyView>.metahub(metaId, maxPixel: 1920) }
            guard let next, !Task.isCancelled else { return }
            // Where the people are, so the picture can sit clear of the title. Never waited for: if it isn't known yet the
            // picture shows at once and settles into place when the answer arrives.
            let key = url ?? fallback ?? URL(fileURLWithPath: "/")
            let known = await SubjectFinder.shared.cachedSubject(for: key)
            guard !Task.isCancelled else { return }
            let item = HeroLayerItem(image: next, subject: known.known ? known.rect : nil, entering: !layers.isEmpty)
            layers.append(item)
            if !known.known {
                let found = await SubjectFinder.shared.subject(for: key)
                if !Task.isCancelled, let i = layers.firstIndex(where: { $0.id == item.id }) {
                    withAnimation(.easeInOut(duration: 0.9)) { layers[i].subject = found }
                }
            }
            try? await Task.sleep(for: .milliseconds(1500))
            // Once the new picture has fully covered the old ones, drop them.
            if let last = layers.last { layers = [last] }
        }
    }
}

/// A Home row's title. Focusable: it opens the full list ("See all").
private struct RowHeader: View {
    let title: String
    var compact = false
    @Environment(\.accent) private var accent

    var body: some View {
        FocusLabel { f in
            HStack(spacing: 12) {
                Text(title).font(compact ? Theme.Font.ui(21, .semibold) : Theme.Font.display(38))
                    .foregroundStyle(compact ? (f ? Theme.pitch : accent.mix(with: .white, by: 0.12)) : Theme.bone)
                Image(systemName: "chevron.right").font(.system(size: compact ? 16 : 24, weight: .bold))
                    .foregroundStyle(compact ? (f ? Theme.pitch : accent.mix(with: .white, by: 0.12)) : (f ? accent : Theme.slate))
                    .offset(x: f ? 5 : 0)
                if !compact && f { Text("See all").font(Theme.Font.ui(22, .semibold)).foregroundStyle(accent.mix(with: .white, by: 0.12)).transition(.opacity) }
            }
            .padding(.horizontal, compact ? 18 : 10).padding(.vertical, compact ? 6 : 4)
            .background { if compact { Capsule().fill(f ? accent : Color.white.opacity(0.10)) } }
            .animation(Theme.Motion.focus, value: f)
        }
    }
}

import SwiftUI

/// Title page. Press Play and the hero shrinks into a listing card (poster, title, details) while the
/// sources slide up beneath it, all on the same screen. Below the fold: episodes, cast, facts, similar titles.
struct MetaDetailView: View {
    let addon: Addon
    let item: MetaItem
    let store: AddonStore
    /// Open straight into the sources view (Home's Play on a film), animating in after a beat.
    var openSources = false
    /// Open this episode's sources as soon as the show's episode list has loaded.
    var openEpisode: String? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @State private var meta: MetaItem?
    @State private var season: Int?
    @State private var tint = TitleTint.fallback
    @State private var extras = MetaExtras()
    @State private var similar: [MetaItem] = []
    @State private var sources: SourceTarget?
    @State private var searchTarget: SearchTarget?
    @State private var didAutoOpen = false
    @Namespace private var morph
    private let client = AddonClient()

    struct SourceTarget: Equatable { let videoId: String; let title: String; let label: String? }
    struct SearchTarget: Identifiable { let name: String; var id: String { name } }

    private var resolved: MetaItem { meta ?? item }
    private var isSeries: Bool { !resolved.videos.isEmpty }
    private var backdrop: URL? { (resolved.landscapeArt).flatMap(URL.init(string:)) }
    private var filmTarget: SourceTarget { SourceTarget(videoId: resolved.id, title: resolved.name, label: nil) }

    var body: some View {
        ZStack {
            if let t = sources { sourcesMode(t) } else { detailMode }
        }
        .environment(\.accent, tint.accent)
        .animation(.easeInOut(duration: 0.6), value: tint.accent)
        .background { ZStack { Theme.pitch; TreasureGlow(intensity: 0.5).environment(\.accent, tint.accent) }.ignoresSafeArea() }
        .task(id: backdrop) { if let b = backdrop { tint = await TintExtractor.shared.tint(for: b) } }
        .titleAccent(backdrop)
        .task { await loadMeta() }
        .task { extras = await MetaExtrasLoader.load(type: item.type, id: item.id) }
        .task(id: resolved.genres?.joined(separator: ",")) {
            similar = await MetaExtrasLoader.similar(type: item.type, genres: resolved.genres ?? [], people: resolved.people, excluding: item.id)
        }
        .task {
            guard openSources, !didAutoOpen, !item.type.isEmpty else { return }
            didAutoOpen = true
            try? await Task.sleep(for: .milliseconds(450))   // let the page appear first, then morph
            if !isSeries { open(filmTarget) }
        }
        .task(id: resolved.videos.count) {
            guard let ep = openEpisode, !didAutoOpen, let v = resolved.videos.first(where: { $0.id == ep }) else { return }
            didAutoOpen = true
            try? await Task.sleep(for: .milliseconds(450))
            open(episodeTarget(v))
        }
        // Menu closes the sources view first; a second press leaves the page.
        .onExitCommand { if sources != nil { close() } else { dismiss() } }
        .fullScreenCover(item: $searchTarget) { t in SearchView(store: store, initialQuery: t.name) }
    }

    private func open(_ t: SourceTarget) { withAnimation(.spring(response: 0.85, dampingFraction: 0.86)) { sources = t } }
    private func close() { withAnimation(.spring(response: 0.7, dampingFraction: 0.88)) { sources = nil } }

    // MARK: Detail mode

    private var detailMode: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 34) {
                    metaRow
                    if let d = resolved.description {
                        Text(d).font(Theme.Font.ui(28)).foregroundStyle(Theme.mist)
                            .lineSpacing(10).frame(maxWidth: 1000, alignment: .leading)
                    }
                    actions
                    if isSeries { episodes }
                    if !extras.cast.isEmpty { castSection }
                    if !facts.isEmpty { factsSection }
                    if !similar.isEmpty { similarSection }
                }
                .padding(.horizontal, Theme.Spacing.edgePadding)
                .padding(.bottom, 90)
            }
        }
        .ignoresSafeArea(edges: .top)
        .transition(.opacity)
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                CachedImage(url: backdrop, maxPixel: 1920, metaId: resolved.id, smartFit: true, subjectTarget: CGPoint(x: 0.68, y: 0.3), hiddenTop: 0.12) { Theme.surface }
                    .frame(maxWidth: .infinity).frame(height: 620).clipped()
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Theme.pitch, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea(edges: [.top, .horizontal]) // art bleeds; text below stays in the safe area
            .matchedGeometryEffect(id: "backdrop", in: morph)
            VStack(alignment: .leading, spacing: 14) {
                Text((resolved.type == "series" ? "Series" : "Film").uppercased())
                    .font(Theme.Font.ui(23, .bold)).tracking(4.6).foregroundStyle(tint.accent.mix(with: .white, by: 0.12))
                Text(resolved.name).font(Theme.Font.display(resolved.name.count > 24 ? 80 : 104)).tracking(-0.035 * 90)
                    .lineLimit(2).minimumScaleFactor(0.6).foregroundStyle(Theme.bone)
                    .matchedGeometryEffect(id: "title", in: morph)
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.bottom, 20)
        }
        .frame(height: 620)
    }

    private var metaParts: [String] {
        [resolved.releaseInfo, resolved.genres?.prefix(3).joined(separator: " · "), resolved.imdbRating.map { "★ \($0)" },
         extras.runtime, extras.ageRating].compactMap { $0 }.filter { !$0.isEmpty }
    }

    private var metaRow: some View {
        HStack(spacing: 14) {
            ForEach(Array(metaParts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("·") }
                Text(p)
            }
        }
        .font(Theme.Font.ui(24)).monospacedDigit().foregroundStyle(Theme.ash)
    }

    private var actions: some View {
        HStack(spacing: 20) {
            if isSeries {
                if let target = primaryEpisode {
                    Button { open(episodeTarget(target.video)) } label: {
                        Label(target.resuming ? "Resume \(playLabel(target.video).replacingOccurrences(of: "Play ", with: ""))" : playLabel(target.video),
                              systemImage: "play.fill")
                    }
                    .buttonStyle(EmberPill()).focusEffectDisabled()
                }
            } else {
                Button { open(filmTarget) } label: {
                    Label(resume.entry(forMeta: resolved.id) != nil ? "Resume" : "Play", systemImage: "play.fill")
                }
                .buttonStyle(EmberPill()).focusEffectDisabled()
            }
            Button { library.toggle(resolved) } label: {
                Label(library.contains(resolved.id) ? "In Trove" : "Add to Trove",
                      systemImage: library.contains(resolved.id) ? "checkmark" : "plus")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: library.contains(resolved.id))
            }
            .buttonStyle(GlassPill()).focusEffectDisabled()
        }
        .padding(.top, 4)
    }

    // MARK: Sources mode (the listing card + sources beneath)

    private func sourcesMode(_ t: SourceTarget) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            listingCard(t)
            StreamPickerView(store: store, type: resolved.type, videoId: t.videoId, title: t.title,
                             metaId: resolved.id, genres: resolved.genres ?? [], episodes: isSeries ? episodeRefs : [],
                             seriesName: resolved.name, artwork: resolved.landscapeArt, embedded: true)
                .id(t.videoId)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 54)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// An IMDb-style listing: poster on the left, title and the facts that matter on the right.
    private func listingCard(_ t: SourceTarget) -> some View {
        // The card grows with its content (an episode adds a line, a long title or blurb adds more) instead of having a
        // fixed height that cropped the top of the text. The artwork and wash are backgrounds, so they follow its size.
        HStack(alignment: .top, spacing: 40) {
            CachedImage(url: resolved.poster.flatMap(URL.init(string:)), fallback: backdrop, maxPixel: 700, metaId: resolved.id, smartFit: true) { ShimmerBlock() }
                .frame(width: 190, height: 285).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            VStack(alignment: .leading, spacing: 10) {
                Text((resolved.type == "series" ? "Series" : "Film").uppercased())
                    .font(Theme.Font.ui(20, .bold)).tracking(4).foregroundStyle(tint.accent.mix(with: .white, by: 0.12))
                Text(resolved.name).font(Theme.Font.display(60)).tracking(-0.035 * 60).lineLimit(2).minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Theme.bone)
                    .matchedGeometryEffect(id: "title", in: morph)
                if let label = t.label {
                    Text(label).font(Theme.Font.ui(25, .semibold)).foregroundStyle(tint.accent.mix(with: .white, by: 0.12)).lineLimit(1)
                }
                metaRow
                if let d = resolved.description {
                    Text(d).font(Theme.Font.ui(23)).foregroundStyle(Theme.mist).lineSpacing(4).lineLimit(2)
                        .frame(maxWidth: 980, alignment: .leading)
                }
                if let crew = crewLine {
                    Text(crew).font(Theme.Font.ui(21)).foregroundStyle(Theme.ash).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(28)
        .frame(maxWidth: .infinity, minHeight: 340, alignment: .topLeading)
        .background {
            ZStack {
                CachedImage(url: backdrop, maxPixel: 1280, metaId: resolved.id, smartFit: true, subjectTarget: CGPoint(x: 0.75, y: 0.4), hiddenTop: 0.2) { Theme.surface }
                    .matchedGeometryEffect(id: "backdrop", in: morph)
                LinearGradient(colors: [Theme.pitch.opacity(0.94), Theme.pitch.opacity(0.78), Theme.pitch.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30))
        .overlay(RoundedRectangle(cornerRadius: 30).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var crewLine: String? {
        var parts: [String] = []
        if !extras.directors.isEmpty { parts.append("Directed by " + extras.directors.prefix(2).joined(separator: ", ")) }
        if !extras.cast.isEmpty { parts.append("Starring " + extras.cast.prefix(3).map(\.name).joined(separator: ", ")) }
        return parts.isEmpty ? nil : parts.joined(separator: "   ·   ")
    }

    // MARK: Cast, facts, similar

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("Cast")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 26) {
                    ForEach(Array(extras.cast.prefix(18).enumerated()), id: \.element.id) { i, c in
                        Button { searchTarget = SearchTarget(name: c.name) } label: { castCard(c).entrance(i) }
                            .buttonStyle(BareStyle()).focusEffectDisabled()
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 18)
            }
        }
    }

    private func castCard(_ c: CastMember) -> some View {
        FocusLabel { f in
            VStack(spacing: 12) {
                Group {
                    if let p = c.photo.flatMap(URL.init(string:)) {
                        CachedImage(url: p, maxPixel: 420) { ShimmerBlock() }.aspectRatio(contentMode: .fill)
                    } else {
                        Theme.surface.overlay(Image(systemName: "person.fill").font(.system(size: 54)).foregroundStyle(Theme.slate))
                    }
                }
                .frame(width: 150, height: 150).clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1).opacity(f ? 0 : 1))
                .overlay(Circle().inset(by: -5).stroke(tint.accent, lineWidth: f ? 4 : 0))
                VStack(spacing: 3) {
                    Text(c.name).font(Theme.Font.ui(22, .semibold)).foregroundStyle(f ? Theme.bone : Theme.mist).lineLimit(1)
                    if let ch = c.character { Text(ch).font(Theme.Font.ui(19)).foregroundStyle(Theme.ash).lineLimit(1) }
                }
                .frame(width: 190)
            }
            .scaleEffect(f ? 1.07 : 1).animation(Theme.Motion.focusPop, value: f)
        }
    }

    private var facts: [(String, String)] {
        [("Director", extras.directors.prefix(3).joined(separator: ", ")),
         ("Writers", extras.writers.prefix(3).joined(separator: ", ")),
         ("Runtime", extras.runtime ?? ""),
         ("Rated", extras.ageRating ?? ""),
         ("Country", extras.country ?? ""),
         ("Awards", extras.awards ?? "")].filter { !$0.1.isEmpty }
    }

    private var factsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("Details")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)],
                      alignment: .leading, spacing: 20) {
                ForEach(facts, id: \.0) { f in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(f.0.uppercased()).font(Theme.Font.ui(18, .bold)).tracking(3.4).foregroundStyle(Theme.slate)
                        Text(f.1).font(Theme.Font.ui(25, .semibold)).foregroundStyle(Theme.bone).lineLimit(3)
                    }
                    .padding(24).frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.glass.opacity(0.55)))
                }
            }
        }
    }

    private var similarSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("More like this")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(Array(similar.enumerated()), id: \.element.id) { i, s in
                        NavigationLink(value: MetaRoute(addon: addon, item: s)) {
                            LandscapeTile(image: s.landscapeArt, fallback: s.poster, title: s.name, metaId: s.id, year: s.year, watched: sync.watchedIds.contains(s.id), width: 300, index: i)
                        }
                        .buttonStyle(BareStyle()).focusEffectDisabled()
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 16)
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(Theme.Font.display(36)).foregroundStyle(Theme.bone)
    }

    // MARK: Episodes

    private var seasonNumbers: [Int] {
        Array(Set(resolved.videos.map { $0.season ?? -1 })).sorted()
    }
    private var activeSeason: Int {
        if let season { return season }
        // Land on the season the viewer is actually in, not always Season 1: the one holding
        // the unfinished episode (else the next one after the last finished episode).
        return defaultSeason ?? seasonNumbers.first(where: { $0 > 0 }) ?? seasonNumbers.first ?? -1
    }

    /// The season of the episode resume points at: the unfinished one, else the one after the
    /// latest finished episode (both come from the same logic that drives the primary button).
    private var defaultSeason: Int? {
        if let r = resume.entry(forMeta: resolved.id),
           let v = resolved.videos.first(where: { $0.id == r.videoId }), let s = v.season { return s }
        if let last = resume.latest(forMeta: resolved.id), let nextId = last.nextId,
           let v = resolved.videos.first(where: { $0.id == nextId }), let s = v.season { return s }
        return nil
    }
    private var visibleVideos: [MetaItem.Video] {
        resolved.videos.filter { ($0.season ?? -1) == activeSeason }
            .sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
    }

    /// Where the big button goes: the episode you were partway through, else the first of the season.
    private var primaryEpisode: (video: MetaItem.Video, resuming: Bool)? {
        if let r = resume.entry(forMeta: resolved.id), let v = resolved.videos.first(where: { $0.id == r.videoId }) { return (v, true) }
        // Finished an episode: lead with the next one.
        if let last = resume.latest(forMeta: resolved.id), last.isFinished, let nextId = last.nextId,
           let v = resolved.videos.first(where: { $0.id == nextId }) { return (v, false) }
        return visibleVideos.first.map { ($0, false) }
    }

    private func playLabel(_ v: MetaItem.Video) -> String {
        guard let s = v.season, let e = v.episode, s > 0 else { return "Play" }
        return "Play S\(s) · E\(e)"
    }

    private func episodeTarget(_ v: MetaItem.Video) -> SourceTarget {
        let label: String? = { guard let s = v.season, let e = v.episode, s > 0 else { return v.title }
            return "S\(s) · E\(e)" + (v.title.map { "  ·  \($0)" } ?? "") }()
        return SourceTarget(videoId: v.id, title: episodeTitle(v), label: label)
    }

    /// Every real episode in watch order (specials excluded), for next-episode autoplay.
    private var episodeRefs: [EpisodeRef] {
        resolved.videos.filter { ($0.season ?? 0) > 0 }
            .sorted { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) }
            .map { EpisodeRef(id: $0.id, label: "S\($0.season ?? 0) · E\($0.episode ?? 0)", title: $0.title ?? "Episode \($0.episode ?? 0)", thumbnail: $0.thumbnail, playerTitle: episodeTitle($0)) }
    }

    private func episodeTitle(_ v: MetaItem.Video) -> String {
        guard let s = v.season, let e = v.episode, s > 0 else { return v.title ?? resolved.name }
        return "\(resolved.name) · S\(s) E\(e)"
    }

    private var episodes: some View {
        VStack(alignment: .leading, spacing: 20) {
            if seasonNumbers.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(seasonNumbers, id: \.self) { n in
                            Button(n < 0 ? "Episodes" : n == 0 ? "Specials" : "Season \(n)") { season = n }
                                .buttonStyle(ChipStyle(selected: n == activeSeason))
                        }
                    }
                    .padding(.vertical, 8).padding(.horizontal, 4)
                }
            }
            LazyVStack(spacing: 12) {
                ForEach(visibleVideos) { v in
                    Button { open(episodeTarget(v)) } label: {
                        FocusLabel { f in
                            HStack(spacing: 22) {
                                Text(v.episode.map(String.init) ?? "–").font(Theme.Font.display(34))
                                    .monospacedDigit().foregroundStyle(f ? tint.accent.mix(with: .white, by: 0.12) : Theme.slate)
                                    .frame(width: 64, alignment: .leading)
                                if let t = v.thumbnail {
                                    CachedImage(url: URL(string: t), maxPixel: 500) { ShimmerBlock() }
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 200, height: 112).clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                Text(v.title ?? "Episode \(v.episode ?? 0)").font(Theme.Font.ui(27, .semibold))
                                    .foregroundStyle(Theme.bone).lineLimit(2)
                                Spacer()
                                if resume.entries.contains(where: { $0.videoId == v.id && $0.isFinished }) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.signal).accessibilityLabel("Watched")
                                } else {
                                    Image(systemName: "play.fill").foregroundStyle(f ? tint.accent.mix(with: .white, by: 0.12) : Theme.slate)
                                }
                            }
                            .padding(.horizontal, 28).padding(.vertical, 16)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(f ? Theme.glassLift : Theme.glass.opacity(0.6)))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2)
                                .stroke(tint.accent, lineWidth: f ? 4 : 0))
                        }
                    }
                    .buttonStyle(BareStyle()).focusEffectDisabled()
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: Data

    private func loadMeta() async {
        // Ask every installed addon that declares `meta` for this type/id, not just the
        // one the catalog card came from -- dedicated metadata addons are common.
        var candidates = store.addons(handling: "meta", type: item.type, id: item.id)
        // Items from a built-in catalog (not installed) still know how to describe themselves.
        if !candidates.contains(where: { $0.manifest.id == addon.manifest.id }), addon.manifest.supports(resource: "meta", type: item.type) {
            candidates.append(addon)
        }
        for candidate in candidates {
            if let fetched = try? await client.meta(for: candidate, type: item.type, id: item.id) {
                meta = fetched
                return
            }
        }
    }
}

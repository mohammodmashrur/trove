import Foundation

/// What Trove has learned about the viewer, from everything it can see: what they watched here, what they saved,
/// and (when signed in) what the Stremio account says they watched and saved. More signal, more refined picks.
struct TasteSignals: Sendable {
    /// Genre -> weight (recent and completed titles count more). Empty until there's something to learn from.
    var genreWeights: [String: Double] = [:]
    /// Directors and actors from what the viewer watched and saved -> weight.
    var peopleWeights: [String: Double] = [:]
    /// Titles that anchor "Because you watched ...", strongest first.
    var anchors: [Anchor] = []
    /// Everything already watched or finished (by id). Discovery rows skip these.
    var watched: Set<String> = []
    /// Everything already saved to the library (by id).
    var saved: Set<String> = []
    /// The same two sets keyed by cross-namespace `titleKey`, so a title the viewer finished as `tt…`
    /// is still recognised when a catalogue returns it as `tmdb:…` (ids alone let watched titles leak back).
    var watchedKeys: Set<String> = []
    var savedKeys: Set<String> = []
    /// How many signals with usable genre information there are: gates how personal Home gets. A seed with
    /// no genres (common for Stremio account items before lookup) does NOT count -- it carries no taste.
    var strength = 0

    struct Anchor: Sendable { let id: String; let type: String; let name: String; let genres: [String]; let weight: Double; var people: [String] = [] }

    /// 0 (no idea yet) ... 1 (a lot to go on). Drives how many personal rows appear and how hard taste re-ranks.
    var confidence: Double { min(1, Double(strength) / 40) }
    var isPersonal: Bool { strength >= 3 && !genreWeights.isEmpty }
    var topGenres: [String] { genreWeights.sorted { $0.value > $1.value }.map(\.key) }

    func hasWatched(_ item: MetaItem) -> Bool { watched.contains(item.id) || watchedKeys.contains(item.titleKey) }
    func hasSaved(_ item: MetaItem) -> Bool { saved.contains(item.id) || savedKeys.contains(item.titleKey) }

    /// How well a title's genres match what the viewer likes (0...1), with per-genre `idf` weights that
    /// down-weight ubiquitous genres (Drama, Comedy, Action sit on almost everything) so the match is driven
    /// by the specific genres that distinguish taste. Normalised by twice the strongest single idf-weighted
    /// genre, so one top-genre match scores ~0.5 and two reach the cap — scores spread out instead of all
    /// piling up at 1.
    func affinity(_ genres: [String]?, idf: (String) -> Double = { _ in 1 }) -> Double {
        guard let genres, !genres.isEmpty else { return 0 }
        let top = genreWeights.map { $0.value * idf($0.key) }.max() ?? 0
        guard top > 0 else { return 0 }
        let s = genres.reduce(0.0) { $0 + (genreWeights[$1] ?? 0) * idf($1) }
        return min(1, s / (top * 2))
    }

    /// How much of the viewer's history these directors and actors appear in (0...1). Two strong matches reach the cap.
    func peopleAffinity(_ people: [String]) -> Double {
        let top = peopleWeights.values.max() ?? 0
        guard top > 0 else { return 0 }
        return min(1, people.reduce(0) { $0 + (peopleWeights[$1] ?? 0) } / (top * 2))
    }
}

/// Genres for titles that only came from Stremio (the account stores no genres), looked up once and remembered.
enum GenreCache {
    private static let key = "Trove.genres.v1"
    nonisolated(unsafe) private static var memory: [String: [String]] = {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]]) ?? [:]
    }()

    static func cached(_ id: String) -> [String]? { memory[id] }

    private static let peopleKey = "Trove.people.v1"
    nonisolated(unsafe) private static var peopleMemory: [String: [String]] = {
        (UserDefaults.standard.dictionary(forKey: peopleKey) as? [String: [String]]) ?? [:]
    }()

    static func people(_ id: String) -> [String] { peopleMemory[id] ?? [] }

    static func resolve(_ seeds: [(id: String, type: String)], limit: Int = 24) async {
        let unknown = seeds.filter { (memory[$0.id] == nil || peopleMemory[$0.id] == nil) && $0.id.hasPrefix("tt") }.prefix(limit)
        guard !unknown.isEmpty else { return }
        await withTaskGroup(of: (String, [String]?, [String]).self) { group in
            for s in unknown {
                group.addTask {
                    let type = s.type == "series" ? "series" : "movie"
                    guard let url = URL(string: "https://v3-cinemeta.strem.io/meta/\(type)/\(s.id).json"),
                          let (data, resp) = try? await URLSession.shared.data(from: url),
                          (resp as? HTTPURLResponse)?.statusCode == 200,
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let meta = json["meta"] as? [String: Any] else { return (s.id, nil, []) }
                    let people = Array((meta["director"] as? [String] ?? []).prefix(2)) + Array((meta["cast"] as? [String] ?? []).prefix(4))
                    return (s.id, meta["genres"] as? [String] ?? [], people)
                }
            }
            for await (id, g, people) in group { if let g { memory[id] = g; peopleMemory[id] = people } }
        }
        UserDefaults.standard.set(memory, forKey: key)
        UserDefaults.standard.set(peopleMemory, forKey: peopleKey)
    }
}

/// Builds Home the way a streaming service does: a fixed, sensible structure (trending, popular, new, top rated,
/// genres, anime), filled from whichever add-ons offer the catalogs, then personalised by taste.
/// Our own algorithm decides what to ask for and how to arrange it; the add-ons only supply titles.
enum HomePlanner {
    struct Request: Sendable {
        let addon: Addon
        let type: String
        let catalogId: String
        var extra: [String: String] = [:]
        var key: String { "\(addon.id)|\(type)|\(catalogId)|\(extra.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&"))" }
    }

    fileprivate enum Kind { case trending, forYou, because(String), popularMovies, popularSeries, newReleases, topRated, genre(String), anime, other }

    fileprivate struct Plan {
        let id: String
        let title: String
        let kind: Kind
        let requests: [Request]
    }

    private static let defaultGenres = ["Action", "Comedy", "Drama", "Sci-Fi", "Thriller", "Horror", "Romance", "Crime",
                                        "Animation", "Fantasy", "Documentary", "Mystery", "Adventure", "Family"]

    // MARK: Entry point

    static func build(pool: [Addon], signals: TasteSignals, shown: Set<String>, client: AddonClient) async -> HomeFeedCache.Restored {
        let plans = makePlans(pool: pool, signals: signals)

        // Widen the personal-row pool with extra genre-targeted fetches for the viewer's top anchors, in
        // parallel with the main catalogue fetch rather than after it. These add coverage for taste genres
        // that aren't in today's rotation; the stack exposes no per-title "similar" source, so this is
        // content-based (genre) widening, not collaborative similarity. A miss just falls back to the
        // discovery pool, as before.
        async let resultsTask = fetch(plans.flatMap(\.requests), client: client)
        async let candidatesTask: [BandEntry] = signals.isPersonal
            ? candidates(for: signals.anchors, pool: pool, client: client) : []
        let results = await resultsTask
        let candidatePool = await candidatesTask

        // Inverse document frequency for genre weighting: a genre on almost every title (Drama, Comedy)
        // carries little taste signal, so it is down-weighted; a rare one (Documentary, Animation) counts
        // more. Document frequency is counted only over the genre-neutral catalogues (trending, popular,
        // new, top-rated) — never the genre rows, whose whole job is to over-represent single genres and
        // would otherwise make a liked genre look "common" and cancel its own weight.
        // Allow-list, not a deny-list: only the catalogues with no genre bias of their own. anime and add-on
        // catalogues (`.other`) lean toward particular genres, so counting them would skew the frequencies the
        // same way the genre rows would.
        func isNeutral(_ kind: Kind) -> Bool {
            switch kind {
            case .trending, .popularMovies, .popularSeries, .newReleases, .topRated: return true
            default: return false
            }
        }
        let neutralKeys: Set<String> = Set(plans.filter { isNeutral($0.kind) }.flatMap { $0.requests.map(\.key) })
        var genreDF: [String: Int] = [:]
        var docCount = 0
        for (key, list) in results where neutralKeys.contains(key) {
            for m in list { docCount += 1; for g in Recommender.genres(m.genres) { genreDF[g, default: 0] += 1 } }
        }
        let docs = Double(max(docCount, 1))
        // Clamp the upper end: a genre that happens not to appear in the neutral sample at all would otherwise
        // get log(1 + docs) ≈ 6, enough for a barely-liked rare genre to outrank the viewer's actual top genre.
        func idf(_ g: String) -> Double { min(3.0, log(1 + docs / Double((genreDF[g] ?? 0) + 1))) }

        var rows: [BrowseRow] = []
        var allEntries: [BandEntry] = []
        var used: [String: Int] = [:]           // how often a title already appears higher up (by dedup key)
        var byId: [String: BandEntry] = [:]
        let mix = 0.1 + 0.6 * signals.confidence   // how hard taste re-ranks popular lists
        /// Genre match, raised by shared directors and actors.
        func affinity(_ item: MetaItem) -> Double {
            let genre = signals.affinity(Recommender.genres(item.genres), idf: idf)
            return min(1, genre * 0.65 + signals.peopleAffinity(item.people) * 0.6)
        }

        func entries(for plan: Plan, excludingWatched: Bool) -> [BandEntry] {
            var seen = TitleDedup()
            var lists: [[BandEntry]] = []
            for r in plan.requests {
                // A catalogue entry with no art, or with nothing but a name, is filler: it makes a row
                // look broken on a TV, where every tile is large.
                let items = (results[r.key] ?? []).filter { $0.isPresentable && !Recommender.isFiller($0, liked: signals.genreWeights) }
                lists.append(items.map { BandEntry(addon: r.addon, item: $0, source: r.catalogId) })
            }
            // Interleave the sources, so a row that draws on several of them reads evenly instead of
            // stacking one catalogue then the next. Deduped on title, not id: the same film comes back
            // as `tt0133093` from one catalogue and `tmdb:603` from another.
            var merged: [BandEntry] = []
            for i in 0..<(lists.map(\.count).max() ?? 0) {
                for l in lists where i < l.count && seen.insert(l[i].item) { merged.append(l[i]) }
            }
            if excludingWatched { merged = merged.filter { !signals.hasWatched($0.item) } }
            // Re-rank: the source's own order (which is its popularity) blended with taste and how good it is.
            // Nothing random, so a row is the same every time you look.
            let n = Double(max(merged.count, 1))
            let scored = merged.enumerated().map { i, e -> (BandEntry, Double) in
                let base = 1 - Double(i) / n
                return (e, base * (1 - mix) + affinity(e.item) * mix + Recommender.quality(e.item) * 0.2)
            }
            return scored.sorted { $0.1 > $1.1 }.map(\.0)
        }

        for plan in plans {
            switch plan.kind {
            case .forYou, .because:
                continue   // built from the pool below
            default:
                var list = entries(for: plan, excludingWatched: true)
                // Don't repeat what's already shown higher up, unless that would leave the row thin.
                let fresh = list.filter { used[$0.item.titleKey, default: 0] == 0 }
                if fresh.count >= 24 && plan.id != "top-rated" { list = fresh }
                if plan.id == "top-rated" {
                    // The catalogue's own order is not actually by rating (it came back 7.7, 7.0, none,
                    // 7.5, 8.3...), so a row called "Critically acclaimed" was neither. Rank it by the
                    // rating, and drop anything that has none: an unrated title cannot be acclaimed.
                    list = list.compactMap { e -> (BandEntry, Double)? in
                        guard let v = e.item.rating, v >= 7.8 else { return nil }
                        return (e, v)
                    }
                    .sorted { $0.1 > $1.1 }.map(\.0)
                }
                if plan.id.hasPrefix("new-") {
                    let oldest = Calendar.current.component(.year, from: Date()) - 1
                    list = list.filter { Int($0.item.year ?? "") ?? 0 >= oldest }
                }
                list = Array(list.prefix(40))
                guard list.count >= 5 else { continue }
                for e in list { used[e.item.titleKey, default: 0] += 1; byId[e.item.titleKey] = e }
                rows.append(BrowseRow(id: plan.id, title: plan.title, entries: list))
                allEntries.append(contentsOf: list)
            }
        }

        // Personal rows are built from the discovery pool PLUS the fetched candidates (titles similar to
        // the viewer's anchors), deduped, then slotted near the top as the signal grows.
        var discovery = Array(byId.values)
        if !candidatePool.isEmpty {
            var seen = TitleDedup()
            for e in discovery { _ = seen.insert(e.item) }
            for e in candidatePool where seen.insert(e.item) { discovery.append(e) }
        }
        var personal: [BrowseRow] = []
        if signals.isPersonal {
            let candidateRows = discovery.filter { !signals.hasSaved($0.item) && !signals.hasWatched($0.item) }
            func rank(_ e: BandEntry) -> Double {
                affinity(e.item) + Recommender.quality(e.item) * 0.35 + (shown.contains(e.item.id) ? -0.15 : 0)
            }
            // Only titles that match something: an unrelated one is not "picked for you", however good.
            let ranked = candidateRows.filter { affinity($0.item) > 0.15 }.sorted { rank($0) > rank($1) }
            if ranked.count >= 6 { personal.append(BrowseRow(id: "for-you", title: "Picked for you", entries: Array(ranked.prefix(20)))) }
            // More signal, more anchors: "Because you watched ..." rows.
            let anchorCount = signals.strength >= 25 ? 3 : signals.strength >= 10 ? 2 : 1
            for a in signals.anchors.prefix(anchorCount) {
                let want = Set(Recommender.genres(a.genres)), people = Set(a.people)
                guard !want.isEmpty else { continue }
                // Sharing a director or an actor counts for more than sharing a genre.
                let like = discovery.filter { $0.item.id != a.id && !signals.hasWatched($0.item) }
                    .map { e -> (BandEntry, Int, Int) in
                        (e, want.intersection(Recommender.genres(e.item.genres)).count, people.intersection(e.item.people).count)
                    }
                    .filter { $0.1 >= min(2, want.count) || $0.2 > 0 }
                    .sorted {
                        let l = Double($0.2 * 3 + $0.1) + Recommender.quality($0.0.item), r = Double($1.2 * 3 + $1.1) + Recommender.quality($1.0.item)
                        return l > r
                    }
                    .map(\.0)
                if like.count >= 6 { personal.append(BrowseRow(id: "because-\(a.id)", title: "Because you watched \(a.name)", entries: Array(like.prefix(20)))) }
            }
        }
        // Personal rows sit after the fixed opening (what's hot, then what just landed), the way services
        // lead with those and only then get personal.
        var finalRows = rows
        let opening = ["trending", "new-movies", "new-series"]
        let at = opening.compactMap { id in finalRows.firstIndex { $0.id == id } }.max().map { $0 + 1 } ?? 0
        finalRows.insert(contentsOf: personal, at: min(at, finalRows.count))

        // The banner: the hottest, best-looking and (when we know the viewer) most relevant titles, fresh ones first.
        var heroPool: [BandEntry] = []
        for id in ["trending", "for-you", "popular-movies", "popular-series", "top-rated"] {
            if let row = finalRows.first(where: { $0.id == id }) { heroPool.append(contentsOf: row.entries.prefix(8)) }
        }
        var seenHero = TitleDedup()
        // Only well-regarded titles get the biggest space on the screen.
        let hero = heroPool.filter { ($0.item.background != nil || $0.item.id.hasPrefix("tt")) && ($0.item.rating ?? 0) >= 6.5 && seenHero.insert($0.item) }
        let unseen = hero.filter { !shown.contains($0.item.id) }
        let seenAlready = hero.filter { shown.contains($0.item.id) }
        var band = Array((unseen + seenAlready).prefix(12))
        if band.count < 6 { band = Array((hero + allEntries.filter { seenHero.insert($0.item) }).prefix(12)) }

        // The shelf tabs (Movies, Series, Anime) draw from the whole pool.
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_PRINT_HOME"] != nil {
            print("HOME banner: \(band.prefix(8).map(\.item.name).joined(separator: " | "))")
            for row in finalRows { print("HOME \(row.title): \(row.entries.prefix(8).map(\.item.name).joined(separator: " | "))") }
            fflush(stdout)
        }
        #endif
        var poolSeen = TitleDedup()
        let poolAll = (band + allEntries).filter { poolSeen.insert($0.item) }
        return HomeFeedCache.Restored(entries: band, pool: poolAll, rows: finalRows)
    }

    // MARK: Planning

    /// The requests behind a Home row (without paging), so "See all" can keep loading more of the same list.
    static func requests(forRowId id: String, pool: [Addon]) -> [Request] {
        let planned = makePlans(pool: pool, signals: TasteSignals()).first { $0.id == id }?.requests ?? []
        let requests: [Request] = planned.map { var r = $0; r.extra["skip"] = nil; return r }
        guard id.hasPrefix("new-") else { return requests }
        // The row itself is filtered from the popularity list; the full list of new releases is the year catalogue.
        let type = id == "new-series" ? "series" : "movie"
        let year = String(Calendar.current.component(.year, from: Date()))
        return pool.first { a in a.manifest.catalogs.contains { $0.type == type && $0.id == "year" } }
            .map { [Request(addon: $0, type: type, catalogId: "year", extra: ["genre": year])] } ?? []
    }

    private static func makePlans(pool: [Addon], signals: TasteSignals) -> [Plan] {
        func addon(type: String, catalog: String) -> Addon? {
            pool.first { a in a.manifest.catalogs.contains { $0.type == type && $0.id == catalog } && a.manifest.supports(resource: "catalog", type: type) }
        }
        func cat(_ a: Addon, _ type: String, _ id: String) -> AddonManifest.Catalog? { a.manifest.catalogs.first { $0.type == type && $0.id == id } }
        func req(_ type: String, _ catalog: String, extra: [String: String] = [:]) -> Request? {
            guard let a = addon(type: type, catalog: catalog), let c = cat(a, type, catalog) else { return nil }
            // Catalogs that demand an extra we don't supply (e.g. "year" needs a genre) are skipped.
            if (c.extra ?? []).contains(where: { $0.isRequired == true && extra[$0.name] == nil }) { return nil }
            return Request(addon: a, type: type, catalogId: catalog, extra: extra)
        }
        func genreOption(_ a: Addon, _ type: String, _ id: String, _ g: String) -> String? {
            cat(a, type, id)?.extra?.first { $0.name == "genre" }?.options?.first { $0.caseInsensitiveCompare(g) == .orderedSame }
        }
        let year = String(Calendar.current.component(.year, from: Date()))

        var plans: [Plan] = []
        func add(_ id: String, _ title: String, _ kind: Kind, _ reqs: [Request?]) {
            let r = reqs.compactMap { $0 }
            if !r.isEmpty { plans.append(Plan(id: id, title: title, kind: kind, requests: r)) }
        }

        // Trending means trending: only the catalogues that actually rank by what people are watching now.
        // Merging the generic "top" lists in here (as this used to) made the row indistinguishable from
        // Popular, and filled it with the same titles the rows below already carry.
        let trending = [req("movie", "tmdb.trending"), req("series", "tmdb.trending")].compactMap { $0 }
        add("trending", "Trending now", .trending,
            trending.isEmpty ? [req("movie", "top"), req("series", "top")] : trending.map { Optional($0) })
        // What just landed comes straight after what's hot: these are the two rows people open the app for.
        // Recent titles out of the popularity list, so "new" means new things people are watching, not every
        // release of the year. Pages deeper than the first, because only a few on each page are recent.
        for (type, id, title) in [("movie", "new-movies", "New movies"), ("series", "new-series", "New series")] {
            add(id, title, .newReleases, [req(type, "top"), req(type, "top", extra: ["skip": "50"]), req(type, "top", extra: ["skip": "100"])])
        }

        // Page one of each, always. A random page meant "Popular" was rarely the popular page, and the
        // row came back in a different order on every rebuild.
        add("popular-movies", "Popular movies", .popularMovies, [req("movie", "top") ?? req("movie", "tmdb.top")])
        add("popular-series", "Popular series", .popularSeries, [req("series", "top") ?? req("series", "tmdb.top")])
        add("top-rated", "Critically acclaimed", .topRated, [req("movie", "top"), req("series", "top"), req("movie", "imdbRating"), req("series", "imdbRating")])

        // Genre rows: what the viewer likes first (more of them as the signal grows), then a daily rotation of the rest.
        let rotation = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let rest = defaultGenres.enumerated().sorted { ($0.offset + rotation) % defaultGenres.count < ($1.offset + rotation) % defaultGenres.count }.map(\.element)
        let liked = signals.topGenres.filter { defaultGenres.contains($0) }.prefix(2 + Int(signals.confidence * 4))
        var genres = Array(liked)
        for g in rest where !genres.contains(g) { genres.append(g) }
        let genreRows = signals.isPersonal ? 7 : 5
        for g in genres.prefix(genreRows) {
            let m = addon(type: "movie", catalog: "top"), s = addon(type: "series", catalog: "top")
            let mg = m.flatMap { genreOption($0, "movie", "top", g) }, sg = s.flatMap { genreOption($0, "series", "top", g) }
            add("genre-\(g)", g, .genre(g), [mg.flatMap { req("movie", "top", extra: ["genre": $0]) }, sg.flatMap { req("series", "top", extra: ["genre": $0]) }])
        }

        add("anime", "Anime", .anime, [req("anime", "kitsu-anime-popular"), req("anime", "kitsu-anime-airing")])

        // Catalogs from the user's own add-ons that the structure above doesn't already cover.
        let known: Set<String> = ["top", "year", "imdbRating", "tmdb.top", "tmdb.year", "tmdb.language", "tmdb.trending", "tmdb.latest", "tmdb.search",
                                  "last-videos", "calendar-videos", "kitsu-anime-trending", "kitsu-anime-airing", "kitsu-anime-popular",
                                  "kitsu-anime-rating", "kitsu-anime-list", "kitsu-anime-last-videos"]
        var extras = 0
        for a in pool where extras < 4 {
            guard let c = a.manifest.catalogs.first(where: { !known.contains($0.id) && a.manifest.supports(resource: "catalog", type: $0.type)
                                                              && !($0.extra?.contains { $0.isRequired == true } ?? false) }) else { continue }
            extras += 1
            add("addon-\(a.id)-\(c.identity)", c.name, .other, [Request(addon: a, type: c.type, catalogId: c.id)])
        }
        return plans
    }

    // MARK: Candidate generation

    /// Extra candidates for the personal rows: the genre catalogues for each of the viewer's top three
    /// anchors, re-ranked by how many genres they share with that anchor, wrapped as BandEntry. This is
    /// content-based (genre) widening — the add-on stack exposes no per-title "similar"/"recommended"
    /// source — so it adds coverage for taste genres that aren't in today's rotation rather than true
    /// collaborative similarity. Fetched in parallel with its own 6 s deadline so it can never hold the
    /// feed back; a miss just yields fewer candidates and the rows fall back to the discovery pool.
    private static func candidates(for anchors: [TasteSignals.Anchor], pool: [Addon], client: AddonClient) async -> [BandEntry] {
        func opener(_ type: String) -> Addon? { pool.first { $0.manifest.supports(resource: "meta", type: type) } ?? pool.first }
        let typed: [(anchor: TasteSignals.Anchor, addon: Addon)] = anchors.prefix(3).compactMap { a in
            guard !a.genres.isEmpty else { return nil }
            let type = a.type == "series" ? "series" : "movie"
            return opener(type).map { (a, $0) }
        }
        guard !typed.isEmpty else { return [] }
        return await withTaskGroup(of: [BandEntry]?.self) { group in
            for (a, addon) in typed {
                let type = a.type == "series" ? "series" : "movie"
                group.addTask {
                    let items = await MetaExtrasLoader.similar(type: type, genres: a.genres, excluding: a.id)
                    return items.map { BandEntry(addon: addon, item: $0, source: "similar") }
                }
            }
            group.addTask { try? await Task.sleep(for: .seconds(6)); return nil }   // the deadline
            var out: [BandEntry] = []
            var answered = 0
            for await list in group {
                guard let list else { group.cancelAll(); break }   // deadline hit first
                out.append(contentsOf: list)
                answered += 1
                if answered == typed.count { group.cancelAll(); break }
            }
            return out
        }
    }

    // MARK: Fetching

    /// All requests at once, with a deadline: a slow add-on can't hold Home back, it just misses this round.
    private static func fetch(_ requests: [Request], client: AddonClient) async -> [String: [MetaItem]] {
        var unique: [String: Request] = [:]
        for r in requests { unique[r.key] = r }
        return await withTaskGroup(of: (String, [MetaItem]?).self) { group in
            for (key, r) in unique {
                group.addTask { (key, try? await client.catalog(for: r.addon, type: r.type, catalogId: r.catalogId, extra: r.extra)) }
            }
            group.addTask { try? await Task.sleep(for: .seconds(7)); return ("", nil) }   // the deadline
            var out: [String: [MetaItem]] = [:]
            var answered = 0
            for await (key, items) in group {
                if key.isEmpty { group.cancelAll(); break }
                answered += 1
                if let items { out[key] = items }
                if answered == unique.count { group.cancelAll(); break }   // everyone replied: no need to wait out the deadline
            }
            return out
        }
    }
}


extension TasteSignals {
    /// Gathers every signal: local watching, the library, progress, and whatever the Stremio account holds.
    @MainActor static func collect(taste: TasteModel, library: LibraryStore, resume: ResumeStore, sync: LibrarySync) async -> TasteSignals {
        var out = TasteSignals()
        let now = Date()
        func decay(_ d: Date, half: Double) -> Double { pow(0.5, now.timeIntervalSince(d) / 86400 / half) }
        func add(_ genres: [String], _ w: Double) { for g in Recommender.genres(genres) { out.genreWeights[g, default: 0] += w } }
        var anchors: [String: Anchor] = [:]
        func anchor(_ id: String, _ type: String, _ name: String, _ genres: [String], _ w: Double) {
            guard !genres.isEmpty, !name.isEmpty else { return }
            if let old = anchors[id], old.weight >= w { return }
            anchors[id] = Anchor(id: id, type: type, name: name, genres: genres, weight: w, people: GenreCache.people(id))
        }
        var genresById: [String: [String]] = [:]

        // strength only grows on a signal that actually carries genres: a seed with none tells us nothing
        // about taste, and counting it used to inflate confidence (and how hard popular rows got re-ranked).
        for e in taste.events {
            add(e.genres, e.completionFraction * decay(e.watchedAt, half: 30))
            if !e.genres.isEmpty { out.strength += 1 }
            if e.completionFraction >= 0.9 { out.watched.insert(e.metaId) }
            genresById[e.metaId] = e.genres
        }
        for item in library.items {
            let w = 0.8 * decay(item.addedAt, half: 60)
            add(item.genres, w)
            if !item.genres.isEmpty { out.strength += 1 }
            out.saved.insert(item.id); out.savedKeys.insert(MetaItem.titleKey(name: item.name, type: item.type))
            genresById[item.id] = item.genres
            anchor(item.id, item.type, item.name, item.genres, w)
        }
        for r in resume.entries {
            if r.isFinished { out.watched.insert(r.metaId); out.watchedKeys.insert(MetaItem.titleKey(name: r.name, type: r.type)) }
            if let g = genresById[r.metaId] { anchor(r.metaId, r.type, r.name, g, (r.isFinished ? 1.0 : 0.6) * decay(r.updatedAt, half: 45)) }
        }
        // Stremio's own record of what was watched and saved. Every title with a history is looked up once, for its
        // genres (the account stores none) and its directors and actors.
        var seeds = sync.tasteSeeds
        #if DEBUG
        // TROVE_DEBUG_TASTE="movie:tt…,series:tt…" pretends these were watched, to check what gets recommended.
        for pair in (ProcessInfo.processInfo.environment["TROVE_DEBUG_TASTE"] ?? "").split(separator: ",") {
            let p = pair.split(separator: ":").map(String.init)
            if p.count == 2 { seeds.append(.init(id: p[1], type: p[0], name: p[1], watched: true, weight: 1, date: Date())) }
        }
        #endif
        await GenreCache.resolve(library.items.map { ($0.id, $0.type) } + resume.entries.map { ($0.metaId, $0.type) })
        await GenreCache.resolve(seeds.sorted { $0.weight * decay($0.date, half: 90) > $1.weight * decay($1.date, half: 90) }
            .map { ($0.id, $0.type) })
        for s in seeds {
            let g = genresById[s.id] ?? GenreCache.cached(s.id) ?? []
            let w = s.weight * decay(s.date, half: 90)
            add(g, w)
            if !g.isEmpty { out.strength += 1 }
            let key = MetaItem.titleKey(name: s.name, type: s.type)
            if s.watched { out.watched.insert(s.id); out.watchedKeys.insert(key) } else { out.saved.insert(s.id); out.savedKeys.insert(key) }
            anchor(s.id, s.type, s.name, g, w)
        }
        // People are added after the lookups above, so this build already benefits from them.
        for (id, anchor) in anchors { anchors[id]?.people = GenreCache.people(id); for person in GenreCache.people(id) { out.peopleWeights[person, default: 0] += anchor.weight } }
        out.anchors = anchors.values.sorted { $0.weight > $1.weight }
        return out
    }
}

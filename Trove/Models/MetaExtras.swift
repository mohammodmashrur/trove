import Foundation

struct CastMember: Identifiable, Hashable, Sendable {
    let name: String
    let character: String?
    let photo: String?
    var id: String { name + (character ?? "") }
}

/// Everything the title page shows beyond the basic Stremio meta: cast with photos, crew, facts,
/// and similar titles.
struct MetaExtras: Sendable {
    var cast: [CastMember] = []
    var directors: [String] = []
    var writers: [String] = []
    var runtime: String?
    var awards: String?
    var ageRating: String?
    var country: String?
    var tmdbId: Int?
    var isEmpty: Bool { cast.isEmpty && directors.isEmpty && writers.isEmpty && runtime == nil && awards == nil && ageRating == nil && country == nil }
}

/// Fetches cast, crew and facts from the public Cinemeta and TMDB add-ons (no keys needed). Every call fails soft:
/// a missing field is just hidden.
enum MetaExtrasLoader {
    private static let cinemeta = URL(string: "https://v3-cinemeta.strem.io")!
    private static let tmdbAddon = URL(string: "https://tmdb.elfhosted.com")!

    static func load(type: String, id: String) async -> MetaExtras {
        guard id.hasPrefix("tt") || id.hasPrefix("tmdb:") else { return MetaExtras() }   // only ids these sources know
        async let a = fetchMeta(base: tmdbAddon, type: type, id: id)
        async let b = fetchMeta(base: cinemeta, type: type, id: id)
        let (tmdb, cine) = await (a, b)
        var x = MetaExtras()
        // TMDB add-on first: it carries cast photos and character names.
        if let extras = tmdb?["app_extras"] as? [String: Any], let cast = extras["cast"] as? [[String: Any]] {
            x.cast = cast.compactMap { c in
                guard let n = c["name"] as? String else { return nil }
                return CastMember(name: n, character: (c["character"] as? String).flatMap { $0.isEmpty ? nil : $0 }, photo: c["photo"] as? String)
            }
        }
        if x.cast.isEmpty, let names = cine?["cast"] as? [String] { x.cast = names.map { CastMember(name: $0, character: nil, photo: nil) } }
        x.directors = strings(tmdb?["director"]) + (strings(tmdb?["director"]).isEmpty ? strings(cine?["director"]) : [])
        x.writers = strings(tmdb?["writer"]).isEmpty ? strings(cine?["writer"]) : strings(tmdb?["writer"])
        x.runtime = (cine?["runtime"] as? String) ?? (tmdb?["runtime"] as? String)
        x.awards = cine?["awards"] as? String
        x.ageRating = (tmdb?["ageRating"] as? String) ?? (cine?["ageRating"] as? String)
        x.country = (cine?["country"] as? String) ?? (tmdb?["country"] as? String)
        x.tmdbId = (cine?["moviedb_id"] as? Int) ?? Int("\(cine?["moviedb_id"] ?? "")")
        return x
    }

    private static func fetchMeta(base: URL, type: String, id: String) async -> [String: Any]? {
        let url = base.appendingPathComponent("meta/\(type)/\(id).json")
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["meta"] as? [String: Any]
    }

    private static func strings(_ v: Any?) -> [String] {
        if let a = v as? [String] { return a }
        if let s = v as? String, !s.isEmpty { return [s] }
        return []
    }

    /// Titles like this one: the top of the catalog for the title's genres, ranked by genres in common.
    static func similar(type: String, genres: [String], people: [String] = [], excluding id: String) async -> [MetaItem] {
        // Cinemeta's genre names, whatever the source called them.
        let genres = Recommender.genres(genres)
        let picks = Array(genres.prefix(2))
        guard !picks.isEmpty else { return [] }
        let client = AddonClient()
        guard let manifest = try? await client.fetchManifest(from: cinemeta.appendingPathComponent("manifest.json")) else { return [] }
        let addon = Addon(transportUrl: cinemeta.appendingPathComponent("manifest.json"), manifest: manifest)
        var pool: [MetaItem] = []
        await withTaskGroup(of: [MetaItem].self) { group in
            for g in picks {
                group.addTask { (try? await client.catalog(for: addon, type: type, catalogId: "top", extra: ["genre": g])) ?? [] }
            }
            for await items in group { pool.append(contentsOf: items) }
        }
        var seen = Set<String>([id])
        let want = Set(genres), who = Set(people)
        // Shared director or actors first, then shared genres, with the rating settling the rest.
        func score(_ item: MetaItem) -> Double {
            Double(who.intersection(item.people).count * 3 + want.intersection(Recommender.genres(item.genres)).count) + Recommender.quality(item)
        }
        return pool.filter { ($0.poster != nil || $0.background != nil) && !Recommender.isFiller($0, liked: [:]) }
            .filter { seen.insert($0.id).inserted }
            .sorted { score($0) > score($1) }
            .prefix(16).map { $0 }
    }
}

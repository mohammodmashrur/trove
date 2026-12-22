import Foundation

/// A catalog list entry or detail-page meta object.
/// https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/responses/meta.md
struct MetaItem: Decodable, Identifiable, Sendable {
    struct Video: Decodable, Hashable, Identifiable, Sendable {
        let id: String
        let title: String?
        let released: String?
        let season: Int?
        let episode: Int?
        let thumbnail: String?

        enum CodingKeys: String, CodingKey { case id, title, name, released, season, episode, thumbnail }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            // Addons disagree: Cinemeta sends `name`, others send `title`.
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? c.decodeIfPresent(String.self, forKey: .name)
            released = try c.decodeIfPresent(String.self, forKey: .released)
            season = try c.decodeIfPresent(Int.self, forKey: .season)
            episode = try c.decodeIfPresent(Int.self, forKey: .episode)
            thumbnail = try c.decodeIfPresent(String.self, forKey: .thumbnail)
        }
    }

    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let logo: String?
    let description: String?
    let releaseInfo: String?
    let imdbRating: String?
    let genres: [String]?
    let director: [String]?
    let cast: [String]?
    @LossyArray var videos: [Video]

    enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, logo, description
        case releaseInfo, imdbRating, genres, genre, videos, director, cast
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "other"
        // Some addons omit `name` on thin catalog previews; don't drop the whole item for it.
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        poster = try container.decodeIfPresent(String.self, forKey: .poster)
        background = try container.decodeIfPresent(String.self, forKey: .background)
        logo = try container.decodeIfPresent(String.self, forKey: .logo)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        releaseInfo = try container.decodeIfPresent(String.self, forKey: .releaseInfo)
        // Some addons send imdbRating as a number instead of a string.
        imdbRating = try container.decodeIfPresent(LossyString.self, forKey: .imdbRating)?.value
        // TMDB's catalogues send `genre`, Cinemeta sends both.
        genres = try container.decodeIfPresent([String].self, forKey: .genres)
            ?? (try? container.decodeIfPresent([String].self, forKey: .genre))
        // Not every source sends these as lists; a different shape just means we don't know.
        director = try? container.decodeIfPresent([String].self, forKey: .director)
        cast = try? container.decodeIfPresent([String].self, forKey: .cast)
        videos = try container.decodeIfPresent(LossyArray<Video>.self, forKey: .videos)?.wrappedValue ?? []
    }
}

extension MetaItem: Encodable {
    /// Used only to save the Home feed for the next launch, so episodes (`videos`) are left out.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(type, forKey: .type); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(poster, forKey: .poster); try c.encodeIfPresent(background, forKey: .background)
        try c.encodeIfPresent(logo, forKey: .logo); try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(releaseInfo, forKey: .releaseInfo); try c.encodeIfPresent(imdbRating, forKey: .imdbRating)
        try c.encodeIfPresent(genres, forKey: .genres)
        try c.encodeIfPresent(director.map { Array($0.prefix(2)) }, forKey: .director)
        try c.encodeIfPresent(cast.map { Array($0.prefix(4)) }, forKey: .cast)
    }
}

extension MetaItem: Hashable {
    // Identity by `id` only -- the `@LossyArray` wrapper on `videos` doesn't
    // synthesize Hashable, and content equality isn't needed for navigation values.
    static func == (lhs: MetaItem, rhs: MetaItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct CatalogResponse: Decodable, Sendable {
    @LossyArray var metas: [MetaItem]
}

struct MetaResponse: Decodable, Sendable {
    let meta: MetaItem
}


extension MetaItem {
    /// Builds a MetaItem without decoding (library items are stored locally).
    init(id: String, type: String, name: String, poster: String?, background: String?,
         description: String?, releaseInfo: String?, genres: [String]?) {
        self.id = id; self.type = type; self.name = name
        self.poster = poster; self.background = background; self.logo = nil
        self.description = description; self.releaseInfo = releaseInfo; self.imdbRating = nil
        self.genres = genres
        self.director = nil; self.cast = nil
        self._videos = LossyArray(wrappedValue: [])
    }
}


extension MetaItem {
    /// Widescreen artwork: the add-on's backdrop, else (for IMDb titles) Metahub's backdrop, else the poster.
    var landscapeArt: String? {
        background ?? (id.hasPrefix("tt") ? "https://images.metahub.space/background/medium/\(id)/img" : poster)
    }
}


extension MetaItem {
    /// The release year (or first year of a run) from the add-on's release info, for showing beside the title.
    var year: String? {
        guard let info = releaseInfo,
              let r = info.range(of: #"(19|20)\d{2}"#, options: .regularExpression) else { return nil }
        return String(info[r])
    }
}


extension MetaItem {
    /// Identity for deduplication ACROSS add-ons, ignoring the year. The same film arrives as
    /// `tt0133093` from one catalogue and `tmdb:603` from another, so an id check alone lets it
    /// appear twice in the same row. Pair this with `TitleDedup`, which handles the year.
    /// Which catalogue's numbering an id belongs to ("imdb", "tmdb", "kitsu"...).
    var idNamespace: String {
        if let colon = id.firstIndex(of: ":") { return String(id[id.startIndex..<colon]) }
        return id.hasPrefix("tt") ? "imdb" : "other"
    }

    var titleKey: String { Self.titleKey(name: name, type: type) }

    /// The cross-namespace identity from a bare name and type, so callers that only hold those (taste
    /// signals, library/resume entries) can match the same title that a catalogue returns under a
    /// different id namespace.
    static func titleKey(name: String, type: String) -> String {
        let n = name.lowercased()
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        let kind = type == "series" || type == "anime" ? "s" : "m"
        return "\(kind)|\(n)"
    }

    /// Enough to put in front of someone: real artwork, and either a rating, a description or a year.
    /// Catalogues are full of thin entries (a name and nothing else) that make a row look like filler.
    var isPresentable: Bool {
        guard poster != nil || background != nil || id.hasPrefix("tt") else { return false }
        if imdbRating != nil { return true }
        if let d = description, d.count > 40 { return true }
        return year != nil
    }

    /// 0...1. Used only to break ties and to keep thin entries off the front of a row.
    var substance: Double {
        var s = 0.0
        if let r = imdbRating, let v = Double(r) { s += min(1, max(0, (v - 4) / 5)) * 0.6 }
        if let d = description, d.count > 80 { s += 0.2 }
        if background != nil { s += 0.1 }
        if year != nil { s += 0.1 }
        return min(1, s)
    }
}

/// A small, stable nudge so a row never looks mechanically ordered. Deterministic (FNV-1a), unlike
/// `Double.random`, which reshuffled every row on every rebuild; it moves once a day instead.
func stableNudge(_ id: String, salt: Int) -> Double {
    var h: UInt64 = 0xcbf29ce484222325
    for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    h = (h ^ UInt64(bitPattern: Int64(salt))) &* 0x100000001b3
    return Double(h % 1000) / 1000
}


/// Keeps one copy of each title across catalogues that disagree about it.
///
/// Three rules, in order:
/// 1. The same id twice is always a repeat.
/// 2. Two different ids from the SAME namespace (two `tt...`, two `tmdb:...`) are two different
///    titles, whatever they are called. That catalogue already keeps itself straight, and matching
///    on name alone would merge genuinely different films and hide search results.
/// 3. Only across namespaces does the name decide, because that is where `tt0133093` and `tmdb:603`
///    are the same film. Years within one of each other count as agreement: catalogues routinely
///    differ by a year around a release date (one show arrived as both ChiaroScuro 2025 and 2026).
///    A gap of more than a year is a remake, and stays its own title.
struct TitleDedup {
    private struct Slot { var years: [Int] = []; var undated = false; var namespaces: Set<String> = [] }
    private var ids = Set<String>()
    private var seen: [String: Slot] = [:]

    /// True when this title has not been taken yet (and takes it).
    mutating func insert(_ item: MetaItem) -> Bool {
        guard ids.insert(item.id).inserted else { return false }
        let key = item.titleKey, namespace = item.idNamespace
        var slot = seen[key] ?? Slot()
        let year = Int(item.year ?? "")
        if !slot.namespaces.contains(namespace) {
            if let year {
                if slot.undated || slot.years.contains(where: { abs($0 - year) <= 1 }) { return false }
            } else if slot.undated || !slot.years.isEmpty {
                return false   // nothing to tell it apart from a copy already in
            }
        }
        if let year { slot.years.append(year) } else { slot.undated = true }
        slot.namespaces.insert(namespace)
        seen[key] = slot
        return true
    }
}

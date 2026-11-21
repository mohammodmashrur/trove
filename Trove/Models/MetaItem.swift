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
    @LossyArray var videos: [Video]

    enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, logo, description
        case releaseInfo, imdbRating, genres, videos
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
        genres = try container.decodeIfPresent([String].self, forKey: .genres)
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

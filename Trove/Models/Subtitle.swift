import Foundation

/// https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/responses/subtitles.md
struct Subtitle: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let url: String
    let lang: String

    enum CodingKeys: String, CodingKey { case id, url, lang }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Not every addon sends an `id`; fall back to the url, which is unique enough for a list.
        let url = try container.decode(String.self, forKey: .url)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? url
        self.url = url
        lang = try container.decodeIfPresent(String.self, forKey: .lang) ?? "unknown"
    }
}

struct SubtitlesResponse: Decodable, Sendable {
    @LossyArray var subtitles: [Subtitle]
}

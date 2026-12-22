import Foundation

/// The judgement behind Home's rows: what counts as filler, how good a title is, and what two sources mean by a genre.
enum Recommender {
    /// Daily programmes. They top raw popularity lists (a new episode every night) without being anything people browse for.
    private static let dailyGenres: Set<String> = ["Talk", "Talk-Show", "News", "Reality", "Reality-TV", "Game-Show", "Game Show", "Soap"]

    /// Sources name genres differently; taste learned from one must match titles from the other.
    static func genres(_ raw: [String]?) -> [String] {
        var out: [String] = []
        for genre in raw ?? [] {
            let names: [String] = switch genre {
            case "Science Fiction": ["Sci-Fi"]
            case "Sci-Fi & Fantasy": ["Sci-Fi", "Fantasy"]
            case "Action & Adventure": ["Action", "Adventure"]
            default: [genre]
            }
            for name in names where !out.contains(name) { out.append(name) }
        }
        return out
    }

    /// Left out of discovery rows: daily programmes (unless the viewer actually watches that kind) and poorly rated titles.
    static func isFiller(_ item: MetaItem, liked: [String: Double]) -> Bool {
        if let daily = (item.genres ?? []).first(where: dailyGenres.contains), (liked[daily] ?? 0) < 1 { return true }
        if let rating = item.rating, rating < 5.5 { return true }
        return false
    }

    /// 0...1 from the rating. Unrated titles (usually brand new) sit in the middle rather than at the bottom.
    static func quality(_ item: MetaItem) -> Double {
        min(1, max(0, ((item.rating ?? 6.5) - 5) / 4))
    }
}

extension MetaItem {
    /// nil when there is no usable rating; some sources send "0" for unrated.
    var rating: Double? { imdbRating.flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil } }

    /// Directors and lead actors, for "more like what you watched".
    var people: [String] { Array((director ?? []).prefix(2)) + Array((cast ?? []).prefix(4)) }
}

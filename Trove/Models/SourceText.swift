import Foundation

/// How source names and resolutions are written, shared by the tvOS and iOS apps.
enum SourceText {
    /// Every way a resolution is spelled in badges: the resolution box already says it.
    static func aliases(_ r: StreamQuality.Resolution) -> [String] {
        switch r { case .uhd8k: ["8k", "4320p"]; case .uhd4k: ["4k", "2160p", "uhd"]; case .hd1080: ["1080p", "fhd"]; case .hd720: ["720p", "hd"]; case .sd: ["sd", "480p"] }
    }

    static func label(_ r: StreamQuality.Resolution) -> String {
        switch r { case .uhd8k: "8K"; case .uhd4k: "4K"; case .hd1080: "1080p"; case .hd720: "720p"; case .sd: "SD" }
    }

    static func clean(_ t: String) -> String {
        let scalars = t.unicodeScalars.filter { !($0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000)) && $0.value != 0xFE0F && $0.value != 0x200D }
        return String(String.UnicodeScalarView(scalars)).split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Addon text arrives as emoji-laden multiline blobs whose first line is just the title
    /// (identical on every row). Strip emoji, drop the title line, and lead with what differs.
    static func lines(_ s: StreamItem, title: String) -> [String] {
        let raw = (s.description ?? s.title ?? "").replacingOccurrences(of: "(\\s*/\\s*){2,}", with: "  /  ", options: .regularExpression)
        var out = raw.split(whereSeparator: \.isNewline).map { clean(String($0)) }.filter { !$0.isEmpty }
        if let first = out.first, first.lowercased().hasPrefix(title.lowercased().prefix(8)) { out.removeFirst() }
        return out
    }

    /// The release name is the most telling line: the file name if the add-on gave one, else the first line that isn't just the title.
    static func headline(_ s: StreamItem, title: String) -> String {
        if let f = s.behaviorHints?.filename, !f.isEmpty {
            // Dots become spaces, except the one inside "5.1" or "7.1".
            let name = f.replacingOccurrences(of: #"(?<!\d)\.|\.(?!\d(?!\d))"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: "_", with: " ")
            return clean(name.replacingOccurrences(of: #"\s(mkv|mp4|avi|ts)$"#, with: "", options: .regularExpression))
        }
        return lines(s, title: title).first ?? s.displayName
    }

    static func detail(_ s: StreamItem, title: String) -> String? {
        let hasFile = !(s.behaviorHints?.filename ?? "").isEmpty
        let l = lines(s, title: title).dropFirst(hasFile ? 0 : 1).prefix(2)
        return l.isEmpty ? nil : l.joined(separator: "  ·  ")
    }
}

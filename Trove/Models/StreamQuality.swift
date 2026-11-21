import Foundation

/// Parses the free-text `name`/`title`/`description`/`filename` addons stuff
/// quality info into -- there's no structured field for this in the protocol
/// -- into badges for the UI and a sort key for "pick the best source".
struct StreamQuality {
    enum Resolution: Int, Comparable {
        case sd = 0, hd720 = 1, hd1080 = 2, uhd4k = 3, uhd8k = 4
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let resolution: Resolution
    let isRemux: Bool
    let hdr: String?          // "DV", "HDR10+", "HDR10", "HLG"
    let audio: String?        // "Atmos", "TrueHD", "DTS:X", "DTS-HD", "5.1", ...
    let bytes: Int?
    let sourceText: String

    init(stream: StreamItem) {
        let text = [stream.name, stream.title, stream.description, stream.behaviorHints?.filename]
            .compactMap { $0 }
            .joined(separator: " ")
        sourceText = text
        let lower = text.lowercased()
        // Word-boundary tokens for short/ambiguous markers -- a raw substring
        // check on "dv" also matches "Adventure" and "DVDRip".
        let tokens = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))

        if tokens.contains("2160p") || tokens.contains("4k") || lower.contains("uhd") {
            resolution = .uhd4k
        } else if tokens.contains("8k") {
            resolution = .uhd8k
        } else if tokens.contains("1080p") {
            resolution = .hd1080
        } else if tokens.contains("720p") {
            resolution = .hd720
        } else {
            resolution = .sd
        }

        isRemux = tokens.contains("remux")

        if tokens.contains("dv") || lower.contains("dolby vision") || tokens.contains("dovi") {
            hdr = "DV"
        } else if lower.contains("hdr10+") {
            hdr = "HDR10+"
        } else if lower.contains("hdr10") || lower.contains("hdr") {
            hdr = "HDR10"
        } else if lower.contains("hlg") {
            hdr = "HLG"
        } else {
            hdr = nil
        }

        if lower.contains("atmos") {
            audio = "Atmos"
        } else if lower.contains("truehd") {
            audio = "TrueHD"
        } else if lower.contains("dts:x") || lower.contains("dts-x") || lower.contains("dtsx") {
            audio = "DTS:X"
        } else if lower.contains("dts-hd") || lower.contains("dts hd") {
            audio = "DTS-HD"
        } else if lower.contains("dts") {
            audio = "DTS"
        } else if lower.contains("7.1") {
            audio = "7.1"
        } else if lower.contains("5.1") {
            audio = "5.1"
        } else {
            audio = nil
        }

        bytes = stream.behaviorHints?.videoSize
    }

    /// Badges in display order, e.g. ["2160p", "REMUX", "DV", "Atmos", "62 GB"].
    var badges: [String] {
        var items: [String] = []
        if resolution != .sd { items.append(resolutionLabel) }
        if isRemux { items.append("REMUX") }
        if let hdr { items.append(hdr) }
        if let audio { items.append(audio) }
        if let bytes { items.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)) }
        return items
    }

    private var resolutionLabel: String {
        switch resolution {
        case .sd: return "SD"
        case .hd720: return "720p"
        case .hd1080: return "1080p"
        case .uhd4k: return "2160p"
        case .uhd8k: return "4320p"
        }
    }

    /// Higher sorts first: resolution, then remux, then HDR/DV presence, then
    /// lossless-ish audio, then file size (bigger ~ less compressed, as a tiebreaker).
    var score: (Int, Int, Int, Int, Int) {
        let hdrScore = hdr == "DV" ? 3 : hdr == "HDR10+" ? 2 : hdr != nil ? 1 : 0
        let audioScore = ["Atmos", "TrueHD", "DTS:X"].contains(audio ?? "") ? 2
            : ["DTS-HD", "DTS", "7.1"].contains(audio ?? "") ? 1 : 0
        return (resolution.rawValue, isRemux ? 1 : 0, hdrScore, audioScore, bytes ?? 0)
    }
}

extension StreamItem {
    var quality: StreamQuality { StreamQuality(stream: self) }
}

import Foundation
import AetherEngineKit

/// A stretch of an episode worth offering to skip: the opening titles, or a "previously on" recap.
///
/// Taken from the chapters the file itself carries (`AetherEngine.mediaChapters`), which most scene and
/// anime releases author. Nothing is asked of any server, so this costs no network call and sends
/// nothing about what is being watched to anyone.
struct SkipMarker: Identifiable, Equatable {
    let id: Int
    let label: String
    let start: Double
    let end: Double

    /// The button shows for the chapter's run, stopping a couple of seconds early so it never
    /// lingers past the point it would skip to.
    func covers(_ t: Double) -> Bool { t >= start && t < end - 2 }

    private static let introWords = ["intro", "opening", "op credit", "title sequence", "opening credits", "theme song", "main titles"]
    private static let recapWords = ["recap", "previously"]

    /// Exact names that only count on their own, so "Opera House" or "Edgar" never match.
    private static let introExact: Set<String> = ["op", "opening", "intro", "titles", "title", "theme", "opening theme", "ncop"]

    private static func classify(_ rawName: String) -> String? {
        let n = rawName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        if introExact.contains(n) { return "Skip intro" }
        if recapWords.contains(where: { n.contains($0) }) { return "Skip recap" }
        if introWords.contains(where: { n.contains($0) }) { return "Skip intro" }
        return nil
    }

    /// Chapters worth offering, in order. Anything implausible as an intro is dropped: an "intro" that
    /// starts late in the film, one lasting a few seconds, or one long enough to be an act.
    static func markers(from chapters: [ChapterInfo], duration: Double) -> [SkipMarker] {
        guard duration > 0 else { return [] }
        return chapters.compactMap { c in
            guard let label = classify(c.name) else { return nil }
            let length = c.durationSeconds > 0 ? c.durationSeconds : 0
            guard length >= 8, length <= 240 else { return nil }
            guard c.startSeconds >= 0, c.startSeconds <= duration * 0.45 else { return nil }
            return SkipMarker(id: c.id, label: label, start: c.startSeconds, end: c.startSeconds + length)
        }
    }
}

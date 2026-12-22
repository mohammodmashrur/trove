import Foundation
import AetherEngineKit

/// Subtitles are ON by default (in the viewer's language); choosing "Off" in the player is
/// remembered, as is the last language picked. Stored in UserDefaults (tvOS-safe).
enum SubtitlePreference {
    private static var enabledKey: String { ProfileScope.current.key("Trove.subtitles.enabled") }
    private static var languageKey: String { ProfileScope.current.key("Trove.subtitles.language") }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// 2-letter code, e.g. "en". Defaults to the device language.
    static var language: String {
        get { UserDefaults.standard.string(forKey: languageKey) ?? Locale.current.language.languageCode?.identifier ?? "en" }
        set { UserDefaults.standard.set(alpha2(newValue), forKey: languageKey) }
    }

    /// "eng" / "en-US" / "English" -> "en" so addon codes and embedded track codes compare equal.
    static func alpha2(_ code: String?) -> String {
        guard let code, !code.isEmpty else { return "" }
        let lower = code.lowercased()
        if lower.count == 2 { return lower }
        if let a2 = Locale.LanguageCode(lower).identifier(.alpha2) { return a2 }
        return String(lower.prefix(2))
    }

    private static let imageCodecs: Set<String> = ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"]

    /// Lower is better. Embedded text tracks are always in sync with the file, so they beat addon
    /// subtitles; commentary, forced-only, SDH and bitmap (PGS) tracks come last.
    private static func penalty(_ t: TrackInfo) -> Int {
        (t.isCommentary ? 16 : 0) + (t.isForced ? 8 : 0) + (imageCodecs.contains(t.codec) ? 4 : 0)
            + (t.isExternal ? 2 : 0) + (t.isHearingImpaired ? 1 : 0) + (t.isDefault ? 0 : 0)
    }

    /// Engine track ID (not array offset: `selectSubtitleTrack(index:)` takes the AVStream / synthetic
    /// external ID) of the best subtitle track for the preferred language, or nil.
    static func bestTrackID(in tracks: [TrackInfo]) -> Int? {
        let want = alpha2(language)
        let ranked = tracks.enumerated()
            .filter { alpha2($0.element.language) == want }
            .sorted { (penalty($0.element), $0.offset) < (penalty($1.element), $1.offset) }
        if let best = ranked.first {
            let t = best.element
            Log.subs.info("best subtitle: id=\(t.id, privacy: .public) codec=\(t.codec, privacy: .public) external=\(t.isExternal, privacy: .public) forced=\(t.isForced, privacy: .public) sdh=\(t.isHearingImpaired, privacy: .public) of \(ranked.count, privacy: .public) matching, \(tracks.filter { !$0.isExternal }.count, privacy: .public) embedded")
        }
        return ranked.first?.element.id
    }

    /// Turn the preferred subtitle on, unless the viewer switched them off.
    /// Returns true when finished (selected one, or the viewer has subtitles off).
    @MainActor @discardableResult static func applyDefault(to engine: AetherEngine) -> Bool {
        guard enabled else { Log.subs.info("subtitles off by preference"); return true }
        guard let id = bestTrackID(in: engine.subtitleTracks) else { return false }
        Log.subs.info("selecting subtitle id=\(id, privacy: .public) of \(engine.subtitleTracks.count, privacy: .public) lang=\(language, privacy: .public)")
        engine.selectSubtitleTrack(index: id)
        return true
    }
}

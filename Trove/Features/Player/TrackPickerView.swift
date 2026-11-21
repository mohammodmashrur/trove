import SwiftUI
import AetherEngineKit

/// Audio & subtitles as a Trove panel: your language first, one best entry per other language,
/// a clear "Off", and a check on whatever is active.
struct TrackPickerView: View {
    let engine: AetherEngine
    let onDismiss: () -> Void

    @State private var audioIndex: Int?
    @State private var subIndex: Int?
    @State private var showAllLanguages = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Audio & Subtitles").font(Theme.Font.display(48)).foregroundStyle(Theme.bone)
            HStack(alignment: .top, spacing: 48) {
                column("Audio") { audioRows }
                column("Subtitles") { subtitleRows }
            }
        }
        .onAppear {
            audioIndex = engine.activeAudioTrackIndex
            subIndex = engine.activeSubtitleTrackIndex
        }
    }

    private func column<C: View>(_ title: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(Theme.Font.ui(19, .bold)).tracking(3.8).foregroundStyle(Theme.slate)
            ScrollView { LazyVStack(spacing: 10) { rows() }.padding(.vertical, 6).padding(.horizontal, 4) }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Audio

    @ViewBuilder private var audioRows: some View {
        let tracks = engine.audioTracks
        if tracks.isEmpty {
            Text("Only one audio track").font(Theme.Font.ui(24)).foregroundStyle(Theme.ash)
        }
        ForEach(tracks, id: \.id) { track in
            row(Self.audioLabel(track), selected: audioIndex == track.id) {
                engine.selectAudioTrack(index: track.id)   // engine takes the stream ID, not the array offset
                audioIndex = track.id
            }
        }
    }

    // MARK: Subtitles

    private var preferred: String { SubtitlePreference.alpha2(SubtitlePreference.language) }

    /// Tracks in the viewer's language (all variants), then one best track per other language.
    private var subtitleEntries: (mine: [(Int, TrackInfo)], others: [(Int, TrackInfo)]) {
        let all = engine.subtitleTracks.map { ($0.id, $0) }   // keyed by engine track ID
        let mine = all.filter { SubtitlePreference.alpha2($0.1.language) == preferred }
        var seen = Set<String>()
        let others = all.filter { SubtitlePreference.alpha2($0.1.language) != preferred }
            .sorted { ($0.1.isForced ? 1 : 0) + ($0.1.isHearingImpaired ? 1 : 0) < ($1.1.isForced ? 1 : 0) + ($1.1.isHearingImpaired ? 1 : 0) }
            .filter { seen.insert(SubtitlePreference.alpha2($0.1.language)).inserted }
            .sorted { Self.language($0.1) < Self.language($1.1) }
        return (Array(mine.prefix(40)), others)
    }

    @ViewBuilder private var subtitleRows: some View {
        row("Off", selected: subIndex == nil) {
            SubtitlePreference.enabled = false   // remembered across titles
            engine.clearSubtitle()
            subIndex = nil
        }
        let entries = subtitleEntries
        ForEach(entries.mine, id: \.0) { index, track in
            subtitleRow(index, track, numbered: entries.mine.count > 1 ? entries.mine.firstIndex(where: { $0.0 == index }).map { $0 + 1 } : nil)
        }
        if !entries.others.isEmpty {
            row(showAllLanguages ? "Hide other languages" : "Other languages (\(entries.others.count))", selected: false, muted: true) {
                withAnimation(.easeOut(duration: 0.2)) { showAllLanguages.toggle() }
            }
            if showAllLanguages {
                ForEach(entries.others, id: \.0) { index, track in subtitleRow(index, track, numbered: nil) }
            }
        }
    }

    private func subtitleRow(_ index: Int, _ track: TrackInfo, numbered: Int?) -> some View {
        row(Self.subtitleLabel(track, number: numbered), selected: subIndex == index) {
            SubtitlePreference.enabled = true
            if let lang = track.language { SubtitlePreference.language = lang }
            engine.selectSubtitleTrack(index: index)
            subIndex = index
        }
    }

    // MARK: Row

    private func row(_ title: String, selected: Bool, muted: Bool = false, action: @escaping () -> Void) -> some View {
        PanelRow(action: action) {
            HStack(spacing: 16) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.ember : Theme.slate)
                Text(title).font(Theme.Font.ui(26, .semibold)).foregroundStyle(muted ? Theme.ash : Theme.bone).lineLimit(1)
                Spacer()
            }
        }
    }

    // MARK: Labels

    private static func language(_ track: TrackInfo) -> String {
        if let code = track.language, !code.isEmpty {
            let a2 = SubtitlePreference.alpha2(code)
            return Locale.current.localizedString(forLanguageCode: a2.isEmpty ? code : a2) ?? code
        }
        return track.name
    }

    private static func audioLabel(_ track: TrackInfo) -> String {
        var parts = [language(track)]
        if track.isAtmos { parts.append("Atmos") } else if track.channels > 0 { parts.append(channelLabel(track.channels)) }
        if track.isCommentary { parts.append("Commentary") }
        if track.isVisualImpaired { parts.append("Audio Description") }
        return parts.joined(separator: " · ")
    }

    private static func subtitleLabel(_ track: TrackInfo, number: Int?) -> String {
        var parts = [language(track)]
        if track.isForced { parts.append("Forced") }
        if track.isHearingImpaired { parts.append("SDH") }
        parts.append(track.isExternal ? "Add-on" : "In file")
        if let number { parts.append("#\(number)") }
        return parts.joined(separator: " · ")
    }

    private static func channelLabel(_ channels: Int) -> String {
        switch channels {
        case 2: return "Stereo"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return "\(channels)ch"
        }
    }
}

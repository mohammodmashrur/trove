import SwiftUI
import AetherEngineKit

/// A side panel over the video: sources, or audio and subtitles.
struct PlayerPanel: View {
    let engine: AetherEngine
    let panel: PlayerStage.Panel
    let title: String
    let candidates: [StreamItem]
    let currentId: String
    let lastUsed: LastSourceRecord?
    let onPickSource: (StreamItem) -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.4).ignoresSafeArea().onTapGesture(perform: onClose)
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(panel == .sources ? "Sources" : "Audio & subtitles")
                            .font(Theme.Font.display(20)).foregroundStyle(Theme.bone)
                        Spacer()
                        GlassCircleButton(systemName: "xmark", label: "Close panel", size: 44, iconSize: 15, action: onClose)
                    }
                    if panel == .sources {
                        SourceRows(title: title, streams: candidates, currentId: currentId, lastUsed: lastUsed, onPick: onPickSource)
                    } else {
                        TrackList(engine: engine)
                    }
                }
                .padding(16)
            }
            .frame(width: 380)
            .background(Color(hex: 0x0F0F13, opacity: 0.97).ignoresSafeArea())
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// Your language first, one best subtitle per other language, a clear "Off", and a check on whatever is active.
private struct TrackList: View {
    let engine: AetherEngine
    @State private var audioIndex: Int?
    @State private var subtitleIndex: Int?
    @State private var showAllLanguages = false

    private var preferred: String { SubtitlePreference.alpha2(SubtitlePreference.language) }

    var body: some View {
        let entries = subtitleEntries
        VStack(alignment: .leading, spacing: 4) {
            header("Audio")
            if engine.audioTracks.isEmpty {
                Text("Only one audio track").font(Theme.Font.ui(14)).foregroundStyle(Theme.ash)
            }
            ForEach(engine.audioTracks, id: \.id) { track in
                row(Self.audioLabel(track), selected: audioIndex == track.id) {
                    engine.selectAudioTrack(index: track.id)
                    audioIndex = track.id
                }
            }
            header("Subtitles").padding(.top, 12)
            row("Off", selected: subtitleIndex == nil) {
                SubtitlePreference.enabled = false   // remembered across titles
                engine.clearSubtitle()
                subtitleIndex = nil
            }
            ForEach(Array(entries.mine.enumerated()), id: \.element.id) { i, track in
                subtitleRow(track, number: entries.mine.count > 1 ? i + 1 : nil)
            }
            if !entries.others.isEmpty {
                row(showAllLanguages ? "Hide other languages" : "Other languages (\(entries.others.count))", selected: false) {
                    withAnimation { showAllLanguages.toggle() }
                }
                if showAllLanguages {
                    ForEach(entries.others, id: \.id) { subtitleRow($0, number: nil) }
                }
            }
        }
        .onAppear {
            audioIndex = engine.activeAudioTrackIndex
            subtitleIndex = engine.activeSubtitleTrackIndex
        }
    }

    private var subtitleEntries: (mine: [TrackInfo], others: [TrackInfo]) {
        let all = engine.subtitleTracks
        let mine = all.filter { SubtitlePreference.alpha2($0.language) == preferred }
        var seen = Set<String>()
        let others = all.filter { SubtitlePreference.alpha2($0.language) != preferred }
            .sorted { ($0.isForced ? 1 : 0) + ($0.isHearingImpaired ? 1 : 0) < ($1.isForced ? 1 : 0) + ($1.isHearingImpaired ? 1 : 0) }
            .filter { seen.insert(SubtitlePreference.alpha2($0.language)).inserted }
            .sorted { Self.language($0) < Self.language($1) }
        return (Array(mine.prefix(40)), others)
    }

    private func subtitleRow(_ track: TrackInfo, number: Int?) -> some View {
        var parts = [Self.language(track)]
        if track.isForced { parts.append("Forced") }
        if track.isHearingImpaired { parts.append("SDH") }
        parts.append(track.isExternal ? "Add-on" : "In file")
        if let number { parts.append("#\(number)") }
        return row(parts.joined(separator: " · "), selected: subtitleIndex == track.id) {
            SubtitlePreference.enabled = true
            if let lang = track.language { SubtitlePreference.language = lang }
            engine.selectSubtitleTrack(index: track.id)
            subtitleIndex = track.id
        }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased()).font(Theme.Font.ui(11, .bold)).tracking(2).foregroundStyle(Theme.slate)
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.ember : Theme.slate)
                Text(title).font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
                Spacer()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static func language(_ track: TrackInfo) -> String {
        if let code = track.language, !code.isEmpty {
            let a2 = SubtitlePreference.alpha2(code)
            return Locale.current.localizedString(forLanguageCode: a2.isEmpty ? code : a2) ?? code
        }
        return track.name
    }

    private static func audioLabel(_ track: TrackInfo) -> String {
        var parts = [language(track)]
        if track.isAtmos {
            parts.append("Atmos")
        } else if track.channels > 0 {
            parts.append(track.channels == 2 ? "Stereo" : track.channels == 6 ? "5.1" : track.channels == 8 ? "7.1" : "\(track.channels)ch")
        }
        if track.isCommentary { parts.append("Commentary") }
        if track.isVisualImpaired { parts.append("Audio Description") }
        return parts.joined(separator: " · ")
    }
}

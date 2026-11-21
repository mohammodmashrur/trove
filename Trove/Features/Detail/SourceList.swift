import SwiftUI

private struct Entry: Identifiable {
    let stream: StreamItem
    let quality: StreamQuality   // computed once, not per render
    var id: String { stream.id }
    var playable: Bool { if case .direct = stream.kind { true } else { false } }
}

/// Spec-styled source list: filter chips, quality badges, our own focus ring
/// (ember, inset) -- never the system's white highlight that bleeds onto neighbours.
struct SourceList: View {
    let title: String
    let streams: [StreamItem]
    var currentId: String?
    /// False when embedded under the title page's listing card, which already carries the title.
    var showHeader = true
    /// What was played last for this title: that source is tagged and moved to the top.
    var lastUsed: LastSourceRecord?
    let onPick: (StreamItem) -> Void

    @Environment(\.accent) private var accent
    @State private var filter: StreamQuality.Resolution?
    private let entries: [Entry]

    init(title: String, streams: [StreamItem], currentId: String? = nil, showHeader: Bool = true, lastUsed: LastSourceRecord? = nil, onPick: @escaping (StreamItem) -> Void) {
        self.title = title; self.streams = streams; self.currentId = currentId; self.showHeader = showHeader; self.lastUsed = lastUsed; self.onPick = onPick
        let all = streams.map { Entry(stream: $0, quality: $0.quality) }
        let playable = all.filter(\.playable)
        // Several add-ons often return the same release: show it once.
        var seen = Set<String>()
        entries = playable.filter { e in
            let key = [Self.lines(e.stream, title: title).prefix(2).joined(separator: "|"), Self.label(e.quality.resolution), e.quality.badges.joined(separator: ",")].joined(separator: "#")
            return seen.insert(key).inserted
        }
    }

    private var resolutions: [StreamQuality.Resolution] {
        Array(Set(entries.map(\.quality.resolution))).sorted(by: >)
    }
    /// The first source that matches what was played last time.
    private var lastUsedId: String? { lastUsed.flatMap { r in entries.first { LastSource.matches($0.stream, r) }?.id } }
    /// The visible list, with the last-used source first.
    private var shown: [Entry] {
        let list = entries.filter { filter == nil || $0.quality.resolution == filter }
        guard let id = lastUsedId, let i = list.firstIndex(where: { $0.id == id }), i > 0 else { return list }
        var out = list; out.insert(out.remove(at: i), at: 0)
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if showHeader {
                HStack(alignment: .firstTextBaseline) {
                    Text("Sources").font(Theme.Font.display(52)).foregroundStyle(Theme.bone)
                    Text(title).font(Theme.Font.ui(26)).foregroundStyle(Theme.ash).lineLimit(1)
                    Spacer()
                }
            }
            HStack(spacing: 14) {
                if resolutions.count > 1 {
                    chip("All", nil)
                    ForEach(resolutions, id: \.self) { chip(Self.label($0), $0) }
                }
                Spacer()
                if !entries.isEmpty {
                    Text("\(shown.count) source\(shown.count == 1 ? "" : "s")").font(Theme.Font.ui(23, .semibold)).foregroundStyle(Theme.slate)
                }
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    if entries.isEmpty {
                        Text("No playable sources").font(Theme.Font.display(34)).foregroundStyle(Theme.bone).padding(.top, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(shown) { e in row(e) }
                }
                .padding(.vertical, 6).padding(.horizontal, 4)
            }
            .scrollClipDisabled(false)
        }
    }

    private func chip(_ text: String, _ value: StreamQuality.Resolution?) -> some View {
        Button { filter = value } label: { Text(text) }
            .buttonStyle(ChipStyle(selected: filter == value)).focusEffectDisabled()
    }

    private func row(_ e: Entry) -> some View {
        Button { onPick(e.stream) } label: {
            FocusLabel { f in
                HStack(alignment: .center, spacing: 22) {
                    Text(Self.label(e.quality.resolution)).font(Theme.Font.display(28))
                        .foregroundStyle(e.stream.id == currentId ? Theme.pitch : (f ? accent.mix(with: .white, by: 0.12) : Theme.mist))
                        .frame(width: 96, height: 64)
                        .background(RoundedRectangle(cornerRadius: 14).fill(e.stream.id == currentId ? Theme.signal : Color.white.opacity(f ? 0.14 : 0.08)))
                    VStack(alignment: .leading, spacing: 8) {
                        Text(headline(e.stream)).font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
                        if let d = detail(e.stream) {
                            Text(d).font(Theme.Font.ui(21)).foregroundStyle(Theme.ash).lineLimit(1)
                        }
                        HStack(spacing: 10) {
                            if e.id == lastUsedId {
                                Label("LAST USED", systemImage: "clock.arrow.circlepath").font(Theme.Font.ui(18, .bold)).labelStyle(.titleAndIcon)
                                    .foregroundStyle(accent.mix(with: .white, by: 0.2))
                                    .padding(.horizontal, 12).frame(height: 32)
                                    .background(Capsule().fill(accent.opacity(0.22)))
                                    .overlay(Capsule().stroke(accent.opacity(0.7), lineWidth: 1.5))
                            } else if e.id == shown.first?.id && filter == nil {
                                Text("TOP PICK").font(Theme.Font.ui(19, .bold)).foregroundStyle(Theme.pitch)
                                    .padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(accent))
                            }
                            ForEach(e.quality.badges.filter { !Self.aliases(e.quality.resolution).contains($0.lowercased()) }, id: \.self) { b in
                                Text(b).font(Theme.Font.ui(19, .bold))
                                    .foregroundStyle(b == "REMUX" || b == "DV" ? Theme.pitch : Theme.mist)
                                    .padding(.horizontal, 12).frame(height: 32)
                                    .background(Capsule().fill(b == "REMUX" || b == "DV" ? accent.mix(with: .white, by: 0.12) : Color.white.opacity(0.10)))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24).padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(f ? Theme.glassLift : Theme.glass.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).inset(by: 2)
                    .stroke(accent, lineWidth: f ? 4 : 0))
            }
        }
        .buttonStyle(BareStyle())
        .focusEffectDisabled()
    }

    /// Every way a resolution is spelled in badges: the resolution box already says it.
    static func aliases(_ r: StreamQuality.Resolution) -> [String] {
        switch r { case .uhd8k: ["8k", "4320p"]; case .uhd4k: ["4k", "2160p", "uhd"]; case .hd1080: ["1080p", "fhd"]; case .hd720: ["720p", "hd"]; case .sd: ["sd", "480p"] }
    }

    static func label(_ r: StreamQuality.Resolution) -> String {
        switch r { case .uhd8k: "8K"; case .uhd4k: "4K"; case .hd1080: "1080p"; case .hd720: "720p"; case .sd: "SD" }
    }

    /// Addon text arrives as emoji-laden multiline blobs whose first line is just the title
    /// (identical on every row). Strip emoji, drop the title line, and lead with what differs.
    private static func lines(_ s: StreamItem, title: String) -> [String] {
        let raw = (s.description ?? s.title ?? "").replacingOccurrences(of: "(\\s*/\\s*){2,}", with: "  /  ", options: .regularExpression)
        var out = raw.split(whereSeparator: \.isNewline).map { clean(String($0)) }.filter { !$0.isEmpty }
        if let first = out.first, first.lowercased().hasPrefix(title.lowercased().prefix(8)) { out.removeFirst() }
        return out
    }
    static func clean(_ t: String) -> String {
        let scalars = t.unicodeScalars.filter { !($0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000)) && $0.value != 0xFE0F && $0.value != 0x200D }
        return String(String.UnicodeScalarView(scalars)).split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
    private func headline(_ s: StreamItem) -> String {
        // The release name is the most telling line: the file name if the add-on gave one, else the first line that isn't just the title.
        if let f = s.behaviorHints?.filename, !f.isEmpty {
            let name = f.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
            return Self.clean(name.replacingOccurrences(of: #"\s(mkv|mp4|avi|ts)$"#, with: "", options: .regularExpression))
        }
        return Self.lines(s, title: title).first ?? s.displayName
    }
    private func detail(_ s: StreamItem) -> String? {
        let hasFile = !(s.behaviorHints?.filename ?? "").isEmpty
        let l = Self.lines(s, title: title).dropFirst(hasFile ? 0 : 1).prefix(2)
        return l.isEmpty ? nil : l.joined(separator: "  ·  ")
    }
}

/// The panel chrome (spec §4: a sheet over the lower two thirds).
struct SourcePanel<Content: View>: View {
    let onDismiss: () -> Void
    @ViewBuilder var content: () -> Content
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture(perform: onDismiss)
            content()
                .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 40).padding(.bottom, 30)
                .frame(maxWidth: .infinity).frame(height: 720)
                .background(
                    // No hairline: the panel's top edge is a soft dark-to-glow gradient.
                    UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
                        .fill(LinearGradient(colors: [Color(hex: 0x050508, opacity: 0.99), Color(hex: 0x0D0D11, opacity: 0.985)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay { TreasureGlow(intensity: 0.32).clipShape(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)) }
                )
                .ignoresSafeArea(edges: .bottom)
        }
        .onExitCommand(perform: onDismiss)
    }
}

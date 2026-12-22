import SwiftUI

/// Playable sources with resolution filters; the last-used or best one is marked and sits first.
/// Used by the title page's sheet and the player's source switcher.
struct SourceRows: View {
    let title: String
    let streams: [StreamItem]
    var currentId: String? = nil
    var lastUsed: LastSourceRecord? = nil
    let onPick: (StreamItem) -> Void

    @State private var filter: StreamQuality.Resolution?

    private struct Row: Identifiable {
        let stream: StreamItem
        let quality: StreamQuality
        var id: String { stream.id }
    }

    /// Direct links only, and one copy of each release (several add-ons often return the same one).
    private var rows: [Row] {
        var seen = Set<String>()
        return streams.compactMap { stream in
            guard case .direct = stream.kind else { return nil }
            let quality = stream.quality
            let key = [SourceText.lines(stream, title: title).prefix(2).joined(separator: "|"),
                       SourceText.label(quality.resolution), quality.badges.joined(separator: ",")].joined(separator: "#")
            return seen.insert(key).inserted ? Row(stream: stream, quality: quality) : nil
        }
    }

    var body: some View {
        let all = rows
        let resolutions = Array(Set(all.map(\.quality.resolution))).sorted(by: >)
        let lastUsedId = lastUsed.flatMap { record in all.first { LastSource.matches($0.stream, record) }?.id }
        var shown = all.filter { filter == nil || $0.quality.resolution == filter }
        if let i = shown.firstIndex(where: { $0.id == lastUsedId }), i > 0 { shown.insert(shown.remove(at: i), at: 0) }

        return VStack(alignment: .leading, spacing: 8) {
            if resolutions.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(text: "All", selected: filter == nil) { filter = nil }
                        ForEach(resolutions, id: \.self) { r in
                            Chip(text: SourceText.label(r), selected: filter == r) { filter = r }
                        }
                    }
                }
            }
            if all.isEmpty {
                Text(streams.isEmpty ? "No sources found" : "None of these sources can be played here (torrent and web links aren't supported).")
                    .font(Theme.Font.ui(14)).foregroundStyle(Theme.ash).padding(.vertical, 16)
            }
            LazyVStack(spacing: 8) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                    let tag = row.id == lastUsedId ? "LAST USED" : (index == 0 && filter == nil ? "TOP PICK" : nil)
                    Button { onPick(row.stream) } label: {
                        SourceRow(title: title, stream: row.stream, quality: row.quality, tag: tag, isCurrent: row.id == currentId)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct SourceRow: View {
    let title: String
    let stream: StreamItem
    let quality: StreamQuality
    let tag: String?
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: Layout.gap) {
            Text(SourceText.label(quality.resolution))
                .font(Theme.Font.ui(13, .bold))
                .foregroundStyle(isCurrent ? Theme.pitch : Theme.bone)
                .frame(width: 52, height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(isCurrent ? Theme.signal : Color.white.opacity(0.08)))
            VStack(alignment: .leading, spacing: 4) {
                Text(SourceText.headline(stream, title: title))
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(2)
                if let extra {
                    Text(extra).font(Theme.Font.ui(12)).foregroundStyle(Theme.ash).lineLimit(2)
                }
                if let tag {
                    Text(tag).font(Theme.Font.ui(10, .bold)).foregroundStyle(Theme.ember)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.ember.opacity(0.2)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: isCurrent ? "checkmark" : "play.fill").foregroundStyle(tag == nil ? Theme.slate : Theme.ember)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tag == nil ? Color.clear : Theme.ember.opacity(0.45), lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Picture and sound badges, then whatever else the add-on said.
    private var extra: String? {
        let badges = quality.badges.filter { !SourceText.aliases(quality.resolution).contains($0.lowercased()) }.joined(separator: " · ")
        let parts = [badges.isEmpty ? nil : badges, SourceText.detail(stream, title: title)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}

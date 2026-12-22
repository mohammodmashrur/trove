import SwiftUI

struct EpisodeRow: View {
    let video: MetaItem.Video
    let entry: ResumeEntry?

    var body: some View {
        HStack(spacing: Layout.gap) {
            Color.clear
                .frame(width: 132, height: 76)
                .overlay {
                    CachedImage(url: video.thumbnail.flatMap(URL.init(string:)), maxPixel: 500) { Theme.surface }.scaledToFill()
                }
                .clipped()
                .overlay(alignment: .bottom) {
                    if let entry, !entry.isFinished, entry.time > 30 {
                        ProgressLine(fraction: entry.fraction).padding(.horizontal, 8).padding(.bottom, 6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text([video.episode.map { "\($0)." }, video.title ?? "Episode"].compactMap { $0 }.joined(separator: " "))
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).lineLimit(2)
                Text(status.text).font(Theme.Font.ui(12)).foregroundStyle(status.color).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var status: (text: String, color: Color) {
        if let entry {
            if entry.isFinished { return ("Watched", Theme.signal) }
            if entry.time > 30 { return ("\(max(1, Int((entry.duration - entry.time) / 60))) min left", Theme.emberText) }
        }
        // Add-ons send ISO dates; show just the day it came out.
        let date = video.released.flatMap { try? Date(String($0.prefix(10)), strategy: .iso8601.year().month().day()) }
        return (date?.formatted(date: .abbreviated, time: .omitted) ?? "", Theme.ash)
    }
}

struct CastCard: View {
    let member: CastMember

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let photo = member.photo.flatMap(URL.init(string:)) {
                    Color.clear.overlay { CachedImage(url: photo, maxPixel: 300) { Theme.surface }.scaledToFill() }
                } else {
                    Theme.surface.overlay(Image(systemName: "person.fill").font(.system(size: 28)).foregroundStyle(Theme.slate))
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(Circle())
            Text(member.name).font(Theme.Font.ui(12, .semibold)).foregroundStyle(Theme.bone).lineLimit(2)
                .multilineTextAlignment(.center)
            if let character = member.character {
                Text(character).font(Theme.Font.ui(11)).foregroundStyle(Theme.ash).lineLimit(1)
            }
        }
        .frame(width: 88)
        .accessibilityElement(children: .combine)
    }
}

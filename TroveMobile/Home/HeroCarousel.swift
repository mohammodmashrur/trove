import SwiftUI

/// The big artwork at the top of Home: swipe to change title.
struct HeroCarousel: View {
    let entries: [BandEntry]
    @State private var selection: String?
    @Environment(LibraryStore.self) private var library

    static let height: CGFloat = 520

    var body: some View {
        VStack(spacing: 12) {
            TabView(selection: $selection) {
                ForEach(entries) { entry in
                    slide(entry).tag(Optional(entry.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: Self.height)
            if entries.count > 1 { dots }
        }
        .task(id: current?.id) {
            guard let art = current?.item.landscapeArt.flatMap(URL.init(string:)) else { return }
            let tint = await TintExtractor.shared.tint(for: art)
            guard !Task.isCancelled else { return }
            AppAccent.shared.set(tint.accent)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var current: BandEntry? { entries.first { $0.id == selection } ?? entries.first }

    private var dots: some View {
        HStack(spacing: 4) {
            ForEach(entries) { entry in
                Capsule()
                    .fill(entry.id == current?.id ? Theme.ember : Color.white.opacity(0.3))
                    .frame(width: entry.id == current?.id ? 20 : 4, height: 4)
            }
        }
        .animation(Theme.Motion.content, value: current?.id)
        .accessibilityHidden(true)
    }

    private func slide(_ entry: BandEntry) -> some View {
        let item = entry.item
        let isSeries = item.type == "series"
        return ZStack(alignment: .bottom) {
            NavigationLink(value: MetaRoute(addon: entry.addon, item: item)) {
                Color.clear
                    .overlay {
                        CachedImage(url: item.landscapeArt.flatMap(URL.init(string:)), fallback: item.poster.flatMap(URL.init(string:)),
                                    maxPixel: 1800, metaId: item.id) { Theme.surface }
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(stops: [.init(color: Theme.pitch.opacity(0.6), location: 0),
                                               .init(color: .clear, location: 0.22),
                                               .init(color: .clear, location: 0.4),
                                               .init(color: Theme.pitch.opacity(0.82), location: 0.72),
                                               .init(color: Theme.pitch, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.name), details")

            VStack(spacing: 12) {
                TitleLogo(item: item, size: 34).allowsHitTesting(false)
                Text(([item.year] + (item.genres ?? []).prefix(2).map { Optional($0) }).compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Font.ui(13)).foregroundStyle(Theme.mist).lineLimit(1)
                HStack(spacing: 12) {
                    NavigationLink(value: MetaRoute(addon: entry.addon, item: item, openSources: !isSeries)) {
                        Label(isSeries ? "Episodes" : "Play", systemImage: isSeries ? "list.bullet" : "play.fill")
                    }
                    .buttonStyle(CapsuleButtonStyle())
                    GlassCircleButton(systemName: library.contains(item.id) ? "checkmark" : "plus",
                                      label: library.contains(item.id) ? "Remove from your Trove" : "Add to your Trove") {
                        library.toggle(item)
                    }
                }
            }
            .padding(.horizontal, Layout.margin).padding(.bottom, 4)
        }
    }
}

/// The title's logo artwork, or its name set in type when there is no logo. Near-black logos are drawn in white
/// so they show on the dark page; the rest keep their own colours.
struct TitleLogo: View {
    let item: MetaItem
    var size: CGFloat = 34
    @State private var logo: UIImage?
    @State private var isDark = false

    private var url: URL? {
        if let logo = item.logo { return URL(string: logo) }
        return item.id.hasPrefix("tt") ? URL(string: "https://images.metahub.space/logo/medium/\(item.id)/img") : nil
    }

    var body: some View {
        Group {
            if let logo {
                Image(uiImage: logo).renderingMode(isDark ? .template : .original).resizable().scaledToFit()
                    .foregroundStyle(.white)
                    .frame(maxWidth: 240, maxHeight: 88)
                    .shadow(color: .black.opacity(0.7), radius: 8, y: 2)
            } else {
                Text(item.name).font(Theme.Font.display(size)).foregroundStyle(Theme.bone)
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.6), radius: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(.isHeader)
        .task(id: url) {
            guard let url else { logo = nil; return }
            let loaded = await ImageMemory.load(url, maxPixel: 800)
            isDark = loaded.map(Self.isNearBlack) ?? false
            logo = loaded
        }
    }

    /// Average brightness of the visible pixels, sampled small.
    private static func isNearBlack(_ image: UIImage) -> Bool {
        let side = 32
        guard let cg = image.cgImage,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return false }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var light = 0.0, coverage = 0.0
        // Premultiplied, so each channel is already weighted by how opaque the pixel is.
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            light += 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
            coverage += Double(pixels[i + 3]) / 255
        }
        return coverage > 0 && light / coverage < 64
    }
}

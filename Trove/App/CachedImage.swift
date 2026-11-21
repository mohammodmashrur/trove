import SwiftUI
import UIKit

/// A real image pipeline (Nuke/Kingfisher-grade prefetch+downsampling) is out
/// of scope for this pass -- this is the pragmatic middle ground: a shared
/// URLSession backed by a large disk+memory URLCache, so posters/backdrops
/// that reappear while scrolling don't refetch, without a new dependency.
/// SwiftUI's own `AsyncImage` has no way to plug in a custom URLSession, so
/// this loads manually and renders through `Image(uiImage:)`.
enum ImageLoading {
    /// Artwork addresses from add-ons are sometimes plain http. Connections are encrypted, so they are upgraded to https
    /// (almost every image host supports it); if one doesn't, its picture simply falls back to another source.
    static func secure(_ url: URL) -> URL {
        guard url.scheme == "http", var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.scheme = "https"
        return c.url ?? url
    }

    static let session: URLSession = {
        let cache = URLCache(memoryCapacity: 128 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024)
        let config = URLSessionConfiguration.default
        config.urlCache = cache
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()
}

/// Decoded images kept in memory, so a poster that comes back on screen paints on the first frame.
enum ImageMemory {
    // NSCache is thread-safe; Swift just can't see that.
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 192 * 1024 * 1024; return c }()
    static func key(_ url: URL, _ maxPixel: CGFloat) -> NSString { "\(url.absoluteString)@\(Int(maxPixel))" as NSString }
    static func get(_ url: URL?, _ maxPixel: CGFloat) -> UIImage? { url.flatMap { cache.object(forKey: key($0, maxPixel)) } }
    static func set(_ image: UIImage, _ url: URL, _ maxPixel: CGFloat) {
        cache.setObject(image, forKey: key(url, maxPixel), cost: Int(image.size.width * image.size.height * 4))
    }

    /// Loads (cache first), decodes and downsamples to `maxPixel` off the main thread, then remembers the result.
    static func load(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        if let hit = get(url, maxPixel) { return hit }
        // Retry a couple of times: many tiles load at once and a single timeout shouldn't leave a tile blank for good.
        var fetched: Data?
        for attempt in 0..<3 {
            if let (d, r) = try? await ImageLoading.session.data(from: ImageLoading.secure(url)), (r as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true {
                fetched = d; break
            }
            try? await Task.sleep(for: .milliseconds(600 * (attempt + 1)))
            if Task.isCancelled { return nil }
        }
        guard let data = fetched else { return nil }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return nil }
            let thumb: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                          kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, thumb as CFDictionary).map { UIImage(cgImage: $0) }
        }.value
        if let image { set(image, url, maxPixel) }
        return image
    }

    /// Warms the cache for images that are about to be shown.
    static func prefetch(_ urls: [URL?], maxPixel: CGFloat) {
        for u in urls.compactMap({ $0 }) { Task.detached(priority: .utility) { _ = await load(u, maxPixel: maxPixel) } }
    }
}

struct CachedImage<Placeholder: View>: View {
    let url: URL?
    /// Tried when `url` fails (e.g. a dead backdrop link but a working poster).
    var fallback: URL? = nil
    /// Longest side, in pixels, the image is decoded at. Tiles need far less than a full-screen hero.
    var maxPixel: CGFloat = 900
    /// IMDb id (tt…): when the given URLs are dead, the Metahub artwork for the same title is tried.
    var metaId: String? = nil
    /// Portrait posters and odd shapes are shown whole over a blurred copy of themselves, instead of being cropped to the frame.
    var smartFit = false
    /// Content-aware placement: where (fractions of the frame) the picture's subject should land, clear of any text.
    var subjectTarget: CGPoint? = nil
    var hiddenTop: CGFloat = 0.5
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var uiImage: UIImage?
    @State private var failed = false
    @State private var subject: CGRect?

    init(url: URL?, fallback: URL? = nil, maxPixel: CGFloat = 900, metaId: String? = nil, smartFit: Bool = false, subjectTarget: CGPoint? = nil, hiddenTop: CGFloat = 0.5, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url; self.fallback = fallback; self.metaId = metaId; self.smartFit = smartFit; self.subjectTarget = subjectTarget; self.hiddenTop = hiddenTop; self.maxPixel = maxPixel; self.placeholder = placeholder
        _uiImage = State(initialValue: ImageMemory.get(url, maxPixel))   // already decoded? paint immediately
    }

    /// Last resort for IMDb-keyed titles: Metahub's backdrop, then its poster.
    static func metahub(_ id: String?, maxPixel: CGFloat) async -> UIImage? {
        guard let id, id.hasPrefix("tt") else { return nil }
        for kind in ["background", "poster"] {
            if let u = URL(string: "https://images.metahub.space/\(kind)/medium/\(id)/img"),
               let img = await ImageMemory.load(u, maxPixel: maxPixel) { return img }
        }
        return nil
    }

    var body: some View {
        Group {
            if let uiImage {
                if smartFit { FittedArt(image: uiImage, subject: subject, target: subjectTarget, hiddenTop: hiddenTop).transition(.opacity) }
                else { Image(uiImage: uiImage).resizable().transition(.opacity) }
            } else if failed {
                // Every source for this image is dead: a quiet stand-in rather than a shimmer that never ends.
                Theme.surface.overlay(Image(systemName: "film").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.slate.opacity(0.6)))
            } else {
                placeholder()
            }
        }
        .animation(.easeOut(duration: 0.35), value: uiImage != nil)
        .task(id: url) {
            guard let url else { uiImage = nil; return }
            if let hit = ImageMemory.get(url, maxPixel) { uiImage = hit; return }
            uiImage = nil; failed = false; subject = nil
            var used: URL? = url
            if let image = await ImageMemory.load(url, maxPixel: maxPixel) { uiImage = image }
            else if let fallback, let image = await ImageMemory.load(fallback, maxPixel: maxPixel) { uiImage = image; used = fallback }
            else if let image = await Self.metahub(metaId, maxPixel: maxPixel) { uiImage = image; used = nil }
            else if !Task.isCancelled { failed = true }
            if subjectTarget != nil, let used, uiImage != nil, !Task.isCancelled { subject = await SubjectFinder.shared.subject(for: used) }
        }
    }
}


/// Artwork that fits its frame properly. Widescreen art (about 1.5 to 2.0 : 1) fills the frame; anything else,
/// such as a portrait poster, is shown whole in the middle over a soft blurred copy, so nothing important is cropped.
struct FittedArt: View {
    let image: UIImage
    /// Hero use: the whole poster sits on the right, clear of the title text on the left.
    var trailing = false
    /// Where the picture's subject is (0...1, top-left origin) and where it should end up; both set = content-aware.
    var subject: CGRect? = nil
    var target: CGPoint? = nil
    /// With no subject known: how much of the vertical crop is taken off the top (0.5 = centred, lower keeps more of the top).
    var hiddenTop: CGFloat = 0.5

    private var widescreen: Bool {
        let r = image.size.width / max(image.size.height, 1)
        return r >= 1.5 && r <= 2.0
    }

    /// How the widescreen picture sits in the frame: how much of its height is cropped off the top, and any scale/shift
    /// that steers the subject to the target.
    private func layout(in size: CGSize) -> (hidden: CGFloat, scale: CGFloat, dx: CGFloat, dy: CGFloat) {
        let W = size.width, H = size.height
        let fillH = W / (image.size.width / max(image.size.height, 1))   // the picture's height when its width fits the frame
        let overflow = max(0, fillH - H)                                  // how much a wide frame has to crop vertically
        var hidden = hiddenTop * overflow
        var sub = subject
        if let s = subject, let t = target, overflow > 0 {
            // Choose the crop window that puts the subject at the target height, so faces are never cut off the top.
            hidden = min(overflow, max(0, s.midY * fillH - t.y * H))
            sub = CGRect(x: s.minX, y: t.y - s.height / 2, width: s.width, height: s.height)   // vertical is handled by the crop
        }
        if let sub, let target {
            let tr = SubjectPlacement.transform(subject: sub, target: target)
            return (hidden, tr.scale, tr.dx, tr.dy)
        }
        return (hidden, 1, 0, 0)
    }

    var body: some View {
        GeometryReader { g in
            if widescreen {
                let L = layout(in: g.size)
                Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top)
                    .offset(y: -L.hidden)
                    .scaleEffect(L.scale).offset(x: L.dx * g.size.width, y: L.dy * g.size.height)
                    .animation(.easeInOut(duration: 0.7), value: L.scale)
                    .frame(width: g.size.width, height: g.size.height).clipped()
            } else {
                ZStack {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height)
                        .blur(radius: 24).overlay(Color.black.opacity(0.35)).clipped()
                    Image(uiImage: image).resizable().scaledToFit().frame(width: g.size.width, height: g.size.height)
                        .padding(.trailing, trailing ? g.size.width * 0.12 : 0)
                        .frame(width: g.size.width, height: g.size.height, alignment: trailing ? .trailing : .center)
                }
            }
        }
    }
}

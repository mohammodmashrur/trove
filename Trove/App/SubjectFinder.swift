import Foundation
import ImageIO
import Vision
import CoreGraphics

/// Finds where the subject of a picture is (faces first, otherwise the most eye-catching object), so the hero can
/// place the picture so that people and focal points sit clear of the title and buttons, instead of behind them.
/// Runs off the main thread on a small copy of the image and remembers each result.
actor SubjectFinder {
    static let shared = SubjectFinder()
    private var cache: [URL: CGRect?] = [:]

    /// Instant lookup: whether this picture has been analysed already, and what was found.
    func cachedSubject(for url: URL) -> (known: Bool, rect: CGRect?) {
        if let hit = cache[url] { return (true, hit) }
        return (false, nil)
    }

    /// The subject's bounding box, normalised to 0...1 with the origin at the top left, or nil if nothing stood out.
    func subject(for url: URL) async -> CGRect? {
        if let hit = cache[url] { return hit }
        guard let (data, _) = try? await ImageLoading.session.data(from: ImageLoading.secure(url)) else { return nil }
        let rect = Self.analyse(data)
        cache[url] = rect
        return rect
    }

    private static func union(_ rects: [CGRect]) -> CGRect? {
        guard var out = rects.first else { return nil }
        for r in rects.dropFirst() { out = out.union(r) }
        return out
    }

    private static func analyse(_ data: Data) -> CGRect? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary) else { return nil }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let faces = VNDetectFaceRectanglesRequest()
        let attention = VNGenerateAttentionBasedSaliencyImageRequest()
        try? handler.perform([faces, attention])

        // Faces win: the biggest few, with room around them for hair, shoulders and the rest of the person.
        let found = (faces.results ?? []).sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }.prefix(3)
        var box: CGRect?
        if !found.isEmpty {
            box = union(found.map(\.boundingBox))
            box = box.map { $0.insetBy(dx: -$0.width * 0.35, dy: -$0.height * 0.5) }
        } else if let salient = (attention.results?.first as? VNSaliencyImageObservation)?.salientObjects, !salient.isEmpty {
            box = union(salient.map(\.boundingBox))
        }
        guard let b = box?.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)), b.width > 0.02, b.height > 0.02 else { return nil }
        // Vision's origin is bottom-left; the screen's is top-left.
        return CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
    }
}

/// How to scale and nudge a widescreen picture so its subject lands on `target` (fractions of the frame), without ever
/// exposing an edge. Returns the scale and offsets as fractions of the frame's width and height.
enum SubjectPlacement {
    static func transform(subject: CGRect, target: CGPoint, maxScale: CGFloat = 1.32) -> (scale: CGFloat, dx: CGFloat, dy: CGFloat) {
        let cx = subject.midX, cy = subject.midY
        // Leave the picture alone when the subject is already about where we want it.
        guard abs(cx - target.x) > 0.07 || abs(cy - target.y) > 0.12 else { return (1, 0, 0) }
        var s: CGFloat = 1
        while s <= maxScale {
            let dx = target.x - 0.5 - (cx - 0.5) * s
            let dy = target.y - 0.5 - (cy - 0.5) * s
            let room = (s - 1) / 2
            if abs(dx) <= room && abs(dy) <= room { return (s, dx, dy) }
            s += 0.02
        }
        // Not enough room even at the largest zoom: go as far as the edges allow.
        let room = (maxScale - 1) / 2
        let dx = max(-room, min(room, target.x - 0.5 - (cx - 0.5) * maxScale))
        let dy = max(-room, min(room, target.y - 0.5 - (cy - 0.5) * maxScale))
        return (maxScale, dx, dy)
    }
}

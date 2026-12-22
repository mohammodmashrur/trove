import SwiftUI
import UIKit
import ImageIO

struct TitleTint: Sendable, Equatable {
    var tint: Color
    var deep: Color
    /// Brightness (0...1) of the artwork's left-middle region, where hero copy is drawn.
    var leftLuma: Double = 0.2
    /// A vivid colour pulled from the artwork: buttons, highlights and glow follow it.
    var accent: Color = Theme.rose
    static let fallback = TitleTint(tint: Color(hex: 0x1B3440), deep: Color(hex: 0x101B22))
}

/// Spec §2: sample the darkest 25% of the artwork's pixels, raise lightness to
/// ~L18, clamp chroma so it never reads as a colour cast. Runs off the main
/// thread and is cached per URL -- never sampled during a focus change.
actor TintExtractor {
    static let shared = TintExtractor()
    private var cache: [URL: TitleTint] = [:]

    func tint(for url: URL) async -> TitleTint {
        if let hit = cache[url] { return hit }
        guard let (data, _) = try? await ImageLoading.session.data(from: ImageLoading.secure(url)),
              let result = Self.compute(data) else { return .fallback }
        cache[url] = result
        return result
    }

    private static func compute(_ data: Data) -> TitleTint? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary) else { return nil }
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var samples: [(l: Double, r: Double, g: Double, b: Double)] = []
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            samples.append((0.2126 * r + 0.7152 * g + 0.0722 * b, r, g, b))
        }
        guard !samples.isEmpty else { return nil }
        // Average brightness over the left ~42% x middle 60%: that is where the title and blurb land.
        var lSum = 0.0, lN = 0.0
        for y in Int(Double(h) * 0.2)..<max(Int(Double(h) * 0.8), Int(Double(h) * 0.2) + 1) {
            for x in 0..<max(1, Int(Double(w) * 0.42)) {
                let i = (y * w + x) * 4
                lSum += 0.2126 * Double(px[i]) / 255 + 0.7152 * Double(px[i + 1]) / 255 + 0.0722 * Double(px[i + 2]) / 255
                lN += 1
            }
        }
        let leftLuma = lN > 0 ? lSum / lN : 0.2
        let dark = samples.sorted { $0.l < $1.l }.prefix(max(1, samples.count / 4))
        let n = Double(dark.count)
        let r = dark.reduce(0) { $0 + $1.r } / n, g = dark.reduce(0) { $0 + $1.g } / n, b = dark.reduce(0) { $0 + $1.b } / n
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        let s = min(sat, 0.45)
        let tint = UIColor(hue: hue, saturation: s, brightness: 0.22, alpha: 1)
        let deep = UIColor(hue: hue, saturation: s, brightness: 0.22 * 0.55, alpha: 1)
        // Accent: the artwork's dominant *vivid* hue. A 24-bin hue histogram (weighted by saturation x brightness)
        // finds the strongest colour family, so opposing hues (orange sky + teal sea) never average into mud.
        let bins = 24
        var weight = [Double](repeating: 0, count: bins), satSum = [Double](repeating: 0, count: bins)
        var vividTotal = 0.0, colourful = 0.0
        for s in samples {
            var h: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
            UIColor(red: s.r, green: s.g, blue: s.b, alpha: 1).getHue(&h, saturation: &sa, brightness: &br, alpha: &al)
            guard sa > 0.3, br > 0.35 else { continue }
            // Cubed saturation: a small, punchy splash of colour beats a large area of skin, sand or haze.
            let wgt = Double(sa * sa * sa * br * br)
            colourful += Double(sa * br)
            let k = min(bins - 1, Int(Double(h) * Double(bins)))
            weight[k] += wgt; satSum[k] += wgt * Double(sa); vividTotal += wgt
        }
        var accent = Theme.rose
        if colourful / Double(samples.count) > 0.012 {   // monochrome / muted posters keep the house accent
            // Smooth over neighbouring bins, take the peak, then average hue + saturation around it.
            let smooth = (0..<bins).map { weight[($0 + bins - 1) % bins] + weight[$0] * 2 + weight[($0 + 1) % bins] }
            let peak = smooth.indices.max { smooth[$0] < smooth[$1] } ?? 0
            var vx = 0.0, vy = 0.0, ws = 0.0, sw = 0.0
            for d in -1...1 {
                let k = (peak + d + bins) % bins
                let hue = (Double(k) + 0.5) / Double(bins) * 2 * .pi
                vx += cos(hue) * weight[k]; vy += sin(hue) * weight[k]; ws += satSum[k]; sw += weight[k]
            }
            var ah = atan2(vy, vx) / (2 * .pi); if ah < 0 { ah += 1 }
            // Always pushed close to full colour: buttons in the artwork's literal shade come out tan and dull.
            let sat = min(0.96, max(0.88, sw > 0 ? ws / sw + 0.2 : 0.9))
            accent = Color(UIColor(hue: CGFloat(ah), saturation: CGFloat(sat), brightness: 1.0, alpha: 1))
        }
        if accent == Theme.rose {
            // Muted or near-monochrome art: take the overall tint if there is one, otherwise a cool silver that suits grey.
            let avg = UIColor(red: samples.reduce(0) { $0 + $1.r } / Double(samples.count), green: samples.reduce(0) { $0 + $1.g } / Double(samples.count),
                              blue: samples.reduce(0) { $0 + $1.b } / Double(samples.count), alpha: 1)
            var h: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
            avg.getHue(&h, saturation: &sa, brightness: &br, alpha: &al)
            accent = sa > 0.08 ? Color(UIColor(hue: h, saturation: 0.85, brightness: 1.0, alpha: 1)) : Color(hex: 0xDDE3F0)
        }
        return TitleTint(tint: Color(tint), deep: Color(deep), leftLuma: leftLuma, accent: accent)
    }
}

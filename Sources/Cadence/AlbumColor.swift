import AppKit

/// Picks the most vivid colour in an album cover, adjusted so it stays
/// readable as lyric text. Returns nil for black-and-white covers.
enum AlbumColor {
    static func vivid(from image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = 32
        var px = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(data: &px, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Group pixels into 12 hue buckets, weighting colourful bright pixels most.
        struct Bucket { var score = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let c = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            let s = Double(c.saturationComponent), v = Double(c.brightnessComponent)
            guard s > 0.25, v > 0.3 else { continue }
            let w = s * s * v
            let k = Int(c.hueComponent * 12) % 12
            buckets[k].score += w
            buckets[k].r += r * w; buckets[k].g += g * w; buckets[k].b += b * w
        }
        guard let best = buckets.max(by: { $0.score < $1.score }),
              best.score > Double(size * size) * 0.01 else { return nil }   // too little colour
        let avg = NSColor(srgbRed: best.r / best.score, green: best.g / best.score,
                          blue: best.b / best.score, alpha: 1)
        return NSColor(hue: avg.hueComponent,
                       saturation: min(max(avg.saturationComponent * 1.15, 0.55), 0.85),
                       brightness: max(avg.brightnessComponent, 0.95),
                       alpha: 1)
    }
}

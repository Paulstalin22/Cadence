import SwiftUI

/// Full-screen moving album art behind the lyrics.
///  - cover: the artwork fills the landscape screen and slowly pans and zooms.
///  - flow:  soft blobs of the artwork's colours drift and turn, like a living gradient.
struct AlbumBackdrop: View {
    let art: NSImage
    let mode: Settings.Backdrop

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                ZStack {
                    Color.black
                    switch mode {
                    case .cover, .off: cover(t, geo.size)
                    case .flow: flow(t, geo.size)
                    }
                    // Keep the lyrics readable: darken, more at the edges.
                    Color.black.opacity(mode == .flow ? 0.25 : 0.48)
                    RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center,
                                   startRadius: geo.size.height * 0.25, endRadius: geo.size.width * 0.75)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
    }

    /// Artwork cropped to fill the screen, drifting like a slow camera move.
    private func cover(_ t: Double, _ size: CGSize) -> some View {
        Image(nsImage: art)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .scaleEffect(1.18 + 0.07 * sin(t / 19))
            .offset(x: size.width * 0.035 * sin(t / 23), y: size.height * 0.05 * cos(t / 29))
            .blur(radius: 1.5)   // hides upscaling of a 640-pixel cover on a large screen
    }

    /// Three huge, soft copies of the artwork turning at different speeds.
    private func flow(_ t: Double, _ size: CGSize) -> some View {
        let side = max(size.width, size.height) * 1.3
        return ZStack {
            ForEach(0..<3, id: \.self) { k in
                let speed = [1.0, -0.7, 0.45][k]
                Image(nsImage: art)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(t * 4 * speed + Double(k) * 120))
                    .offset(x: size.width * 0.25 * cos(t / (13 + Double(k) * 5) + Double(k) * 2),
                            y: size.height * 0.25 * sin(t / (17 + Double(k) * 4) + Double(k)))
                    .opacity(k == 0 ? 1 : 0.6)
                    .blendMode(k == 0 ? .normal : .screen)
            }
        }
        .blur(radius: 70)
        .saturation(1.3)
    }
}

extension NSImage {
    /// A small copy, so the flowing background can blur it cheaply.
    func shrunk(to px: CGFloat) -> NSImage {
        let out = NSImage(size: NSSize(width: px, height: px))
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        out.unlockFocus()
        return out
    }
}

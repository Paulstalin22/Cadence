import SwiftUI

/// Cadence's icon: a small constellation of lit stars on a dusk gradient.
struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.10, blue: 0.30), Color(red: 0.52, green: 0.18, blue: 0.36)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
            Canvas { ctx, size in
                let o = CGPoint(x: 100, y: 100)   // inside the rounded square
                for k in 0..<26 {
                    let p = CGPoint(x: o.x + 60 + noise(k, 5) * 700, y: o.y + 60 + noise(k, 9) * 700)
                    let r = 3 + noise(k, 2) * 4
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.35)))
                }
                let pts = [CGPoint(x: 250, y: 660), CGPoint(x: 400, y: 520), CGPoint(x: 560, y: 590), CGPoint(x: 770, y: 360)]
                let orange = Color(red: 1, green: 0.6, blue: 0.3)
                var line = Path()
                line.addLines(pts)
                ctx.stroke(line, with: .color(orange.opacity(0.85)), style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
                for (k, p) in pts.enumerated() {
                    let r: CGFloat = k == pts.count - 1 ? 52 : 34
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 2.2, y: p.y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                             with: .color(orange.opacity(0.18)))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(orange))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.45, y: p.y - r * 0.45, width: r * 0.9, height: r * 0.9)),
                             with: .color(.white.opacity(0.9)))
                }
            }
            .frame(width: 1024, height: 1024)
        }
        .frame(width: 1024, height: 1024)
    }

    /// Writes the icon as a 1024-pixel PNG (used by build.sh to make the .icns).
    @MainActor static func write(to path: String) {
        let r = ImageRenderer(content: AppIconView())
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

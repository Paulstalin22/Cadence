import SwiftUI

/// `Cadence --render-styles <folder>` draws every style to a PNG using sample
/// lyrics, so styles can be checked without music or an unlocked screen.
@MainActor
enum RenderTest {
    /// `--render-backdrop <image> <folder>`: Stars lyrics over each background, at a laptop's landscape size.
    static func backdrops(image: String, to folder: String) {
        guard let art = NSImage(contentsOfFile: image) else { return }
        let lines = LRCParser.parse("[00:01.00]I have been running through the city lights all night long and I still cannot find my way back home to you\n[00:09.00]Dance with me", duration: 12)
        for mode in [Settings.Backdrop.cover, .flow] {
            let view = ZStack {
                AlbumBackdrop(art: mode == .flow ? art.shrunk(to: 64) : art, mode: mode)
                LyricsBlock(lines: lines, time: 6.5, style: .stars, typeface: .rounded, fontSize: 36,
                            accent: AlbumColor.vivid(from: art) ?? .white)
                    .frame(maxWidth: 1512 * 0.94)
            }
            .frame(width: 1512, height: 982)
            save(view, to: URL(fileURLWithPath: folder).appendingPathComponent("backdrop-\(mode.rawValue).png"))
        }
    }

    private static func save(_ view: some View, to url: URL) {
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }

    static func moods(to folder: String) {
        let samples: [(String, String)] = [
            ("love", "Hold me close baby I love you"), ("heartbreak", "Now I'm alone and crying broken"),
            ("longing", "I miss you every night I wish you'd call"), ("hype", "Turn it up we dance at the party"),
            ("chill", "Slow ride under the city lights"), ("angry", "I hate the lies you burn it down"),
            ("hopeful", "Rise up and fly into the sun"), ("neutral", "Walking down the street today"),
        ]
        let accent = NSColor(red: 0.95, green: 0.51, blue: 0.24, alpha: 1)
        for (name, text) in samples {
            let lines = LRCParser.parse("[00:01.00]\(text)\n[00:09.00]Next line here", duration: 12)
            let view = ZStack {
                MoodAtmosphere(lines: lines, time: 3.2, accent: accent)
                LyricsBlock(lines: lines, time: 3.2, style: name == "love" ? .terminal : .web, typeface: .rounded, fontSize: 36, accent: accent,
                            title: "Save Your Tears", artist: "The Weeknd")
                    .frame(maxWidth: 1512 * 0.94)
            }
            .frame(width: 1512, height: 982)
            .background(LinearGradient(colors: [Color(red: 0.12, green: 0.14, blue: 0.22), Color(red: 0.32, green: 0.2, blue: 0.24)],
                                       startPoint: .top, endPoint: .bottom))
            save(view, to: URL(fileURLWithPath: folder).appendingPathComponent("mood-\(name).png"))
        }
    }

    static func run(to folder: String) {
        let lrc = """
        [00:01.00]Under the city lights we run tonight
        [00:05.00]Hold my hand and never let it go
        [00:09.00]Every star is burning just for you
        [00:13.00]Dance with me until the sun comes home
        [00:17.00]Love is louder than the rain
        """
        let lines = LRCParser.parse(lrc, duration: 22)
        let accent = NSColor(red: 0.95, green: 0.51, blue: 0.24, alpha: 1)
        for style in Settings.Style.allCases {
            let view = LyricsBlock(lines: lines, time: 11.0, style: style, typeface: .rounded, fontSize: 36, accent: accent,
                                   title: "Save Your Tears", artist: "The Weeknd")
                .frame(width: 1512, height: 640)
                .background(LinearGradient(colors: [Color(red: 0.12, green: 0.14, blue: 0.22), Color(red: 0.32, green: 0.2, blue: 0.24)],
                                           startPoint: .top, endPoint: .bottom))
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: view)
            r.scale = 1
            guard let img = r.nsImage, let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(style.rawValue).png"))
        }
    }
}

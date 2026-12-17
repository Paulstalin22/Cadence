import SwiftUI

/// The feeling of a lyric line, guessed from its words.
enum Mood: String, CaseIterable {
    case love, heartbreak, longing, hype, chill, angry, hopeful, neutral

    var label: String {
        switch self {
        case .love: return "in love"
        case .heartbreak: return "heartbroken"
        case .longing: return "missing you"
        case .hype: return "hyped"
        case .chill: return "chilling"
        case .angry: return "fired up"
        case .hopeful: return "dreaming"
        case .neutral: return "vibing"
        }
    }

    var emoji: String {
        switch self {
        case .love: return "❤️"
        case .heartbreak: return "💔"
        case .longing: return "🥺"
        case .hype: return "🔥"
        case .chill: return "🌙"
        case .angry: return "😤"
        case .hopeful: return "✨"
        case .neutral: return "🎧"
        }
    }

    var symbol: String {
        switch self {
        case .love: return "heart.fill"
        case .heartbreak: return "heart.slash.fill"
        case .longing: return "hourglass"
        case .hype: return "flame.fill"
        case .chill: return "moon.stars.fill"
        case .angry: return "bolt.fill"
        case .hopeful: return "sparkles"
        case .neutral: return "music.mic"
        }
    }

    /// How the Terminal style writes a line: `call(extra"lyric")`.
    var code: (call: String, extra: String) {
        switch self {
        case .love: return ("love.confess", "")
        case .heartbreak: return ("heart.ache", "")
        case .longing: return ("miss", "you, ")
        case .hype: return ("party.turnUp", "")
        case .chill: return ("night.drift", "")
        case .angry: return ("throw Rage", "")
        case .hopeful: return ("dream.chase", "")
        case .neutral: return ("sing", "")
        }
    }

    private static let words: [Mood: [String]] = [
        .love: ["love", "lover", "loving", "loved", "kiss", "kisses", "baby", "babe", "darling", "honey", "heart",
                "hold", "touch", "together", "mine", "sweet", "beautiful", "adore", "crush", "forever", "lips", "yours"],
        .heartbreak: ["cry", "crying", "cried", "tears", "tear", "broken", "break", "breaking", "goodbye", "alone", "lonely",
                      "hurt", "hurts", "pain", "sorry", "lost", "sad", "gone", "leave", "leaving", "left", "lie", "lies",
                      "apart", "empty", "regret", "bleed", "scars", "save"],
        .longing: ["miss", "missing", "remember", "wish", "waiting", "wait", "far", "someday", "again", "memories",
                   "yesterday", "used", "home", "call", "return", "anymore", "still"],
        .hype: ["party", "dance", "dancing", "jump", "loud", "wild", "club", "drink", "drinks", "crazy", "money", "fire",
                "lit", "shake", "move", "bounce", "rich", "celebrate", "turn", "run", "faster", "go"],
        .chill: ["night", "tonight", "moon", "sleep", "slow", "easy", "ride", "drive", "calm", "breathe", "sky",
                 "stars", "star", "lights", "city", "ocean", "waves", "midnight", "late", "float"],
        .angry: ["hate", "fight", "war", "kill", "mad", "rage", "gun", "blood", "scream", "damn", "enemy", "revenge",
                 "devil", "burn", "burning", "fuck", "shit", "done", "liar"],
        .hopeful: ["dream", "dreams", "hope", "sun", "sunshine", "light", "rise", "fly", "free", "smile", "happy",
                   "alive", "believe", "shine", "gold", "wonder", "tomorrow", "better", "heaven", "high"],
    ]
    private static let lookup: [String: Mood] = {
        var m: [String: Mood] = [:]
        for (mood, list) in words { for w in list { m[w] = mood } }
        return m
    }()

    /// The strongest feeling in a piece of text, or neutral.
    nonisolated(unsafe) private static var lineCache: [String: Mood] = [:]
    static func of(_ text: String) -> Mood {
        if let m = lineCache[text] { return m }
        let m = score(text)
        if lineCache.count > 400 { lineCache.removeAll() }
        lineCache[text] = m
        return m
    }

    private static func score(_ text: String) -> Mood {
        var score: [Mood: Int] = [:]
        for w in text.split(whereSeparator: { !$0.isLetter && $0 != "'" }) {
            if let m = lookup[w.lowercased()] { score[m, default: 0] += 1 }
        }
        return score.max { a, b in a.value != b.value ? a.value < b.value : a.key.order > b.key.order }?.key ?? .neutral
    }

    private var order: Int { Mood.allCases.firstIndex(of: self)! }

    /// The feeling of a whole song, worked out once per lyric sheet.
    @MainActor private static var songCache: [String: Mood] = [:]
    @MainActor static func song(_ lines: [LyricLine]) -> Mood {
        let key = "\(lines.count)|\(lines.first?.text ?? "")|\(lines.last?.text ?? "")"
        if let m = songCache[key] { return m }
        let m = of(lines.map(\.text).joined(separator: " "))
        if songCache.count > 50 { songCache.removeAll() }
        songCache[key] = m
        return m
    }
}

// MARK: - Mood effects: the whole screen reacts to how the song feels

struct MoodAtmosphere: View {
    let lines: [LyricLine]
    let time: Double
    let accent: NSColor
    var strength: Double = 1
    var tag = true
    var forced: Mood? = nil      // the window's "try a mood" preview

    var body: some View {
        let i = lines.lastIndex { $0.start <= time } ?? -1
        let own = lines.indices.contains(i) ? Mood.of(lines[i].text) : .neutral
        let mood = forced ?? (own != .neutral ? own : Mood.song(lines))
        // A beat on every sung word: 1 at the start of a word, fading to 0.
        let pulse: Double = {
            guard lines.indices.contains(i), let w = lines[i].words.last(where: { $0.start <= time }) else { return 0 }
            return 1 - max(0, min(1, (time - w.start) / max(w.end - w.start, 0.05)))
        }()
        ZStack {
            Canvas { ctx, size in
                var effects = ctx
                effects.opacity = strength
                let painter = MoodPainter(t: time, pulse: pulse, accent: Color(nsColor: accent), size: size)
                painter.paint(&effects, mood)
                if tag { painter.chip(&ctx, mood) }
            }
            .id(mood)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 1.4), value: mood)
        .allowsHitTesting(false)
    }
}

private struct MoodPainter {
    let t: Double
    let pulse: Double
    let accent: Color
    let size: CGSize
    var W: CGFloat { size.width }
    var H: CGFloat { size.height }

    func paint(_ ctx: inout GraphicsContext, _ mood: Mood) {
        switch mood {
        case .love: love(&ctx)
        case .heartbreak: rain(&ctx)
        case .longing: haze(&ctx)
        case .hype: club(&ctx)
        case .chill: fireflies(&ctx)
        case .angry: embers(&ctx)
        case .hopeful: sunrise(&ctx)
        case .neutral: wave(&ctx)
        }
    }

    // A small tag near the bottom saying what the song feels like.
    func chip(_ ctx: inout GraphicsContext, _ mood: Mood) {
        let label = Text("\(mood.emoji)  \(mood.label)")
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.8))
        let r = ctx.resolve(label)
        let s = r.measure(in: size)
        let box = CGRect(x: W / 2 - s.width / 2 - 14, y: H - 120, width: s.width + 28, height: s.height + 12)
        ctx.fill(Path(roundedRect: box, cornerRadius: box.height / 2), with: .color(.black.opacity(0.28)))
        ctx.draw(r, at: CGPoint(x: box.midX, y: box.midY))
    }

    /// Something drifting upward forever: 0…1 through its trip.
    private func rise(_ k: Int, speed: Double) -> Double {
        fmod(noise(k, 2) + t * speed * (0.6 + 0.8 * noise(k, 1)), 1)
    }

    private func glow(_ ctx: inout GraphicsContext, at p: CGPoint, radius: CGFloat, color: Color, _ alpha: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)),
                 with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(0)]),
                                       center: p, startRadius: 0, endRadius: radius))
    }

    private func symbol(_ ctx: inout GraphicsContext, _ name: String, at p: CGPoint, size s: CGFloat, color: Color, _ alpha: Double, angle: Double = 0) {
        var g = ctx
        g.opacity = max(0, min(1, alpha))
        g.translateBy(x: p.x, y: p.y)
        g.rotate(by: .radians(angle))
        var img = g.resolve(Image(systemName: name))
        img.shading = .color(color)
        g.draw(img, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
    }

    // Love: hearts float up through a warm glow that swells with every word.
    private func love(_ ctx: inout GraphicsContext) {
        let pink = Color(red: 1, green: 0.42, blue: 0.6)
        glow(&ctx, at: CGPoint(x: W / 2, y: H * 1.05), radius: H * (0.75 + 0.05 * pulse), color: pink, 0.22 + 0.08 * pulse)
        for k in 0..<26 {
            let ph = rise(k, speed: 0.05)
            let p = CGPoint(x: W * noise(k, 3) + sin(t * 0.7 + Double(k)) * 30, y: H * (1.08 - ph * 1.2))
            let s = 14 + 30 * noise(k, 4)
            let fade = min(ph * 4, 1) * (1 - ph)
            symbol(&ctx, "heart.fill", at: p, size: s, color: k % 3 == 0 ? accent : pink, (0.25 + 0.35 * noise(k, 5)) * fade,
                   angle: sin(t + Double(k)) * 0.25)
        }
    }

    // Heartbreak: cold rain on the glass.
    private func rain(_ ctx: inout GraphicsContext) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.25, green: 0.35, blue: 0.6).opacity(0.16)))
        var streaks = Path()
        for k in 0..<110 {
            let ph = fmod(noise(k, 2) + t * (0.9 + 0.6 * noise(k, 1)), 1)
            let x = W * noise(k, 3) - ph * 60, y = H * (ph * 1.2 - 0.1)
            let len = 30 + 40 * noise(k, 4)
            streaks.move(to: CGPoint(x: x, y: y))
            streaks.addLine(to: CGPoint(x: x - len * 0.18, y: y + len))
        }
        ctx.stroke(streaks, with: .color(.white.opacity(0.16)), lineWidth: 1.4)
        // Drops sliding down the glass.
        for k in 0..<14 {
            let ph = fmod(noise(k, 6) + t * 0.04 * (0.5 + noise(k, 7)), 1)
            let p = CGPoint(x: W * noise(k, 8), y: H * ph)
            let r = 3 + 5 * noise(k, 9)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 1.3, width: r * 2, height: r * 2.6)),
                     with: .color(.white.opacity(0.18)))
        }
    }

    // Longing: slow mist and dust drifting past, like a memory.
    private func haze(_ ctx: inout GraphicsContext) {
        for k in 0..<3 {
            let x = W * (0.5 + 0.45 * sin(t * 0.05 + Double(k) * 2.1))
            let y = H * (0.3 + 0.25 * Double(k))
            glow(&ctx, at: CGPoint(x: x, y: y), radius: W * 0.35, color: Color(red: 0.75, green: 0.75, blue: 0.9), 0.12)
        }
        for k in 0..<45 {
            let ph = fmod(noise(k, 2) + t * 0.012 * (0.5 + noise(k, 1)), 1)
            let p = CGPoint(x: W * (ph * 1.2 - 0.1), y: H * noise(k, 3) + sin(t * 0.4 + Double(k)) * 18)
            let r = 1.5 + 3 * noise(k, 4)
            glow(&ctx, at: p, radius: r * 3, color: .white, 0.35 * (0.5 + 0.5 * sin(t + Double(k))))
        }
    }

    // Hype: club lights sweeping from below, flashing on the beat, with confetti.
    private func club(_ ctx: inout GraphicsContext) {
        let colours = [accent, Color(red: 0.4, green: 0.5, blue: 1), Color(red: 1, green: 0.3, blue: 0.7), Color(red: 0.3, green: 0.95, blue: 0.8)]
        for k in 0..<6 {
            let base = CGPoint(x: W * (0.1 + 0.16 * Double(k)), y: H + 20)
            let a = -Double.pi / 2 + sin(t * (0.6 + 0.15 * Double(k)) + Double(k)) * 0.55
            let len = H * 1.3, spread = 0.07
            var beam = Path()
            beam.move(to: base)
            beam.addLine(to: CGPoint(x: base.x + cos(a - spread) * len, y: base.y + sin(a - spread) * len))
            beam.addLine(to: CGPoint(x: base.x + cos(a + spread) * len, y: base.y + sin(a + spread) * len))
            beam.closeSubpath()
            let c = colours[k % colours.count]
            ctx.fill(beam, with: .linearGradient(Gradient(colors: [c.opacity(0.12 + 0.16 * pulse), c.opacity(0)]),
                                                 startPoint: base, endPoint: CGPoint(x: base.x + cos(a) * len, y: base.y + sin(a) * len)))
        }
        for k in 0..<40 {
            let ph = fmod(noise(k, 2) + t * 0.12 * (0.6 + noise(k, 1)), 1)
            let p = CGPoint(x: W * noise(k, 3) + sin(t * 2 + Double(k)) * 20, y: H * (ph * 1.1 - 0.05))
            var g = ctx
            g.translateBy(x: p.x, y: p.y)
            g.rotate(by: .radians(t * 3 * (noise(k, 4) - 0.5) * 4))
            g.fill(Path(CGRect(x: -5, y: -2.5, width: 10, height: 5)), with: .color(colours[k % colours.count].opacity(0.55)))
        }
    }

    // Chill: fireflies wandering under a soft moon glow.
    private func fireflies(_ ctx: inout GraphicsContext) {
        glow(&ctx, at: CGPoint(x: W * 0.82, y: H * 0.12), radius: H * 0.45, color: Color(red: 0.7, green: 0.8, blue: 1), 0.16)
        for k in 0..<34 {
            let p = CGPoint(x: W * noise(k, 3) + sin(t * 0.3 * (0.5 + noise(k, 1)) + Double(k)) * 60,
                            y: H * noise(k, 4) + cos(t * 0.25 * (0.5 + noise(k, 2)) + Double(k) * 1.7) * 40)
            let tw = 0.5 + 0.5 * sin(t * (1 + noise(k, 5) * 2) + Double(k) * 3)
            glow(&ctx, at: p, radius: 16, color: Color(red: 1, green: 0.92, blue: 0.55), 0.55 * tw)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)),
                     with: .color(Color(red: 1, green: 0.97, blue: 0.8).opacity(0.9 * tw)))
        }
    }

    // Angry: embers rising and a red edge that flares on every word.
    private func embers(_ ctx: inout GraphicsContext) {
        let red = Color(red: 1, green: 0.25, blue: 0.1)
        let edge = 0.18 + 0.2 * pulse
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [.clear, .clear, red.opacity(edge)]),
                                       center: CGPoint(x: W / 2, y: H / 2), startRadius: 0, endRadius: max(W, H) * 0.65))
        for k in 0..<50 {
            let ph = rise(k, speed: 0.09)
            let p = CGPoint(x: W * noise(k, 3) + sin(t * 1.5 + Double(k)) * 25, y: H * (1.05 - ph * 1.1))
            let flick = 0.5 + 0.5 * sin(t * 9 + Double(k) * 2)
            let c = Color(red: 1, green: 0.45 + 0.35 * noise(k, 4), blue: 0.1)
            glow(&ctx, at: p, radius: 7, color: c, 0.7 * (1 - ph) * flick)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(c.opacity((1 - ph) * flick)))
        }
    }

    // Hopeful: slow golden rays from above and twinkling light.
    private func sunrise(_ ctx: inout GraphicsContext) {
        let gold = Color(red: 1, green: 0.85, blue: 0.45)
        let src = CGPoint(x: W / 2, y: -H * 0.15)
        glow(&ctx, at: src, radius: H * 0.8, color: gold, 0.22 + 0.06 * pulse)
        for k in 0..<12 {
            let a = Double.pi / 2 + (Double(k) - 5.5) * 0.14 + sin(t * 0.12) * 0.05
            let len = H * 1.4, spread = 0.025 + 0.02 * noise(k, 1)
            var ray = Path()
            ray.move(to: src)
            ray.addLine(to: CGPoint(x: src.x + cos(a - spread) * len, y: src.y + sin(a - spread) * len))
            ray.addLine(to: CGPoint(x: src.x + cos(a + spread) * len, y: src.y + sin(a + spread) * len))
            ray.closeSubpath()
            let alpha = 0.06 + 0.06 * (0.5 + 0.5 * sin(t * 0.7 + Double(k) * 1.3))
            ctx.fill(ray, with: .linearGradient(Gradient(colors: [gold.opacity(alpha), gold.opacity(0)]),
                                                startPoint: src, endPoint: CGPoint(x: src.x + cos(a) * len, y: src.y + sin(a) * len)))
        }
        for k in 0..<22 {
            let p = CGPoint(x: W * noise(k, 3), y: H * noise(k, 4))
            let tw = max(0, sin(t * (0.8 + noise(k, 5)) + Double(k) * 2))
            symbol(&ctx, "sparkle", at: p, size: 10 + 16 * noise(k, 6), color: gold, 0.7 * tw)
        }
    }

    // Vibing: a sound wave along the bottom that moves with the singing.
    private func wave(_ ctx: inout GraphicsContext) {
        for layer in 0..<3 {
            var p = Path()
            let amp = H * (0.025 + 0.03 * pulse) * (1 - 0.25 * Double(layer))
            let baseY = H * (0.86 + 0.025 * Double(layer))
            for x in stride(from: 0, through: W, by: 6) {
                let u = Double(x / W)
                let y = baseY + amp * (sin(u * 9 + t * 1.6 + Double(layer)) + 0.5 * sin(u * 23 - t * 2.3)) * sin(u * .pi)
                if x == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(p, with: .color(accent.opacity(0.35 - 0.1 * Double(layer))), lineWidth: 2.5)
        }
    }
}

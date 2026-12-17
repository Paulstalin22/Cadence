import SwiftUI

/// Everything a style needs to draw one moment of the song.
struct StyleContext {
    let lines: [LyricLine]
    let i: Int                 // current line, -1 before the first
    let time: Double
    let fontSize: CGFloat
    let accent: NSColor
    let typeface: Settings.Typeface
    var ink: NSColor = .white
    var soft: NSColor = .white
    var title: String? = nil
    var artist: String? = nil

    /// A line's own feeling, or neutral.
    func ownMood(_ j: Int) -> Mood { line(j).map { Mood.of($0.text) } ?? .neutral }
    /// A line's feeling, falling back to the song's when the line gives no clue.
    @MainActor func mood(_ j: Int) -> Mood {
        let own = ownMood(j)
        return own != .neutral ? own : Mood.song(lines)
    }

    var inkColor: Color { Color(nsColor: ink) }
    var softColor: Color { Color(nsColor: soft) }
    var accentColor: Color { Color(nsColor: accent) }
    var line: LyricLine? { lines.indices.contains(i) ? lines[i] : nil }
    func line(_ j: Int) -> LyricLine? { lines.indices.contains(j) ? lines[j] : nil }

    func progress(_ w: LyricWord) -> Double {
        max(0, min(1, (time - w.start) / max(w.end - w.start, 0.05)))
    }
    /// Index of the word being sung in the current line.
    var wordIndex: Int? { line?.words.lastIndex(where: { $0.start <= time }) }

    func font(_ scale: CGFloat, _ weight: Font.Weight) -> Font {
        typeface.font(size: fontSize * scale, weight: weight)
    }

    func highlighted(_ line: LyricLine, dim: NSColor, lit: NSColor? = nil) -> AttributedString {
        let lit = lit ?? accent
        var out = AttributedString()
        for w in line.words {
            var piece = AttributedString(w.text)
            piece.foregroundColor = Color(nsColor: dim.blended(withFraction: progress(w), of: lit) ?? lit)
            out += piece
        }
        return out
    }

    static func clean(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
    }
}

/// Deterministic 0..<1 noise so layouts stay put for a given line.
func noise(_ a: Int, _ b: Int) -> Double {
    var x = UInt64(bitPattern: Int64((a &* 73_856_093) ^ (b &* 19_349_663))) &+ 0x9E37_79B9_7F4A_7C15
    x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
    x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
    x ^= x >> 31
    return Double(x % 10_000) / 10_000
}

// MARK: - Lens: three words, the middle one magnified

struct LensStyle: View {
    let c: StyleContext
    var body: some View {
        let words = c.line?.words ?? []
        let w = c.wordIndex
        let word = { (k: Int) -> String in
            words.indices.contains(k) ? words[k].text.trimmingCharacters(in: .whitespaces) : " "
        }
        VStack(spacing: -c.fontSize * 0.15) {
            Text(word((w ?? 0) - 1))
                .font(c.font(1.0, .bold)).foregroundStyle(c.softColor.opacity(0.5))
                .scaleEffect(x: 0.85, y: 0.7)
            Text(w == nil ? "♪" : word(w!))
                .font(c.font(2.3, .black)).foregroundStyle(c.accentColor)
                .scaleEffect(x: 1.18, y: 1.0)
                .id("\(c.i)-\(w ?? -1)")
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            Text(word((w ?? -1) + 1))
                .font(c.font(1.0, .bold)).foregroundStyle(c.softColor.opacity(0.5))
                .scaleEffect(x: 0.85, y: 0.7)
        }
        .lineLimit(1)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: w)
        .modifier(Outline(on: true))
    }
}

// MARK: - Drift: words land on a wall that slowly turns in 3D

struct DriftStyle: View {
    let c: StyleContext
    var body: some View {
        Group {
            if let line = c.line, !line.words.isEmpty {
                Text(c.highlighted(line, dim: .clear, lit: c.ink))
            } else {
                Text("♪").foregroundStyle(c.accentColor)
            }
        }
        .font(c.font(1.7, .black))
        .textCase(.uppercase)
        .multilineTextAlignment(.leading)
        .lineLimit(4)
        .frame(maxWidth: c.fontSize * 16, alignment: .leading)
        .rotation3DEffect(.degrees(14 + sin(c.time * 0.35) * 10), axis: (x: 0.25, y: 1, z: 0.05), perspective: 0.6)
        .rotationEffect(.degrees(-4 + cos(c.time * 0.27) * 2))
        .shadow(color: c.accentColor.opacity(0.7), radius: 0, x: 4, y: 4)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity.combined(with: .scale(scale: 1.1)))
    }
}

// MARK: - Terminal: the lyric typed out as code

struct TerminalStyle: View {
    let c: StyleContext
    var body: some View {
        let mono = Font.system(size: c.fontSize * 0.7, weight: .medium, design: .monospaced)
        VStack(alignment: .leading, spacing: c.fontSize * 0.3) {
            HStack(spacing: 6) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.8)).frame(width: c.fontSize * 0.3, height: c.fontSize * 0.3) }
                Spacer()
                Text(fileName).font(.system(size: c.fontSize * 0.32, design: .monospaced)).foregroundStyle(.white.opacity(0.4))
                Spacer()
            }
            Text(comment).font(mono)
            ForEach(max(c.i - 3, 0)..<max(c.i, 0), id: \.self) { j in
                Text(codeLine(j, text: c.line(j)?.text ?? "", done: true)).font(mono)
            }
            Text(codeLine(c.i, text: typed, done: false) + cursor).font(mono)
        }
        .lineLimit(2)
        .padding(c.fontSize * 0.6)
        .frame(maxWidth: c.fontSize * 26, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: c.fontSize * 0.4).fill(Color(white: 0.06).opacity(0.88)))
        .overlay(RoundedRectangle(cornerRadius: c.fontSize * 0.4).stroke(.white.opacity(0.1)))
    }

    /// The song as a file, the artist as its extension: save_your_tears.the_weeknd
    private var fileName: String {
        func slug(_ s: String?, _ fallback: String, _ max: Int) -> String {
            let out = (s ?? "").lowercased()
                .map { $0.isLetter || $0.isNumber ? $0 : "_" }
                .reduce(into: "") { s, ch in if !(ch == "_" && s.last == "_") { s.append(ch) } }
                .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            return out.isEmpty ? fallback : String(out.prefix(max))
        }
        return slug(c.title, "lyrics", 28) + "." + slug(c.artist, "song", 20)
    }

    private var comment: AttributedString {
        let m = c.mood(c.i)
        var a = AttributedString("  // mood: \(m.label) \(m.emoji)")
        a.foregroundColor = Color(red: 0.45, green: 0.75, blue: 0.5)
        return a
    }

    private var cursor: AttributedString {
        var a = AttributedString("▌")
        a.foregroundColor = c.accentColor.opacity(Int(c.time * 2.2) % 2 == 0 ? 1 : 0)
        return a
    }

    private var typed: String {
        guard let line = c.line else { return "" }
        return line.words.filter { $0.start <= c.time }.map(\.text).joined()
    }

    private func codeLine(_ j: Int, text: String, done: Bool) -> AttributedString {
        func run(_ s: String, _ color: Color) -> AttributedString {
            var a = AttributedString(s); a.foregroundColor = color; return a
        }
        let n = String(format: "%3d  ", max(j, 0) + 1)
        var out = run(n, .white.opacity(0.25))
        let code = c.mood(j).code
        out += run(code.call, Color(red: 1, green: 0.48, blue: 0.68))
        out += run("(", .white.opacity(0.6))
        if !code.extra.isEmpty { out += run(code.extra, Color(red: 0.55, green: 0.75, blue: 1)) }
        out += run("\"", .white.opacity(0.6))
        out += run(text, done ? Color.white.opacity(0.55) : c.accentColor)
        if done { out += run("\")", .white.opacity(0.6)) }
        return out
    }
}

// MARK: - Constellation: each line traced star by star

struct StarsStyle: View {
    let c: StyleContext
    var body: some View {
        Canvas { ctx, size in
            // Faint background stars.
            for k in 0..<90 {
                let p = CGPoint(x: noise(k, 7) * size.width, y: noise(k, 11) * size.height)
                let s = 2 + 2 * noise(k, 3)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s, height: s)), with: .color(.white.opacity(0.3)))
            }
            guard let line = c.line, !line.words.isEmpty else { return }
            let n = line.words.count
            // Long lines wrap onto extra rows so every word keeps room for its label.
            let margin = c.fontSize * 1.6
            let perRow = max(3, Int((size.width - margin * 2) / (c.fontSize * 3.4)))
            let rows = Int(ceil(Double(n) / Double(perRow)))
            let rowH = size.height / CGFloat(rows)
            let pts: [CGPoint] = (0..<n).map { k in
                let row = k / perRow
                let inRow = min(perRow, n - row * perRow)
                let pos = k - row * perRow
                let col = row % 2 == 0 ? pos : inRow - 1 - pos   // zigzag so rows join up
                let slot = (size.width - margin * 2) / CGFloat(inRow)
                let x = margin + slot * (CGFloat(col) + 0.5) + (noise(c.i, k) - 0.5) * slot * 0.35
                let y = rowH * CGFloat(row) + rowH * (0.15 + 0.5 * noise(k, c.i &* 31))
                return CGPoint(x: min(max(x, margin), size.width - margin), y: y)
            }
            // Strands between stars, drawn as each word is sung.
            for k in 1..<max(n, 1) {
                let p = c.progress(line.words[k])
                guard p > 0 else { break }
                var path = Path()
                path.move(to: pts[k - 1])
                path.addLine(to: CGPoint(x: pts[k - 1].x + (pts[k].x - pts[k - 1].x) * p,
                                         y: pts[k - 1].y + (pts[k].y - pts[k - 1].y) * p))
                ctx.stroke(path, with: .color(c.accentColor.opacity(0.7)), lineWidth: 3)
            }
            for (k, word) in line.words.enumerated() {
                let p = c.progress(word)
                let lit = word.start <= c.time
                let r: CGFloat = lit ? 11 + 7 * (1 - p) : 6
                if lit {
                    ctx.fill(Path(ellipseIn: CGRect(x: pts[k].x - r * 2.5, y: pts[k].y - r * 2.5, width: r * 5, height: r * 5)),
                             with: .color(c.accentColor.opacity(0.18)))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: pts[k].x - r, y: pts[k].y - r, width: r * 2, height: r * 2)),
                         with: .color(lit ? c.accentColor : c.inkColor.opacity(0.3)))
                let label = Text(word.text.trimmingCharacters(in: .whitespaces))
                    .font(c.font(0.8, .bold))
                    .foregroundStyle(lit ? c.inkColor : c.inkColor.opacity(0.28))
                ctx.draw(ctx.resolve(label), at: CGPoint(x: pts[k].x, y: pts[k].y + c.fontSize * 0.75), anchor: .top)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: c.fontSize * 11)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity)
    }
}

// MARK: - Branch: a line grows across the screen, lighting a node per word

struct BranchStyle: View {
    let c: StyleContext
    var body: some View {
        Canvas { ctx, size in
            guard let line = c.line, !line.words.isEmpty else { return }
            let n = line.words.count
            func y(_ x: CGFloat) -> CGFloat {
                size.height / 2 + sin(x / size.width * .pi * 2 + CGFloat(c.i)) * size.height * 0.14
            }
            let margin = c.fontSize * 2
            let xs = (0..<n).map { n == 1 ? size.width / 2 : margin + CGFloat($0) * (size.width - margin * 2) / CGFloat(n - 1) }
            // How far the branch has grown.
            var head: CGFloat = 0
            for (k, w) in line.words.enumerated() where w.start <= c.time {
                let next = k + 1 < n ? xs[k + 1] : xs[k]
                head = xs[k] + (next - xs[k]) * c.progress(w)
            }
            var faint = Path(), grown = Path()
            for x in stride(from: CGFloat(0), through: size.width, by: 4) {
                let p = CGPoint(x: x, y: y(x))
                if x == 0 { faint.move(to: p); grown.move(to: p) } else { faint.addLine(to: p) }
                if x > 0 && x <= head { grown.addLine(to: p) }
            }
            ctx.stroke(faint, with: .color(c.inkColor.opacity(0.14)), lineWidth: 2)
            ctx.stroke(grown, with: .color(c.accentColor.opacity(0.35)), style: StrokeStyle(lineWidth: 10, lineCap: .round))
            ctx.stroke(grown, with: .color(c.accentColor), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            for (k, w) in line.words.enumerated() {
                let lit = w.start <= c.time
                let p = CGPoint(x: xs[k], y: y(xs[k]))
                let r: CGFloat = lit ? 9 : 5
                if k == c.wordIndex {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 2.4, y: p.y - r * 2.4, width: r * 4.8, height: r * 4.8)),
                             with: .color(c.accentColor.opacity(0.22)))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(lit ? c.accentColor : c.inkColor.opacity(0.25)))
                let up = k % 2 == 0
                var stem = Path()
                stem.move(to: p); stem.addLine(to: CGPoint(x: p.x, y: p.y + (up ? -1 : 1) * c.fontSize * 0.7))
                ctx.stroke(stem, with: .color(c.inkColor.opacity(lit ? 0.5 : 0.1)), lineWidth: 1.5)
                let label = Text(w.text.trimmingCharacters(in: .whitespaces))
                    .font(c.font(0.78, .bold))
                    .foregroundStyle(lit ? c.inkColor : c.inkColor.opacity(0.28))
                ctx.draw(ctx.resolve(label),
                         at: CGPoint(x: p.x, y: p.y + (up ? -1 : 1) * c.fontSize * 0.75),
                         anchor: up ? .bottom : .top)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: c.fontSize * 6)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity)
    }
}

// MARK: - Web: each line spins a web, one strand per word

struct WebStyle: View {
    let c: StyleContext
    var body: some View {
        Canvas { ctx, size in
            guard let line = c.line, !line.words.isEmpty else { return }
            let words = line.words
            let n = max(words.count, 3)
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.height * 0.4, size.width * 0.3)
            let sway = sin(c.time * 0.5) * 0.035
            let rings = 5
            func pt(_ k: Int, _ r: CGFloat) -> CGPoint {
                let a = -Double.pi / 2 + Double(k) / Double(n) * 2 * .pi + sway
                return CGPoint(x: mid.x + cos(a) * r * 1.25, y: mid.y + sin(a) * r)
            }
            func toward(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
            func ring(_ q: Int) -> CGFloat { radius * (0.18 + 0.82 * CGFloat(q) / CGFloat(rings)) }

            // The whole web, faint.
            var faint = Path()
            for k in 0..<n { faint.move(to: mid); faint.addLine(to: pt(k, radius)) }
            for q in 1...rings {
                faint.move(to: pt(0, ring(q)))
                for k in 1...n { faint.addLine(to: pt(k % n, ring(q))) }
            }
            ctx.stroke(faint, with: .color(c.inkColor.opacity(0.1)), lineWidth: 1)

            // Strands spun as each word is sung.
            var spokes = Path(), threads = Path()
            for (k, w) in words.enumerated() where w.start <= c.time {
                let t = c.progress(w)
                spokes.move(to: mid)
                spokes.addLine(to: toward(mid, pt(k, radius), t))
                if k > 0 {
                    for q in 1...rings {
                        threads.move(to: pt(k - 1, ring(q)))
                        threads.addLine(to: toward(pt(k - 1, ring(q)), pt(k, ring(q)), t))
                    }
                }
                if k == words.count - 1, words.count == n, t >= 1 {   // the last word closes the web
                    for q in 1...rings { threads.move(to: pt(k, ring(q))); threads.addLine(to: pt(0, ring(q))) }
                }
            }
            ctx.stroke(threads, with: .color(c.accentColor.opacity(0.55)), lineWidth: 1.6)
            ctx.stroke(spokes, with: .color(c.accentColor.opacity(0.3)), lineWidth: 7)
            ctx.stroke(spokes, with: .color(c.accentColor), lineWidth: 2.5)

            // A dewdrop and a word at the end of every strand.
            for (k, w) in words.enumerated() {
                let lit = w.start <= c.time
                let tip = pt(k, radius)
                let r: CGFloat = lit ? (k == c.wordIndex ? 9 : 6) : 3.5
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)),
                         with: .color(lit ? c.accentColor : c.inkColor.opacity(0.3)))
                let at = pt(k, radius + c.fontSize * 0.55)
                let anchor: UnitPoint = abs(at.x - mid.x) < c.fontSize ? (at.y < mid.y ? .bottom : .top)
                    : (at.x < mid.x ? .trailing : .leading)
                let label = Text(w.text.trimmingCharacters(in: .whitespaces))
                    .font(c.font(k == c.wordIndex ? 0.9 : 0.75, .bold))
                    .foregroundStyle(lit ? c.inkColor : c.inkColor.opacity(0.28))
                ctx.draw(ctx.resolve(label), at: at, anchor: anchor)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: c.fontSize * 12)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}

// MARK: - Chat: the song as a message thread

struct ChatStyle: View {
    let c: StyleContext
    var body: some View {
        VStack(spacing: c.fontSize * 0.25) {
            ForEach(max(c.i - 3, 0)...max(c.i, 0), id: \.self) { j in
                bubble(j).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let next = c.line(c.i + 1), next.start - c.time < 1.5, next.start > c.time {
                typing(right: (c.i + 1) % 2 == 1)
            }
        }
        .frame(maxWidth: c.fontSize * 24)
        .animation(.spring(duration: 0.4), value: c.i)
    }

    @ViewBuilder private func bubble(_ j: Int) -> some View {
        let right = j % 2 == 1
        let current = j == c.i
        if let line = c.line(j) {
            HStack {
                if right { Spacer(minLength: c.fontSize * 3) }
                Group {
                    if current, !line.words.isEmpty {
                        Text(c.highlighted(line, dim: (right ? NSColor.black : .white).withAlphaComponent(0.35),
                                           lit: right ? .black : .white))
                    } else {
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .foregroundStyle(right ? Color.black : Color.white)
                    }
                }
                .font(c.font(0.82, .medium))
                .multilineTextAlignment(.leading)
                .padding(.horizontal, c.fontSize * 0.55)
                .padding(.vertical, c.fontSize * 0.3)
                .background(RoundedRectangle(cornerRadius: c.fontSize * 0.6, style: .continuous)
                    .fill(right ? c.accentColor : Color(white: 0.2)))
                .opacity(current ? 1 : 0.75)
                .overlay(alignment: right ? .topLeading : .topTrailing) {
                    let m = c.ownMood(j)
                    if m != .neutral && (j < c.i || (c.line?.words.last.map { $0.start <= c.time } ?? false)) {
                        Text(m.emoji)
                            .font(.system(size: c.fontSize * 0.42))
                            .padding(c.fontSize * 0.1)
                            .background(Circle().fill(Color(white: 0.16)))
                            .overlay(Circle().stroke(Color(white: 0.05), lineWidth: 2))
                            .offset(x: (right ? -1 : 1) * c.fontSize * 0.3, y: -c.fontSize * 0.32)
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    }
                }
                if !right { Spacer(minLength: c.fontSize * 3) }
            }
        }
    }

    private func typing(right: Bool) -> some View {
        HStack {
            if right { Spacer() }
            HStack(spacing: 5) {
                ForEach(0..<3) { k in
                    Circle().fill(.white.opacity(0.35 + 0.5 * max(0, sin(c.time * 6 - Double(k)))))
                        .frame(width: c.fontSize * 0.22, height: c.fontSize * 0.22)
                }
            }
            .padding(.horizontal, c.fontSize * 0.45).padding(.vertical, c.fontSize * 0.32)
            .background(Capsule().fill(Color(white: 0.2)))
            if !right { Spacer() }
        }
    }
}

// MARK: - Alerts: each line arrives as a notification card

struct AlertsStyle: View {
    let c: StyleContext
    var body: some View {
        ZStack(alignment: .top) {
            ForEach(max(c.i - 2, 0)...max(c.i, 0), id: \.self) { j in
                let depth = CGFloat(c.i - j)
                card(j, showText: depth == 0)
                    .scaleEffect(1 - depth * 0.06, anchor: .bottom)
                    .offset(y: depth * c.fontSize * 0.35)
                    .opacity(depth == 0 ? 1 : 0.8 - depth * 0.25)
                    .zIndex(-Double(depth))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: c.fontSize * 20)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: c.i)
    }

    @ViewBuilder private func card(_ j: Int, showText: Bool) -> some View {
        let f = c.fontSize
        HStack(alignment: .top, spacing: f * 0.35) {
            RoundedRectangle(cornerRadius: f * 0.26, style: .continuous)
                .fill(c.accentColor)
                .frame(width: f * 1.1, height: f * 1.1)
                .overlay(Image(systemName: c.mood(j).symbol).font(.system(size: f * 0.52, weight: .bold)).foregroundStyle(.black.opacity(0.75)))
            VStack(alignment: .leading, spacing: f * 0.08) {
                HStack {
                    Text(c.mood(j) == .neutral ? "CADENCE" : c.mood(j).label.uppercased()).font(.system(size: f * 0.34, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text(j == c.i ? "now" : "\(c.i - j)m ago").font(.system(size: f * 0.34)).foregroundStyle(.white.opacity(0.5))
                }
                Group {
                    if j == c.i, let line = c.line, !line.words.isEmpty {
                        Text(c.highlighted(line, dim: .white.withAlphaComponent(0.35), lit: .white))
                    } else {
                        Text(c.line(j).map { $0.text.isEmpty ? "♪" : $0.text } ?? "♪").foregroundStyle(.white)
                    }
                }
                .font(c.font(0.72, .semibold))
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            }
        }
        .opacity(showText ? 1 : 0)   // cards behind show only their edge
        .padding(c.fontSize * 0.42)
        .background(RoundedRectangle(cornerRadius: c.fontSize * 0.62, style: .continuous).fill(.black.opacity(0.35)))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: c.fontSize * 0.62, style: .continuous))
    }
}

// MARK: - Symbols: a row of icons for the words that have one

struct SymbolsStyle: View {
    let c: StyleContext
    var body: some View {
        let words = c.line?.words ?? []
        let icons: [(Int, String)] = words.enumerated().compactMap { k, w in
            WordSymbols.map[StyleContext.clean(w.text)].map { (k, $0) }
        }
        VStack(spacing: c.fontSize * 0.45) {
            HStack(spacing: c.fontSize * 0.5) {
                ForEach(icons, id: \.0) { k, name in
                    let lit = words[k].start <= c.time
                    Image(systemName: name)
                        .font(.system(size: c.fontSize * 1.1, weight: .semibold))
                        .foregroundStyle(lit ? c.accentColor : c.inkColor.opacity(0.25))
                        .scaleEffect(k == c.wordIndex ? 1.25 : 1)
                        .animation(.spring(duration: 0.3, bounce: 0.5), value: c.wordIndex)
                }
            }
            .frame(height: icons.isEmpty ? 0 : c.fontSize * 1.4)
            Group {
                if let line = c.line, !line.words.isEmpty {
                    Text(c.highlighted(line, dim: c.ink.withAlphaComponent(0.45)))
                } else {
                    Text("♪").foregroundStyle(c.accentColor)
                }
            }
            .font(c.font(1, .bold))
        }
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity)
    }
}

enum WordSymbols {
    static let map: [String: String] = [
        "love": "heart.fill", "heart": "heart.fill", "hearts": "heart.fill", "kiss": "mouth.fill",
        "fire": "flame.fill", "burn": "flame.fill", "burning": "flame.fill", "hot": "flame.fill",
        "night": "moon.stars.fill", "moon": "moon.fill", "tonight": "moon.stars.fill", "dark": "moon.fill",
        "sun": "sun.max.fill", "sunshine": "sun.max.fill", "day": "sun.max.fill", "light": "lightbulb.fill",
        "star": "star.fill", "stars": "sparkles", "sky": "cloud.fill", "rain": "cloud.rain.fill",
        "storm": "cloud.bolt.rain.fill", "hurricane": "hurricane", "snow": "snowflake", "cold": "snowflake",
        "money": "dollarsign.circle.fill", "cash": "banknote.fill", "rich": "dollarsign.circle.fill",
        "car": "car.fill", "drive": "car.fill", "road": "road.lanes", "home": "house.fill", "house": "house.fill",
        "phone": "phone.fill", "call": "phone.fill", "music": "music.note", "song": "music.note",
        "dance": "figure.dance", "dancing": "figure.dance", "eyes": "eye.fill", "eye": "eye.fill", "see": "eye.fill",
        "time": "clock.fill", "forever": "infinity", "world": "globe", "earth": "globe.americas.fill",
        "flower": "camera.macro", "flowers": "camera.macro", "tears": "drop.fill", "cry": "drop.fill",
        "crying": "drop.fill", "water": "drop.fill", "ocean": "water.waves", "sea": "water.waves",
        "fly": "airplane", "away": "airplane", "king": "crown.fill", "queen": "crown.fill", "crown": "crown.fill",
        "smile": "face.smiling.fill", "happy": "face.smiling.fill", "bed": "bed.double.fill", "sleep": "bed.double.fill",
        "dream": "cloud.moon.fill", "dreams": "cloud.moon.fill", "lock": "lock.fill", "key": "key.fill",
        "gun": "scope", "die": "bolt.heart.fill", "alive": "bolt.heart.fill", "baby": "heart.circle.fill",
        "party": "party.popper.fill", "gold": "medal.fill", "diamond": "diamond.fill", "diamonds": "diamond.fill",
        "wine": "wineglass.fill", "drink": "wineglass.fill", "run": "figure.run", "running": "figure.run",
        "talk": "bubble.left.fill", "say": "bubble.left.fill", "trust": "hand.raised.fill", "hand": "hand.raised.fill",
    ]
}

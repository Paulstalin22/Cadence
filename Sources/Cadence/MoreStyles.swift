import SwiftUI

// MARK: - Flow layout: words wrap onto centred rows

struct FlowLayout: Layout {
    var spacing: CGFloat = 0
    var lineSpacing: CGFloat = 0

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var out: [Row] = [], row = Row()
        for (k, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if !row.items.isEmpty && row.width + spacing + s.width > maxWidth {
                out.append(row); row = Row()
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + s.width
            row.height = max(row.height, s.height)
            row.items.append(k)
        }
        if !row.items.isEmpty { out.append(row) }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: r.map(\.width).max() ?? 0,
                      height: r.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(r.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.midX - row.width / 2
            for k in row.items {
                let s = subviews[k].sizeThatFits(.unspecified)
                subviews[k].place(at: CGPoint(x: x, y: y + (row.height - s.height) / 2), proposal: .unspecified)
                x += s.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

// MARK: - Karaoke: colour sweeps through each word, a ball bouncing on the beat

struct KaraokeStyle: View {
    let c: StyleContext
    var body: some View {
        VStack(spacing: c.fontSize * 0.55) {
            if let line = c.line, !line.words.isEmpty {
                FlowLayout(lineSpacing: c.fontSize * 0.45) {
                    ForEach(Array(line.words.enumerated()), id: \.offset) { k, w in word(w, current: k == c.wordIndex) }
                }
            } else {
                Text("♪").font(c.font(1.3, .black)).foregroundStyle(c.accentColor)
            }
            Text(c.line(c.i + 1)?.text ?? " ")
                .font(c.font(0.55, .semibold))
                .foregroundStyle(c.softColor.opacity(0.5))
        }
        .padding(.top, c.fontSize * 0.8)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity.combined(with: .offset(y: c.fontSize * 0.4)))
    }

    private func word(_ w: LyricWord, current: Bool) -> some View {
        let p = c.progress(w)
        let text = Text(w.text).font(c.font(1.25, .black))
        return text
            .foregroundStyle(c.inkColor.opacity(0.38))
            .overlay(alignment: .leading) {
                text.foregroundStyle(c.accentColor)
                    .mask(alignment: .leading) {
                        GeometryReader { g in Rectangle().frame(width: g.size.width * p) }
                    }
            }
            .overlay(alignment: .top) {
                if current {
                    Circle()
                        .fill(c.accentColor)
                        .frame(width: c.fontSize * 0.3, height: c.fontSize * 0.3)
                        .shadow(color: c.accentColor.opacity(0.8), radius: 6)
                        .offset(y: -c.fontSize * 0.3 - abs(sin(p * .pi)) * c.fontSize * 0.5)
                }
            }
    }
}

// MARK: - Subtitles: a film caption, each word settling in as it's sung

struct SubtitlesStyle: View {
    let c: StyleContext
    private var cream: NSColor { NSColor(red: 1, green: 0.97, blue: 0.82, alpha: 1) }

    var body: some View {
        VStack(spacing: c.fontSize * 0.3) {
            Group {
                if let line = c.line, !line.words.isEmpty {
                    Text(c.highlighted(line, dim: cream.withAlphaComponent(0.45), lit: cream))
                } else {
                    Text("[ ♪ music ♪ ]").italic().foregroundStyle(Color(nsColor: cream).opacity(0.8))
                }
            }
            .font(c.font(0.95, .semibold))
            .shadow(color: .black, radius: 0, x: 2, y: 2)
            .shadow(color: .black.opacity(0.9), radius: 3)
            .padding(.horizontal, c.fontSize * 0.5)
            .padding(.vertical, c.fontSize * 0.18)
            .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.45)))
            .id(c.i)
            .transition(.opacity)
            Text(c.title.map { "♪ \($0)" } ?? " ")
                .font(.system(size: c.fontSize * 0.32, weight: .medium).italic())
                .foregroundStyle(.white.opacity(0.45))
        }
        .animation(.easeOut(duration: 0.15), value: c.i)
    }
}

// MARK: - Bubbles: each word floats up in a soap bubble

struct BubblesStyle: View {
    let c: StyleContext
    var body: some View {
        Canvas { ctx, size in
            guard let line = c.line, !line.words.isEmpty else { return }
            let words = line.words, n = words.count, f = c.fontSize
            let margin = f * 1.4
            let perRow = max(4, Int((size.width - margin * 2) / (f * 3.2)))
            let rows = Int(ceil(Double(n) / Double(perRow)))
            for (k, w) in words.enumerated() {
                let row = k / perRow, inRow = min(perRow, n - row * perRow), col = k - row * perRow
                let slot = (size.width - margin * 2) / CGFloat(inRow)
                let since = c.time - w.start
                let sung = since >= 0
                let lift = sung ? min(since, 5) * f * 0.32 : 0
                let x = margin + slot * (CGFloat(col) + 0.5) + sin(c.time * 1.3 + Double(k)) * f * (sung ? 0.18 : 0.06)
                let y = size.height * 0.62 + CGFloat(row - rows + 1) * f * 2.5 - lift + noise(k, c.i) * f * 0.3
                let label = ctx.resolve(Text(w.text.trimmingCharacters(in: .whitespaces))
                    .font(c.font(k == c.wordIndex ? 0.72 : 0.62, .bold))
                    .foregroundStyle(sung ? c.inkColor : c.inkColor.opacity(0.4)))
                let tw = label.measure(in: size).width
                let r = max(tw / 2 + f * 0.38, f * 0.85) * (k == c.wordIndex ? 1.08 : 1)
                let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                let tint = k == c.wordIndex ? c.accentColor : Color.white
                ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
                    Gradient(colors: [tint.opacity(0.02), tint.opacity(sung ? 0.22 : 0.08)]),
                    center: CGPoint(x: x, y: y), startRadius: r * 0.3, endRadius: r))
                ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(sung ? 0.55 : 0.25)), lineWidth: 1.5)
                // Rainbow sheen and a highlight, like a real bubble.
                var arc = Path()
                arc.addArc(center: CGPoint(x: x, y: y), radius: r - 3, startAngle: .degrees(20), endAngle: .degrees(110), clockwise: false)
                ctx.stroke(arc, with: .linearGradient(Gradient(colors: [.cyan.opacity(0.5), .pink.opacity(0.5), .yellow.opacity(0.4)]),
                                                      startPoint: CGPoint(x: x + r, y: y), endPoint: CGPoint(x: x - r, y: y + r)),
                           lineWidth: 2.5)
                ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.55, y: y - r * 0.62, width: r * 0.36, height: r * 0.22)),
                         with: .color(.white.opacity(0.6)))
                ctx.draw(label, at: CGPoint(x: x, y: y))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: c.fontSize * 10)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity.combined(with: .scale(scale: 1.04)))
    }
}

// MARK: - Equalizer: a bar for every word that jumps when it's sung

struct EqualizerStyle: View {
    let c: StyleContext
    var body: some View {
        Canvas { ctx, size in
            guard let line = c.line, !line.words.isEmpty else { return }
            let words = line.words, n = words.count, f = c.fontSize
            let margin = f * 1.2
            let slot = (size.width - margin * 2) / CGFloat(n)
            let barW = min(slot * 0.62, f * 1.5)
            let floor = size.height * 0.74
            let maxH = size.height * 0.62
            let lighter = Color(nsColor: c.accent.blended(withFraction: 0.45, of: .white) ?? c.accent)
            for (k, w) in words.enumerated() {
                let x = margin + slot * (CGFloat(k) + 0.5)
                let since = c.time - w.start
                var level = 0.07 + 0.03 * sin(c.time * 3 + Double(k))
                if since >= 0 {
                    level = 0.42 + 0.58 * exp(-since * 1.6) + 0.07 * sin(c.time * 9 + Double(k) * 1.7)
                }
                let h = maxH * CGFloat(min(level, 1))
                let bar = CGRect(x: x - barW / 2, y: floor - h, width: barW, height: h)
                let lit = since >= 0
                ctx.fill(Path(roundedRect: bar, cornerRadius: barW * 0.2), with: lit
                    ? .linearGradient(Gradient(colors: [lighter, c.accentColor]), startPoint: CGPoint(x: x, y: bar.minY), endPoint: CGPoint(x: x, y: floor))
                    : .color(c.inkColor.opacity(0.15)))
                if lit {   // reflection
                    ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: floor + 4, width: barW, height: h * 0.3), cornerRadius: barW * 0.2),
                             with: .linearGradient(Gradient(colors: [c.accentColor.opacity(0.25), .clear]),
                                                   startPoint: CGPoint(x: x, y: floor), endPoint: CGPoint(x: x, y: floor + h * 0.3)))
                    ctx.fill(Path(CGRect(x: bar.minX, y: bar.minY - 7, width: barW, height: 3)), with: .color(.white.opacity(0.8)))
                }
                let scale = min(0.62, slot / (f * 2.6))
                let label = Text(w.text.trimmingCharacters(in: .whitespaces))
                    .font(c.font(k == c.wordIndex ? scale * 1.15 : scale, .bold))
                    .foregroundStyle(lit ? c.inkColor : c.inkColor.opacity(0.35))
                ctx.draw(ctx.resolve(label), at: CGPoint(x: x, y: floor + h * 0.3 + f * 0.45), anchor: .top)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: c.fontSize * 9)
        .modifier(Outline(on: true))
        .id(c.i)
        .transition(.opacity)
    }
}

// MARK: - Vinyl: a record spins beside the lyrics

struct VinylStyle: View {
    let c: StyleContext
    var body: some View {
        let f = c.fontSize
        HStack(spacing: f * 1.1) {
            Canvas { ctx, size in record(&ctx, size) }
                .frame(width: f * 7.6, height: f * 7)
            VStack(alignment: .leading, spacing: f * 0.35) {
                Text((c.title ?? "Now playing").uppercased())
                    .font(c.font(0.32, .bold)).kerning(2)
                    .foregroundStyle(c.accentColor.opacity(0.9))
                Group {
                    if let line = c.line, !line.words.isEmpty {
                        Text(c.highlighted(line, dim: c.ink.withAlphaComponent(0.4)))
                    } else {
                        Text("♪").foregroundStyle(c.accentColor)
                    }
                }
                .font(c.font(1.0, .bold))
                .id(c.i)
                .transition(.opacity.combined(with: .offset(x: f * 0.4)))
                Text(c.line(c.i + 1)?.text ?? " ")
                    .font(c.font(0.5, .semibold))
                    .foregroundStyle(c.softColor.opacity(0.5))
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: f * 17, alignment: .leading)
        }
        .modifier(Outline(on: true))
    }

    private func record(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let R = min(size.width, size.height) * 0.47
        let o = CGPoint(x: R + 4, y: size.height / 2)
        let spin = c.time * 2 * .pi * 0.55       // about 33 rpm
        func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)) }
        ctx.fill(circle(R + 6), with: .color(.black.opacity(0.35)))
        ctx.fill(circle(R), with: .color(Color(white: 0.06)))
        var grooves = Path()
        for r in stride(from: R * 0.4, through: R * 0.97, by: 4) {
            grooves.addEllipse(in: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2))
        }
        ctx.stroke(grooves, with: .color(.white.opacity(0.05)), lineWidth: 1)
        // Light catching the grooves stays put while the record turns.
        for a in [-0.6, 2.55] {
            var sheen = Path()
            sheen.move(to: o)
            sheen.addArc(center: o, radius: R * 0.98, startAngle: .radians(a), endAngle: .radians(a + 0.35), clockwise: false)
            sheen.closeSubpath()
            ctx.fill(sheen, with: .color(.white.opacity(0.07)))
        }
        // The label turns.
        var label = ctx
        label.translateBy(x: o.x, y: o.y)
        label.rotate(by: .radians(spin))
        let lr = R * 0.36
        label.fill(Path(ellipseIn: CGRect(x: -lr, y: -lr, width: lr * 2, height: lr * 2)), with: .color(c.accentColor))
        label.fill(Path(ellipseIn: CGRect(x: -lr * 0.8, y: -lr * 0.8, width: lr * 1.6, height: lr * 1.6)),
                   with: .color(.black.opacity(0.12)))
        let mood = label.resolve(Text(c.mood(c.i).emoji).font(.system(size: lr * 0.55)))
        label.draw(mood, at: CGPoint(x: 0, y: -lr * 0.42))
        let name = label.resolve(Text("CADENCE").font(.system(size: lr * 0.2, weight: .heavy)).foregroundStyle(.black.opacity(0.6)))
        label.draw(name, at: CGPoint(x: 0, y: lr * 0.45))
        ctx.fill(circle(R * 0.035), with: .color(Color(white: 0.85)))
        // Tonearm resting on the record.
        let pivot = CGPoint(x: o.x + R * 1.08, y: o.y - R * 0.95)
        let head = CGPoint(x: o.x + R * 0.5, y: o.y + R * 0.38 + sin(c.time * 0.8) * 1.5)
        var arm = Path()
        arm.move(to: pivot)
        arm.addLine(to: head)
        ctx.stroke(arm, with: .color(Color(white: 0.75)), style: StrokeStyle(lineWidth: R * 0.045, lineCap: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: pivot.x - R * 0.1, y: pivot.y - R * 0.1, width: R * 0.2, height: R * 0.2)),
                 with: .color(Color(white: 0.6)))
        var g = ctx
        g.translateBy(x: head.x, y: head.y)
        g.rotate(by: .radians(atan2(head.y - pivot.y, head.x - pivot.x)))
        g.fill(Path(roundedRect: CGRect(x: -R * 0.04, y: -R * 0.06, width: R * 0.16, height: R * 0.12), cornerRadius: 3),
               with: .color(Color(white: 0.85)))
    }
}

// MARK: - Notes: each line on a handwritten sticky note

struct NotesStyle: View {
    let c: StyleContext
    private let paper: [Color] = [Color(red: 1, green: 0.92, blue: 0.55), Color(red: 1, green: 0.75, blue: 0.82),
                                  Color(red: 0.72, green: 0.93, blue: 0.8), Color(red: 0.74, green: 0.86, blue: 1)]

    var body: some View {
        ZStack {
            ForEach(max(c.i - 2, 0)...max(c.i, 0), id: \.self) { j in
                let depth = CGFloat(c.i - j)
                note(j, current: depth == 0)
                    .scaleEffect(1 - depth * 0.07)
                    .offset(x: depth * c.fontSize * 1.6 * (j % 2 == 0 ? -1 : 1), y: -depth * c.fontSize * 0.5)
                    .opacity(depth == 0 ? 1 : 0.75 - depth * 0.2)
                    .zIndex(-Double(depth))
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.25), value: c.i)
    }

    private func note(_ j: Int, current: Bool) -> some View {
        let f = c.fontSize
        let ink = NSColor(white: 0.13, alpha: 1)
        let hand = Font.custom("Marker Felt", size: f * 0.82).weight(.medium)
        return VStack(alignment: .leading, spacing: f * 0.2) {
            Group {
                if current, let line = c.line, !line.words.isEmpty {
                    Text(c.highlighted(line, dim: ink.withAlphaComponent(0.3), lit: ink))
                } else {
                    Text(c.line(j).map { $0.text.isEmpty ? "♪" : $0.text } ?? "♪").foregroundStyle(Color(nsColor: ink))
                }
            }
            .font(hand)
            .lineLimit(4)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                let m = c.ownMood(j)
                if m != .neutral { Text(m.emoji).font(.system(size: f * 0.55)) }
            }
        }
        .opacity(current ? 1 : 0)   // notes underneath show only their paper
        .multilineTextAlignment(.leading)
        .padding(f * 0.55)
        .frame(width: f * 11, height: f * 6.4, alignment: .topLeading)
        .background(
            LinearGradient(colors: [paper[j % paper.count], paper[j % paper.count].opacity(0.88)], startPoint: .top, endPoint: .bottom)
                .shadow(.drop(color: .black.opacity(0.35), radius: 10, y: 6))
        )
        .overlay(alignment: .top) {   // tape
            Rectangle().fill(.white.opacity(0.45))
                .frame(width: f * 2.4, height: f * 0.55)
                .rotationEffect(.degrees(-4))
                .offset(y: -f * 0.25)
        }
        .rotationEffect(.degrees((noise(j, 5) - 0.5) * 8))
    }
}

// MARK: - Post: the song as a social post, the likes climbing as it's sung

struct PostStyle: View {
    let c: StyleContext
    var body: some View {
        let f = c.fontSize
        let line = c.line
        let since = max(0, c.time - (line?.start ?? c.time))
        let done = line?.words.last.map { c.time >= $0.end } ?? false
        let likes = Int(noise(c.i, 3) * 4000) + Int(since * 211)
        let mood = c.ownMood(c.i)
        return VStack(alignment: .leading, spacing: f * 0.3) {
            HStack(spacing: f * 0.3) {
                Circle().fill(c.accentColor).frame(width: f * 1.05, height: f * 1.05)
                    .overlay(Image(systemName: "music.mic").font(.system(size: f * 0.48, weight: .bold)).foregroundStyle(.black.opacity(0.7)))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: f * 0.12) {
                        Text(c.artist ?? "Cadence").font(.system(size: f * 0.42, weight: .bold))
                        Image(systemName: "checkmark.seal.fill").font(.system(size: f * 0.34)).foregroundStyle(.blue)
                    }
                    Text("@\(handle) · now").font(.system(size: f * 0.34)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white)
            Group {
                if let line, !line.words.isEmpty {
                    Text(c.highlighted(line, dim: NSColor.white.withAlphaComponent(0.35), lit: .white))
                        + Text(mood != .neutral && done ? "  #\(mood.label.replacingOccurrences(of: " ", with: ""))" : "")
                            .foregroundColor(c.accentColor)
                } else {
                    Text("♪").foregroundStyle(c.accentColor)
                }
            }
            .font(c.font(0.78, .semibold))
            .multilineTextAlignment(.leading)
            .id(c.i)
            .transition(.opacity)
            HStack(spacing: f * 1.1) {
                stat("bubble.right", Int(noise(c.i, 4) * 300) + Int(since * 9))
                stat("arrow.2.squarepath", Int(noise(c.i, 6) * 800) + Int(since * 33))
                HStack(spacing: f * 0.12) {
                    Image(systemName: done ? "heart.fill" : "heart")
                        .foregroundStyle(done ? Color(red: 1, green: 0.25, blue: 0.4) : .white.opacity(0.6))
                        .scaleEffect(done ? 1.15 : 1)
                    Text(short(likes)).monospacedDigit()
                }
                .animation(.spring(duration: 0.3, bounce: 0.6), value: done)
            }
            .font(.system(size: f * 0.36, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
        }
        .padding(f * 0.55)
        .frame(maxWidth: f * 17, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: f * 0.5, style: .continuous).fill(Color(white: 0.07).opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: f * 0.5, style: .continuous).stroke(.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
    }

    private var handle: String {
        let s = (c.title ?? "nowplaying").lowercased().filter { $0.isLetter || $0.isNumber }
        return s.isEmpty ? "nowplaying" : String(s.prefix(18))
    }

    private func stat(_ icon: String, _ n: Int) -> some View {
        HStack(spacing: c.fontSize * 0.12) { Image(systemName: icon); Text(short(n)).monospacedDigit() }
    }

    private func short(_ n: Int) -> String {
        n >= 1000 ? String(format: "%.1fK", Double(n) / 1000) : "\(n)"
    }
}

import AppKit
import SwiftUI
import Combine

// MARK: - Window

/// One transparent, click-through panel per display, floating above other windows.
@MainActor
final class OverlayController {
    private var panels: [NSPanel] = []
    private let engine: LyricsEngine
    private let settings: Settings
    private var bag: Set<AnyCancellable> = []

    init(engine: LyricsEngine, settings: Settings) {
        self.engine = engine
        self.settings = settings
        settings.$hiddenDisplays.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
        settings.$lockScreen.removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
    }

    func rebuild() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        let screens = NSScreen.screens.filter(settings.shows)
        for screen in screens {
            let p = NSPanel(contentRect: screen.frame,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            // The window covers the whole screen (for the background); lyrics keep clear of the menu bar and Dock.
            let f = screen.frame, v = screen.visibleFrame
            let insets = EdgeInsets(top: f.maxY - v.maxY, leading: v.minX - f.minX,
                                    bottom: v.minY - f.minY, trailing: f.maxX - v.maxX)
            let host = NSHostingView(rootView: OverlayView(engine: engine, settings: settings, insets: insets))
            host.sizingOptions = []
            p.contentView = host
            p.setFrame(screen.frame, display: true)
            p.orderFrontRegardless()
            if settings.lockScreen { LockScreenLayer.shared.adopt(p) }
            panels.append(p)
        }
    }
}

// MARK: - Views

struct OverlayView: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var settings: Settings
    @ObservedObject var lock = ScreenLockState.shared
    var insets = EdgeInsets()

    /// The moving album background shows only on the lock screen.
    private var backdropArt: NSImage? {
        guard lock.isLocked, settings.lockScreen else { return nil }
        switch settings.backdrop {
        case .off: return nil
        case .cover: return engine.albumArt
        case .flow: return engine.albumArtSmall
        }
    }

    private var showMood: Bool {
        settings.moodEffects && lock.isLocked && settings.lockScreen && visible && !engine.lines.isEmpty
    }

    private var alignment: Alignment {
        (lock.isLocked && settings.lockScreen ? settings.lockPosition : settings.position).alignment
    }

    private var visible: Bool {
        settings.enabled && !engine.lines.isEmpty && (engine.isPlaying || !settings.hideWhenPaused)
            && (!settings.onlyLockScreen || (lock.isLocked && settings.lockScreen))
            && !(lock.isLocked && lock.userActive)   // step aside while you unlock
    }

    var body: some View {
        ZStack {
            if let art = backdropArt {
                AlbumBackdrop(art: art, mode: settings.backdrop)
                    .id(engine.track?.id)
                    .transition(.opacity)
            }
            if showMood {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !engine.isPlaying || !visible)) { ctx in
                    MoodAtmosphere(lines: engine.lines, time: engine.time(at: ctx.date),
                                   accent: settings.highlight(album: engine.albumColor),
                                   strength: settings.moodStrength.opacity, tag: settings.moodTag)
                }
                .transition(.opacity)
            }
            lyrics.padding(insets)
        }
        .animation(.easeInOut(duration: 1.2), value: engine.track?.id)
        .opacity(visible ? 1 : 0)
        .animation(.easeInOut(duration: lock.userActive ? 0.15 : 0.6), value: visible)
    }

    private var lyrics: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !engine.isPlaying || !visible)) { ctx in
                if visible {
                    LyricsBlock(lines: engine.lines, time: engine.time(at: ctx.date),
                                style: settings.style, typeface: settings.typeface, fontSize: CGFloat(settings.fontPoints),
                                accent: settings.highlight(album: engine.albumColor),
                                ink: settings.inkColor, soft: settings.softColor,
                                title: engine.track?.title, artist: engine.track?.artist)
                }
            }
            .frame(maxWidth: geo.size.width * 0.94)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .padding(.vertical, 60)
        }
        .animation(.spring(duration: 0.5), value: alignment)
        .animation(.easeInOut(duration: 0.8), value: engine.albumColor)
    }
}

struct LyricsBlock: View {
    let lines: [LyricLine]
    let time: Double
    let style: Settings.Style
    let typeface: Settings.Typeface
    let fontSize: CGFloat
    let accent: NSColor
    var ink: NSColor = .white      // lyric text
    var soft: NSColor = .white     // lines before and after
    var title: String? = nil
    var artist: String? = nil

    private var ctx: StyleContext {
        StyleContext(lines: lines, i: index, time: time, fontSize: fontSize, accent: accent, typeface: typeface,
                     ink: style.ownColours ? .white : ink, soft: style.ownColours ? .white : soft, title: title, artist: artist)
    }

    private var index: Int { lines.lastIndex(where: { $0.start <= time }) ?? -1 }
    private var accentColor: Color { Color(nsColor: accent) }

    var body: some View {
        let i = index
        return Group {
            switch style {
            case .classic, .card: threeLines(i)
            case .spotlight: spotlight(i)
            case .glow: glow(i)
            case .stack: stack(i)
            case .focus: focus(i)
            case .typewriter: typewriter(i)
            case .lens: LensStyle(c: ctx)
            case .drift: DriftStyle(c: ctx)
            case .symbols: SymbolsStyle(c: ctx)
            case .terminal: TerminalStyle(c: ctx)
            case .stars: StarsStyle(c: ctx)
            case .branch: BranchStyle(c: ctx)
            case .web: WebStyle(c: ctx)
            case .karaoke: KaraokeStyle(c: ctx)
            case .subtitles: SubtitlesStyle(c: ctx)
            case .bubbles: BubblesStyle(c: ctx)
            case .equalizer: EqualizerStyle(c: ctx)
            case .vinyl: VinylStyle(c: ctx)
            case .notes: NotesStyle(c: ctx)
            case .post: PostStyle(c: ctx)
            case .chat: ChatStyle(c: ctx)
            case .alerts: AlertsStyle(c: ctx)
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(4)
        .minimumScaleFactor(0.5)
        .animation(.spring(duration: 0.35), value: i)
    }

    // MARK: Classic & Card — previous, current, next

    private func threeLines(_ i: Int) -> some View {
        VStack(spacing: fontSize * 0.35) {
            secondary(i - 1).font(font(0.6, .semibold))
            current(i, dim: ink.withAlphaComponent(0.45))
                .font(font(1, .bold))
                .id(i)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: fontSize * 0.5)), removal: .opacity))
            secondary(i + 1).font(font(0.6, .semibold))
        }
        .padding(.horizontal, style == .card ? fontSize * 0.9 : 0)
        .padding(.vertical, style == .card ? fontSize * 0.6 : 0)
        .background {
            if style == .card {
                RoundedRectangle(cornerRadius: fontSize * 0.6, style: .continuous)
                    .fill(.black.opacity(0.55))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: fontSize * 0.6, style: .continuous))
            }
        }
        .modifier(Outline(on: style != .card))
    }

    // MARK: Spotlight — the current line only, very large

    private func spotlight(_ i: Int) -> some View {
        current(i, dim: ink.withAlphaComponent(0.45))
            .font(font(1.45, .black))
            .id(i)
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92)), removal: .opacity))
            .modifier(Outline(on: true))
    }

    // MARK: Glow — neon light in the accent colour

    private func glow(_ i: Int) -> some View {
        VStack(spacing: fontSize * 0.4) {
            current(i, dim: ink.withAlphaComponent(0.32), lit: ink.blended(withFraction: 0.7, of: accent) ?? accent)
                .font(font(1.15, .heavy))
                .shadow(color: .black.opacity(0.6), radius: 1.5)
                .background {
                    current(i, dim: .clear).font(font(1.15, .heavy))
                        .blur(radius: fontSize * 0.28)
                        .opacity(0.95)
                }
                .background {
                    current(i, dim: .clear).font(font(1.15, .heavy))
                        .blur(radius: fontSize * 0.9)
                        .opacity(0.6)
                }
                .id(i)
                .transition(.opacity)
            secondary(i + 1).font(font(0.55, .medium))
                .shadow(color: .black.opacity(0.8), radius: 4)
        }
    }

    // MARK: Stack — five lines that scroll up, fading and blurring away from the centre

    private func stack(_ i: Int) -> some View {
        VStack(spacing: fontSize * 0.3) {
            ForEach(max(i - 2, -2)...(i + 2), id: \.self) { j in
                let d = abs(j - i)
                Group {
                    if j == i { current(i, dim: ink.withAlphaComponent(0.4)) }
                    else { Text(lineText(j)).foregroundStyle(Color(nsColor: soft)) }
                }
                .font(font(d == 0 ? 1 : 0.62, d == 0 ? .bold : .semibold))
                .opacity(d == 0 ? 1 : d == 1 ? 0.55 : 0.25)
                .blur(radius: CGFloat(d) * 1.2)
                .transition(.opacity)
            }
        }
        .modifier(Outline(on: true))
    }

    // MARK: Focus — one word at a time, huge, with the line underneath

    private func focus(_ i: Int) -> some View {
        let words = lines.indices.contains(i) ? lines[i].words : []
        let w = words.lastIndex(where: { $0.start <= time })
        let word = w.map { words[$0].text.trimmingCharacters(in: .whitespaces) } ?? "♪"
        return VStack(spacing: fontSize * 0.5) {
            Text(word)
                .font(font(2.2, .black))
                .foregroundStyle(accentColor)
                .lineLimit(1)
                .id("\(i)-\(w ?? -1)")
                .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .opacity))
                .animation(.spring(duration: 0.25, bounce: 0.4), value: w)
            current(i, dim: ink.withAlphaComponent(0.4))
                .font(font(0.5, .semibold))
        }
        .modifier(Outline(on: true))
    }

    // MARK: Typewriter — words appear only as they are sung

    private func typewriter(_ i: Int) -> some View {
        current(i, dim: .clear)
            .font(.system(size: fontSize * 1.1, weight: .bold, design: .monospaced))
            .id(i)
            .transition(.opacity)
            .modifier(Outline(on: true))
    }

    // MARK: Helpers

    private func font(_ scale: CGFloat, _ weight: Font.Weight) -> Font {
        typeface.font(size: fontSize * scale, weight: weight)
    }

    private func lineText(_ i: Int) -> String {
        guard lines.indices.contains(i) else { return " " }
        return lines[i].text.isEmpty ? "♪" : lines[i].text
    }

    @ViewBuilder private func secondary(_ i: Int) -> some View {
        Text(lines.indices.contains(i) ? lineText(i) : "")
            .foregroundStyle(Color(nsColor: soft).opacity(0.55))
    }

    @ViewBuilder private func current(_ i: Int, dim: NSColor, lit: NSColor? = nil) -> some View {
        if !lines.indices.contains(i) || lines[i].words.isEmpty {
            Text("♪").foregroundStyle(accentColor.opacity(0.85))
        } else {
            Text(highlighted(lines[i], dim: dim, lit: lit ?? accent))
        }
    }

    /// Each word fades from `dim` to the accent colour as it is sung.
    private func highlighted(_ line: LyricLine, dim: NSColor, lit: NSColor) -> AttributedString {
        var out = AttributedString()
        for w in line.words {
            let p = max(0, min(1, (time - w.start) / max(w.end - w.start, 0.05)))
            var piece = AttributedString(w.text)
            piece.foregroundColor = Color(nsColor: dim.blended(withFraction: p, of: lit) ?? lit)
            out += piece
        }
        return out
    }
}

/// Dark edge so light text stays readable over any background.
struct Outline: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(on ? 0.9 : 0), radius: 2)
            .shadow(color: .black.opacity(on ? 0.7 : 0), radius: 10, y: 2)
    }
}

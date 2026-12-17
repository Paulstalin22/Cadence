import SwiftUI

/// Small view state. (@State needs a compiler plugin that the command-line tools lack.)
final class Flag: ObservableObject { @Published var on = false }
final class Step: ObservableObject { @Published var k = 0 }
final class PreviewState: ObservableObject {
    @Published var style: Settings.Style
    @Published var mood: Mood? = nil       // "try a mood" in the Mood panel
    let start = Date()
    init(_ style: Settings.Style) { self.style = style }
}

// MARK: - Sample song for previews (made-up lyrics, so previews play with no music on)

@MainActor
enum SampleSong {
    static let length = 24.0
    static let lines: [LyricLine] = LRCParser.parse("""
        [00:01.00]Under the city lights we run tonight
        [00:05.00]Hold my hand and never let it go
        [00:09.00]Every star is burning just for you
        [00:13.00]Dance with me until the sun comes home
        [00:17.00]Love is louder than the rain
        [00:21.00]
        """, duration: length)

    /// A made-up "album cover" for when nothing is playing.
    static let art: NSImage = NSImage(size: NSSize(width: 600, height: 600), flipped: false) { r in
        NSGradient(colors: [NSColor(red: 0.18, green: 0.10, blue: 0.40, alpha: 1),
                            NSColor(red: 0.85, green: 0.35, blue: 0.35, alpha: 1)])?.draw(in: r, angle: -60)
        for (x, y, d, c) in [(0.7, 0.7, 0.5, NSColor.systemOrange), (0.25, 0.3, 0.45, .systemPink), (0.6, 0.2, 0.3, .systemPurple)] {
            c.withAlphaComponent(0.7).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.width * (x - d / 2), y: r.height * (y - d / 2),
                                        width: r.width * d, height: r.height * d)).fill()
        }
        return true
    }
    static let artSmall = art.shrunk(to: 64)
    static let color = AlbumColor.vivid(from: art) ?? .systemOrange
}

// MARK: - A scaled copy of the lock screen, drawn at a real screen size so it matches what you'll see

struct ScreenPreview: View {
    let style: Settings.Style
    @ObservedObject var settings: Settings
    @ObservedObject var engine: LyricsEngine
    let time: Double
    var live = true            // moving background and clock; tiles use a plain one
    var mood: Mood? = nil      // show this mood's effect even if it's switched off
    var minFont: Double = 0

    static let screen = CGSize(width: 1512, height: 982)

    var body: some View {
        GeometryReader { g in
            content
                .frame(width: Self.screen.width, height: Self.screen.height)
                .scaleEffect(g.size.width / Self.screen.width, anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .aspectRatio(Self.screen.width / Self.screen.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var playing: Bool { engine.albumArt != nil }
    private var accent: NSColor { settings.highlight(album: playing ? engine.albumColor : SampleSong.color) }

    private var content: some View {
        ZStack {
            if live && settings.backdrop != .off {
                AlbumBackdrop(art: settings.backdrop == .flow ? (engine.albumArtSmall ?? SampleSong.artSmall)
                                                               : (engine.albumArt ?? SampleSong.art),
                              mode: settings.backdrop)
            } else {
                LinearGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.24), Color(red: 0.33, green: 0.21, blue: 0.27)],
                               startPoint: .top, endPoint: .bottom)
            }
            if live && (settings.moodEffects || mood != nil) {
                MoodAtmosphere(lines: SampleSong.lines, time: time, accent: accent,
                               strength: settings.moodStrength.opacity, tag: settings.moodTag, forced: mood)
            }
            if live { clock }
            LyricsBlock(lines: SampleSong.lines, time: time, style: style, typeface: settings.typeface,
                        fontSize: CGFloat(max(settings.fontPoints, minFont)), accent: accent,
                        ink: settings.inkColor, soft: settings.softColor,
                        title: engine.track?.title ?? "Sample Song", artist: engine.track?.artist ?? "Cadence")
                .frame(maxWidth: Self.screen.width * 0.94)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: live ? settings.lockPosition.alignment : .center)
                .padding(.vertical, 90)
        }
    }

    private var clock: some View {
        VStack(spacing: 0) {
            Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: 28, weight: .semibold))
            Text(Date.now, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                .font(.system(size: 120, weight: .bold, design: .rounded))
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 50)
    }
}

// MARK: - The window

struct SettingsView: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var settings: Settings
    @StateObject private var ui: PreviewState
    private var previewing: Settings.Style { ui.style }

    init(engine: LyricsEngine, settings: Settings) {
        self.engine = engine
        self.settings = settings
        _ui = StateObject(wrappedValue: PreviewState(settings.style))
    }

    private static let bg = Color(red: 0.075, green: 0.075, blue: 0.09)

    var body: some View {
        VStack(spacing: 0) {
            TopBar(engine: engine, settings: settings, ui: ui)
            Divider().opacity(0.4)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    stage
                    info
                    Divider().opacity(0.4)
                    allStyles
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
            }
        }
        .frame(minWidth: 960, minHeight: 760)
        .background(Self.bg)
        .preferredColorScheme(.dark)
        .sheet(isPresented: Binding(get: { !settings.onboarded }, set: { if !$0 { settings.onboarded = true } })) {
            Welcome(engine: engine, settings: settings)
        }
    }

    // Live preview with arrows to step through styles.
    private var stage: some View {
        HStack(spacing: 18) {
            arrow("chevron.left", step: -1)
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                ScreenPreview(style: previewing, settings: settings, engine: engine,
                              time: ctx.date.timeIntervalSince(ui.start).truncatingRemainder(dividingBy: SampleSong.length),
                              mood: ui.mood)
            }
            .frame(maxWidth: 780)
            .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
            arrow("chevron.right", step: 1)
        }
        .frame(maxWidth: .infinity)
    }

    private func arrow(_ icon: String, step: Int) -> some View {
        Button {
            let all = Settings.Style.allCases
            let k = all.firstIndex(of: previewing)!
            ui.style = all[(k + step + all.count) % all.count]
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(step < 0 ? "Previous style" : "Next style")
    }

    private var info: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(previewing.rawValue).font(.system(size: 24, weight: .bold))
                    Text(previewing.group)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(.white.opacity(0.1)))
                        .foregroundStyle(.secondary)
                }
                Text(previewing.blurb).foregroundStyle(.secondary)
            }
            Spacer()
            let pinned = settings.pinned.contains(previewing)
            Button { settings.togglePin(previewing) } label: {
                Label(pinned ? "Pinned" : "Pin to Menu", systemImage: pinned ? "pin.fill" : "pin")
            }
            .controlSize(.large)
            .help(pinned ? "Remove from the menu bar menu" : "Add to the menu bar menu for quick switching")
            if previewing == settings.style {
                Label("In use", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
                    .frame(minWidth: 130)
            } else {
                Button("Use This Style") { settings.style = previewing }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minWidth: 130)
            }
        }
    }

    private var allStyles: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("All Styles").font(.system(size: 17, weight: .semibold))
            ForEach(["Lines", "Moving Words", "Scenes", "Screens"], id: \.self) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16)], spacing: 16) {
                        ForEach(Settings.Style.allCases.filter { $0.group == group }, id: \.self) { st in
                            tile(st)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ st: Settings.Style) -> some View {
        let inUse = st == settings.style
        return VStack(alignment: .leading, spacing: 7) {
            ScreenPreview(style: st, settings: settings, engine: engine, time: 11, live: false, minFont: 110)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(st == previewing ? Color.accentColor : .white.opacity(0.08),
                                      lineWidth: st == previewing ? 2.5 : 1)
                }
            HStack(spacing: 5) {
                Text(st.rawValue).font(.system(size: 13, weight: .medium))
                if inUse { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12)) }
                Spacer()
                if settings.pinned.contains(st) { Image(systemName: "pin.fill").foregroundStyle(.secondary).font(.system(size: 10)) }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { ui.style = st }
        .help("Click to preview")
    }
}

// MARK: - Top bar: player status on the left, settings panels on the right

struct TopBar: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var settings: Settings
    @ObservedObject var ui: PreviewState

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 22, height: 22)
            Text("Cadence").font(.system(size: 15, weight: .semibold))
            Spacer().frame(width: 10)
            PlayerPill(name: "Spotify", bundleID: "com.spotify.client", engine: engine)
            PlayerPill(name: "Music", bundleID: "com.apple.Music", engine: engine)
            Spacer()
            PanelButton(title: "Size", icon: "textformat.size") { SizePanel(settings: settings) }
            PanelButton(title: "Font", icon: "textformat") { FontPanel(settings: settings) }
            PanelButton(title: "Lock Screen", icon: "lock.fill") { LockPanel(settings: settings) }
            PanelButton(title: "Colours", icon: "paintpalette.fill") { ColourPanel(settings: settings) }
            PanelButton(title: "Mood", icon: "theatermasks.fill", onClose: { ui.mood = nil }) { MoodPanel(settings: settings, ui: ui) }
        }
        .padding(.leading, 84)   // room for the window's close/minimise buttons
        .padding(.trailing, 18)
        .frame(height: 52)
    }
}

struct PanelButton<Panel: View>: View {
    let title: String
    let icon: String
    var onClose: () -> Void = {}
    @ViewBuilder let panel: () -> Panel
    @StateObject private var open = Flag()

    var body: some View {
        Button { open.on.toggle() } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(Capsule().fill(.white.opacity(open.on ? 0.18 : 0.08)))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open.on, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.headline)
                panel()
            }
            .padding(18)
            .frame(width: 320)
        }
        .onChange(of: open.on) { _, on in if !on { onClose() } }
    }
}

// MARK: Panels

struct SizePanel: View {
    @ObservedObject var settings: Settings
    var body: some View {
        HStack {
            Image(systemName: "textformat.size.smaller")
            Slider(value: $settings.fontPoints, in: 20...90, step: 1)
            Image(systemName: "textformat.size.larger")
        }
        HStack {
            ForEach(Settings.Size.allCases, id: \.self) { s in
                Button(s.rawValue) { settings.fontPoints = s.points }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            Spacer()
            Button("Reset") { settings.fontPoints = Settings.defaultPoints }.controlSize(.small)
        }
        Text("\(Int((settings.fontPoints / Settings.defaultPoints * 100).rounded()))%  ·  \(Int(settings.fontPoints)) pt")
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }
}

struct FontPanel: View {
    @ObservedObject var settings: Settings
    var body: some View {
        VStack(spacing: 2) {
            ForEach(Settings.Typeface.allCases, id: \.self) { t in
                Button { settings.typeface = t } label: {
                    HStack(spacing: 12) {
                        Text("Aa").font(t.font(size: 22, weight: .semibold)).frame(width: 44, alignment: .leading)
                        Text(t.rawValue).font(t.font(size: 14, weight: .regular))
                        Spacer()
                        if t == settings.typeface { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(t == settings.typeface ? .white.opacity(0.08) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct LockPanel: View {
    @ObservedObject var settings: Settings
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Show lyrics on the lock screen", isOn: $settings.lockScreen)
                .disabled(!LockScreenLayer.shared.available)
            Toggle("Also show while unlocked", isOn: Binding(get: { !settings.onlyLockScreen },
                                                            set: { settings.onlyLockScreen = !$0 }))
            Toggle("Keep the screen awake while music plays", isOn: $settings.keepAwake)
            Toggle("Hide when paused", isOn: $settings.hideWhenPaused)
            if NSScreen.screens.count > 1 {
                Divider()
                Text("Displays").font(.caption).foregroundStyle(.secondary)
                ForEach(NSScreen.screens, id: \.localizedName) { screen in
                    Toggle(screen.localizedName, isOn: Binding(
                        get: { settings.shows(screen) },
                        set: { on in
                            if on { settings.hiddenDisplays.remove(screen.localizedName) }
                            else { settings.hiddenDisplays.insert(screen.localizedName) }
                        }))
                }
            }
            Divider()
            labeled("Background") {
                Picker("", selection: $settings.backdrop) {
                    ForEach(Settings.Backdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            labeled("Position when locked") { positions($settings.lockPosition) }
            labeled("Position when unlocked") { positions($settings.position) }
                .disabled(settings.onlyLockScreen)
                .opacity(settings.onlyLockScreen ? 0.4 : 1)
        }
    }

    private func labeled<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            c()
        }
    }

    private func positions(_ b: Binding<Settings.Position>) -> some View {
        Picker("", selection: b) {
            ForEach(Settings.Position.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
    }
}

struct ColourPanel: View {
    @ObservedObject var settings: Settings
    private let presets: [Settings.Accent] = [.white, .sunshine, .rose, .mint, .sky]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Match the album cover", isOn: Binding(get: { settings.accent == .album },
                                                         set: { settings.accent = $0 ? .album : .sunshine }))
            Text("Words light up in the brightest colour on the cover. Black-and-white covers use white.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Highlight colour").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(presets, id: \.self) { a in
                    Circle().fill(Color(nsColor: a.color))
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(.white, lineWidth: settings.accent == a ? 2.5 : 0).padding(-4))
                        .onTapGesture { settings.accent = a }
                        .help(a.rawValue)
                }
                Spacer()
                ColorPicker("Custom", selection: Binding(get: { Color(nsColor: settings.customColor) },
                                                         set: { settings.customColor = NSColor($0); settings.accent = .custom }),
                            supportsOpacity: false)
            }
            .opacity(settings.accent == .album ? 0.4 : 1)
            Divider()
            HStack {
                ColorPicker("Lyric text", selection: Binding(get: { Color(nsColor: settings.inkColor) },
                                                             set: { settings.inkColor = NSColor($0) }), supportsOpacity: false)
                Spacer()
                ColorPicker("Other lines", selection: Binding(get: { Color(nsColor: settings.softColor) },
                                                              set: { settings.softColor = NSColor($0) }), supportsOpacity: false)
            }
            HStack {
                Text("Chat, Alerts and Terminal keep their own colours.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Reset Colours") { settings.resetColours() }.controlSize(.small)
            }
        }
    }
}

// MARK: - Player status: a dot per player, with a checklist of what has to be true for lyrics to show

struct PlayerPill: View {
    let name: String
    let bundleID: String
    @ObservedObject var engine: LyricsEngine
    @StateObject private var open = Flag()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let s = PlayerState(name: name, bundleID: bundleID, engine: engine)
            Button { open.on.toggle() } label: {
                HStack(spacing: 6) {
                    Circle().fill(s.dot).frame(width: 8, height: 8)
                    Text(name).font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("\(name): click for details")
            .popover(isPresented: $open.on, arrowEdge: .bottom) { PlayerChecklist(state: s, engine: engine) }
        }
    }
}

@MainActor
struct PlayerState {
    let name: String
    let running: Bool
    let permitted: Bool
    let mine: Bool
    let lyricsOK: Bool

    init(name: String, bundleID: String, engine: LyricsEngine) {
        self.name = name
        running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
        permitted = engine.status != .permissionNeeded
        mine = engine.track?.source == name
        lyricsOK = mine && (engine.status == .wordSynced || engine.status == .synced)
    }

    var dot: Color {
        if !running { return .gray }
        if !permitted { return .red }
        return lyricsOK ? .green : .yellow
    }
}

struct PlayerChecklist: View {
    let state: PlayerState
    @ObservedObject var engine: LyricsEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(state.name).font(.headline)
            row(state.running, "\(state.name) is open",
                state.running ? "Cadence can follow it." : "Open \(state.name) to use it with Cadence.")
            row(state.running ? state.permitted : nil, "Cadence can read what's playing",
                state.permitted ? "Permission granted." : "macOS permission was turned down.")
            if !state.permitted {
                HStack {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                    Button("Ask Again") {
                        // Clears Cadence's permission so macOS asks afresh on the next check.
                        let p = Process()
                        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                        p.arguments = ["reset", "AppleEvents", Bundle.main.bundleIdentifier ?? "local.cadence.lyrics"]
                        try? p.run()
                    }
                }
                .controlSize(.small)
                .padding(.leading, 26)
            }
            row(state.mine, "What's playing",
                state.mine ? engine.track.map { "\($0.title) — \($0.artist)" } ?? "" : "Nothing from \(state.name) right now.")
            row(state.mine ? state.lyricsOK : nil, "Lyrics found",
                state.mine ? engine.status.label : "Play a song to check.")
            if state.mine {
                Divider()
                Text("Lyrics early or late?").font(.subheadline.weight(.semibold))
                HStack {
                    Button("Earlier") { engine.nudge(0.25) }
                    Button("Later") { engine.nudge(-0.25) }
                    Button("Reset") { engine.nudge(0) }
                    Spacer()
                    Text(String(format: "%+.2fs", engine.offset)).monospacedDigit().foregroundStyle(.secondary)
                }
                .controlSize(.small)
                Text("Saved for this song only.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 330)
    }

    /// ok: true = done, false = problem, nil = can't tell yet.
    private func row(_ ok: Bool?, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok == true ? "checkmark.circle.fill" : ok == false ? "xmark.circle.fill" : "circle.dashed")
                .foregroundStyle(ok == true ? Color.green : ok == false ? Color.red : Color.secondary)
                .font(.system(size: 15))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - First run: four short steps

struct Welcome: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var settings: Settings
    @StateObject private var step = Step()

    private let pages: [(icon: String, title: String, text: String)] = [
        ("lock.display", "Lyrics on your lock screen",
         "Cadence shows the words of whatever you're playing, lighting up word by word, right on your lock screen."),
        ("music.note.list", "Connect your player",
         "Play a song in Spotify or Music. When macOS asks whether Cadence may control it, choose Allow. That's how Cadence knows the song and where you are in it."),
        ("square.grid.2x2", "Pick a style",
         "Below the preview are all the styles. Click one to preview it, then Use This Style. Pin your favourites to the menu bar to switch mid-song."),
        ("keyboard", "Lock and enjoy",
         "Press Control-Command-Q while music plays. Touch any key or the trackpad and the lyrics step aside so you can type your password."),
    ]

    var body: some View {
        let p = pages[step.k]
        VStack(spacing: 18) {
            Image(systemName: p.icon)
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(Color(nsColor: settings.highlight(album: engine.albumColor ?? SampleSong.color)))
                .frame(height: 64)
            Text(p.title).font(.system(size: 24, weight: .bold))
            Text(p.text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if step.k == 1 {
                Label(engine.track.map { "Now playing: \($0.title) — \($0.artist)" } ?? "Waiting for a song…",
                      systemImage: engine.track == nil ? "hourglass" : "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(engine.track == nil ? Color.secondary : Color.green)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { k in
                    Circle().fill(k == step.k ? Color.primary : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
                }
            }
            HStack {
                if step.k > 0 { Button("Back") { step.k -= 1 } } else { Button("Skip") { settings.onboarded = true } }
                Spacer()
                if step.k < pages.count - 1 {
                    Button("Next") { step.k += 1 }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Get Started") { settings.onboarded = true }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(width: 460, height: 400)
        .animation(.easeInOut(duration: 0.2), value: step.k)
    }
}

// MARK: - Mood: effects that match how each line feels

struct MoodPanel: View {
    @ObservedObject var settings: Settings
    @ObservedObject var ui: PreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Mood effects on the lock screen", isOn: $settings.moodEffects)
            Text("Cadence reads how each line feels and fills the screen to match: hearts, rain, club lights, fireflies and more. Themes like Terminal, Chat and Alerts follow the mood either way.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Strength").font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: $settings.moodStrength) {
                        ForEach(Settings.MoodStrength.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                }
                Toggle("Show the mood tag", isOn: $settings.moodTag)
            }
            .disabled(!settings.moodEffects)
            .opacity(settings.moodEffects ? 1 : 0.4)
            Divider()
            Text("Try a mood in the preview").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], spacing: 6) {
                ForEach(Mood.allCases, id: \.self) { m in
                    Button { ui.mood = ui.mood == m ? nil : m } label: {
                        Text("\(m.emoji) \(m.label)")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(ui.mood == m ? 0.2 : 0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

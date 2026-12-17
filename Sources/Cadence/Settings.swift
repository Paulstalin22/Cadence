import SwiftUI

@MainActor
final class Settings: ObservableObject {
    enum Style: String, CaseIterable {
        case classic = "Classic", card = "Card", spotlight = "Spotlight", glow = "Glow", stack = "Stack"
        case focus = "Focus", lens = "Lens", drift = "Drift", typewriter = "Typewriter", symbols = "Symbols"
        case terminal = "Terminal", stars = "Stars", branch = "Branch", web = "Web"
        case chat = "Chat", alerts = "Alerts"
        case karaoke = "Karaoke", subtitles = "Subtitles", bubbles = "Bubbles", equalizer = "Equalizer"
        case vinyl = "Vinyl", notes = "Notes", post = "Post"

        var group: String {
            switch self {
            case .classic, .card, .spotlight, .glow, .stack, .karaoke, .subtitles: return "Lines"
            case .focus, .lens, .drift, .typewriter, .symbols, .bubbles: return "Moving Words"
            case .terminal, .stars, .branch, .web, .equalizer, .vinyl: return "Scenes"
            case .chat, .alerts, .notes, .post: return "Screens"
            }
        }
        /// Screens styles keep their own look and ignore the text colours.
        var ownColours: Bool { group == "Screens" || self == .terminal }

        var blurb: String {
            switch self {
            case .classic: return "Three lines, the middle one lighting word by word."
            case .card: return "Classic, on a dark frosted card."
            case .spotlight: return "Just the line being sung, very large."
            case .glow: return "The current line lit in neon, in your highlight colour."
            case .stack: return "Five lines scrolling up, blurring away from the centre."
            case .focus: return "One huge word at a time, with the line beneath it."
            case .lens: return "Three words stacked, the one being sung magnified."
            case .drift: return "Words land on a wall that slowly turns in 3D."
            case .typewriter: return "Words appear only as they're sung."
            case .symbols: return "Icons light up above the words that have one."
            case .terminal: return "The lyric typed out as code, under a blinking cursor."
            case .stars: return "Each word becomes a star, joined to the last as it's sung."
            case .branch: return "A line grows across the screen, lighting a node for each word."
            case .web: return "Each line spins a web, one strand for every word."
            case .chat: return "The song as a message thread, a bubble for every line."
            case .alerts: return "Each line arrives as a notification card."
            case .karaoke: return "Colour sweeps through each word, with a ball bouncing on the beat."
            case .subtitles: return "A film caption, each word settling in as it's sung."
            case .bubbles: return "Every word floats up in its own soap bubble."
            case .equalizer: return "A bar for each word that jumps as it's sung."
            case .vinyl: return "A record spins beside the lyrics, the mood on its label."
            case .notes: return "Each line on a handwritten sticky note."
            case .post: return "The song as a social post, the likes climbing as it plays."
            }
        }
    }
    enum MoodStrength: String, CaseIterable {
        case subtle = "Subtle", balanced = "Balanced", full = "Full"
        var opacity: Double { [.subtle: 0.45, .balanced: 0.75, .full: 1.0][self]! }
    }
    enum Backdrop: String, CaseIterable { case cover = "Moving Cover", flow = "Colour Flow", off = "Off" }
    enum Typeface: String, CaseIterable {
        case rounded = "SF Rounded", pro = "SF Pro", newYork = "New York", mono = "SF Mono"
        case helvetica = "Helvetica Neue", avenir = "Avenir Next", futura = "Futura", didot = "Didot"
        func font(size: CGFloat, weight: Font.Weight) -> Font {
            switch self {
            case .rounded: return .system(size: size, weight: weight, design: .rounded)
            case .pro: return .system(size: size, weight: weight)
            case .newYork: return .system(size: size, weight: weight, design: .serif)
            case .mono: return .system(size: size, weight: weight, design: .monospaced)
            default: return .custom(rawValue, size: size).weight(weight)
            }
        }
    }
    /// Quick size presets; the window also has a free slider.
    enum Size: String, CaseIterable {
        case small = "Small", medium = "Medium", large = "Large", huge = "Huge"
        var points: Double { [.small: 26, .medium: 36, .large: 50, .huge: 68][self]! }
    }
    static let defaultPoints = 36.0
    enum Position: String, CaseIterable {
        case top = "Top", center = "Center", bottom = "Bottom"
        var alignment: Alignment { [.top: .top, .center: .center, .bottom: .bottom][self]! }
    }
    enum Accent: String, CaseIterable {
        case album = "Album Cover", white = "White", sunshine = "Sunshine", rose = "Rose", mint = "Mint", sky = "Sky", custom = "Custom"
        var color: NSColor {
            switch self {
            case .album, .white, .custom: return .white
            case .sunshine: return NSColor(red: 1.00, green: 0.84, blue: 0.30, alpha: 1)
            case .rose: return NSColor(red: 1.00, green: 0.45, blue: 0.62, alpha: 1)
            case .mint: return NSColor(red: 0.45, green: 0.95, blue: 0.75, alpha: 1)
            case .sky: return NSColor(red: 0.45, green: 0.78, blue: 1.00, alpha: 1)
            }
        }
    }

    private let d = UserDefaults.standard

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var style: Style {
        didSet {
            d.set(style.rawValue, forKey: "style")
            // Record who changed it, to trace unexpected switches.
            let caller = Thread.callStackSymbols.dropFirst(2).prefix(6)
                .compactMap { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).first.map(String.init) }
                .joined(separator: " < ")
            Log.write("style \(oldValue.rawValue) -> \(style.rawValue) from \(caller)")
        }
    }
    @Published var typeface: Typeface { didSet { d.set(typeface.rawValue, forKey: "typeface") } }
    @Published var backdrop: Backdrop { didSet { d.set(backdrop.rawValue, forKey: "backdrop") } }
    @Published var fontPoints: Double { didSet { d.set(fontPoints, forKey: "fontPoints") } }
    @Published var customColor: NSColor { didSet { d.set(customColor.hexString, forKey: "customColor") } }
    @Published var position: Position { didSet { d.set(position.rawValue, forKey: "position") } }
    @Published var accent: Accent { didSet { d.set(accent.rawValue, forKey: "accent") } }
    /// Displays (by name) that should not show lyrics.
    @Published var hiddenDisplays: Set<String> { didSet { d.set(Array(hiddenDisplays), forKey: "hiddenDisplays") } }
    /// Styles pinned to the menu bar menu.
    @Published var pinned: [Style] { didSet { d.set(pinned.map(\.rawValue), forKey: "pinned") } }
    @Published var inkColor: NSColor { didSet { d.set(inkColor.hexString, forKey: "inkColor") } }
    @Published var softColor: NSColor { didSet { d.set(softColor.hexString, forKey: "softColor") } }
    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }
    @Published var moodEffects: Bool { didSet { d.set(moodEffects, forKey: "moodEffects") } }
    @Published var moodStrength: MoodStrength { didSet { d.set(moodStrength.rawValue, forKey: "moodStrength") } }
    @Published var moodTag: Bool { didSet { d.set(moodTag, forKey: "moodTag") } }
    @Published var hideWhenPaused: Bool { didSet { d.set(hideWhenPaused, forKey: "hideWhenPaused") } }
    @Published var lockScreen: Bool { didSet { d.set(lockScreen, forKey: "lockScreen") } }
    @Published var lockPosition: Position { didSet { d.set(lockPosition.rawValue, forKey: "lockPosition") } }
    @Published var keepAwake: Bool { didSet { d.set(keepAwake, forKey: "keepAwake") } }
    @Published var onlyLockScreen: Bool { didSet { d.set(onlyLockScreen, forKey: "onlyLockScreen") } }

    init() {
        d.register(defaults: ["enabled": true, "hideWhenPaused": true, "lockScreen": true, "keepAwake": true, "onlyLockScreen": true])
        enabled = d.bool(forKey: "enabled")
        style = Style(rawValue: d.string(forKey: "style") ?? "") ?? .classic
        typeface = Typeface(rawValue: d.string(forKey: "typeface") ?? "") ?? .rounded
        backdrop = Backdrop(rawValue: d.string(forKey: "backdrop") ?? "") ?? .cover
        let oldSize = Size(rawValue: d.string(forKey: "size") ?? "")?.points   // from before the slider
        fontPoints = d.object(forKey: "fontPoints") as? Double ?? oldSize ?? Self.defaultPoints
        customColor = NSColor(hex: d.string(forKey: "customColor") ?? "") ?? NSColor(red: 0.62, green: 0.55, blue: 1, alpha: 1)
        position = Position(rawValue: d.string(forKey: "position") ?? "") ?? .bottom
        accent = Accent(rawValue: d.string(forKey: "accent") ?? "") ?? .sunshine
        hiddenDisplays = Set(d.stringArray(forKey: "hiddenDisplays") ?? [])
        pinned = (d.stringArray(forKey: "pinned") ?? ["Stars", "Classic", "Chat"]).compactMap(Style.init(rawValue:))
        inkColor = NSColor(hex: d.string(forKey: "inkColor") ?? "") ?? .white
        softColor = NSColor(hex: d.string(forKey: "softColor") ?? "") ?? .white
        onboarded = d.bool(forKey: "onboarded")
        moodEffects = d.bool(forKey: "moodEffects")
        moodStrength = MoodStrength(rawValue: d.string(forKey: "moodStrength") ?? "") ?? .balanced
        moodTag = d.object(forKey: "moodTag") as? Bool ?? true
        hideWhenPaused = d.bool(forKey: "hideWhenPaused")
        lockScreen = d.bool(forKey: "lockScreen")
        lockPosition = Position(rawValue: d.string(forKey: "lockPosition") ?? "") ?? .center
        keepAwake = d.bool(forKey: "keepAwake")
        onlyLockScreen = d.bool(forKey: "onlyLockScreen")
    }

    func togglePin(_ s: Style) {
        if let k = pinned.firstIndex(of: s) { pinned.remove(at: k) } else { pinned.append(s) }
    }

    func resetColours() {
        accent = .album
        inkColor = .white
        softColor = .white
    }

    func shows(_ screen: NSScreen) -> Bool { !hiddenDisplays.contains(screen.localizedName) }

    /// The colour words light up in.
    func highlight(album: NSColor?) -> NSColor {
        switch accent {
        case .album: return album ?? .white
        case .custom: return customColor
        default: return accent.color
        }
    }
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    convenience init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                  blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

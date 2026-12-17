import AppKit
import SwiftUI
import ServiceManagement

final class ClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, checked: Bool = false, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let settings = Settings()
    let engine = LyricsEngine()
    var overlay: OverlayController!
    var statusItem: NSStatusItem!
    let awake = DisplayAwake()
    var awakeTimer: Timer?
    var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "music.mic", accessibilityDescription: "Cadence")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        overlay = OverlayController(engine: engine, settings: settings)   // builds its windows itself
        engine.start()
        // Register as a login item the first time Cadence runs from Applications.
        if !UserDefaults.standard.bool(forKey: "loginItemOffered"),
           Bundle.main.bundlePath.hasPrefix("/Applications/") {
            UserDefaults.standard.set(true, forKey: "loginItemOffered")
            setOpenAtLogin(true)
        }
        _ = ScreenLockState.shared
        awakeTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.awake.set(self.settings.keepAwake && self.settings.enabled && self.engine.isPlaying && !self.engine.lines.isEmpty
                              && (!self.settings.onlyLockScreen || ScreenLockState.shared.isLocked))
            }
        }
        // Show the window the first time, so people can find their way around.
        if !UserDefaults.standard.bool(forKey: "windowShown") {
            UserDefaults.standard.set(true, forKey: "windowShown")
            openWindow()
        }
    }

    /// Opening Cadence again from Finder or Spotlight brings the window up.
    nonisolated func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { openWindow() }
        return false
    }

    // MARK: Window (the Dock icon shows only while it's open)

    func openWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 860),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Cadence"
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(red: 0.075, green: 0.075, blue: 0.09, alpha: 1)
            let host = NSHostingController(rootView: SettingsView(engine: engine, settings: settings))
            host.sizingOptions = []
            w.contentViewController = host
            w.setContentSize(NSSize(width: 1060, height: 860))
            w.center()
            w.setFrameAutosaveName("CadenceWindow")
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)   // you asked for it, so come to the front
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { NSApp.setActivationPolicy(.accessory) }
    }

    // MARK: Menu bar menu: just what you reach for mid-song; everything else is in the window

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated { build(menu) }
    }

    private func build(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = settings

        let header = NSMenuItem(title: engine.track.map { "\($0.title) — \($0.artist)" } ?? "Nothing playing",
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let status = NSMenuItem(title: engine.status.label, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if case .failed = engine.status { menu.addItem(ClosureItem("Try Again") { [weak self] in self?.engine.retry() }) }
        menu.addItem(.separator())

        let open = ClosureItem("Open Cadence…") { [weak self] in self?.openWindow() }
        open.keyEquivalent = ","
        menu.addItem(open)
        menu.addItem(.separator())

        menu.addItem(ClosureItem("Show Lyrics", checked: s.enabled) { s.enabled.toggle() })
        menu.addItem(ClosureItem("Only on Lock Screen", checked: s.onlyLockScreen) { s.onlyLockScreen.toggle() })
        menu.addItem(ClosureItem("Mood Effects", checked: s.moodEffects) { s.moodEffects.toggle() })
        if !s.pinned.isEmpty {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: "Pinned Styles"))
            for st in s.pinned { menu.addItem(ClosureItem(st.rawValue, checked: st == s.style) { s.style = st }) }
        }
        let styleItem = NSMenuItem(title: s.pinned.isEmpty ? "Style" : "All Styles", action: nil, keyEquivalent: "")
        let styleMenu = NSMenu()
        var lastGroup = ""
        for st in Settings.Style.allCases {
            if st.group != lastGroup {
                if !lastGroup.isEmpty { styleMenu.addItem(.separator()) }
                styleMenu.addItem(NSMenuItem.sectionHeader(title: st.group))
                lastGroup = st.group
            }
            styleMenu.addItem(ClosureItem(st.rawValue, checked: st == s.style) { s.style = st })
        }
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)
        let sizeItem = NSMenuItem(title: "Text Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for sz in Settings.Size.allCases {
            sizeMenu.addItem(ClosureItem(sz.rawValue, checked: abs(s.fontPoints - sz.points) < 0.5) { s.fontPoints = sz.points })
        }
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)
        menu.addItem(ClosureItem("Keep Screen Awake While Playing", checked: s.keepAwake) { s.keepAwake.toggle() })

        let timing = NSMenuItem(title: String(format: "Timing for This Song (%+.2fs)", engine.offset), action: nil, keyEquivalent: "")
        let tm = NSMenu()
        tm.addItem(ClosureItem("Lyrics Earlier (+0.25s)") { [weak self] in self?.engine.nudge(0.25) })
        tm.addItem(ClosureItem("Lyrics Later (−0.25s)") { [weak self] in self?.engine.nudge(-0.25) })
        tm.addItem(ClosureItem("Reset") { [weak self] in self?.engine.nudge(0) })
        timing.submenu = tm
        timing.isEnabled = engine.track != nil
        menu.addItem(timing)
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Open at Login", checked: SMAppService.mainApp.status == .enabled) { [weak self] in
            self?.setOpenAtLogin(SMAppService.mainApp.status != .enabled)
        })
        menu.addItem(ClosureItem("About Cadence") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(options: [
                .credits: NSAttributedString(string: "Synced lyrics on your lock screen.\nLyrics from LRCLIB (lrclib.net).",
                                             attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]),
            ])
        })
        let quit = ClosureItem("Quit Cadence") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.write("open at login: \(error.localizedDescription)")
        }
        Log.write("open at login: status \(SMAppService.mainApp.status.rawValue)")
    }
}

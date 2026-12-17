import AppKit

MainActor.assumeIsolated {
    if let k = CommandLine.arguments.firstIndex(of: "--render-styles"), k + 1 < CommandLine.arguments.count {
        RenderTest.run(to: CommandLine.arguments[k + 1])
        exit(0)
    }
    if let k = CommandLine.arguments.firstIndex(of: "--render-backdrop"), k + 2 < CommandLine.arguments.count {
        RenderTest.backdrops(image: CommandLine.arguments[k + 1], to: CommandLine.arguments[k + 2])
        exit(0)
    }
    if let k = CommandLine.arguments.firstIndex(of: "--render-moods"), k + 1 < CommandLine.arguments.count {
        RenderTest.moods(to: CommandLine.arguments[k + 1])
        exit(0)
    }
    if let k = CommandLine.arguments.firstIndex(of: "--render-icon"), k + 1 < CommandLine.arguments.count {
        AppIconView.write(to: CommandLine.arguments[k + 1])
        exit(0)
    }
    // `--lookup <title> <artist> <album> <seconds>`: show what lyrics Cadence would find.
    if let k = CommandLine.arguments.firstIndex(of: "--lookup"), k + 4 < CommandLine.arguments.count {
        let a = CommandLine.arguments
        let t = Track(id: "test", title: a[k + 1], artist: a[k + 2], album: a[k + 3], duration: Double(a[k + 4]) ?? 0,
                      source: "Spotify", artworkURL: "")
        Task {
            switch await LyricsFetcher.shared.fetch(t) {
            case .synced(let lines, let words): print("synced, \(lines.count) lines, word timing: \(words)")
            case .plain: print("plain text only (cannot be shown)")
            case let other: print("\(other)")
            }
            exit(0)
        }
        RunLoop.main.run()
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    app.run()
}

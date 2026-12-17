import AppKit

struct Track: Equatable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Double   // seconds
    let source: String     // "Spotify" or "Music"
    let artworkURL: String // Spotify only; Music artwork is read separately
}

struct PlayerSnapshot {
    let track: Track?
    let position: Double
    let isPlaying: Bool
    let at: Date
    let permissionDenied: Bool
}

/// Reads what Spotify / Apple Music is playing via AppleScript.
/// Scripts check `is running` first so they never launch a player.
final class NowPlayingReader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "cadence.nowplaying")
    private lazy var spotify = NSAppleScript(source: Self.script(app: "Spotify", idProp: "id", durationExpr: "((duration of t) / 1000)", artExpr: "(artwork url of t)"))
    private lazy var music = NSAppleScript(source: Self.script(app: "Music", idProp: "persistent ID", durationExpr: "(duration of t)", artExpr: "\"\""))
    private lazy var musicArt = NSAppleScript(source: """
        if application "Music" is running then
            tell application "Music"
                try
                    return raw data of artwork 1 of current track
                end try
            end tell
        end if
        return ""
        """)

    private static func script(app: String, idProp: String, durationExpr: String, artExpr: String) -> String {
        """
        if application "\(app)" is running then
            tell application "\(app)"
                set pState to (player state as text)
                if pState is "stopped" then return ""
                try
                    set t to current track
                    set sep to (character id 30)
                    return ((\(idProp) of t) as text) & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & (\(durationExpr) as text) & sep & (player position as text) & sep & pState & sep & (\(artExpr) as text)
                on error
                    return ""
                end try
            end tell
        end if
        return ""
        """
    }

    /// Calls `done` on the main queue.
    func read(_ done: @escaping (PlayerSnapshot) -> Void) {
        queue.async {
            let snap = self.query()
            DispatchQueue.main.async { done(snap) }
        }
    }

    /// Cover image for a track: downloaded for Spotify, read from the app for Music.
    func artwork(for track: Track) async -> NSImage? {
        if track.source == "Music" {
            return await withCheckedContinuation { cont in
                queue.async {
                    let data = self.musicArt?.executeAndReturnError(nil).data
                    cont.resume(returning: data.flatMap { NSImage(data: $0) })
                }
            }
        }
        guard let url = URL(string: track.artworkURL), url.scheme == "https" else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return NSImage(data: data)
    }

    private struct Parsed { let track: Track; let position: Double; let playing: Bool }

    private func query() -> PlayerSnapshot {
        let (s, sDenied) = run(spotify, source: "Spotify")
        let (m, mDenied) = run(music, source: "Music")
        let now = Date()
        let pick: Parsed? = [s, m].compactMap { $0 }.first(where: { $0.playing }) ?? s ?? m
        return PlayerSnapshot(track: pick?.track,
                              position: pick?.position ?? 0,
                              isPlaying: pick?.playing ?? false,
                              at: now,
                              permissionDenied: pick == nil && (sDenied || mDenied))
    }

    private func run(_ script: NSAppleScript?, source: String) -> (Parsed?, Bool) {
        guard let script else { return (nil, false) }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err)
        if let err {
            let code = err[NSAppleScript.errorNumber] as? Int
            Log.write("\(source) script error \(code ?? 0): \(err[NSAppleScript.errorMessage] ?? "")")
            return (nil, code == -1743)   // errAEEventNotPermitted
        }
        guard let str = out.stringValue, !str.isEmpty else { return (nil, false) }
        let f = str.components(separatedBy: "\u{1E}")
        guard f.count >= 8 else { return (nil, false) }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let track = Track(id: f[0], title: f[1], artist: f[2], album: f[3], duration: num(f[4]), source: source, artworkURL: f[7])
        return (Parsed(track: track, position: num(f[5]), playing: f[6] == "playing"), false)
    }
}

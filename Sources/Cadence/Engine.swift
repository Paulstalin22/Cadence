import AppKit
import Combine

@MainActor
final class LyricsEngine: ObservableObject {
    enum Status: Equatable {
        case idle, searching, wordSynced, synced, unsynced, instrumental, notFound, permissionNeeded
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "Nothing playing"
            case .searching: return "Looking for lyrics…"
            case .wordSynced: return "Word-synced lyrics ✓"
            case .synced: return "Line-synced lyrics ✓ (word timing estimated)"
            case .unsynced: return "Only unsynced lyrics found"
            case .instrumental: return "Instrumental"
            case .notFound: return "No lyrics found"
            case .permissionNeeded: return "Needs permission to read Spotify/Music"
            case .failed(let m): return "Couldn't load lyrics: \(m)"
            }
        }
    }

    @Published private(set) var track: Track?
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var status: Status = .idle
    @Published private(set) var isPlaying = false
    @Published private(set) var offset: Double = 0
    @Published private(set) var albumColor: NSColor?
    @Published private(set) var albumArt: NSImage?
    @Published private(set) var albumArtSmall: NSImage?   // for the blurred flow background
    private var artTask: Task<Void, Never>?

    private var basePosition: Double = 0
    private var baseDate = Date()
    private let reader = NowPlayingReader()
    private var timer: Timer?
    private var fetchTask: Task<Void, Never>?
    private var polling = false

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    /// Playback position (plus the user's timing nudge) at a given moment.
    func time(at date: Date) -> Double {
        (isPlaying ? basePosition + date.timeIntervalSince(baseDate) : basePosition) + offset
    }

    func nudge(_ delta: Double) {
        guard let t = track else { return }
        offset = delta == 0 ? 0 : offset + delta
        Offsets.set(offset, for: t.id)
    }

    func retry() {
        guard let t = track else { return }
        load(t)
    }

    private func poll() {
        guard !polling else { return }
        polling = true
        reader.read { [weak self] snap in
            MainActor.assumeIsolated {
                self?.polling = false
                self?.apply(snap)
            }
        }
    }

    private func apply(_ s: PlayerSnapshot) {
        guard let t = s.track else {
            if track != nil || status != .idle {
                fetchTask?.cancel()
                track = nil; lines = []; isPlaying = false
            }
            status = s.permissionDenied ? .permissionNeeded : .idle
            return
        }
        if t.id != track?.id || t.title != track?.title {
            Log.write("now playing: \(t.title) — \(t.artist) [\(t.source)] at \(s.position)s, playing=\(s.isPlaying)")
            track = t
            offset = Offsets.get(t.id)
            sync(s)
            load(t)
            loadArtwork(t)
            return
        }
        let predicted = isPlaying ? basePosition + s.at.timeIntervalSince(baseDate) : basePosition
        if s.isPlaying != isPlaying || abs(predicted - s.position) > 0.15 { sync(s) }
    }

    private func sync(_ s: PlayerSnapshot) {
        basePosition = s.position
        baseDate = s.at
        isPlaying = s.isPlaying
    }

    private func loadArtwork(_ t: Track) {
        albumColor = nil
        albumArt = nil
        albumArtSmall = nil
        artTask?.cancel()
        artTask = Task { [weak self, reader] in
            let image = await reader.artwork(for: t)
            guard let self, !Task.isCancelled, self.track?.id == t.id else { return }
            self.albumColor = image.flatMap(AlbumColor.vivid)
            self.albumArt = image
            self.albumArtSmall = image?.shrunk(to: 64)
            Log.write("album colour for \(t.title): \(self.albumColor.map { String(format: "#%02X%02X%02X", Int($0.redComponent * 255), Int($0.greenComponent * 255), Int($0.blueComponent * 255)) } ?? "none (using white)")")
        }
    }

    private func load(_ t: Track) {
        lines = []
        status = .searching
        fetchTask?.cancel()
        fetchTask = Task { [weak self] in
            let result = await LyricsFetcher.shared.fetch(t)
            guard let self, !Task.isCancelled, self.track?.id == t.id else { return }
            switch result {
            case .synced(let l, let exact):
                Log.write("lyrics for \(t.title): \(l.count) lines, \(exact ? "word-synced" : "line-synced"); first: \(l.first.map { $0.words.map { "\($0.text.trimmingCharacters(in: .whitespaces))@\(String(format: "%.2f-%.2f", $0.start, $0.end))" }.prefix(5).joined(separator: " ") } ?? "")")
            default: Log.write("lyrics for \(t.title): \(result)")
            }
            switch result {
            case .synced(let l, let exact): self.lines = l; self.status = exact ? .wordSynced : .synced
            case .plain: self.status = .unsynced
            case .instrumental: self.status = .instrumental
            case .notFound: self.status = .notFound
            case .failed(let m): self.status = .failed(m)
            }
        }
    }
}

/// Per-song timing nudges, remembered between launches.
enum Offsets {
    private static let key = "timingOffsets"
    static func get(_ id: String) -> Double {
        (UserDefaults.standard.dictionary(forKey: key)?[id] as? Double) ?? 0
    }
    static func set(_ v: Double, for id: String) {
        var d = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        d[id] = v == 0 ? nil : v
        UserDefaults.standard.set(d, forKey: key)
    }
}

/// Tiny debug log at ~/Library/Logs/Cadence.log
enum Log {
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Cadence.log")
    static func write(_ s: String) {
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

import Foundation

struct LyricWord {
    let text: String   // includes its trailing space
    let start: Double
    let end: Double
}

struct LyricLine {
    let start: Double
    let end: Double
    let text: String
    let words: [LyricWord]
}

enum LyricsResult {
    case synced([LyricLine], wordLevel: Bool)
    case plain(String)
    case instrumental
    case notFound
    case failed(String)
}

// MARK: - LRC parsing

enum LRCParser {
    private static let lineTag = try! NSRegularExpression(pattern: #"^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
    private static let wordTag = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)>"#)

    private static func seconds(_ m: String, _ s: String) -> Double {
        (Double(m) ?? 0) * 60 + (Double(s.replacingOccurrences(of: ":", with: ".")) ?? 0)
    }

    static func parse(_ text: String, duration: Double) -> [LyricLine] {
        var raws: [(Double, String)] = []
        for rawLine in text.components(separatedBy: .newlines) {
            var rest = rawLine
            var times: [Double] = []
            while let m = lineTag.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
                let ns = rest as NSString
                times.append(seconds(ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2))))
                rest = ns.substring(from: m.range.upperBound)
            }
            let body = rest.trimmingCharacters(in: .whitespaces)
            for t in times { raws.append((t, body)) }
        }
        raws.sort { $0.0 < $1.0 }

        var lines: [LyricLine] = []
        for (i, (start, body)) in raws.enumerated() {
            let end = i + 1 < raws.count ? raws[i + 1].0 : (duration > start ? min(duration, start + 8) : start + 6)
            let words = enhancedWords(body, start: start, end: end) ?? estimatedWords(body, start: start, end: end)
            let plain = words.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            lines.append(LyricLine(start: start, end: end, text: plain, words: words))
        }
        return lines
    }

    /// Enhanced LRC: `[00:12.00] <00:12.00>Hello <00:12.50>world`
    private static func enhancedWords(_ body: String, start: Double, end: Double) -> [LyricWord]? {
        let ns = body as NSString
        let matches = wordTag.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }
        var pieces: [(Double, String)] = []
        let lead = ns.substring(to: matches[0].range.location)
        if !lead.trimmingCharacters(in: .whitespaces).isEmpty { pieces.append((start, lead)) }
        for (i, m) in matches.enumerated() {
            let t = seconds(ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
            let from = m.range.upperBound
            let to = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let txt = ns.substring(with: NSRange(location: from, length: to - from))
            if !txt.isEmpty { pieces.append((t, txt)) }
        }
        return pieces.enumerated().map { i, p in
            LyricWord(text: p.1, start: p.0, end: i + 1 < pieces.count ? pieces[i + 1].0 : end)
        }
    }

    /// Line-synced LRC only: spread words across the line, weighted by length.
    static func estimatedWords(_ body: String, start: Double, end: Double) -> [LyricWord] {
        let tokens = body.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let chars = tokens.reduce(0) { $0 + $1.count }
        let gap = max(end - start, 0.2)
        let span = min(gap * 0.92, max(1.2, Double(chars) * 0.1))
        let weights = tokens.map { Double($0.count + 1) }
        let total = weights.reduce(0, +)
        var t = start
        return tokens.enumerated().map { i, tok in
            let d = span * weights[i] / total
            defer { t += d }
            return LyricWord(text: i == tokens.count - 1 ? tok : tok + " ", start: t, end: t + d)
        }
    }
}

// MARK: - Fetching (LRCLIB, a free open lyrics database)

actor LyricsFetcher {
    static let shared = LyricsFetcher()
    private var cache: [String: LyricsResult] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        c.httpAdditionalHeaders = ["User-Agent": "Cadence/\(version) (macOS lock screen lyrics)"]
        return URLSession(configuration: c)
    }()

    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
        let lyricsfile: String?
        let hasWordSync: Bool?

        /// Has real per-word timing (some copies carry a word file with no times in it).
        var hasWordFile: Bool { hasWordSync != false && !(lyricsfile ?? "").isEmpty }
        var hasTiming: Bool { !(syncedLyrics ?? "").isEmpty || (hasWordSync == true && hasWordFile) }
    }

    func fetch(_ t: Track) async -> LyricsResult {
        let key = "\(t.artist.lowercased())|\(t.title.lowercased())"
        if let hit = cache[key] { return hit }
        do {
            // Judge each copy by what it really gives us: word timing beats line timing beats plain text.
            var result = Self.result(from: try await getExact(t), duration: t.duration)
            if Self.rank(result) < 3, let found = try await search(t) {
                let better = Self.result(from: found, duration: t.duration)
                if Self.rank(better) > Self.rank(result) { result = better }
            }
            cache[key] = result
            return result
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func rank(_ r: LyricsResult) -> Int {
        switch r {
        case .synced(_, let words): return words ? 3 : 2
        case .plain, .instrumental: return 1
        default: return 0
        }
    }

    private static func result(from rec: Record?, duration: Double) -> LyricsResult {
        guard let rec else { return .notFound }
        if let f = rec.lyricsfile, !f.isEmpty {
            let lines = WordTimingParser.parse(f, duration: duration)
            if lines.contains(where: { !$0.words.isEmpty }) { return .synced(lines, wordLevel: true) }
        }
        if let s = rec.syncedLyrics, !s.isEmpty {
            let lines = LRCParser.parse(s, duration: duration)
            if !lines.isEmpty { return .synced(lines, wordLevel: false) }
        }
        if rec.instrumental == true { return .instrumental }
        if let p = rec.plainLyrics, !p.isEmpty { return .plain(p) }
        return .notFound
    }

    private func request(_ path: String, _ items: [URLQueryItem]) async throws -> Data? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = items
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, resp) = try await session.data(from: c.url!)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard (200..<300).contains(code) else { throw URLError(.badServerResponse) }
        return data
    }

    private func getExact(_ t: Track) async throws -> Record? {
        guard let data = try await request("get", [
            .init(name: "track_name", value: t.title),
            .init(name: "artist_name", value: t.artist),
            .init(name: "album_name", value: t.album),
            .init(name: "duration", value: String(Int(t.duration.rounded()))),
        ]) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private func search(_ t: Track) async throws -> Record? {
        guard let data = try await request("search", [
            .init(name: "track_name", value: Self.cleanTitle(t.title)),
            .init(name: "artist_name", value: Self.mainArtist(t.artist)),
        ]) else { return nil }
        let all = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
        let synced = all.filter(\.hasTiming)
        let near = synced.filter { abs(($0.duration ?? 0) - t.duration) < 6 }
        if let best = near.first(where: { $0.hasWordFile }) { return best }
        let close = synced.min { abs(($0.duration ?? 0) - t.duration) < abs(($1.duration ?? 0) - t.duration) }
        if let close, abs((close.duration ?? 0) - t.duration) < 6 { return close }
        return synced.first ?? all.first
    }

    static func cleanTitle(_ s: String) -> String {
        var out = s
        for p in [#"\s*[\(\[][^\)\]]*(feat|ft\.|with |remaster|version|live|edit|mono|stereo|mix)[^\)\]]*[\)\]]"#,
                  #"\s+-\s+.*$"#] {
            out = out.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func mainArtist(_ s: String) -> String {
        let parts = s.components(separatedBy: CharacterSet(charactersIn: ",&"))
        return parts.first?.trimmingCharacters(in: .whitespaces) ?? s
    }
}

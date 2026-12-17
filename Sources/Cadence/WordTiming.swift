import Foundation

/// Reads LRCLIB's `lyricsfile`: a small YAML document with a start time
/// for every word. Only the fields Cadence needs are read:
///
///     lines:
///     - text: Tell me something
///       start_ms: 3200
///       end_ms: 7368
///       words:
///       - text: 'Tell '
///         start_ms: 3200
///         end_ms: 3800      (optional)
enum WordTimingParser {
    private struct RawWord { var text = ""; var start: Double?; var end: Double? }
    private struct RawLine { var text = ""; var start: Double?; var end: Double?; var words: [RawWord] = [] }

    static func parse(_ yaml: String, duration: Double) -> [LyricLine] {
        var raws: [RawLine] = []
        var inLines = false
        for row in yaml.components(separatedBy: .newlines) {
            if row.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            // Any other top-level key (metadata:, plain:, …) ends the lines section.
            if !row.hasPrefix(" ") && !row.hasPrefix("-") {
                inLines = row.hasPrefix("lines:")
                continue
            }
            guard inLines else { continue }
            if let v = value(row, "- text:", indent: 0) {
                raws.append(RawLine(text: v))
            } else if let v = value(row, "- text:", indent: 2) {
                raws[raws.count - 1].words.append(RawWord(text: v))
            } else if let v = value(row, "start_ms:", indent: 2) {
                raws[raws.count - 1].start = ms(v)
            } else if let v = value(row, "end_ms:", indent: 2) {
                raws[raws.count - 1].end = ms(v)
            } else if let v = value(row, "start_ms:", indent: 4) {
                if var w = raws[raws.count - 1].words.popLast() { w.start = ms(v); raws[raws.count - 1].words.append(w) }
            } else if let v = value(row, "end_ms:", indent: 4) {
                if var w = raws[raws.count - 1].words.popLast() { w.end = ms(v); raws[raws.count - 1].words.append(w) }
            }
        }

        let timed = raws.filter { $0.start != nil }.sorted { $0.start! < $1.start! }
        return timed.enumerated().map { i, r in
            let start = r.start!
            let nextStart = i + 1 < timed.count ? timed[i + 1].start! : (duration > start ? duration : start + 6)
            let end = r.end ?? nextStart
            let ws = r.words.filter { $0.start != nil }
            var words = ws.enumerated().map { j, w in
                LyricWord(text: w.text, start: w.start!,
                          end: w.end ?? (j + 1 < ws.count ? ws[j + 1].start! : end))
            }
            if words.isEmpty { words = LRCParser.estimatedWords(r.text, start: start, end: end) }
            return LyricLine(start: start, end: end, text: r.text, words: words)
        }
    }

    /// `row` must be exactly `indent` spaces followed by `key`.
    private static func value(_ row: String, _ key: String, indent: Int) -> String? {
        let prefix = String(repeating: " ", count: indent) + key
        guard row.hasPrefix(prefix) else { return nil }
        return unquote(String(row.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
    }

    private static func ms(_ s: String) -> Double? { Double(s).map { $0 / 1000 } }

    private static func unquote(_ s: String) -> String {
        if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            var out = "", escaping = false
            for c in s.dropFirst().dropLast() {
                if escaping {
                    out.append(c == "n" ? "\n" : c == "t" ? "\t" : c)
                    escaping = false
                } else if c == "\\" { escaping = true } else { out.append(c) }
            }
            return out
        }
        return s
    }
}

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Cadence;

/// <summary>One sung word. Text includes its trailing space.</summary>
public sealed record LyricWord(string Text, double Start, double End);

public sealed record LyricLine(double Start, double End, string Text, IReadOnlyList<LyricWord> Words);

public enum LyricsKind { Synced, Plain, Instrumental, NotFound, Failed }

public sealed record LyricsResult(LyricsKind Kind, IReadOnlyList<LyricLine> Lines, bool WordLevel = false, string Message = "")
{
    public static LyricsResult Of(LyricsKind kind, string message = "") => new(kind, Array.Empty<LyricLine>(), false, message);

    /// <summary>Word timing beats line timing beats plain text.</summary>
    public int Rank => Kind switch
    {
        LyricsKind.Synced => WordLevel ? 3 : 2,
        LyricsKind.Plain or LyricsKind.Instrumental => 1,
        _ => 0,
    };
}

/// <summary>Reads LRC: "[00:12.00] line", and enhanced LRC with "&lt;00:12.50&gt;" word tags.</summary>
public static class LrcParser
{
    static readonly Regex LineTag = new(@"^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]", RegexOptions.Compiled);
    static readonly Regex WordTag = new(@"<(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)>", RegexOptions.Compiled);

    static double Seconds(string m, string s) =>
        double.Parse(m, CultureInfo.InvariantCulture) * 60 +
        double.Parse(s.Replace(':', '.'), CultureInfo.InvariantCulture);

    public static List<LyricLine> Parse(string text, double duration)
    {
        var raws = new List<(double T, string Body)>();
        foreach (var rawLine in text.Replace("\r", "").Split('\n'))
        {
            var rest = rawLine;
            var times = new List<double>();
            Match m;
            while ((m = LineTag.Match(rest)).Success)
            {
                times.Add(Seconds(m.Groups[1].Value, m.Groups[2].Value));
                rest = rest.Substring(m.Length);
            }
            var body = rest.Trim();
            foreach (var t in times) raws.Add((t, body));
        }
        raws = raws.OrderBy(r => r.T).ToList();

        var lines = new List<LyricLine>();
        for (int i = 0; i < raws.Count; i++)
        {
            var (start, body) = raws[i];
            double end = i + 1 < raws.Count ? raws[i + 1].T
                : duration > start ? Math.Min(duration, start + 8) : start + 6;
            var words = EnhancedWords(body, start, end) ?? EstimatedWords(body, start, end);
            var plain = string.Concat(words.Select(w => w.Text)).Trim();
            lines.Add(new LyricLine(start, end, plain, words));
        }
        return lines;
    }

    static List<LyricWord>? EnhancedWords(string body, double start, double end)
    {
        var matches = WordTag.Matches(body);
        if (matches.Count == 0) return null;
        var pieces = new List<(double T, string Text)>();
        var lead = body.Substring(0, matches[0].Index);
        if (lead.Trim().Length > 0) pieces.Add((start, lead));
        for (int i = 0; i < matches.Count; i++)
        {
            var m = matches[i];
            double t = Seconds(m.Groups[1].Value, m.Groups[2].Value);
            int from = m.Index + m.Length;
            int to = i + 1 < matches.Count ? matches[i + 1].Index : body.Length;
            var txt = body.Substring(from, to - from);
            if (txt.Length > 0) pieces.Add((t, txt));
        }
        return pieces.Select((p, i) => new LyricWord(p.Text, p.T, i + 1 < pieces.Count ? pieces[i + 1].T : end)).ToList();
    }

    /// <summary>Line timing only: spread the words across the line, weighted by length.</summary>
    public static List<LyricWord> EstimatedWords(string body, double start, double end)
    {
        var tokens = body.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (tokens.Length == 0) return new List<LyricWord>();
        int chars = tokens.Sum(t => t.Length);
        double gap = Math.Max(end - start, 0.2);
        double span = Math.Min(gap * 0.92, Math.Max(1.2, chars * 0.1));
        var weights = tokens.Select(t => (double)(t.Length + 1)).ToArray();
        double total = weights.Sum();
        double at = start;
        var words = new List<LyricWord>();
        for (int i = 0; i < tokens.Length; i++)
        {
            double d = span * weights[i] / total;
            words.Add(new LyricWord(i == tokens.Length - 1 ? tokens[i] : tokens[i] + " ", at, at + d));
            at += d;
        }
        return words;
    }
}

/// <summary>
/// Reads LRCLIB's "lyricsfile": a small YAML document with a start time for every word.
/// Only the fields Cadence needs are read.
/// </summary>
public static class WordTimingParser
{
    sealed class RawWord { public string Text = ""; public double? Start, End; }
    sealed class RawLine { public string Text = ""; public double? Start, End; public List<RawWord> Words = new(); }

    public static List<LyricLine> Parse(string yaml, double duration)
    {
        var raws = new List<RawLine>();
        bool inLines = false;
        foreach (var row in yaml.Replace("\r", "").Split('\n'))
        {
            if (row.Trim().Length == 0) continue;
            // Any other top-level key (metadata:, plain:, …) ends the lines section.
            if (!row.StartsWith(' ') && !row.StartsWith('-'))
            {
                inLines = row.StartsWith("lines:");
                continue;
            }
            if (!inLines) continue;
            string? v;
            if ((v = Value(row, "- text:", 0)) != null) raws.Add(new RawLine { Text = v });
            else if (raws.Count == 0) continue;
            else if ((v = Value(row, "- text:", 2)) != null) raws[^1].Words.Add(new RawWord { Text = v });
            else if ((v = Value(row, "start_ms:", 2)) != null) raws[^1].Start = Ms(v);
            else if ((v = Value(row, "end_ms:", 2)) != null) raws[^1].End = Ms(v);
            else if ((v = Value(row, "start_ms:", 4)) != null) { if (raws[^1].Words.Count > 0) raws[^1].Words[^1].Start = Ms(v); }
            else if ((v = Value(row, "end_ms:", 4)) != null) { if (raws[^1].Words.Count > 0) raws[^1].Words[^1].End = Ms(v); }
        }

        var timed = raws.Where(r => r.Start != null).OrderBy(r => r.Start).ToList();
        var lines = new List<LyricLine>();
        for (int i = 0; i < timed.Count; i++)
        {
            var r = timed[i];
            double start = r.Start!.Value;
            double nextStart = i + 1 < timed.Count ? timed[i + 1].Start!.Value : duration > start ? duration : start + 6;
            double end = r.End ?? nextStart;
            var ws = r.Words.Where(w => w.Start != null).ToList();
            var words = ws.Select((w, j) => new LyricWord(w.Text, w.Start!.Value,
                w.End ?? (j + 1 < ws.Count ? ws[j + 1].Start!.Value : end))).ToList();
            if (words.Count == 0) words = LrcParser.EstimatedWords(r.Text, start, end);
            lines.Add(new LyricLine(start, end, r.Text, words));
        }
        return lines;
    }

    /// <summary>Row must be exactly <paramref name="indent"/> spaces followed by key.</summary>
    static string? Value(string row, string key, int indent)
    {
        var prefix = new string(' ', indent) + key;
        return row.StartsWith(prefix, StringComparison.Ordinal) ? Unquote(row.Substring(prefix.Length).Trim()) : null;
    }

    static double? Ms(string s) =>
        double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) ? v / 1000 : null;

    static string Unquote(string s)
    {
        if (s.Length >= 2 && s[0] == '\'' && s[^1] == '\'') return s[1..^1].Replace("''", "'");
        if (s.Length >= 2 && s[0] == '"' && s[^1] == '"')
        {
            var sb = new StringBuilder();
            bool escaping = false;
            foreach (var c in s[1..^1])
            {
                if (escaping) { sb.Append(c == 'n' ? '\n' : c == 't' ? '\t' : c); escaping = false; }
                else if (c == '\\') escaping = true;
                else sb.Append(c);
            }
            return sb.ToString();
        }
        return s;
    }
}

/// <summary>Fetches lyrics from LRCLIB (lrclib.net), a free, open lyrics database.</summary>
public static class LyricsFetcher
{
    static readonly HttpClient Http = CreateClient();
    static readonly Dictionary<string, LyricsResult> Cache = new();
    static readonly JsonSerializerOptions Json = new() { PropertyNameCaseInsensitive = true };

    static HttpClient CreateClient()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        c.DefaultRequestHeaders.UserAgent.ParseAdd($"Cadence/{App.Version} (Windows lyrics overlay)");
        return c;
    }

    internal sealed class Record
    {
        public double? Duration { get; set; }
        public bool? Instrumental { get; set; }
        public string? PlainLyrics { get; set; }
        public string? SyncedLyrics { get; set; }
        public string? Lyricsfile { get; set; }
        public bool? HasWordSync { get; set; }

        /// <summary>Has real per-word timing (some copies carry a word file with no times in it).</summary>
        public bool HasWordFile => HasWordSync != false && !string.IsNullOrEmpty(Lyricsfile);
        public bool HasTiming => !string.IsNullOrEmpty(SyncedLyrics) || (HasWordSync == true && HasWordFile);
    }

    public static async Task<LyricsResult> FetchAsync(Track t, CancellationToken ct)
    {
        var key = $"{t.Artist.ToLowerInvariant()}|{t.Title.ToLowerInvariant()}";
        lock (Cache) if (Cache.TryGetValue(key, out var hit)) return hit;
        try
        {
            // Judge each copy by what it really gives us, and keep looking while it lacks word timing.
            var result = t.Duration > 0 ? FromRecord(await GetExact(t, ct), t.Duration) : LyricsResult.Of(LyricsKind.NotFound);
            if (result.Rank < 3 && await Search(t, ct) is { } found)
            {
                var better = FromRecord(found, t.Duration);
                if (better.Rank > result.Rank) result = better;
            }
            lock (Cache) Cache[key] = result;
            return result;
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch (Exception e) { return LyricsResult.Of(LyricsKind.Failed, e.Message); }
    }

    static LyricsResult FromRecord(Record? rec, double duration)
    {
        if (rec == null) return LyricsResult.Of(LyricsKind.NotFound);
        if (!string.IsNullOrEmpty(rec.Lyricsfile))
        {
            var lines = WordTimingParser.Parse(rec.Lyricsfile, duration);
            if (lines.Any(l => l.Words.Count > 0)) return new LyricsResult(LyricsKind.Synced, lines, true);
        }
        if (!string.IsNullOrEmpty(rec.SyncedLyrics))
        {
            var lines = LrcParser.Parse(rec.SyncedLyrics, duration);
            if (lines.Count > 0) return new LyricsResult(LyricsKind.Synced, lines, false);
        }
        if (rec.Instrumental == true) return LyricsResult.Of(LyricsKind.Instrumental);
        if (!string.IsNullOrEmpty(rec.PlainLyrics)) return LyricsResult.Of(LyricsKind.Plain);
        return LyricsResult.Of(LyricsKind.NotFound);
    }

    static async Task<string?> Request(string path, (string Name, string Value)[] query, CancellationToken ct)
    {
        var url = "https://lrclib.net/api/" + path + "?" +
                  string.Join("&", query.Select(q => q.Name + "=" + Uri.EscapeDataString(q.Value)));
        using var resp = await Http.GetAsync(url, ct);
        if (resp.StatusCode == HttpStatusCode.NotFound) return null;
        resp.EnsureSuccessStatusCode();
        return await resp.Content.ReadAsStringAsync(ct);
    }

    static async Task<Record?> GetExact(Track t, CancellationToken ct)
    {
        var json = await Request("get", new[]
        {
            ("track_name", t.Title), ("artist_name", t.Artist), ("album_name", t.Album),
            ("duration", ((int)Math.Round(t.Duration)).ToString(CultureInfo.InvariantCulture)),
        }, ct);
        if (json == null) return null;
        try { return JsonSerializer.Deserialize<Record>(json, Json); } catch { return null; }
    }

    static async Task<Record?> Search(Track t, CancellationToken ct)
    {
        var json = await Request("search", new[] { ("track_name", CleanTitle(t.Title)), ("artist_name", MainArtist(t.Artist)) }, ct);
        if (json == null) return null;
        List<Record> all;
        try { all = JsonSerializer.Deserialize<List<Record>>(json, Json) ?? new(); } catch { return null; }
        var synced = all.Where(r => r.HasTiming).ToList();
        double Off(Record r) => Math.Abs((r.Duration ?? 0) - t.Duration);
        var best = synced.FirstOrDefault(r => Off(r) < 6 && r.HasWordFile);
        if (best != null) return best;
        var close = synced.OrderBy(Off).FirstOrDefault();
        if (close != null && Off(close) < 6) return close;
        return synced.FirstOrDefault() ?? all.FirstOrDefault();
    }

    static readonly Regex[] TitleNoise =
    {
        new(@"\s*[\(\[][^\)\]]*(feat|ft\.|with |remaster|version|live|edit|mono|stereo|mix|official|video|audio|lyric|visuali[sz]er|\bhd\b|4k)[^\)\]]*[\)\]]", RegexOptions.IgnoreCase),
        new(@"\s+-\s+.*$"),
    };

    public static string CleanTitle(string s)
    {
        foreach (var r in TitleNoise) s = r.Replace(s, "");
        return s.Trim();
    }

    public static string MainArtist(string s)
    {
        var cut = Regex.Split(s, @"\s*(?:,|&|\bfeat\.?|\bft\.|\sx\s)\s*", RegexOptions.IgnoreCase);
        return cut.Length > 0 && cut[0].Trim().Length > 0 ? cut[0].Trim() : s;
    }
}

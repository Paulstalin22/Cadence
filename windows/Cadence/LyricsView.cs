using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace Cadence;

/// <summary>Draws the lyrics in the chosen style. Used by the desktop overlay and the Away screen.</summary>
public sealed class LyricsView : FrameworkElement
{
    readonly Engine engine;
    readonly Settings settings;
    readonly bool away;
    bool running;
    DateTime lastFrame;

    static readonly FontFamily Sans = new("Segoe UI Variable Display, Segoe UI, Segoe UI Emoji, Segoe UI Symbol");
    static readonly FontFamily Mono = new("Cascadia Mono, Consolas, Segoe UI Emoji, Segoe UI Symbol");
    static readonly Typeface Bold = new(Sans, FontStyles.Normal, FontWeights.Bold, FontStretches.Normal);
    static readonly Typeface Semi = new(Sans, FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);
    static readonly Typeface Code = new(Mono, FontStyles.Normal, FontWeights.Medium, FontStretches.Normal);
    static readonly Color Ink = Colors.White;
    static readonly Color DefaultAccent = Color.FromRgb(0xFF, 0xB4, 0x5C);

    public LyricsView(Engine engine, Settings settings, bool away)
    {
        this.engine = engine;
        this.settings = settings;
        this.away = away;
        IsHitTestVisible = false;
        SnapsToDevicePixels = true;
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal);
        TextOptions.SetTextRenderingMode(this, TextRenderingMode.Grayscale);
    }

    public double BaseSize => (away ? 58 : 34) * settings.FontScale;

    Color Accent => settings.AlbumColours && engine.AlbumColor is { } c ? c : DefaultAccent;

    /// <summary>Redraw about 30 times a second while lyrics are moving; stop when hidden or paused.</summary>
    public void SetRunning(bool on)
    {
        if (on == running) return;
        running = on;
        if (on) CompositionTarget.Rendering += OnFrame; else CompositionTarget.Rendering -= OnFrame;
        InvalidateVisual();
    }

    void OnFrame(object? sender, EventArgs e)
    {
        var now = DateTime.UtcNow;
        if ((now - lastFrame).TotalMilliseconds < 30) return;
        lastFrame = now;
        InvalidateVisual();
    }

    // ---------- layout ----------

    sealed class Piece
    {
        public LyricWord Word = null!;
        public FormattedText Text = null!;
        public double X, Y;
        Geometry? geometry;
        public Geometry Geometry => geometry ??= Text.BuildGeometry(new Point(X, Y));
    }

    sealed class Block
    {
        public List<Piece> Pieces = new();
        public double Width, Height, Size, MaxWidth;
    }

    IReadOnlyList<LyricLine>? cachedLines;
    double cachedWidth;
    readonly Dictionary<string, Block> cache = new();

    static IReadOnlyList<LyricWord> WordsOf(LyricLine line) =>
        line.Words.Count > 0 ? line.Words : new[] { new LyricWord("♪", line.Start, line.End) };

    double PixelsPerDip => VisualTreeHelper.GetDpi(this).PixelsPerDip;

    FormattedText Text(string s, Typeface tf, double size, Color color, double alpha = 1) =>
        new(s, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, tf, size, Brush(color, alpha), PixelsPerDip);

    /// <summary>Lays a line out in centred rows no wider than maxWidth. Cached per line.</summary>
    Block Lay(int index, Typeface tf, double size, double maxWidth)
    {
        var lines = engine.Lines;
        if (!ReferenceEquals(lines, cachedLines) || Math.Abs(cachedWidth - ActualWidth) > 0.5 || cache.Count > 300)
        {
            cache.Clear();
            cachedLines = lines;
            cachedWidth = ActualWidth;
        }
        var key = $"{index}|{size:F1}|{maxWidth:F0}|{tf.Weight}";
        if (cache.TryGetValue(key, out var hit)) return hit;

        var block = new Block { Size = size, MaxWidth = maxWidth };
        var rows = new List<List<Piece>>();
        var row = new List<Piece>();
        double x = 0, lineHeight = size * 1.28;
        foreach (var w in WordsOf(lines[index]))
        {
            var ft = Text(w.Text, tf, size, Ink);
            if (row.Count > 0 && x + ft.Width > maxWidth) { rows.Add(row); row = new List<Piece>(); x = 0; }
            row.Add(new Piece { Word = w, Text = ft, X = x });
            x += ft.WidthIncludingTrailingWhitespace;
        }
        if (row.Count > 0) rows.Add(row);
        for (int r = 0; r < rows.Count; r++)
        {
            var last = rows[r][^1];
            double width = last.X + last.Text.Width;
            double shift = (maxWidth - width) / 2;
            foreach (var p in rows[r]) { p.X += shift; p.Y = r * lineHeight; }
            block.Width = Math.Max(block.Width, width);
        }
        block.Pieces = rows.SelectMany(r => r).ToList();
        block.Height = Math.Max(1, rows.Count) * lineHeight;
        cache[key] = block;
        return block;
    }

    // ---------- drawing helpers ----------

    enum Mode { Dim, Lit, Wipe }

    static SolidColorBrush Brush(Color c, double alpha)
    {
        var b = new SolidColorBrush(Color.FromArgb((byte)Math.Round(Math.Clamp(alpha, 0, 1) * 255), c.R, c.G, c.B));
        b.Freeze();
        return b;
    }

    static Color Mix(Color a, Color b, double t) => Color.FromRgb(
        (byte)(a.R + (b.R - a.R) * t), (byte)(a.G + (b.G - a.G) * t), (byte)(a.B + (b.B - a.B) * t));

    static double Progress(LyricWord w, double t) =>
        w.End <= w.Start ? (t >= w.Start ? 1 : 0) : Math.Clamp((t - w.Start) / (w.End - w.Start), 0, 1);

    void Fill(DrawingContext dc, Piece p, Point origin, Color c, double alpha)
    {
        p.Text.SetForegroundBrush(Brush(c, alpha));
        dc.DrawText(p.Text, new Point(origin.X + p.X, origin.Y + p.Y));
    }

    /// <summary>A soft dark edge so desktop lyrics stay readable over any wallpaper or window.</summary>
    void Shadow(DrawingContext dc, Piece p, Point origin, double size, double alpha)
    {
        if (away) return;
        dc.PushTransform(new TranslateTransform(origin.X, origin.Y));
        dc.DrawGeometry(null, RoundPen(Colors.Black, 0.16 * alpha, size * 0.26), p.Geometry);
        dc.DrawGeometry(null, RoundPen(Colors.Black, 0.35 * alpha, size * 0.1), p.Geometry);
        dc.Pop();
    }

    void Glow(DrawingContext dc, Piece p, Point origin, Color c, double size, double alpha)
    {
        dc.PushTransform(new TranslateTransform(origin.X, origin.Y));
        dc.DrawGeometry(null, RoundPen(c, 0.08 * alpha, size * 0.55), p.Geometry);
        dc.DrawGeometry(null, RoundPen(c, 0.16 * alpha, size * 0.28), p.Geometry);
        dc.DrawGeometry(null, RoundPen(c, 0.3 * alpha, size * 0.1), p.Geometry);
        dc.Pop();
    }

    static Pen RoundPen(Color c, double alpha, double thickness)
    {
        var pen = new Pen(Brush(c, alpha), thickness) { LineJoin = PenLineJoin.Round, StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        pen.Freeze();
        return pen;
    }

    void DrawBlock(DrawingContext dc, Block b, Point origin, double t, Mode mode, bool glow = false, double alpha = 1)
    {
        var accent = Accent;
        foreach (var p in b.Pieces)
        {
            double pr = Progress(p.Word, t);
            bool started = t >= p.Word.Start;
            Shadow(dc, p, origin, b.Size, alpha);
            switch (mode)
            {
                case Mode.Dim:
                    Fill(dc, p, origin, Ink, 0.45 * alpha);
                    break;
                case Mode.Lit:
                    if (!started) { Fill(dc, p, origin, Ink, 0.5 * alpha); break; }
                    if (glow) Glow(dc, p, origin, accent, b.Size, alpha * Math.Min(1, 0.3 + pr * 2));
                    Fill(dc, p, origin, Mix(Ink, accent, Math.Min(1, 0.25 + pr * 2.5)), alpha);
                    break;
                case Mode.Wipe:
                    Fill(dc, p, origin, Ink, 0.5 * alpha);
                    if (pr > 0)
                    {
                        var at = new Point(origin.X + p.X, origin.Y + p.Y);
                        dc.PushClip(new RectangleGeometry(new Rect(at.X - 2, at.Y - b.Size, p.Text.Width * pr + 2, p.Text.Height + b.Size * 2)));
                        Fill(dc, p, origin, accent, alpha);
                        dc.Pop();
                    }
                    break;
            }
        }
    }

    sealed record Item(Block Block, Mode Mode, bool Glow = false, double Alpha = 1);

    /// <summary>Stacks blocks vertically, centred in the view. Returns each block's origin.</summary>
    List<Point> DrawStack(DrawingContext dc, IList<Item> items, double t, double gap)
    {
        double total = items.Sum(i => i.Block.Height) + gap * Math.Max(0, items.Count - 1);
        double y = (ActualHeight - total) / 2;
        var origins = new List<Point>();
        foreach (var item in items)
        {
            var o = new Point((ActualWidth - item.Block.MaxWidth) / 2, y);
            DrawBlock(dc, item.Block, o, t, item.Mode, item.Glow, item.Alpha);
            origins.Add(o);
            y += item.Block.Height + gap;
        }
        return origins;
    }

    static int CurrentIndex(IReadOnlyList<LyricLine> lines, double t)
    {
        int i = -1;
        for (int k = 0; k < lines.Count && lines[k].Start <= t; k++) i = k;
        return i;
    }

    // ---------- styles ----------

    protected override void OnRender(DrawingContext dc)
    {
        double w = ActualWidth, h = ActualHeight;
        if (w < 10 || h < 10) return;
        var lines = engine.Lines;
        double s = BaseSize;
        if (lines.Count == 0)
        {
            if (away && engine.Track != null) DrawCentred(dc, engine.StatusText, Semi, s * 0.5, Ink, 0.7);
            return;
        }
        double t = engine.Time(DateTime.UtcNow);
        int i = Math.Max(CurrentIndex(lines, t), 0);
        double maxW = Math.Min(w * (away ? 0.8 : 0.86), s * 30);
        int n = lines.Count;

        switch (settings.Style)
        {
            case LyricStyle.Classic:
            {
                var items = new List<Item>();
                if (i > 0) items.Add(new Item(Lay(i - 1, Semi, s * 0.6, maxW), Mode.Dim));
                items.Add(new Item(Lay(i, Bold, s, maxW), Mode.Lit));
                if (i + 1 < n) items.Add(new Item(Lay(i + 1, Semi, s * 0.6, maxW), Mode.Dim));
                DrawStack(dc, items, t, s * 0.3);
                break;
            }
            case LyricStyle.Spotlight:
                DrawStack(dc, new[] { new Item(Lay(i, Bold, s * 1.2, maxW), Mode.Lit) }, t, 0);
                break;
            case LyricStyle.Glow:
            {
                var items = new List<Item> { new(Lay(i, Bold, s * 1.1, maxW), Mode.Lit, Glow: true) };
                if (i + 1 < n) items.Add(new Item(Lay(i + 1, Semi, s * 0.55, maxW), Mode.Dim));
                DrawStack(dc, items, t, s * 0.4);
                break;
            }
            case LyricStyle.Karaoke:
                DrawKaraoke(dc, i, n, t, s, maxW);
                break;
            case LyricStyle.Focus:
                DrawFocus(dc, i, t, s, maxW);
                break;
            case LyricStyle.Stack:
            {
                double[] sizes = { 0.5, 0.65, 1, 0.65, 0.5 }, alphas = { 0.35, 0.7, 1, 0.7, 0.35 };
                var items = new List<Item>();
                for (int k = -2; k <= 2; k++)
                {
                    int j = i + k;
                    if (j < 0 || j >= n) continue;
                    items.Add(new Item(Lay(j, k == 0 ? Bold : Semi, s * sizes[k + 2], maxW), k == 0 ? Mode.Lit : Mode.Dim, Alpha: alphas[k + 2]));
                }
                DrawStack(dc, items, t, s * 0.22);
                break;
            }
            case LyricStyle.Terminal:
                DrawTerminal(dc, i, t, s, maxW);
                break;
            case LyricStyle.Subtitles:
                DrawSubtitles(dc, i, t, s, maxW);
                break;
        }
    }

    void DrawCentred(DrawingContext dc, string text, Typeface tf, double size, Color c, double alpha)
    {
        var ft = Text(text, tf, size, c, alpha);
        ft.MaxTextWidth = Math.Max(10, ActualWidth * 0.8);
        ft.TextAlignment = TextAlignment.Center;
        dc.DrawText(ft, new Point((ActualWidth - ft.MaxTextWidth) / 2, (ActualHeight - ft.Height) / 2));
    }

    /// <summary>Colour sweeps through each word, with a ball bouncing on top.</summary>
    void DrawKaraoke(DrawingContext dc, int i, int n, double t, double s, double maxW)
    {
        var cur = Lay(i, Bold, s, maxW);
        var items = new List<Item> { new(cur, Mode.Wipe) };
        if (i + 1 < n) items.Add(new Item(Lay(i + 1, Semi, s * 0.6, maxW), Mode.Dim));
        var origins = DrawStack(dc, items, t, s * 0.45);
        var o = origins[0];
        var p = cur.Pieces.LastOrDefault(x => t >= x.Word.Start) ?? cur.Pieces[0];
        double pr = Progress(p.Word, t);
        double x = o.X + p.X + p.Text.Width * (t >= p.Word.Start ? pr : 0.5);
        double y = o.Y + p.Y - s * 0.2 - Math.Abs(Math.Sin(pr * Math.PI)) * s * 0.45;
        dc.DrawEllipse(Brush(Accent, 1), null, new Point(x, y), s * 0.11, s * 0.11);
    }

    /// <summary>The word being sung, big; the line underneath.</summary>
    void DrawFocus(DrawingContext dc, int i, double t, double s, double maxW)
    {
        var words = WordsOf(engine.Lines[i]);
        var word = words.LastOrDefault(w => t >= w.Start);
        double pr = word == null ? 0 : Progress(word, t);
        var big = Text((word ?? words[0]).Text.Trim(), Bold, s * 2.3 * (0.92 + 0.08 * Math.Min(1, pr * 3)), word == null ? Ink : Accent, word == null ? 0.5 : 1);
        var line = Lay(i, Semi, s * 0.48, maxW);
        double total = big.Height + s * 0.2 + line.Height;
        double y = (ActualHeight - total) / 2;
        var at = new Point((ActualWidth - big.Width) / 2, y);
        if (!away)
        {
            var g = big.BuildGeometry(at);
            dc.DrawGeometry(null, RoundPen(Colors.Black, 0.3, s * 0.18), g);
        }
        dc.DrawText(big, at);
        DrawBlock(dc, line, new Point((ActualWidth - maxW) / 2, y + big.Height + s * 0.2), t, Mode.Lit);
    }

    /// <summary>The song as code: each line becomes a call named for its mood.</summary>
    void DrawTerminal(DrawingContext dc, int i, double t, double s, double maxW)
    {
        var lines = engine.Lines;
        double fs = s * 0.58, pad = fs * 1.1, lh = fs * 1.6;
        double boxW = Math.Min(maxW, s * 26);
        int prev = Math.Min(i, 3);
        double boxH = pad * 2 + lh * (3 + prev);
        var box = new Rect((ActualWidth - boxW) / 2, (ActualHeight - boxH) / 2, boxW, boxH);
        dc.DrawRoundedRectangle(Brush(Color.FromRgb(14, 14, 18), 0.9), new Pen(Brush(Colors.White, 0.1), 1), box, fs * 0.6, fs * 0.6);

        double y = box.Top + pad;
        Color[] lights = { Color.FromRgb(255, 95, 87), Color.FromRgb(254, 188, 46), Color.FromRgb(40, 200, 64) };
        for (int k = 0; k < 3; k++)
            dc.DrawEllipse(Brush(lights[k], 0.85), null, new Point(box.Left + pad + k * fs * 0.85, y + lh * 0.35), fs * 0.27, fs * 0.27);
        var name = Text(FileName(), Code, fs * 0.55, Ink, 0.4);
        dc.DrawText(name, new Point(box.Left + (boxW - name.Width) / 2, y + lh * 0.35 - name.Height / 2));
        y += lh;

        var mood = MoodOf(i);
        DrawCodeText(dc, $"  // mood: {mood.Label()}", new[] { (0, int.MaxValue, Color.FromRgb(115, 191, 128), 1.0) }, box, pad, y, fs);
        y += lh;
        for (int j = i - prev; j < i; j++) { DrawCodeLine(dc, j, lines[j].Text, false, t, box, pad, y, fs); y += lh; }
        var typed = string.Concat(WordsOf(lines[i]).Where(w => t >= w.Start).Select(w => w.Text));
        DrawCodeLine(dc, i, typed, true, t, box, pad, y, fs);
    }

    void DrawCodeLine(DrawingContext dc, int j, string text, bool current, double t, Rect box, double pad, double y, double fs)
    {
        var (call, extra) = MoodOf(j).Code();
        string num = $"{j + 1,3}  ";
        string head = $"{call}({extra}\"";
        string tail = current ? "" : "\")";
        string cursor = current && (int)(t * 2.2) % 2 == 0 ? "▌" : "";
        string full = num + head + text + tail + cursor;
        int a = num.Length, b = a + head.Length, c = b + text.Length;
        var runs = new List<(int, int, Color, double)>
        {
            (0, a, Ink, 0.28),
            (a, head.Length, Color.FromRgb(255, 121, 198), 1),
            (b, text.Length, current ? Accent : Color.FromRgb(241, 250, 140), current ? 1 : 0.85),
            (c, full.Length - c, current ? Accent : Color.FromRgb(255, 121, 198), 1),
        };
        DrawCodeText(dc, full, runs, box, pad, y, fs);
    }

    void DrawCodeText(DrawingContext dc, string s, IEnumerable<(int Start, int Count, Color Color, double Alpha)> runs, Rect box, double pad, double y, double fs)
    {
        var ft = Text(s, Code, fs, Ink);
        ft.MaxTextWidth = Math.Max(10, box.Width - pad * 2);
        ft.MaxLineCount = 1;
        ft.Trimming = TextTrimming.CharacterEllipsis;
        foreach (var (start, count, color, alpha) in runs)
        {
            int len = Math.Min(count, s.Length - start);
            if (len > 0) ft.SetForegroundBrush(Brush(color, alpha), start, len);
        }
        dc.DrawText(ft, new Point(box.Left + pad, y));
    }

    IReadOnlyList<LyricLine>? moodLines;
    Mood songMood;

    Mood MoodOf(int j)
    {
        var lines = engine.Lines;
        if (!ReferenceEquals(lines, moodLines))
        {
            moodLines = lines;
            songMood = Moods.Of(string.Join(' ', lines.Select(l => l.Text)));
        }
        var m = Moods.Of(lines[j].Text);
        return m == Mood.Neutral ? songMood : m;
    }

    /// <summary>The song as a file and the artist as its extension: save_your_tears.the_weeknd</summary>
    string FileName()
    {
        static string Slug(string? s, string fallback, int max)
        {
            var chars = (s ?? "").ToLowerInvariant().Select(c => char.IsLetterOrDigit(c) ? c : '_');
            var sb = new System.Text.StringBuilder();
            foreach (var c in chars) if (!(c == '_' && sb.Length > 0 && sb[^1] == '_')) sb.Append(c);
            var o = sb.ToString().Trim('_');
            return o.Length == 0 ? fallback : o.Length > max ? o[..max] : o;
        }
        return Slug(engine.Track?.Title, "lyrics", 28) + "." + Slug(engine.Track?.Artist, "song", 20);
    }

    /// <summary>A film caption: dark words on a cream box, with the song name beneath.</summary>
    void DrawSubtitles(DrawingContext dc, int i, double t, double s, double maxW)
    {
        var b = Lay(i, Semi, s * 0.85, maxW);
        double padX = s * 0.45, padY = s * 0.22;
        var title = Text("♪ " + (engine.Track?.Title ?? ""), Semi, s * 0.36, Ink, 0.75);
        double total = b.Height + padY * 2 + s * 0.35 + title.Height;
        double y = (ActualHeight - total) / 2;
        var o = new Point((ActualWidth - maxW) / 2, y + padY);
        double left = o.X + b.Pieces.Min(p => p.X) - padX, right = o.X + b.Pieces.Max(p => p.X + p.Text.Width) + padX;
        dc.DrawRoundedRectangle(Brush(Color.FromRgb(246, 238, 220), 0.94), null, new Rect(left, y, right - left, b.Height + padY * 2), s * 0.12, s * 0.12);
        var dark = Color.FromRgb(20, 18, 16);
        foreach (var p in b.Pieces) Fill(dc, p, o, dark, t >= p.Word.Start ? 1 : 0.5);
        dc.DrawText(title, new Point((ActualWidth - title.Width) / 2, y + b.Height + padY * 2 + s * 0.35));
    }
}

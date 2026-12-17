using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Windows.Media.Control;

namespace Cadence;

/// <summary>
/// "Cadence.exe --selftest folder": checks parsing, fetching, the media API and every style,
/// writes results.txt and a PNG per style, and exits 1 if anything failed. Run by the GitHub build.
/// </summary>
public static class SelfTest
{
    public static int Run(string dir)
    {
        Directory.CreateDirectory(dir);
        var log = new StringBuilder();
        int fails = 0;
        void Check(string name, bool ok, string detail = "", bool required = true)
        {
            log.AppendLine($"{(ok ? "PASS" : required ? "FAIL" : "WARN")}  {name}  {detail}");
            if (!ok && required) fails++;
        }

        try
        {
            var lrc = LrcParser.Parse("[00:01.00]Hello world\n[00:03.50]<00:03.50>Every <00:04.00>star", 10);
            Check("LRC parsing", lrc.Count == 2 && lrc[0].Words.Count == 2 && lrc[1].Words.Count == 2 && Math.Abs(lrc[1].Words[1].Start - 4) < 0.001,
                $"{lrc.Count} lines");

            const string yaml = "metadata:\n  x: 1\nlines:\n- text: Tell me\n  start_ms: 3200\n  end_ms: 5000\n  words:\n  - text: 'Tell '\n    start_ms: 3200\n  - text: me\n    start_ms: 3800\nplain: x\n";
            var wl = WordTimingParser.Parse(yaml, 10);
            Check("Word file parsing", wl.Count == 1 && wl[0].Words.Count == 2 && Math.Abs(wl[0].Words[0].End - 3.8) < 0.001 && wl[0].Words[0].Text == "Tell ",
                $"{wl.Count} lines");

            Check("Title cleanup", LyricsFetcher.CleanTitle("Save Your Tears (Official Music Video)") == "Save Your Tears"
                && LyricsFetcher.MainArtist("The Weeknd & Ariana Grande") == "The Weeknd");

            var r = Task.Run(() => LyricsFetcher.FetchAsync(new Track("t", "Save Your Tears", "The Weeknd", "After Hours", 215, "test"), CancellationToken.None))
                .GetAwaiter().GetResult();
            Check("Lyrics from LRCLIB", r.Kind == LyricsKind.Synced && r.Lines.Count > 10, $"{r.Kind}, {r.Lines.Count} lines, word timing {r.WordLevel} {r.Message}");

            try
            {
                var m = Task.Run(async () => await GlobalSystemMediaTransportControlsSessionManager.RequestAsync()).GetAwaiter().GetResult();
                Check("Windows media sessions", m != null, $"{m?.GetSessions().Count ?? 0} playing apps", required: false);
            }
            catch (Exception e) { Check("Windows media sessions", false, e.Message, required: false); }

            var settings = new Settings();
            var engine = Engine.Demo(settings, 18.3);
            foreach (var style in Enum.GetValues<LyricStyle>())
            {
                settings.Style = style;
                var view = new LyricsView(engine, settings, away: false);
                int ink = Render(view, 1512, 340, null, Path.Combine(dir, $"{style}.png"));
                Check($"Style {style}", ink > 800, $"{ink} drawn pixels");
            }

            settings.Style = LyricStyle.Classic;
            var panel = new AwayPanel(engine, settings);
            panel.Refresh();
            int awayInk = Render(panel, 1600, 900, null, Path.Combine(dir, "Away.png"));
            Check("Away screen", awayInk > 10000, $"{awayInk} drawn pixels");

            var color = AlbumColor.Vivid(BitmapSource.Create(2, 2, 96, 96, PixelFormats.Bgra32, null,
                new byte[] { 40, 60, 230, 255, 40, 60, 230, 255, 40, 60, 230, 255, 40, 60, 230, 255 }, 8));
            Check("Album colour", color is { } c && c.R > c.B, color?.ToString() ?? "none");
        }
        catch (Exception e)
        {
            Check("Self-test crashed", false, e.ToString());
        }

        log.AppendLine(fails == 0 ? "ALL PASSED" : $"{fails} FAILED");
        File.WriteAllText(Path.Combine(dir, "results.txt"), log.ToString());
        return fails == 0 ? 0 : 1;
    }

    /// <summary>Draws an element to a PNG on a dark background; returns how many pixels it drew.</summary>
    static int Render(FrameworkElement element, int w, int h, Brush? background, string path)
    {
        element.Width = w;
        element.Height = h;
        element.Measure(new Size(w, h));
        element.Arrange(new Rect(0, 0, w, h));
        element.UpdateLayout();

        var bare = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32);
        bare.Render(element);
        var px = new byte[w * h * 4];
        bare.CopyPixels(px, w * 4, 0);
        int drawn = 0;
        for (int i = 3; i < px.Length; i += 4) if (px[i] > 40) drawn++;

        var host = new Grid
        {
            Width = w, Height = h,
            Background = background ?? new LinearGradientBrush(Color.FromRgb(36, 38, 58), Color.FromRgb(88, 52, 66), 90),
        };
        var shot = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32);
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            dc.DrawRectangle(host.Background, null, new Rect(0, 0, w, h));
            dc.DrawRectangle(new VisualBrush(element), null, new Rect(0, 0, w, h));
        }
        shot.Render(visual);
        var enc = new PngBitmapEncoder();
        enc.Frames.Add(BitmapFrame.Create(shot));
        using var f = File.Create(path);
        enc.Save(f);
        return drawn;
    }
}

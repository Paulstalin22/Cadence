using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Cadence;

public enum LyricsStatus { Idle, Searching, WordSynced, Synced, Unsynced, Instrumental, NotFound, NoPosition, Failed, NoAccess }

/// <summary>Follows the player, loads lyrics and artwork, and keeps time between reads.</summary>
public sealed class Engine
{
    public Track? Track { get; private set; }
    public IReadOnlyList<LyricLine> Lines { get; private set; } = Array.Empty<LyricLine>();
    public LyricsStatus Status { get; private set; } = LyricsStatus.Idle;
    public string FailMessage { get; private set; } = "";
    public bool IsPlaying { get; private set; }
    public double Offset { get; private set; }
    public Color? AlbumColor { get; private set; }
    public BitmapSource? AlbumArt { get; private set; }

    /// <summary>Raised on the UI thread whenever the song, lyrics, artwork or play state change.</summary>
    public event Action? Changed;

    /// <summary>Set by the self-test to draw a fixed moment.</summary>
    public double? FixedTime { get; set; }

    readonly Settings settings;
    readonly NowPlayingReader reader = new();
    DispatcherTimer? timer;
    double basePosition;
    DateTime baseAt = DateTime.UtcNow;
    bool polling;
    CancellationTokenSource? fetchCts, artCts;

    public Engine(Settings settings) => this.settings = settings;

    public void Start()
    {
        timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        timer.Tick += async (_, _) => await Poll();
        timer.Start();
        _ = Poll();
    }

    /// <summary>Playback position plus the user's timing nudge.</summary>
    public double Time(DateTime utcNow) =>
        FixedTime ?? (IsPlaying ? basePosition + (utcNow - baseAt).TotalSeconds : basePosition) + Offset;

    public string StatusText => Status switch
    {
        LyricsStatus.Idle => "Nothing playing",
        LyricsStatus.Searching => "Looking for lyrics…",
        LyricsStatus.WordSynced => "Word-synced lyrics ✓",
        LyricsStatus.Synced => "Line-synced lyrics ✓ (word timing estimated)",
        LyricsStatus.Unsynced => "Only unsynced lyrics found",
        LyricsStatus.Instrumental => "Instrumental",
        LyricsStatus.NotFound => "No lyrics found for this song",
        LyricsStatus.NoPosition => $"{Track?.Source ?? "This app"} doesn't share the song position",
        LyricsStatus.NoAccess => "Can't read what's playing on this PC",
        LyricsStatus.Failed => "Couldn't load lyrics: " + FailMessage,
        _ => "",
    };

    public void Nudge(double delta)
    {
        if (Track == null) return;
        Offset = delta == 0 ? 0 : Math.Round(Offset + delta, 2);
        settings.SetOffset(Track.Id, Offset);
        Changed?.Invoke();
    }

    public void Retry()
    {
        if (Track != null) LoadLyrics(Track);
    }

    async Task Poll()
    {
        if (polling) return;
        polling = true;
        try
        {
            Apply(await reader.ReadAsync());
        }
        catch (Exception e)
        {
            if (Status != LyricsStatus.NoAccess) Log.Write("reading media sessions failed: " + e.Message);
            Status = LyricsStatus.NoAccess;
            Changed?.Invoke();
        }
        finally { polling = false; }
    }

    void Apply(PlayerSnapshot s)
    {
        if (s.Track == null)
        {
            if (Track != null || Status != LyricsStatus.Idle)
            {
                fetchCts?.Cancel();
                Track = null; Lines = Array.Empty<LyricLine>(); IsPlaying = false; AlbumArt = null; AlbumColor = null;
                Status = LyricsStatus.Idle;
                Changed?.Invoke();
            }
            return;
        }
        if (s.Track.Id != Track?.Id)
        {
            Log.Write($"now playing: {s.Track.Title} — {s.Track.Artist} [{s.Track.Source}] at {s.Position:F1}s, playing={s.IsPlaying}");
            Track = s.Track;
            Offset = settings.GetOffset(s.Track.Id);
            Sync(s);
            if (s.HasTimeline) LoadLyrics(s.Track);
            else { Lines = Array.Empty<LyricLine>(); Status = LyricsStatus.NoPosition; }
            LoadArtwork(s.Track);
            Changed?.Invoke();
            return;
        }
        double predicted = IsPlaying ? basePosition + (s.At - baseAt).TotalSeconds : basePosition;
        if (s.IsPlaying != IsPlaying)
        {
            Sync(s);
            Changed?.Invoke();
        }
        else if (Math.Abs(predicted - s.Position) > 0.4) Sync(s);   // a seek, or drift
    }

    void Sync(PlayerSnapshot s)
    {
        basePosition = s.Position;
        baseAt = s.At;
        IsPlaying = s.IsPlaying;
    }

    async void LoadArtwork(Track t)
    {
        artCts?.Cancel();
        var cts = artCts = new CancellationTokenSource();
        AlbumArt = null; AlbumColor = null;
        // Players often update the cover a moment after the title.
        await Task.Delay(600);
        if (cts.IsCancellationRequested) return;
        var image = await reader.ArtworkAsync();
        if (cts.IsCancellationRequested || Track?.Id != t.Id) return;
        AlbumArt = image;
        AlbumColor = image == null ? null : Cadence.AlbumColor.Vivid(image);
        Log.Write($"album colour for {t.Title}: {(AlbumColor is { } c ? $"#{c.R:X2}{c.G:X2}{c.B:X2}" : "none")}");
        Changed?.Invoke();
    }

    async void LoadLyrics(Track t)
    {
        fetchCts?.Cancel();
        var cts = fetchCts = new CancellationTokenSource();
        Lines = Array.Empty<LyricLine>();
        Status = LyricsStatus.Searching;
        Changed?.Invoke();
        LyricsResult r;
        try { r = await LyricsFetcher.FetchAsync(t, cts.Token); }
        catch (OperationCanceledException) { return; }
        if (cts.IsCancellationRequested || Track?.Id != t.Id) return;
        Log.Write($"lyrics for {t.Title}: {r.Kind}, {r.Lines.Count} lines, word timing: {r.WordLevel} {r.Message}");
        Lines = r.Kind == LyricsKind.Synced ? r.Lines : Array.Empty<LyricLine>();
        FailMessage = r.Message;
        Status = r.Kind switch
        {
            LyricsKind.Synced => r.WordLevel ? LyricsStatus.WordSynced : LyricsStatus.Synced,
            LyricsKind.Plain => LyricsStatus.Unsynced,
            LyricsKind.Instrumental => LyricsStatus.Instrumental,
            LyricsKind.NotFound => LyricsStatus.NotFound,
            _ => LyricsStatus.Failed,
        };
        Changed?.Invoke();
    }

    /// <summary>A fixed song for the self-test and screenshots.</summary>
    public static Engine Demo(Settings settings, double at)
    {
        const string lrc =
            "[00:10.00]<00:10.00>Under <00:10.40>the <00:10.70>city <00:11.10>lights <00:11.60>we <00:11.80>run <00:12.10>tonight\n" +
            "[00:13.00]<00:13.00>Hold <00:13.40>my <00:13.70>hand <00:14.00>and <00:14.30>never <00:14.80>let <00:15.00>it <00:15.20>go\n" +
            "[00:16.00]<00:16.00>Every <00:16.50>star <00:17.00>is <00:17.30>burning <00:18.00>just <00:18.60>for <00:19.00>you\n" +
            "[00:20.00]<00:20.00>Dance <00:20.40>with <00:20.70>me <00:21.00>until <00:21.40>the <00:21.70>sun <00:22.00>comes <00:22.40>home\n" +
            "[00:23.00]Love is louder than the rain\n";
        return new Engine(settings)
        {
            Track = new Track("demo", "Save Your Tears", "The Weeknd", "After Hours", 215, "Spotify"),
            Lines = LrcParser.Parse(lrc, 215),
            Status = LyricsStatus.WordSynced,
            IsPlaying = true,
            AlbumColor = Color.FromRgb(0xFF, 0x8A, 0x3D),
            AlbumArt = DemoCover(),
            FixedTime = at,
        };
    }

    /// <summary>A made-up cover: warm sunset blobs on deep purple.</summary>
    static BitmapSource DemoCover()
    {
        var v = new DrawingVisual();
        using (var dc = v.RenderOpen())
        {
            dc.DrawRectangle(new SolidColorBrush(Color.FromRgb(40, 18, 70)), null, new System.Windows.Rect(0, 0, 300, 300));
            void Blob(double x, double y, double r, Color c) =>
                dc.DrawEllipse(new RadialGradientBrush(c, Color.FromArgb(0, c.R, c.G, c.B)), null, new System.Windows.Point(x, y), r, r);
            Blob(90, 210, 170, Color.FromRgb(255, 120, 60));
            Blob(230, 90, 140, Color.FromRgb(220, 60, 140));
            Blob(170, 170, 90, Color.FromRgb(255, 200, 90));
        }
        var bmp = new RenderTargetBitmap(300, 300, 96, 96, PixelFormats.Pbgra32);
        bmp.Render(v);
        bmp.Freeze();
        return bmp;
    }
}

using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;
using Windows.Media.Control;
using Windows.Storage.Streams;

namespace Cadence;

public sealed record Track(string Id, string Title, string Artist, string Album, double Duration, string Source);

/// <summary>What the player said at one moment. HasTimeline is false for apps that don't share the position.</summary>
public sealed record PlayerSnapshot(Track? Track, double Position, bool IsPlaying, DateTime At, bool HasTimeline = true);

/// <summary>
/// Reads the song and position from Windows' media sessions: the same source as the media
/// flyout, so it works with Spotify, Apple Music, browsers, YouTube Music, Tidal and others.
/// </summary>
public sealed class NowPlayingReader
{
    GlobalSystemMediaTransportControlsSessionManager? manager;
    string? currentApp;
    IRandomAccessStreamReference? thumbnail;

    public async Task<PlayerSnapshot> ReadAsync()
    {
        manager ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
        var now = DateTime.UtcNow;
        var sessions = manager.GetSessions();
        // Prefer whatever is playing; otherwise stay with the app we were following.
        var s = sessions.FirstOrDefault(x => x.GetPlaybackInfo()?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
                ?? sessions.FirstOrDefault(x => x.SourceAppUserModelId == currentApp)
                ?? manager.GetCurrentSession();
        if (s == null) return new PlayerSnapshot(null, 0, false, now);
        currentApp = s.SourceAppUserModelId;

        var props = await s.TryGetMediaPropertiesAsync();
        if (props == null || string.IsNullOrWhiteSpace(props.Title)) return new PlayerSnapshot(null, 0, false, now);

        var info = s.GetPlaybackInfo();
        bool playing = info?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
        var tl = s.GetTimelineProperties();
        double duration = Math.Max(0, (tl.EndTime - tl.StartTime).TotalSeconds);
        double pos = Math.Max(0, (tl.Position - tl.StartTime).TotalSeconds);
        // Players report the position when it changes (play, pause, seek) and when it was taken; carry it forward.
        if (playing && tl.LastUpdatedTime.Year > 2000)
        {
            double since = (DateTimeOffset.UtcNow - tl.LastUpdatedTime).TotalSeconds;
            if (since > 0 && since < 6 * 3600) pos += since * (info?.PlaybackRate ?? 1.0);
        }
        if (duration > 0) pos = Math.Min(pos, duration);

        var (title, artist) = Clean(props.Title.Trim(), (props.Artist ?? "").Trim(), (props.AlbumArtist ?? "").Trim());
        var album = (props.AlbumTitle ?? "").Trim();
        var source = FriendlyName(s.SourceAppUserModelId);
        thumbnail = props.Thumbnail;
        var id = $"{source}|{artist}|{title}".ToLowerInvariant();
        return new PlayerSnapshot(new Track(id, title, artist, album, duration, source), pos, playing, now, duration > 0);
    }

    /// <summary>Browsers often give "Artist - Song (Official Video)" with the channel as artist.</summary>
    static (string Title, string Artist) Clean(string title, string artist, string albumArtist)
    {
        if (artist.Length == 0) artist = albumArtist;
        if (artist.EndsWith(" - Topic", StringComparison.Ordinal)) artist = artist[..^8];
        if (artist.EndsWith("VEVO", StringComparison.Ordinal)) artist = artist[..^4];
        int dash = title.IndexOf(" - ", StringComparison.Ordinal);
        if (dash > 0)
        {
            string left = title[..dash].Trim(), right = title[(dash + 3)..].Trim();
            string a = Squash(artist), l = Squash(left);
            if (a.Length == 0 || l.Contains(a) || a.Contains(l)) return (right, left);
        }
        return (title, artist);
    }

    static string Squash(string s) => new string(s.Where(char.IsLetterOrDigit).ToArray()).ToLowerInvariant();

    static string FriendlyName(string appId)
    {
        var id = appId.ToLowerInvariant();
        if (id.Contains("spotify")) return "Spotify";
        if (id.Contains("applemusic") || id.Contains("itunes")) return "Apple Music";
        if (id.Contains("chrome")) return "Chrome";
        if (id.Contains("msedge")) return "Edge";
        if (id.Contains("firefox")) return "Firefox";
        if (id.Contains("zunemusic") || id.Contains("media player")) return "Media Player";
        if (id.Contains("tidal")) return "Tidal";
        var name = appId.Split('!', '\\').Last();
        return name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? name[..^4] : name;
    }

    /// <summary>The current song's cover, from the media session.</summary>
    public async Task<BitmapSource?> ArtworkAsync()
    {
        var r = thumbnail;
        if (r == null) return null;
        try
        {
            using var ras = await r.OpenReadAsync();
            using var st = ras.AsStreamForRead();
            var ms = new MemoryStream();
            await st.CopyToAsync(ms);
            ms.Position = 0;
            var bi = new BitmapImage();
            bi.BeginInit();
            bi.CacheOption = BitmapCacheOption.OnLoad;
            bi.StreamSource = ms;
            bi.EndInit();
            bi.Freeze();
            return bi;
        }
        catch (Exception e)
        {
            Log.Write("artwork failed: " + e.Message);
            return null;
        }
    }
}

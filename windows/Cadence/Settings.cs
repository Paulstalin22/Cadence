using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Cadence;

public enum LyricStyle { Classic, Spotlight, Glow, Karaoke, Focus, Stack, Terminal, Subtitles }

public enum ScreenSpot { Top, Middle, Bottom }

/// <summary>Everything the user can change, saved to %APPDATA%\Cadence\settings.json.</summary>
public sealed class Settings
{
    public LyricStyle Style { get; set; } = LyricStyle.Classic;
    public bool DesktopLyrics { get; set; } = true;
    public ScreenSpot Position { get; set; } = ScreenSpot.Bottom;
    public bool AwayScreen { get; set; } = true;
    public int AwayMinutes { get; set; } = 1;
    public double FontScale { get; set; } = 1.0;
    public bool AlbumColours { get; set; } = true;
    public bool KeepAwake { get; set; }
    public bool Welcomed { get; set; }
    public Dictionary<string, double> Offsets { get; set; } = new();

    static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Cadence");
    static string FilePath => Path.Combine(Folder, "settings.json");
    static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };

    public static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath)) return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json) ?? new Settings();
        }
        catch (Exception e) { Log.Write("settings unreadable, using defaults: " + e.Message); }
        return new Settings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Json));
        }
        catch (Exception e) { Log.Write("couldn't save settings: " + e.Message); }
    }

    public double GetOffset(string id) => Offsets.TryGetValue(id, out var v) ? v : 0;

    public void SetOffset(string id, double v)
    {
        if (v == 0) Offsets.Remove(id); else Offsets[id] = v;
        Save();
    }
}

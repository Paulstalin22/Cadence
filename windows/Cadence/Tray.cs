using System;
using System.Linq;
using WF = System.Windows.Forms;

namespace Cadence;

/// <summary>The icon in the notification area and its menu: every option lives here.</summary>
public sealed class Tray : IDisposable
{
    readonly Controller c;
    readonly WF.NotifyIcon icon;
    readonly WF.ContextMenuStrip menu = new();

    public Tray(Controller controller)
    {
        c = controller;
        icon = new WF.NotifyIcon
        {
            Icon = LoadIcon(),
            Text = "Cadence",
            Visible = true,
            ContextMenuStrip = menu,
        };
        menu.Opening += (_, _) => Build();
        icon.MouseDoubleClick += (_, _) =>
        {
            c.Settings.DesktopLyrics = !c.Settings.DesktopLyrics;
            c.SettingsChanged();
        };
        Build();
    }

    static System.Drawing.Icon LoadIcon()
    {
        try
        {
            if (Environment.ProcessPath is { } path && System.Drawing.Icon.ExtractAssociatedIcon(path) is { } i) return i;
        }
        catch { }
        return System.Drawing.SystemIcons.Application;
    }

    public void Notify(string title, string text) => icon.ShowBalloonTip(8000, title, text, WF.ToolTipIcon.None);

    /// <summary>Keep the hover text in step with the song.</summary>
    public void Refresh()
    {
        var t = c.Engine.Track;
        var text = t == null ? "Cadence — nothing playing" : $"Cadence — {t.Title}";
        icon.Text = text.Length > 63 ? text[..62] + "…" : text;
    }

    void Build()
    {
        var s = c.Settings;
        var e = c.Engine;
        menu.Items.Clear();

        var t = e.Track;
        menu.Items.Add(Label(t == null ? "Nothing playing" : $"♪  {t.Title}" + (t.Artist.Length > 0 ? $" — {t.Artist}" : "")));
        if (t != null) menu.Items.Add(Label($"{e.StatusText}  ·  {t.Source}"));
        if (e.Status is LyricsStatus.Failed or LyricsStatus.NotFound) menu.Items.Add(Item("Try Again", false, e.Retry));
        menu.Items.Add(new WF.ToolStripSeparator());

        menu.Items.Add(Item("Show Lyrics on the Desktop", s.DesktopLyrics, () => s.DesktopLyrics = !s.DesktopLyrics));
        menu.Items.Add(Item("Fill the Screen When I'm Away", s.AwayScreen, () => s.AwayScreen = !s.AwayScreen));
        menu.Items.Add(Item("Show the Away Screen Now", false, () => c.ShowAway(preview: true)));
        menu.Items.Add(new WF.ToolStripSeparator());

        menu.Items.Add(Sub("Style", Enum.GetValues<LyricStyle>().Select(st =>
            Item(st.ToString(), s.Style == st, () => s.Style = st))));
        menu.Items.Add(Sub("Text Size", new (string, double)[] { ("Small", 0.8), ("Medium", 1.0), ("Large", 1.25), ("Huge", 1.5) }
            .Select(x => Item(x.Item1, Math.Abs(s.FontScale - x.Item2) < 0.01, () => s.FontScale = x.Item2))));
        menu.Items.Add(Sub("Desktop Position", Enum.GetValues<ScreenSpot>().Select(p =>
            Item(p.ToString(), s.Position == p, () => s.Position = p))));
        menu.Items.Add(Sub("Away After", new[] { 1, 2, 5, 10 }.Select(m =>
            Item(m == 1 ? "1 minute" : $"{m} minutes", s.AwayMinutes == m, () => s.AwayMinutes = m))));
        menu.Items.Add(Item("Use Album Colours", s.AlbumColours, () => s.AlbumColours = !s.AlbumColours));
        menu.Items.Add(Sub($"Timing ({(e.Offset >= 0 ? "+" : "")}{e.Offset:0.0}s)", new[]
        {
            Item("Lyrics Earlier (−0.5s)", false, () => e.Nudge(-0.5)),
            Item("Lyrics Later (+0.5s)", false, () => e.Nudge(0.5)),
            Item("Reset Timing", false, () => e.Nudge(0)),
        }));
        menu.Items.Add(new WF.ToolStripSeparator());

        menu.Items.Add(Item("Keep Screen On While Music Plays", s.KeepAwake, () => s.KeepAwake = !s.KeepAwake));
        menu.Items.Add(Item("Start with Windows", Startup.Enabled, () => Startup.Enabled = !Startup.Enabled));
        menu.Items.Add(Item("Open Log", false, () =>
        {
            try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Log.FilePath) { UseShellExecute = true }); }
            catch { }
        }));
        menu.Items.Add(Item("About Cadence", false, () => System.Windows.MessageBox.Show(
            $"Cadence {App.Version} for Windows\n\nSynced, word-by-word lyrics for whatever you're playing.\n" +
            "Lyrics from LRCLIB (lrclib.net).\n\ngithub.com/Paulstalin22/Cadence", "About Cadence")));
        menu.Items.Add(Item("Quit Cadence", false, c.Quit));
    }

    static WF.ToolStripMenuItem Label(string text) => new(text.Length > 60 ? text[..59] + "…" : text) { Enabled = false };

    WF.ToolStripMenuItem Item(string text, bool check, Action act)
    {
        var item = new WF.ToolStripMenuItem(text) { Checked = check };
        item.Click += (_, _) =>
        {
            act();
            c.SettingsChanged();
        };
        return item;
    }

    static WF.ToolStripMenuItem Sub(string text, System.Collections.Generic.IEnumerable<WF.ToolStripMenuItem> items)
    {
        var sub = new WF.ToolStripMenuItem(text);
        sub.DropDownItems.AddRange(items.ToArray<WF.ToolStripItem>());
        return sub;
    }

    public void Dispose()
    {
        icon.Visible = false;
        icon.Dispose();
        menu.Dispose();
    }
}

using System;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Cadence;

/// <summary>Decides when the desktop lyrics and the Away screen show.</summary>
public sealed class Controller
{
    readonly Application app;
    public Settings Settings { get; } = Settings.Load();
    public Engine Engine { get; }
    OverlayWindow overlay = null!;
    AwayWindow away = null!;
    Tray tray = null!;
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(250) };
    TimeSpan lastIdle;
    DateTime ignoreInputUntil, lastFullScreenCheck;
    bool fullScreenApp, keepingAwake;

    public Controller(Application app)
    {
        this.app = app;
        Engine = new Engine(Settings);
    }

    public void Start()
    {
        Log.Write($"Cadence {App.Version} for Windows started");
        overlay = new OverlayWindow(Engine, Settings);
        away = new AwayWindow(Engine, Settings);
        tray = new Tray(this);
        Engine.Changed += OnEngineChanged;
        Engine.Start();
        timer.Tick += (_, _) => Tick();
        timer.Start();
        SystemEvents.DisplaySettingsChanged += (_, _) => app.Dispatcher.BeginInvoke(() => { if (overlay.Shown) overlay.Place(); });
        if (!Settings.Welcomed)
        {
            tray.Notify("Cadence is running",
                "Play a song in Spotify, Apple Music or your browser. Lyrics show at the bottom of the screen, " +
                "and fill the screen when you step away. Right-click the tray icon for styles and options.");
            Settings.Welcomed = true;
            Settings.Save();
        }
    }

    void OnEngineChanged()
    {
        tray.Refresh();
        if (away.Shown) away.Panel.Refresh();
        overlay.View.InvalidateVisual();
        overlay.View.SetRunning(overlay.Shown && Engine.IsPlaying);
        away.Panel.View.SetRunning(away.Shown && Engine.IsPlaying);
    }

    void Tick()
    {
        var now = DateTime.UtcNow;
        var idle = Native.IdleTime();
        bool input = idle < lastIdle;
        lastIdle = idle;
        if ((now - lastFullScreenCheck).TotalSeconds >= 1)
        {
            fullScreenApp = !away.Shown && Native.SomethingFullScreen();
            lastFullScreenCheck = now;
        }

        if (away.Shown)
        {
            if (input && now >= ignoreInputUntil) away.HideAway();
        }
        else if (Settings.AwayScreen && Engine.IsPlaying && Engine.Track != null && !fullScreenApp
                 && idle.TotalSeconds >= Settings.AwayMinutes * 60)
        {
            ShowAway(preview: false);
        }

        overlay.SetShown(Settings.DesktopLyrics && Engine.Lines.Count > 0 && Engine.IsPlaying && !away.Shown && !fullScreenApp);

        bool awake = Settings.KeepAwake && Engine.IsPlaying;
        if (awake != keepingAwake)
        {
            Native.KeepDisplayOn(awake);
            keepingAwake = awake;
        }
    }

    public void ShowAway(bool preview)
    {
        // The click that opened a preview is itself input; give it a moment.
        ignoreInputUntil = DateTime.UtcNow.AddSeconds(preview ? 1.5 : 0.3);
        overlay.SetShown(false);
        away.ShowAway();
        away.Panel.View.SetRunning(Engine.IsPlaying);
    }

    /// <summary>Call after changing a setting from the menu.</summary>
    public void SettingsChanged()
    {
        Settings.Save();
        if (overlay.Shown) overlay.Place();
        overlay.View.InvalidateVisual();
        away.Panel.Refresh();
        Tick();
    }

    public void Quit()
    {
        Native.KeepDisplayOn(false);
        tray.Dispose();
        app.Shutdown();
    }
}

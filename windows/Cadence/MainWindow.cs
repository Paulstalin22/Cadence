using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Cadence;

/// <summary>
/// The window people see when they open Cadence: what's playing, a live preview, and the options.
/// Closing it leaves Cadence running in the tray.
/// </summary>
public sealed class MainWindow : Window
{
    readonly Controller c;
    readonly TextBlock song = new() { FontSize = 20, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
    readonly TextBlock status = new() { FontSize = 13, Opacity = 0.7, Margin = new Thickness(0, 2, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis };
    readonly TextBlock previewNote = new() { FontSize = 12, Opacity = 0.6, Margin = new Thickness(12, 8, 0, 0) };
    readonly LyricsView live, sample;
    readonly Engine demo;
    readonly DispatcherTimer demoClock = new() { Interval = TimeSpan.FromMilliseconds(33) };
    readonly List<Action> sync = new();
    bool syncing, quitting;

    public MainWindow(Controller controller)
    {
        c = controller;
        Title = "Cadence";
#pragma warning disable WPF0001   // the Windows 11 look, dark; still marked experimental in WPF
        ThemeMode = ThemeMode.Dark;
#pragma warning restore WPF0001
        Width = 820;
        Height = 680;
        MinWidth = 720;
        MinHeight = 600;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = new SolidColorBrush(Color.FromRgb(24, 24, 30));
        Foreground = Brushes.White;
        FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
        FontSize = 14;
        Icon = BitmapFrame.Create(new Uri("pack://application:,,,/Cadence;component/Cadence.ico"));

        demo = Engine.Demo(c.Settings, 10);
        live = new LyricsView(c.Engine, c.Settings, away: false);
        sample = new LyricsView(demo, c.Settings, away: false);
        demoClock.Tick += (_, _) => demo.FixedTime = 10 + Environment.TickCount64 % 16000 / 1000.0;

        var root = new DockPanel { Margin = new Thickness(24, 20, 24, 18), LastChildFill = true };
        root.Children.Add(Dock(new StackPanel { Children = { song, status }, Margin = new Thickness(0, 0, 0, 14) }, System.Windows.Controls.Dock.Top));

        var footer = new DockPanel { Margin = new Thickness(0, 16, 0, 0) };
        footer.Children.Add(Dock(Button("Quit Cadence", c.Quit), System.Windows.Controls.Dock.Right));
        footer.Children.Add(Dock(Button("Show the Away Screen Now", () => c.ShowAway(preview: true)), System.Windows.Controls.Dock.Right));
        footer.Children.Add(new TextBlock
        {
            Text = "Close this window and Cadence keeps running by the clock. Open Cadence again to come back here.",
            TextWrapping = TextWrapping.Wrap, FontSize = 12, Opacity = 0.6, VerticalAlignment = VerticalAlignment.Center,
        });
        root.Children.Add(Dock(footer, System.Windows.Controls.Dock.Bottom));
        root.Children.Add(Dock(Options(), System.Windows.Controls.Dock.Bottom));

        root.Children.Add(new Border
        {
            CornerRadius = new CornerRadius(12),
            Background = new LinearGradientBrush(Color.FromRgb(36, 38, 58), Color.FromRgb(88, 52, 66), 90),
            Child = new Grid { ClipToBounds = true, Children = { live, sample, previewNote } },
        });
        Content = root;

        IsVisibleChanged += (_, _) => Refresh();
        StateChanged += (_, _) => Refresh();
        Refresh();
    }

    static T Dock<T>(T element, Dock side) where T : UIElement
    {
        DockPanel.SetDock(element, side);
        return element;
    }

    Panel Options()
    {
        var s = c.Settings;
        var styles = new UniformGrid { Columns = 4, Margin = new Thickness(-3, 14, -3, 10) };
        foreach (var style in Enum.GetValues<LyricStyle>())
        {
            var b = new ToggleButton
            {
                Content = style.ToString(), Margin = new Thickness(3), Padding = new Thickness(8, 7, 8, 7),
                HorizontalAlignment = HorizontalAlignment.Stretch,
            };
            b.Click += (_, _) => { s.Style = style; c.SettingsChanged(); };
            sync.Add(() => b.IsChecked = s.Style == style);
            styles.Children.Add(b);
        }

        var checks = new UniformGrid { Columns = 2 };
        checks.Children.Add(Check("Show lyrics on the desktop", () => s.DesktopLyrics, v => s.DesktopLyrics = v));
        checks.Children.Add(Check("Fill the screen when I'm away", () => s.AwayScreen, v => s.AwayScreen = v));
        checks.Children.Add(Check("Use album colours", () => s.AlbumColours, v => s.AlbumColours = v));
        checks.Children.Add(Check("Start with Windows", () => Startup.Enabled, v => Startup.Enabled = v));

        var picks = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
        picks.Children.Add(Pick("Text size", new[] { ("Small", 0.8), ("Medium", 1.0), ("Large", 1.25), ("Huge", 1.5) }, () => s.FontScale, v => s.FontScale = v));
        picks.Children.Add(Pick("Position", Enum.GetValues<ScreenSpot>().Select(p => (p.ToString(), p)).ToArray(), () => s.Position, v => s.Position = v));
        picks.Children.Add(Pick("Away after", new[] { 1, 2, 5, 10 }.Select(m => (m == 1 ? "1 minute" : $"{m} minutes", m)).ToArray(), () => s.AwayMinutes, v => s.AwayMinutes = v));
        return new StackPanel { Children = { styles, checks, picks } };
    }

    static Button Button(string text, Action act)
    {
        var b = new Button { Content = text, Margin = new Thickness(10, 0, 0, 0), Padding = new Thickness(12, 6, 12, 6) };
        b.Click += (_, _) => act();
        return b;
    }

    CheckBox Check(string text, Func<bool> get, Action<bool> set)
    {
        var b = new CheckBox { Foreground = Brushes.White, Content = text, Margin = new Thickness(0, 3, 0, 3) };
        b.Click += (_, _) => { set(b.IsChecked == true); c.SettingsChanged(); };
        sync.Add(() => b.IsChecked = get());
        return b;
    }

    UIElement Pick<T>(string label, (string Name, T Value)[] options, Func<T> get, Action<T> set)
    {
        var box = new ComboBox { MinWidth = 120, ItemsSource = options.Select(o => o.Name).ToArray() };
        box.SelectionChanged += (_, _) =>
        {
            if (syncing || box.SelectedIndex < 0) return;
            set(options[box.SelectedIndex].Value);
            c.SettingsChanged();
        };
        sync.Add(() => box.SelectedIndex = Array.FindIndex(options, o => Equals(o.Value, get())));
        return new StackPanel
        {
            Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 22, 0),
            Children = { new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) }, box },
        };
    }

    /// <summary>Match the song and settings, and animate only while the window can be seen.</summary>
    public void Refresh()
    {
        syncing = true;
        foreach (var a in sync) a();
        syncing = false;

        var e = c.Engine;
        song.Text = e.Track is { } t ? t.Title + (t.Artist.Length > 0 ? $" — {t.Artist}" : "") : "Play a song to see its lyrics";
        status.Text = e.Track != null ? $"{e.StatusText}  ·  {e.Track.Source}"
            : e.Status == LyricsStatus.NoAccess ? e.StatusText
            : "Cadence is running. It follows Spotify, Apple Music, YouTube and most other players.";

        bool seen = IsVisible && WindowState != WindowState.Minimized;
        bool real = e.Lines.Count > 0;
        live.Visibility = real ? Visibility.Visible : Visibility.Collapsed;
        sample.Visibility = real ? Visibility.Collapsed : Visibility.Visible;
        previewNote.Text = real ? "Preview" : "Preview with a sample song";
        demoClock.IsEnabled = seen && !real;
        sample.SetRunning(seen && !real);
        live.SetRunning(seen && real && e.IsPlaying);
        live.InvalidateVisual();
        sample.InvalidateVisual();
    }

    public void Open()
    {
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        Refresh();
    }

    public void CloseForGood()
    {
        quitting = true;
        Close();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        if (quitting) return;
        e.Cancel = true;
        Hide();
    }
}

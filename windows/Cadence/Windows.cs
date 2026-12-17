using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Cadence;

/// <summary>A see-through strip across the screen that shows lyrics over everything. Clicks pass through it.</summary>
public sealed class OverlayWindow : Window
{
    public LyricsView View { get; }
    readonly Settings settings;
    bool shown;

    public OverlayWindow(Engine engine, Settings settings)
    {
        this.settings = settings;
        View = new LyricsView(engine, settings, away: false);
        Title = "Cadence lyrics";
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = false;
        ResizeMode = ResizeMode.NoResize;
        Focusable = false;
        Content = View;
        SourceInitialized += (_, _) => Native.MakeClickThrough(new WindowInteropHelper(this).Handle);
    }

    public bool Shown => shown;

    public void Place()
    {
        var area = SystemParameters.WorkArea;
        double h = View.BaseSize * 8;
        Width = area.Width;
        Height = h;
        Left = area.Left;
        Top = settings.Position switch
        {
            ScreenSpot.Top => area.Top + 12,
            ScreenSpot.Middle => area.Top + (area.Height - h) / 2,
            _ => area.Bottom - h - 12,
        };
    }

    public void SetShown(bool on)
    {
        if (on == shown) return;
        shown = on;
        if (on)
        {
            Place();
            Opacity = 0;
            Show();
            BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(350)));
        }
        else
        {
            var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(250));
            fade.Completed += (_, _) => { if (!shown) Hide(); };
            BeginAnimation(OpacityProperty, fade);
        }
        View.SetRunning(on);
    }
}

/// <summary>
/// What the Away screen shows: the clock, the album cover drifting behind, and the lyrics.
/// Kept apart from its window so the self-test can draw it.
/// </summary>
public sealed class AwayPanel : Grid
{
    public LyricsView View { get; }
    readonly Engine engine;
    readonly Settings settings;
    readonly Image art = new() { Stretch = Stretch.UniformToFill, Opacity = 0.6, RenderTransformOrigin = new Point(0.5, 0.5) };
    readonly Image thumb = new() { Width = 64, Height = 64, Stretch = Stretch.UniformToFill };
    readonly TextBlock clock = new(), date = new(), song = new(), artist = new();
    static readonly FontFamily Display = new("Segoe UI Variable Display, Segoe UI");

    public AwayPanel(Engine engine, Settings settings)
    {
        this.engine = engine;
        this.settings = settings;
        View = new LyricsView(engine, settings, away: true) { Margin = new Thickness(0, 250, 0, 130) };
        Background = Brushes.Black;
        ClipToBounds = true;

        art.Effect = new BlurEffect { Radius = 70, KernelType = KernelType.Gaussian, RenderingBias = RenderingBias.Performance };
        var scale = new ScaleTransform(1.25, 1.25);
        var move = new TranslateTransform();
        art.RenderTransform = new TransformGroup { Children = { scale, move } };
        Drift(scale, ScaleTransform.ScaleXProperty, 1.25, 1.45, 41);
        Drift(scale, ScaleTransform.ScaleYProperty, 1.25, 1.45, 41);
        Drift(move, TranslateTransform.XProperty, -50, 50, 57);
        Drift(move, TranslateTransform.YProperty, -30, 30, 47);

        var shade = new Rectangle
        {
            Fill = new LinearGradientBrush(Color.FromArgb(90, 0, 0, 0), Color.FromArgb(200, 0, 0, 0), 90),
        };

        Look(clock, 112, FontWeights.SemiBold, 0.95);
        clock.Margin = new Thickness(0, 56, 0, 0);
        Look(date, 26, FontWeights.Medium, 0.8);
        date.Margin = new Thickness(0, 196, 0, 0);

        Look(song, 20, FontWeights.SemiBold, 0.95);
        Look(artist, 17, FontWeights.Normal, 0.7);
        song.HorizontalAlignment = artist.HorizontalAlignment = HorizontalAlignment.Left;
        thumb.Clip = new RectangleGeometry(new Rect(0, 0, 64, 64), 8, 8);
        var texts = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(14, 0, 0, 0), Children = { song, artist } };
        var nowPlaying = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Bottom,
            Margin = new Thickness(48, 0, 0, 44),
            Children = { thumb, texts },
        };
        var hint = new TextBlock { Text = "Move the mouse or press any key to return", Margin = new Thickness(0, 0, 48, 52) };
        Look(hint, 14, FontWeights.Normal, 0.45);
        hint.HorizontalAlignment = HorizontalAlignment.Right;
        hint.VerticalAlignment = VerticalAlignment.Bottom;

        Children.Add(art);
        Children.Add(shade);
        Children.Add(clock);
        Children.Add(date);
        Children.Add(View);
        Children.Add(nowPlaying);
        Children.Add(hint);
    }

    static void Look(TextBlock t, double size, FontWeight weight, double alpha)
    {
        t.FontFamily = Display;
        t.FontSize = size;
        t.FontWeight = weight;
        t.Foreground = new SolidColorBrush(Color.FromArgb((byte)(alpha * 255), 255, 255, 255));
        t.HorizontalAlignment = HorizontalAlignment.Center;
        t.VerticalAlignment = VerticalAlignment.Top;
        t.TextTrimming = TextTrimming.CharacterEllipsis;
        t.MaxWidth = 900;
    }

    static void Drift(Animatable target, DependencyProperty property, double from, double to, double seconds)
    {
        var a = new DoubleAnimation(from, to, TimeSpan.FromSeconds(seconds))
        {
            AutoReverse = true,
            RepeatBehavior = RepeatBehavior.Forever,
            EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut },
        };
        target.BeginAnimation(property, a);
    }

    /// <summary>Pick up a new song, cover or minute.</summary>
    public void Refresh()
    {
        var accent = settings.AlbumColours && engine.AlbumColor is { } c ? c : Color.FromRgb(0x5A, 0x4A, 0x8A);
        art.Source = engine.AlbumArt;
        thumb.Source = engine.AlbumArt;
        thumb.Visibility = engine.AlbumArt == null ? Visibility.Collapsed : Visibility.Visible;
        Background = engine.AlbumArt != null ? Brushes.Black
            : new RadialGradientBrush(Color.FromArgb(150, accent.R, accent.G, accent.B), Colors.Black) { RadiusX = 0.9, RadiusY = 0.9 };
        song.Text = engine.Track?.Title ?? "";
        artist.Text = engine.Track is { } t ? (t.Artist.Length > 0 ? $"{t.Artist} · {t.Source}" : t.Source) : "";
        var now = DateTime.Now;
        clock.Text = now.ToString("t");
        date.Text = now.ToString("dddd d MMMM");
        View.InvalidateVisual();
    }
}

/// <summary>Fills the screen with lyrics while you're away. Any input brings your desktop back.</summary>
public sealed class AwayWindow : Window
{
    public AwayPanel Panel { get; }
    readonly DispatcherTimer clockTimer = new() { Interval = TimeSpan.FromSeconds(5) };
    bool shown;

    public AwayWindow(Engine engine, Settings settings)
    {
        Panel = new AwayPanel(engine, settings);
        Title = "Cadence";
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = false;
        Background = Brushes.Black;
        Cursor = Cursors.None;
        Content = Panel;
        clockTimer.Tick += (_, _) => Panel.Refresh();
    }

    public bool Shown => shown;

    public void ShowAway()
    {
        if (shown) return;
        shown = true;
        Panel.Refresh();
        // Cover the whole main screen, taskbar included.
        Left = 0;
        Top = 0;
        Width = SystemParameters.PrimaryScreenWidth;
        Height = SystemParameters.PrimaryScreenHeight;
        Opacity = 0;
        Show();
        BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(700)));
        clockTimer.Start();
        Panel.View.SetRunning(true);
    }

    public void HideAway()
    {
        if (!shown) return;
        shown = false;
        clockTimer.Stop();
        Panel.View.SetRunning(false);
        var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(180));
        fade.Completed += (_, _) => { if (!shown) Hide(); };
        BeginAnimation(OpacityProperty, fade);
    }
}

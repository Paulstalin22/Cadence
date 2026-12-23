using System;
using System.Threading;
using Windows.Media;
using Windows.Media.Playback;

namespace Cadence;

/// <summary>"Cadence.exe --fake-player": pretends to be a music app for two minutes, so the GitHub build can test the real one.</summary>
static class FakePlayer
{
    public static int Run()
    {
        using var player = new MediaPlayer();
        player.CommandManager.IsEnabled = false;
        var smtc = player.SystemMediaTransportControls;
        smtc.IsEnabled = smtc.IsPlayEnabled = smtc.IsPauseEnabled = true;
        smtc.DisplayUpdater.Type = MediaPlaybackType.Music;
        smtc.DisplayUpdater.MusicProperties.Title = "Save Your Tears";
        smtc.DisplayUpdater.MusicProperties.Artist = "The Weeknd";
        smtc.DisplayUpdater.MusicProperties.AlbumTitle = "After Hours";
        smtc.DisplayUpdater.Update();
        smtc.PlaybackStatus = MediaPlaybackStatus.Playing;
        for (int s = 0; s < 120; s++)
        {
            smtc.UpdateTimelineProperties(new SystemMediaTransportControlsTimelineProperties
            {
                StartTime = TimeSpan.Zero, EndTime = TimeSpan.FromSeconds(215),
                MinSeekTime = TimeSpan.Zero, MaxSeekTime = TimeSpan.FromSeconds(215),
                Position = TimeSpan.FromSeconds(40 + s),
            });
            Thread.Sleep(1000);
        }
        return 0;
    }
}

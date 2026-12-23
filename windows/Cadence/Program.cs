using System;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using System.Windows;

namespace Cadence;

public static class Program
{
    const string ShowEvent = @"Local\Cadence.ShowWindow";

    [STAThread]
    public static int Main(string[] args)
    {
        if (args.Contains("--selftest"))
            return SelfTest.Run(args.Length > 1 ? args[1] : "selftest");
        if (args.Contains("--fake-player"))
            return FakePlayer.Run();
        // Set by "Start with Windows": begin in the tray, without the window.
        bool background = args.Contains("--background");

        CloseOtherVersions();
        using var mutex = new Mutex(false, @"Local\Cadence.Lyrics");
        using var show = new EventWaitHandle(false, EventResetMode.AutoReset, ShowEvent);
        bool first;
        try { first = mutex.WaitOne(500); }
        catch (AbandonedMutexException) { first = true; }
        if (!first)
        {
            // Already running: bring its window up instead of quietly doing nothing.
            Native.LetOthersTakeFocus();
            if (!background) show.Set();
            return 0;
        }

        System.Windows.Forms.Application.EnableVisualStyles();
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_, e) =>
        {
            Log.Write("unexpected error: " + e.Exception);
            e.Handled = true;
        };
        app.Startup += (_, _) =>
        {
            try
            {
                var controller = new Controller(app);
                controller.Start(background);
                ThreadPool.RegisterWaitForSingleObject(show, (_, _) => app.Dispatcher.BeginInvoke(controller.OpenWindow), null, -1, false);
            }
            catch (Exception e)
            {
                Log.Write("couldn't start: " + e);
                MessageBox.Show($"Cadence couldn't start.\n\n{e.Message}\n\nDetails are in {Log.FilePath}", "Cadence", MessageBoxButton.OK, MessageBoxImage.Error);
                app.Shutdown(1);
            }
        };
        return app.Run();
    }

    /// <summary>
    /// A newly downloaded version replaces one that's still running. Otherwise the old one, which may only
    /// be a hidden tray icon, would keep the new one from opening.
    /// </summary>
    static void CloseOtherVersions()
    {
        using var me = Process.GetCurrentProcess();
        var mine = FileVersionInfo.GetVersionInfo(Environment.ProcessPath!).FileVersion;
        foreach (var p in Process.GetProcesses())
        {
            using (p)
            {
                try
                {
                    if (p.Id == me.Id || p.SessionId != me.SessionId || !p.ProcessName.StartsWith("Cadence", StringComparison.OrdinalIgnoreCase)) continue;
                    var info = p.MainModule?.FileVersionInfo;
                    if (info?.ProductName != "Cadence" || info.FileVersion == mine) continue;
                    Log.Write($"replacing running version {info.FileVersion} with {mine}");
                    p.Kill();
                    p.WaitForExit(3000);
                }
                catch (Exception e) { Log.Write("couldn't check another process: " + e.Message); }
            }
        }
    }
}

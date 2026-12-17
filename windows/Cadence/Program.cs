using System;
using System.Threading;
using System.Windows;

namespace Cadence;

public static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        if (args.Length > 0 && args[0] == "--selftest")
            return SelfTest.Run(args.Length > 1 ? args[1] : "selftest");

        using var mutex = new Mutex(true, @"Local\Cadence.Lyrics", out bool first);
        if (!first) return 0;   // already running

        System.Windows.Forms.Application.EnableVisualStyles();
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_, e) =>
        {
            Log.Write("unexpected error: " + e.Exception);
            e.Handled = true;
        };
        var controller = new Controller(app);
        app.Startup += (_, _) => controller.Start();
        return app.Run();
    }
}

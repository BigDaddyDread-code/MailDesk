using System.IO;
using System.Windows;
using MailDesk.Agent;
using MailDesk.App.Services;
using MailDesk.App.ViewModels;
using MailDesk.Core.Security;
using MailDesk.Core.Services;
using MailDesk.Core.Storage;
using MailDesk.Mail;
using Microsoft.Extensions.DependencyInjection;

namespace MailDesk.App;

public partial class App : Application
{
    public static IServiceProvider Services { get; private set; } = null!;

    // One instance per user: the mailbox cache is a single SQLite file and syncs must not race each other.
    private static Mutex? _instanceLock;

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        ShutdownMode = ShutdownMode.OnMainWindowClose;
        _instanceLock = new Mutex(true, @"Local\MailDesk.SingleInstance", out var firstInstance);
        if (!firstInstance)
        {
            BringExistingInstanceForward();
            Shutdown(0);
            return;
        }
        DispatcherUnhandledException += (_, args) =>
        {
            MessageBox.Show(args.Exception.ToString(), "MailDesk: unexpected error", MessageBoxButton.OK, MessageBoxImage.Error);
            args.Handled = true;
        };

        var dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MailDesk");
        Directory.CreateDirectory(dataDir);

        var services = new ServiceCollection();
        services.AddSingleton<IMailStore>(new SqliteMailStore(Path.Combine(dataDir, "maildesk.db")));
        services.AddSingleton<ICredentialProtector, DpapiCredentialProtector>();
        services.AddSingleton<IMailSync, ImapMailSync>();
        services.AddSingleton<IMailSender, MailKitSender>();
        services.AddSingleton<HeuristicTriageAgent>();
        services.AddSingleton<ClaudeTriageAgent>();
        services.AddSingleton<OpenAITriageAgent>();
        services.AddSingleton<IAgentService, SwitchingAgent>();
        services.AddSingleton<ClaudeDrafter>();
        services.AddSingleton<OpenAIDrafter>();
        services.AddSingleton<IDraftingService, SwitchingDrafter>();
        services.AddSingleton<ProposalApplier>();
        services.AddSingleton<MailDesk.Core.Rules.RuleRunner>();
        services.AddSingleton<MainViewModel>();
        services.AddSingleton<MainWindow>();
        Services = services.BuildServiceProvider();

        try
        {
            await Services.GetRequiredService<IMailStore>().InitializeAsync();
        }
        catch (Exception ex)
        {
            MessageBox.Show($"Could not open the local database:\n{ex.Message}", "MailDesk", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
            return;
        }

        var window = Services.GetRequiredService<MainWindow>();
        MainWindow = window;
        window.Show();
        await Services.GetRequiredService<MainViewModel>().LoadAsync();
    }

    private static void BringExistingInstanceForward()
    {
        var me = Environment.ProcessId;
        foreach (var p in System.Diagnostics.Process.GetProcessesByName("MailDesk.App"))
        {
            if (p.Id == me || p.MainWindowHandle == IntPtr.Zero) continue;
            ShowWindow(p.MainWindowHandle, 9); // SW_RESTORE, in case it is minimised
            SetForegroundWindow(p.MainWindowHandle);
            break;
        }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hWnd);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}

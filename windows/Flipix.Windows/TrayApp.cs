using System.Diagnostics;
using Microsoft.Win32;

namespace Flipix;

/// The tray icon with its menu; owns the engine and the windows.
sealed class TrayApp : ApplicationContext
{
    public const string ShowSettingsEvent = @"Local\Flipix.ShowSettings";
    readonly Settings settings = Settings.Shared;
    readonly Engine engine = new();
    readonly NotifyIcon tray = new();
    readonly ContextMenuStrip menu = new();
    readonly System.Windows.Forms.Timer poll = new() { Interval = 300 };
    EventWaitHandle? showSettings;
    RegisteredWaitHandle? showSettingsWait;
    SettingsForm? settingsForm;
    DonateForm? donateForm;
    string iconKey = "";
    Color foreground = Icons.Foreground;

    /// `listen` false: only the icon and the menu, the keyboard is not touched (CI snapshots).
    public TrayApp(bool listen = true)
    {
        engine.LayoutChanged += UpdateIcon;
        if (listen) engine.Start();
        tray.Text = "Flipix";
        tray.ContextMenuStrip = menu;
        menu.Opening += (_, _) => BuildMenu();
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) ShowSettings(); };
        UpdateIcon();
        // Other apps switch layouts without telling anyone, so a flag has to look at the foreground window.
        // The plain mark does not change: no timer then, only a fresh tooltip when the mouse comes near.
        poll.Tick += (_, _) => UpdateIcon();
        tray.MouseMove += (_, _) => UpdateIcon();
        SystemEvents.UserPreferenceChanged += ThemeChanged;
        if (!listen) return;
        var ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        showSettings = new EventWaitHandle(false, EventResetMode.AutoReset, ShowSettingsEvent);
        showSettingsWait = ThreadPool.RegisterWaitForSingleObject(showSettings, (_, _) => ui.Post(_ => ShowSettings(), null), null, -1, false);
        if (!engine.IsRunning)
            MessageBox.Show("Flipix не смог подключиться к клавиатуре.", "Flipix", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        OfferToClosePunto();
        OfferToHideIcon();
    }

    /// Hiding needs a clear yes: the user must know that Flipix keeps running and how to get back to it.
    public static bool ConfirmHiding(IWin32Window? owner = null) =>
        MessageBox.Show(owner, "Скрыть значок Flipix из трея?\n\nFlipix продолжит работать и исправлять текст. Чтобы открыть настройки, "
                               + "вернуть значок или выйти, запустите Flipix ещё раз.",
                        "Flipix", MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;

    void OfferToHideIcon()
    {
        if (settings.HideAsked || settings.MenuIcon == "hidden") return;
        bool hide = ConfirmHiding();
        settings.HideAsked = true;
        if (hide) settings.MenuIcon = "hidden";
        settings.Save();
        UpdateIcon();
    }

    void UpdateIcon()
    {
        if (settings.MenuIcon == "hidden")
        {
            poll.Enabled = false;
            tray.Visible = false;
            return;
        }
        var layout = KeyboardLayout.Current();
        bool paused = !settings.Enabled || !engine.IsRunning;
        var color = foreground;
        poll.Enabled = settings.MenuIcon != "mark";
        string tip = $"Flipix · {layout.Name}";
        if (tray.Text != tip) tray.Text = tip;
        int size = SystemInformation.SmallIconSize.Width;
        string key = $"{settings.MenuIcon}|{(settings.MenuIcon == "mark" ? "" : layout.Language)}|{paused}|{color.ToArgb()}|{size}";
        if (key == iconKey) { tray.Visible = true; return; }
        iconKey = key;
        using var bmp = settings.MenuIcon switch
        {
            "flagMono" => Icons.Flag(layout.Language, size, true, color, paused),
            "flagColor" => Icons.Flag(layout.Language, size, false, color, paused),
            _ => Icons.Mark(size, color, paused),
        };
        var old = tray.Icon;
        tray.Icon = Icons.ToIcon(bmp);
        old?.Dispose();
        tray.Visible = true;
    }

    void ThemeChanged(object sender, UserPreferenceChangedEventArgs e)
    {
        foreground = Icons.Foreground;
        UpdateIcon();
    }

    void BuildMenu()
    {
        menu.Items.Clear();
        menu.Items.Add(new ToolStripMenuItem($"Исправить: {settings.Convert.Title}") { Enabled = false });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(Check("Включён", settings.Enabled, () => { settings.Enabled = !settings.Enabled; UpdateIcon(); }));
        menu.Items.Add(Check("Автоисправление при наборе", settings.AutoConvert, () =>
        {
            settings.AutoConvert = !settings.AutoConvert;
            settingsForm?.Reload();
        }));
        if (engine.FrontExe is { } exe)
        {
            bool excluded = settings.ExcludedApps.Any(a => a.Equals(exe, StringComparison.OrdinalIgnoreCase));
            menu.Items.Add(Check($"Не работать в «{engine.FrontName}»", excluded, () =>
            {
                if (excluded) settings.ExcludedApps.RemoveAll(a => a.Equals(exe, StringComparison.OrdinalIgnoreCase));
                else settings.ExcludedApps.Add(exe);
                settingsForm?.Reload();
            }));
        }
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Настройки…", null, (_, _) => ShowSettings());
        menu.Items.Add("Поддержать автора ☕", Icons.Coffee(32), (_, _) => ShowDonate());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Выйти из Flipix", null, (_, _) => ExitThread());
    }

    /// For the CI snapshot: the menu as it opens from the tray.
    public ContextMenuStrip OpenMenu()
    {
        BuildMenu();
        menu.Show(100, 100);
        return menu;
    }

    ToolStripMenuItem Check(string title, bool on, Action toggle)
    {
        var item = new ToolStripMenuItem(title) { Checked = on };
        item.Click += (_, _) => { toggle(); settings.Save(); };
        return item;
    }

    public void ShowSettings()
    {
        if (settingsForm == null || settingsForm.IsDisposed)
            settingsForm = new SettingsForm(engine, UpdateIcon, ShowDonate, ExitThread);
        settingsForm.Reload();
        settingsForm.Show();
        settingsForm.Activate();
    }

    void ShowDonate()
    {
        if (donateForm == null || donateForm.IsDisposed) donateForm = new DonateForm();
        donateForm.Show();
        donateForm.Activate();
    }

    /// Two layout fixers at once would both react to the same keys.
    void OfferToClosePunto()
    {
        if (settings.PuntoAsked) return;
        var punto = Process.GetProcessesByName("punto");
        if (punto.Length == 0) return;
        settings.PuntoAsked = true;
        settings.Save();
        var answer = MessageBox.Show("Punto Switcher тоже запущен. Две программы будут исправлять одни и те же слова и мешать "
                                     + "друг другу. Закрыть Punto Switcher?\n\nНе забудьте убрать его из автозапуска.",
                                     "Flipix", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
        if (answer == DialogResult.Yes)
            foreach (var p in punto) { try { p.Kill(); } catch { } }
    }

    protected override void ExitThreadCore()
    {
        poll.Dispose();
        showSettingsWait?.Unregister(null);
        showSettings?.Dispose();
        SystemEvents.UserPreferenceChanged -= ThemeChanged;
        tray.Visible = false;
        tray.Dispose();
        engine.Dispose();
        settings.Save();
        base.ExitThreadCore();
    }
}

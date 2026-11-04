using System.Diagnostics;

namespace Flipix;

/// The tray icon with its menu; owns the engine and the windows.
sealed class TrayApp : ApplicationContext
{
    readonly Settings settings = Settings.Shared;
    readonly Engine engine = new();
    readonly NotifyIcon tray = new();
    readonly ContextMenuStrip menu = new();
    readonly System.Windows.Forms.Timer poll = new() { Interval = 300 };
    SettingsForm? settingsForm;
    DonateForm? donateForm;
    string iconKey = "";

    public TrayApp()
    {
        engine.LayoutChanged += UpdateIcon;
        engine.Start();
        tray.Text = "Flipix";
        tray.ContextMenuStrip = menu;
        menu.Opening += (_, _) => BuildMenu();
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) ShowSettings(); };
        UpdateIcon();
        tray.Visible = true;
        // Other apps switch layouts without telling anyone, so the icon follows the foreground window.
        poll.Tick += (_, _) => UpdateIcon();
        poll.Start();
        if (!engine.IsRunning)
            MessageBox.Show("Flipix не смог подключиться к клавиатуре.", "Flipix", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        OfferToClosePunto();
    }

    void UpdateIcon()
    {
        var layout = KeyboardLayout.Current();
        bool paused = !settings.Enabled || !engine.IsRunning;
        var color = Icons.Foreground;
        int size = SystemInformation.SmallIconSize.Width;
        string key = $"{settings.MenuIcon}|{layout.Language}|{paused}|{color.ToArgb()}|{size}";
        if (key == iconKey) return;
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
        tray.Text = $"Flipix · {layout.Name}";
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

    ToolStripMenuItem Check(string title, bool on, Action toggle)
    {
        var item = new ToolStripMenuItem(title) { Checked = on };
        item.Click += (_, _) => { toggle(); settings.Save(); };
        return item;
    }

    public void ShowSettings()
    {
        if (settingsForm == null || settingsForm.IsDisposed)
            settingsForm = new SettingsForm(engine, UpdateIcon, ShowDonate);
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
        poll.Stop();
        tray.Visible = false;
        tray.Dispose();
        engine.Dispose();
        settings.Save();
        base.ExitThreadCore();
    }
}

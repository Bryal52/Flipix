namespace Flipix;

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        if (Lockdown.RunCommand(args) is { } code) return code;
        if (args.Contains("--selftest")) return SelfTest.Run();
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        int snap = Array.IndexOf(args, "--snapshot");
        if (snap >= 0 && snap + 1 < args.Length) return SelfTest.Snapshot(args[snap + 1]);

        using var single = new Mutex(true, @"Local\Flipix.SingleInstance", out bool first);
        if (!first)
        {
            // Already running, maybe with a hidden icon: starting Flipix again opens its settings.
            if (EventWaitHandle.TryOpenExisting(TrayApp.ShowSettingsEvent, out var show))
            {
                Native.AllowSetForegroundWindow(-1);
                show.Set();
                show.Dispose();
            }
            return 0;
        }
        // Before the first key is seen: no network and no helper programs. Refuse to run without that.
        if (!CloseNetwork()) return 1;
        Application.Run(new TrayApp());
        return 0;
    }

    static bool CloseNetwork()
    {
        if (!Lockdown.IsClosed())
        {
            var answer = MessageBox.Show("Flipix видит всё, что вы печатаете, поэтому сначала навсегда закрывает себе интернет.\n\n"
                                         + "Windows один раз попросит права администратора. Без этого Flipix не работает.",
                                         "Flipix", MessageBoxButtons.OKCancel, MessageBoxIcon.Information);
            if (answer != DialogResult.OK) return false;
            if (!Lockdown.AskToClose()) return Refuse();
        }
        return Lockdown.ForbidChildProcesses() || Refuse();
    }

    static bool Refuse()
    {
        MessageBox.Show("Не получилось закрыть программе доступ в интернет, а без этого Flipix не работает.",
                        "Flipix не запущен", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        return false;
    }
}

/// Checks of the conversion logic (no hooks needed) and window snapshots, for CI on a real Windows machine.
static class SelfTest
{
    public static int Run()
    {
        Console.OutputEncoding = System.Text.Encoding.UTF8;
        int failures = 0;
        void Check(string name, string got, string want)
        {
            bool ok = got == want;
            if (!ok) failures++;
            Console.WriteLine($"{(ok ? "ok  " : "FAIL")} {name}: «{got}»{(ok ? "" : $" ≠ «{want}»")}");
        }
        var en = KeyboardLayout.For(Native.LoadKeyboardLayout("00000409", 0x80));  // KLF_NOTELLSHELL
        var ru = KeyboardLayout.For(Native.LoadKeyboardLayout("00000419", 0x80));
        var pair = new LayoutPair(en, ru);
        Console.WriteLine($"layouts: {en.Name} [{en.Language}] ⇄ {ru.Name} [{ru.Language}]");

        var keys = new Dictionary<char, (uint Scan, bool Shift)>();
        foreach (bool shift in new[] { false, true })
            for (uint scan = 0x02; scan <= 0x35; scan++)
            {
                string c = en.Character(scan, false, shift);
                if (c.Length == 1) keys.TryAdd(c[0], (scan, shift));
            }
        List<Stroke> Strokes(string s) => s.Select(c => c == ' '
            ? new Stroke(0x39, false, false, false, en)
            : new Stroke(keys[c].Scan, false, keys[c].Shift, false, en)).ToList();
        Check("keys → second layout", string.Concat(Strokes("Ghbdtn vbh").Select(st => st.TextIn(ru))), "Привет мир");
        Check("caps lock", new Stroke(keys['g'].Scan, false, false, true, en).TextIn(ru), "П");

        var flipper = new TextFlipper(pair);
        Check("flip to second", flipper.Flip("Ghbdtn? vbh!", en), "Привет, мир!");
        Check("flip to first", flipper.Flip("руддщ цщкдв", ru), "hello world");
        Check("flip mixed", flipper.Flip("ghbdtn руддщ", en), "привет hello");

        var checker = new WordChecker();
        Console.WriteLine($"spell checker: en {(checker.Supports(en) ? "yes" : "no")}, ru {(checker.Supports(ru) ? "yes" : "no")}");
        if (checker.Supports(en) && checker.Supports(ru))
        {
            string Auto(string word)
            {
                string converted = string.Concat(Strokes(word).Select(st => st.TextIn(ru)));
                return checker.IsMistyped(word, en, converted, ru) ? converted : word;
            }
            Check("smart flip", flipper.Flip("hello ghbdtn? руддщ", en, checker), "hello привет, hello");
            Check("auto ghbdtn", Auto("ghbdtn"), "привет");
            Check("auto rfr", Auto("rfr"), "как");
            Check("auto hello", Auto("hello"), "hello");
            Check("auto Vjcrdf", Auto("Vjcrdf"), "Москва");
        }
        else Console.WriteLine("skip dictionary checks: no Russian spell checker on this machine");

        Check("case 1", Casing.Next("привет"), "Привет");
        Check("case 2", Casing.Next("Привет"), "ПРИВЕТ");
        Check("case 3", Casing.Next("ПРИВЕТ"), "привет");
        Check("gesture", Settings.Shared.Convert.Title, "дважды Alt");

        Console.WriteLine(failures == 0 ? "all passed" : $"{failures} failed");
        return failures == 0 ? 0 : 1;
    }

    /// Renders the settings tabs, the donate window and the tray icons to PNG files.
    public static int Snapshot(string dir)
    {
        Directory.CreateDirectory(dir);
        using var engine = new Engine();
        void Save(Control c, string name)
        {
            using var bmp = new Bitmap(c.Width, c.Height);
            c.DrawToBitmap(bmp, new Rectangle(Point.Empty, c.Size));
            bmp.Save(Path.Combine(dir, name + ".png"));
        }
        using var form = new SettingsForm(engine, () => { }, () => { }, () => { });
        form.StartPosition = FormStartPosition.Manual;
        form.Location = new Point(-3000, -3000);
        form.Reload();
        form.Show();
        string[] names = { "general", "exceptions", "about" };
        for (int i = 0; i < names.Length; i++)
        {
            form.Tabs.SelectedIndex = i;
            Application.DoEvents();
            Save(form, names[i]);
        }
        using var donate = new DonateForm { StartPosition = FormStartPosition.Manual, Location = new Point(-3000, -3000) };
        donate.Show();
        Application.DoEvents();
        Save(donate, "donate");

        using (var app = new TrayApp(listen: false))
        {
            var menu = app.OpenMenu();
            Application.DoEvents();
            Save(menu, "menu");
            menu.Close();
        }
        // The system file dialog opens and is closed by a timer: everything it needs is in the exe.
        using (var closer = new System.Windows.Forms.Timer { Interval = 1500, Enabled = true })
        using (var dialog = new OpenFileDialog { Filter = "Программы (*.exe)|*.exe", Multiselect = true })
        {
            closer.Tick += (_, _) => Native.PostMessage(Native.GetForegroundWindow(), 0x10 /* WM_CLOSE */, IntPtr.Zero, IntPtr.Zero);
            Console.WriteLine("file dialog: " + dialog.ShowDialog());
        }

        var icons = new (string Name, Bitmap Bmp)[]
        {
            ("tray-mark", Icons.Mark(64, Color.White, false)),
            ("tray-flag-ru", Icons.Flag("ru", 64, true, Color.White, false)),
            ("tray-flag-en", Icons.Flag("en", 64, true, Color.White, false)),
            ("tray-flag-ru-color", Icons.Flag("ru", 64, false, Color.White, false)),
            ("tray-flag-en-color", Icons.Flag("en", 64, false, Color.White, false)),
        };
        using var strip = new Bitmap(icons.Length * 84 + 20, 104);
        using (var g = Graphics.FromImage(strip))
        {
            g.Clear(Color.FromArgb(32, 32, 32));
            for (int i = 0; i < icons.Length; i++) g.DrawImage(icons[i].Bmp, 20 + i * 84, 20, 64, 64);
        }
        strip.Save(Path.Combine(dir, "tray.png"));
        Console.WriteLine("snapshots in " + dir);
        return 0;
    }
}

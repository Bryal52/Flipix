namespace Flipix;

/// Preferences: triggers and options, exceptions, about & privacy.
sealed class SettingsForm : Form
{
    readonly Settings settings = Settings.Shared;
    readonly Engine engine;
    readonly Action onChange;
    readonly Action showDonate;
    readonly Action exit;
    public readonly TabControl Tabs = new() { Dock = DockStyle.Fill, Padding = new Point(14, 5) };

    readonly ComboBox layout1 = Combo(170), layout2 = Combo(170), iconCombo = Combo(230);
    readonly GestureRow convertRow = new(false), switchRow = new(true), caseRow = new(true);
    readonly List<(CheckBox Box, Func<bool> Get, Action<bool> Set)> checks = new();
    readonly CheckBox launchCheck = new() { Text = "Запускать при входе в Windows", AutoSize = true };
    readonly ListBox appsList = new() { Width = 520, Height = 120, IntegralHeight = false };
    readonly TextBox neverText = WordsBox(), alwaysText = WordsBox();
    readonly Label autoNote = Hint("");
    List<KeyboardLayout> layouts = new();
    bool loading;
    static readonly string[] IconKinds = { "mark", "flagMono", "flagColor", "hidden" };

    public SettingsForm(Engine engine, Action onChange, Action showDonate, Action exit)
    {
        this.engine = engine;
        this.onChange = onChange;
        this.showDonate = showDonate;
        this.exit = exit;
        Text = "Flipix";
        Icon = Icons.App;
        Font = SystemFonts.MessageBoxFont;
        AutoScaleMode = AutoScaleMode.Dpi;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(600, 680);
        Tabs.TabPages.Add(Page("Основное", GeneralPage()));
        Tabs.TabPages.Add(Page("Исключения", ExceptionsPage()));
        Tabs.TabPages.Add(Page("О программе", AboutPage()));
        Controls.Add(Tabs);
    }

    static TabPage Page(string title, Control content)
    {
        var page = new TabPage(title) { Padding = new Padding(16), UseVisualStyleBackColor = true };
        content.Dock = DockStyle.Fill;
        page.Controls.Add(content);
        return page;
    }

    static FlowLayoutPanel Column() => new()
    {
        FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true,
    };

    static ComboBox Combo(int width) => new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = width };

    static Label Hint(string text) => new()
    {
        Text = text, AutoSize = true, MaximumSize = new Size(520, 0), ForeColor = SystemColors.GrayText,
        Margin = new Padding(20, 0, 3, 8),
    };

    static Label Caption(string text) => new() { Text = text, AutoSize = true, Margin = new Padding(3, 6, 3, 3) };

    static TextBox WordsBox() => new() { Multiline = true, ScrollBars = ScrollBars.Vertical, Width = 254, Height = 170, AcceptsReturn = true };

    static FlowLayoutPanel Row(params Control[] controls)
    {
        var row = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 2, 0, 2) };
        row.Controls.AddRange(controls);
        return row;
    }

    // MARK: General

    Control GeneralPage()
    {
        var col = Column();
        layout1.SelectedIndexChanged += (_, _) => LayoutChanged();
        layout2.SelectedIndexChanged += (_, _) => LayoutChanged();
        var grid = new TableLayoutPanel { AutoSize = true, ColumnCount = 2 };
        void AddRow(string label, Control control)
        {
            grid.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Right, Margin = new Padding(3, 8, 6, 3) });
            grid.Controls.Add(control);
        }
        AddRow("Раскладки:", Row(layout1, new Label { Text = "⇄", AutoSize = true, Margin = new Padding(4, 6, 4, 0) }, layout2));
        AddRow("Исправить раскладку:", convertRow);
        AddRow("Сменить раскладку:", switchRow);
        AddRow("Сменить регистр:", caseRow);
        foreach (var row in new[] { convertRow, switchRow, caseRow }) row.Changed += GesturesChanged;
        col.Controls.Add(grid);
        col.Controls.Add(Hint("Нажмите клавишу отдельно, без других клавиш. Исправляется последнее слово, а если что-то выделено — "
                              + "выделенный текст. Повторное нажатие возвращает как было. Регистр: слово → Слово → СЛОВО."));

        void Option(string title, Func<bool> get, Action<bool> set, string? help = null)
        {
            var box = new CheckBox { Text = title, AutoSize = true, Margin = new Padding(3, 6, 3, 2) };
            box.CheckedChanged += (_, _) =>
            {
                if (loading) return;
                set(box.Checked);
                settings.Save();
                Reload();
            };
            checks.Add((box, get, set));
            col.Controls.Add(box);
            if (help != null) col.Controls.Add(Hint(help));
        }
        Option("Flipix включён", () => settings.Enabled, v => { settings.Enabled = v; onChange(); });
        Option("Автоматически исправлять раскладку при наборе", () => settings.AutoConvert, v => settings.AutoConvert = v,
               "Слово, набранное не в той раскладке, исправляется после пробела, если его нет в словаре Windows, а в другой "
               + "раскладке оно есть. Отменить — тем же сочетанием, что и «Исправить».");
        col.Controls.Add(autoNote);
        Option("Запоминать отменённые автоисправления", () => settings.LearnFromUndo, v => settings.LearnFromUndo = v,
               "Такое слово попадёт в «Никогда не исправлять».");
        Option("Исправлять всю фразу, а не только последнее слово", () => settings.WholePhrase, v => settings.WholePhrase = v);
        Option("Умная конвертация выделенного", () => settings.SmartSelection, v => settings.SmartSelection = v,
               "В выделенном тексте меняются только слова, набранные не в той раскладке; правильные остаются как есть.");
        Option("Запоминать раскладку для каждого приложения", () => settings.PerAppLayout, v => settings.PerAppLayout = v);

        launchCheck.Margin = new Padding(3, 14, 3, 2);
        launchCheck.CheckedChanged += (_, _) => { if (!loading) LaunchAtLogin.Set(launchCheck.Checked); };
        col.Controls.Add(launchCheck);
        iconCombo.Items.AddRange(new object[] { "Знак Flipix", "Флаг раскладки, белый", "Флаг раскладки, цветной", "Скрыт" });
        iconCombo.SelectedIndexChanged += (_, _) =>
        {
            if (loading) return;
            string kind = IconKinds[Math.Max(0, iconCombo.SelectedIndex)];
            if (kind == settings.MenuIcon) return;
            if (kind == "hidden" && !TrayApp.ConfirmHiding(this)) { Reload(); return; }
            settings.MenuIcon = kind;
            settings.Save();
            onChange();
        };
        var quit = new Button { Text = "Выйти из Flipix", AutoSize = true, Margin = new Padding(24, 3, 3, 3) };
        quit.Click += (_, _) => exit();
        col.Controls.Add(Row(new Label { Text = "Значок в трее:", AutoSize = true, Margin = new Padding(3, 8, 6, 3) }, iconCombo, quit));
        return col;
    }

    // MARK: Exceptions

    Control ExceptionsPage()
    {
        var col = Column();
        col.Controls.Add(Caption("Не работать в приложениях:"));
        col.Controls.Add(appsList);
        var add = new Button { Text = "Добавить…", AutoSize = true };
        add.Click += (_, _) =>
        {
            using var dialog = new OpenFileDialog { Filter = "Программы (*.exe)|*.exe", Multiselect = true,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles) };
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            foreach (var file in dialog.FileNames)
            {
                string exe = Path.GetFileName(file);
                if (!settings.ExcludedApps.Contains(exe, StringComparer.OrdinalIgnoreCase)) settings.ExcludedApps.Add(exe);
            }
            settings.Save();
            Reload();
        };
        var remove = new Button { Text = "Убрать", AutoSize = true };
        remove.Click += (_, _) =>
        {
            if (appsList.SelectedItem is not string exe) return;
            settings.ExcludedApps.Remove(exe);
            settings.Save();
            Reload();
        };
        col.Controls.Add(Row(add, remove));
        col.Controls.Add(Hint("Здесь Flipix не следит за набором вообще. Текущее приложение можно добавить и из меню в трее, если значок не скрыт."));

        neverText.TextChanged += (_, _) => { if (!loading) { settings.NeverWords = Lines(neverText); settings.Save(); } };
        alwaysText.TextChanged += (_, _) => { if (!loading) { settings.AlwaysWords = Lines(alwaysText); settings.Save(); } };
        var never = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false };
        never.Controls.Add(Caption("Никогда не исправлять:"));
        never.Controls.Add(neverText);
        var always = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false };
        always.Controls.Add(Caption("Всегда исправлять:"));
        always.Controls.Add(alwaysText);
        col.Controls.Add(Row(never, always));
        var hint = Hint("По одному слову в строке. Пишите слово так, как оно набирается: например, «ghbdtn» "
                        + "в «Всегда исправлять» превратится в «привет».");
        hint.Margin = new Padding(3, 4, 3, 3);
        col.Controls.Add(hint);
        return col;
    }

    static List<string> Lines(TextBox box) =>
        box.Text.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0).ToList();

    // MARK: About

    Control AboutPage()
    {
        var col = Column();
        var icon = new Picture(new Icon(Icons.App, 96, 96).ToBitmap(), 80);
        var name = new Label { Text = "Flipix", AutoSize = true, Font = new Font(Font.FontFamily, 22, FontStyle.Bold) };
        var version = typeof(SettingsForm).Assembly.GetName().Version;
        var sub = new Label { Text = $"Версия {version?.ToString(3)} · исправляет текст, набранный не в той раскладке", AutoSize = true,
                              ForeColor = SystemColors.GrayText };
        var titles = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, Margin = new Padding(12, 10, 0, 0) };
        titles.Controls.Add(name);
        titles.Controls.Add(sub);
        col.Controls.Add(Row(icon, titles));

        col.Controls.Add(new Label { Text = "Приватность", AutoSize = true, Font = new Font(Font, FontStyle.Bold), Margin = new Padding(3, 16, 3, 6) });
        col.Controls.Add(new Label
        {
            AutoSize = true, MaximumSize = new Size(530, 0),
            Text = "• Ни одного обращения к сети: нет проверки обновлений, статистики, аналитики и «облака». Доступ в интернет "
                   + "закрыт фильтром в ядре Windows, без него Flipix не запускается.\n"
                   + "• Набранное хранится только в памяти: последние ~120 нажатий текущей фразы. Буфер стирается при щелчке "
                   + "мышью, стрелках, Enter, сочетаниях клавиш и смене приложения.\n"
                   + $"• На диск пишутся только настройки ({Path.Combine(Settings.Dir, "settings.json")}).\n"
                   + "• Словари — встроенная проверка орфографии Windows, она работает без интернета.\n"
                   + "• Буфер обмена нужен для выделенного текста и сразу возвращается как был.",
        });
        var donate = new Button { Text = "Поддержать автора ☕", AutoSize = true, Margin = new Padding(3, 18, 3, 3) };
        donate.Click += (_, _) => showDonate();
        col.Controls.Add(donate);
        return col;
    }

    // MARK: State

    public void Reload()
    {
        loading = true;
        layouts = KeyboardLayout.Enabled();
        foreach (var (combo, selected) in new[] { (layout1, engine.Pair?.First), (layout2, engine.Pair?.Second) })
        {
            combo.Items.Clear();
            foreach (var l in layouts) combo.Items.Add(l.Name);
            combo.SelectedIndex = layouts.FindIndex(l => l.Hkl == selected?.Hkl);
        }
        convertRow.Gesture = settings.Convert;
        switchRow.Gesture = settings.Switch;
        caseRow.Gesture = settings.Case;
        foreach (var (box, get, _) in checks) box.Checked = get();
        checks.First(c => c.Box.Text.StartsWith("Запоминать отменённые")).Box.Enabled = settings.AutoConvert;
        launchCheck.Checked = LaunchAtLogin.IsOn;
        iconCombo.SelectedIndex = Math.Max(0, Array.IndexOf(IconKinds, settings.MenuIcon));
        appsList.Items.Clear();
        foreach (var app in settings.ExcludedApps) appsList.Items.Add(app);
        if (!neverText.Focused) neverText.Text = string.Join(Environment.NewLine, settings.NeverWords);
        if (!alwaysText.Focused) alwaysText.Text = string.Join(Environment.NewLine, settings.AlwaysWords);
        var missing = engine.Pair == null ? new List<KeyboardLayout>()
            : new[] { engine.Pair.First, engine.Pair.Second }.Where(l => !engine.Checker.Supports(l)).ToList();
        autoNote.Text = missing.Count == 0 ? ""
            : "⚠ В Windows нет словаря для: " + string.Join(", ", missing.Select(l => l.Name))
              + ". Добавьте его: Параметры → Время и язык → Язык и регион → язык → Языковые параметры → «Проверка орфографии». "
              + "Пока его нет, автоисправление работает только по списку «Всегда исправлять».";
        autoNote.Visible = missing.Count > 0;
        loading = false;
    }

    void LayoutChanged()
    {
        if (loading) return;
        if (layout1.SelectedIndex >= 0) settings.FirstLayout = layouts[layout1.SelectedIndex].Id;
        if (layout2.SelectedIndex >= 0) settings.SecondLayout = layouts[layout2.SelectedIndex].Id;
        settings.Save();
        engine.ReloadLayouts();
        Reload();
        onChange();
    }

    void GesturesChanged()
    {
        if (loading) return;
        settings.Convert = convertRow.Gesture;
        settings.Switch = switchRow.Gesture;
        settings.Case = caseRow.Gesture;
        settings.Save();
    }
}

/// Key + side + "double" for one action.
sealed class GestureRow : FlowLayoutPanel
{
    readonly ComboBox key = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 110 };
    readonly ComboBox side = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 90 };
    readonly CheckBox twice = new() { Text = "двойное нажатие", AutoSize = true, Margin = new Padding(6, 6, 3, 3) };
    readonly string[] keys;
    bool loading;
    public event Action? Changed;

    public GestureRow(bool allowOff)
    {
        AutoSize = true;
        WrapContents = false;
        Margin = new Padding(0, 2, 0, 2);
        keys = allowOff ? Gesture.Keys : Gesture.Keys.Skip(1).ToArray();
        var names = new Dictionary<string, string> { ["off"] = "Выключено", ["alt"] = "Alt", ["shift"] = "Shift", ["ctrl"] = "Ctrl", ["win"] = "Win" };
        key.Items.AddRange(keys.Select(k => (object)names[k]).ToArray());
        side.Items.AddRange(new object[] { "любой", "левый", "правый" });
        Controls.AddRange(new Control[] { key, side, twice });
        key.SelectedIndexChanged += (_, _) => OnChanged();
        side.SelectedIndexChanged += (_, _) => OnChanged();
        twice.CheckedChanged += (_, _) => OnChanged();
    }

    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public Gesture Gesture
    {
        get => new()
        {
            Key = keys[Math.Max(0, key.SelectedIndex)],
            Side = Gesture.Sides[Math.Max(0, side.SelectedIndex)],
            Double = twice.Checked,
        };
        set
        {
            loading = true;
            key.SelectedIndex = Math.Max(0, Array.IndexOf(keys, value.Key));
            side.SelectedIndex = Math.Max(0, Array.IndexOf(Gesture.Sides, value.Side));
            twice.Checked = value.Double;
            UpdateEnabled();
            loading = false;
        }
    }

    void UpdateEnabled()
    {
        bool on = keys[Math.Max(0, key.SelectedIndex)] != "off";
        side.Enabled = on;
        twice.Enabled = on;
    }

    void OnChanged()
    {
        UpdateEnabled();
        if (!loading) Changed?.Invoke();
    }
}

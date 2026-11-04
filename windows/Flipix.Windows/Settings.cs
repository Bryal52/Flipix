using System.Text.Json;
using Microsoft.Win32;

namespace Flipix;

/// A modifier key tapped on its own: Alt, Shift, Ctrl or Win, either side or just one.
sealed class Gesture
{
    public string Key { get; set; } = "off";  // off, alt, shift, ctrl, win
    public string Side { get; set; } = "any"; // any, left, right
    public bool Double { get; set; }

    public static readonly string[] Keys = { "off", "alt", "shift", "ctrl", "win" };
    public static readonly string[] Sides = { "any", "left", "right" };

    /// Virtual key codes of the modifier: left first, right second.
    public uint[] VirtualKeys
    {
        get
        {
            (uint l, uint r) = Key switch
            {
                "alt" => (0xA4u, 0xA5u),
                "shift" => (0xA0u, 0xA1u),
                "ctrl" => (0xA2u, 0xA3u),
                "win" => (0x5Bu, 0x5Cu),
                _ => (0u, 0u),
            };
            if (l == 0) return Array.Empty<uint>();
            return Side == "left" ? new[] { l } : Side == "right" ? new[] { r } : new[] { l, r };
        }
    }

    public string Title
    {
        get
        {
            if (Key == "off") return "выключено";
            string name = Key switch { "alt" => "Alt", "shift" => "Shift", "ctrl" => "Ctrl", _ => "Win" };
            string side = Side == "left" ? "левый " : Side == "right" ? "правый " : "";
            return (Double ? "дважды " : "") + side + name;
        }
    }
}

/// All preferences, stored in %APPDATA%\Flipix\settings.json.
sealed class Settings
{
    public Gesture Convert { get; set; } = new() { Key = "alt", Double = true };
    public Gesture Switch { get; set; } = new();
    public Gesture Case { get; set; } = new();
    public bool Enabled { get; set; } = true;
    public bool AutoConvert { get; set; }
    public bool LearnFromUndo { get; set; } = true;
    public bool WholePhrase { get; set; }
    public bool SmartSelection { get; set; }
    public bool PerAppLayout { get; set; }
    public bool PuntoAsked { get; set; }
    /// Tray icon: "mark" (Flipix), "flagMono" (white flag of the layout), "flagColor".
    public string MenuIcon { get; set; } = "mark";
    public string FirstLayout { get; set; } = "";
    public string SecondLayout { get; set; } = "";
    public List<string> ExcludedApps { get; set; } = new();
    public List<string> NeverWords { get; set; } = new();
    public List<string> AlwaysWords { get; set; } = new();
    public Dictionary<string, string> AppLayouts { get; set; } = new();

    public static string Dir { get; } = Environment.GetEnvironmentVariable("FLIPIX_HOME")
        ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Flipix");
    static string FilePath => Path.Combine(Dir, "settings.json");
    static readonly JsonSerializerOptions Json = new() { WriteIndented = true };

    public static Settings Shared { get; } = Load();

    static Settings Load()
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json) ?? new Settings(); }
        catch { return new Settings(); }
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Dir);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Json));
        }
        catch { }
    }
}

static class LaunchAtLogin
{
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static bool IsOn
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey);
            return key?.GetValue("Flipix") is string;
        }
    }

    public static void Set(bool on)
    {
        using var key = Registry.CurrentUser.CreateSubKey(RunKey);
        if (on) key.SetValue("Flipix", $"\"{Environment.ProcessPath}\"");
        else key.DeleteValue("Flipix", false);
    }
}

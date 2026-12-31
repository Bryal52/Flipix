using System.Text.Json;
using System.Text.Json.Serialization;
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

    /// Whether this physical key (left or right) belongs to the gesture.
    public bool Uses(uint vk)
    {
        uint left = Key switch { "alt" => 0xA4, "shift" => 0xA0, "ctrl" => 0xA2, "win" => 0x5B, _ => 0 };
        return left != 0 && (vk == left && Side != "right" || vk == left + 1 && Side != "left");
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

/// JSON code generated at build time: faster start, no reflection.
[JsonSourceGenerationOptions(WriteIndented = true)]
[JsonSerializable(typeof(Settings))]
[JsonSerializable(typeof(DonateData))]
sealed partial class Json : JsonSerializerContext;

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
    /// The user has been asked once whether to hide the tray icon.
    public bool HideAsked { get; set; }
    /// Tray icon: "mark" (Flipix), "flagMono" (white flag of the layout), "flagColor", "hidden" (no icon).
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

    public static Settings Shared { get; } = Load();

    static Settings Load()
    {
        try { return JsonSerializer.Deserialize(File.ReadAllText(FilePath), Json.Default.Settings) ?? new Settings(); }
        catch { return new Settings(); }
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Dir);
            // Through a second file: a crash or power cut in the middle cannot lose the settings.
            File.WriteAllText(FilePath + ".new", JsonSerializer.Serialize(this, Json.Default.Settings));
            File.Move(FilePath + ".new", FilePath, true);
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

using System.Globalization;

namespace Flipix;

/// One keyboard layout enabled in Windows (English – US, Russian, …).
sealed class KeyboardLayout
{
    public IntPtr Hkl { get; }
    public string Id => ((long)Hkl).ToString("X");
    public CultureInfo Culture { get; }
    public string Language => Culture.TwoLetterISOLanguageName;
    public string Name => Culture.DisplayName;
    public string ShortName => Language.ToUpperInvariant();
    public bool IsCyrillic => new[] { "ru", "uk", "be", "bg", "sr", "mk", "kk", "ky", "tg", "mn" }.Contains(Language);

    public KeyboardLayout(IntPtr hkl)
    {
        Hkl = hkl;
        try { Culture = new CultureInfo((int)((long)hkl & 0xFFFF)); }
        catch { Culture = CultureInfo.InvariantCulture; }
    }

    /// The character the key with this scan code produces in this layout (dead keys give nothing).
    public string Character(uint scan, bool extended, bool shift, bool capsLock = false)
    {
        uint vk = Native.MapVirtualKeyEx(scan | (extended ? 0xE000u : 0), 3 /* MAPVK_VSC_TO_VK_EX */, Hkl);
        if (vk == 0) return "";
        var state = new byte[256];
        if (shift) { state[0x10] = 0x80; state[0xA0] = 0x80; }
        if (capsLock) state[0x14] = 0x01;
        var buf = new char[8];
        // Flag 4: do not change the keyboard state (no dead key left pending in the real input).
        int n = Native.ToUnicodeEx(vk, scan, state, buf, buf.Length, 4, Hkl);
        return n > 0 ? new string(buf, 0, n) : "";
    }

    /// Asks the foreground window to switch to this layout.
    public void Select() => Native.PostMessage(Native.GetForegroundWindow(), Native.WM_INPUTLANGCHANGEREQUEST, IntPtr.Zero, Hkl);

    public static List<KeyboardLayout> Enabled()
    {
        int n = Native.GetKeyboardLayoutList(0, null);
        var list = new IntPtr[n];
        Native.GetKeyboardLayoutList(n, list);
        return list.Select(h => new KeyboardLayout(h)).ToList();
    }

    public static KeyboardLayout Current()
    {
        uint thread = Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out _);
        return new KeyboardLayout(Native.GetKeyboardLayout(thread));
    }
}

/// The two layouts Flipix converts between.
sealed class LayoutPair
{
    public KeyboardLayout First { get; }
    public KeyboardLayout Second { get; }

    public LayoutPair(KeyboardLayout first, KeyboardLayout second) { First = first; Second = second; }

    /// Picks the configured layouts, falling back to the first Latin and the first Cyrillic one.
    public static LayoutPair? Resolve(string firstId, string secondId, List<KeyboardLayout>? all = null)
    {
        all ??= KeyboardLayout.Enabled();
        if (all.Count < 2) return null;
        var a = all.FirstOrDefault(l => l.Id == firstId) ?? all.FirstOrDefault(l => !l.IsCyrillic) ?? all[0];
        var b = all.FirstOrDefault(l => l.Id == secondId && l.Id != a.Id)
            ?? all.FirstOrDefault(l => l.IsCyrillic && l.Id != a.Id)
            ?? all.First(l => l.Id != a.Id);
        return new LayoutPair(a, b);
    }

    public KeyboardLayout Other(KeyboardLayout layout) => layout.Hkl == First.Hkl ? Second : First;
    public bool Contains(KeyboardLayout layout) => layout.Hkl == First.Hkl || layout.Hkl == Second.Hkl;
}

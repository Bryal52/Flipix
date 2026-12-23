using System.Globalization;

namespace Flipix;

/// One keyboard layout enabled in Windows (English – US, Russian, …).
sealed class KeyboardLayout
{
    public IntPtr Hkl { get; }
    public string Id => ((long)Hkl).ToString("X");
    public CultureInfo Culture { get; }
    public string Language { get; }
    public string Name => Culture.DisplayName;
    public bool IsCyrillic => Language is "ru" or "uk" or "be" or "bg" or "sr" or "mk" or "kk" or "ky" or "tg" or "mn";

    static readonly Dictionary<IntPtr, KeyboardLayout> known = new();

    /// One object per layout: this is asked for on every key press. UI thread only.
    public static KeyboardLayout For(IntPtr hkl)
    {
        if (!known.TryGetValue(hkl, out var layout)) known[hkl] = layout = new KeyboardLayout(hkl);
        return layout;
    }

    KeyboardLayout(IntPtr hkl)
    {
        Hkl = hkl;
        try { Culture = new CultureInfo((int)((long)hkl & 0xFFFF)); }
        catch { Culture = CultureInfo.InvariantCulture; }
        Language = Culture.TwoLetterISOLanguageName;
    }

    /// The character the key with this scan code produces in this layout (dead keys give nothing).
    public string Character(uint scan, bool extended, bool shift, bool capsLock = false)
    {
        uint vk = Native.MapVirtualKeyEx(scan | (extended ? 0xE000u : 0), 3 /* MAPVK_VSC_TO_VK_EX */, Hkl);
        if (vk == 0) return "";
        Span<byte> state = stackalloc byte[256];
        state.Clear();
        if (shift) { state[0x10] = 0x80; state[0xA0] = 0x80; }
        if (capsLock) state[0x14] = 0x01;
        Span<char> buf = stackalloc char[8];
        // Flag 4: do not change the keyboard state (no dead key left pending in the real input).
        int n = Native.ToUnicodeEx(vk, scan, in state[0], ref buf[0], buf.Length, 4, Hkl);
        return n > 0 ? new string(buf[..n]) : "";
    }

    /// Asks the foreground window to switch to this layout.
    public void Select() => Native.PostMessage(Native.GetForegroundWindow(), Native.WM_INPUTLANGCHANGEREQUEST, IntPtr.Zero, Hkl);

    public static List<KeyboardLayout> Enabled()
    {
        int n = Native.GetKeyboardLayoutList(0, null);
        var list = new IntPtr[n];
        Native.GetKeyboardLayoutList(n, list);
        return list.Select(For).ToList();
    }

    public static KeyboardLayout Current()
    {
        uint thread = Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out _);
        return For(Native.GetKeyboardLayout(thread));
    }
}

/// The two layouts Flipix converts between.
sealed class LayoutPair
{
    public KeyboardLayout First { get; }
    public KeyboardLayout Second { get; }

    public LayoutPair(KeyboardLayout first, KeyboardLayout second) { First = first; Second = second; }

    /// Picks the configured layouts, falling back to the first Latin and the first Cyrillic one.
    public static LayoutPair? Resolve(string firstId, string secondId)
    {
        var all = KeyboardLayout.Enabled();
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

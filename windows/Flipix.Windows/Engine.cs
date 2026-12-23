using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Flipix;

/// Watches the keyboard, remembers the word being typed and fixes it on a trigger or automatically.
/// Nothing typed ever leaves memory: the buffer holds at most `MaxStrokes` keys and is cleared
/// on every click, cursor move, shortcut or app switch.
sealed class Engine : IDisposable
{
    readonly Settings settings = Settings.Shared;
    readonly Injector injector = new();
    readonly WordChecker checker = new();
    readonly SynchronizationContext ui;
    readonly Native.HookProc keyboardProc, mouseProc;
    readonly Native.WinEventProc foregroundProc;
    IntPtr keyboardHook, mouseHook, foregroundHook;

    public LayoutPair? Pair { get; private set; }
    TextFlipper? flipper;
    readonly List<Stroke> buffer = new();
    const int MaxStrokes = 120;
    string? lastAutoWord;   // set right after an auto-fix, so undoing it can teach Flipix
    int injecting;          // jobs queued on the injector; user keys typed meanwhile go after them

    /// Last real application window (not the taskbar or Flipix itself): for "don't work in this app".
    public string? FrontExe { get; private set; }
    string? frontPath;
    IntPtr frontHwnd;

    /// Its readable name. Read from the file only when the tray menu asks for it.
    public string? FrontName
    {
        get
        {
            try
            {
                if (frontPath != null && FileVersionInfo.GetVersionInfo(frontPath).FileDescription is { } d && d.Trim().Length > 0) return d;
            }
            catch { }
            return FrontExe;
        }
    }

    // Modifier taps
    uint heldModifier;
    uint? modifierDown;
    long modifierDownTime;
    uint? lastTapVk;
    long lastTapTime;
    CancellationTokenSource? pendingSingle;
    const int TapWindowMs = 400;

    public event Action? LayoutChanged;
    public bool IsRunning => keyboardHook != IntPtr.Zero;
    public WordChecker Checker => checker;

    static readonly uint[] Modifiers = { 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C };
    static bool IsModifier(uint vk) => vk is (>= 0xA0 and <= 0xA5) or 0x5B or 0x5C;

    public Engine()
    {
        ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        keyboardProc = KeyboardProc;
        mouseProc = MouseProc;
        foregroundProc = ForegroundChanged;
        ReloadLayouts();
    }

    public void ReloadLayouts()
    {
        Pair = LayoutPair.Resolve(settings.FirstLayout, settings.SecondLayout);
        flipper = Pair == null ? null : new TextFlipper(Pair);
        buffer.Clear();
    }

    public void Start()
    {
        IntPtr module = Native.GetModuleHandle(null);
        keyboardHook = Native.SetWindowsHookEx(Native.WH_KEYBOARD_LL, keyboardProc, module, 0);
        foregroundHook = Native.SetWinEventHook(Native.EVENT_SYSTEM_FOREGROUND, Native.EVENT_SYSTEM_FOREGROUND, IntPtr.Zero,
                                                foregroundProc, 0, 0, 0);
        ForegroundChanged(IntPtr.Zero, 0, Native.GetForegroundWindow(), 0, 0, 0, 0);
    }

    public void Dispose()
    {
        if (keyboardHook != IntPtr.Zero) Native.UnhookWindowsHookEx(keyboardHook);
        StopWatchingMouse();
        if (foregroundHook != IntPtr.Zero) Native.UnhookWinEvent(foregroundHook);
        keyboardHook = foregroundHook = IntPtr.Zero;
    }

    /// Windows calls a mouse hook on every movement of the mouse, so it exists only while there is
    /// something for a click to reset: from the first key until the next click.
    void WatchMouse()
    {
        if (mouseHook == IntPtr.Zero)
            mouseHook = Native.SetWindowsHookEx(Native.WH_MOUSE_LL, mouseProc, Native.GetModuleHandle(null), 0);
    }

    void StopWatchingMouse()
    {
        if (mouseHook != IntPtr.Zero) Native.UnhookWindowsHookEx(mouseHook);
        mouseHook = IntPtr.Zero;
    }

    void ForegroundChanged(IntPtr hook, uint type, IntPtr hwnd, int idObject, int idChild, uint thread, uint time)
    {
        if (hwnd == IntPtr.Zero) return;
        string cls = Native.ClassName(hwnd);
        if (cls is "Shell_TrayWnd" or "NotifyIconOverflowWindow" or "TopLevelWindowForOverflowXamlIsland" or "Shell_SecondaryTrayWnd")
            return;
        Native.GetWindowThreadProcessId(hwnd, out uint pid);
        if (pid == Environment.ProcessId) return;
        string? path = Native.ProcessPath(pid);
        string? exe = Path.GetFileName(path);
        if (settings.PerAppLayout && exe != null)
        {
            if (FrontExe != null && frontHwnd != IntPtr.Zero)
            {
                uint prevThread = Native.GetWindowThreadProcessId(frontHwnd, out _);
                string id = KeyboardLayout.For(Native.GetKeyboardLayout(prevThread)).Id;
                if (settings.AppLayouts.GetValueOrDefault(FrontExe) != id)
                {
                    settings.AppLayouts[FrontExe] = id;
                    settings.Save();
                }
            }
            if (settings.AppLayouts.TryGetValue(exe, out var stored)
                && KeyboardLayout.Enabled().FirstOrDefault(l => l.Id == stored) is { } layout)
                Native.PostMessage(hwnd, Native.WM_INPUTLANGCHANGEREQUEST, IntPtr.Zero, layout.Hkl);
        }
        frontHwnd = hwnd;
        FrontExe = exe;
        frontPath = path;
        Reset();
    }

    // MARK: Hooks

    IntPtr MouseProc(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0 && (int)wParam is Native.WM_LBUTTONDOWN or Native.WM_RBUTTONDOWN or Native.WM_MBUTTONDOWN)
        {
            OtherInput();  // a click: the caret may have moved anywhere
            Reset();
            ui.Post(_ => { if (buffer.Count == 0 && modifierDown == null && lastTapVk == null) StopWatchingMouse(); }, null);
        }
        return Native.CallNextHookEx(mouseHook, nCode, wParam, lParam);
    }

    IntPtr KeyboardProc(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode < 0) return Native.CallNextHookEx(keyboardHook, nCode, wParam, lParam);
        var k = Marshal.PtrToStructure<Native.KBDLLHOOKSTRUCT>(lParam);
        if (k.dwExtraInfo == Injector.Marker || !settings.Enabled) return Native.CallNextHookEx(keyboardHook, nCode, wParam, lParam);

        int msg = (int)wParam;
        bool down = msg is Native.WM_KEYDOWN or Native.WM_SYSKEYDOWN;
        bool block;
        try { block = down ? KeyDown(k) : KeyUp(k); }
        catch { block = false; }
        if (block) return (IntPtr)1;
        if (down && injecting > 0 && !IsModifier(k.vkCode))
        {
            // Flipix is still retyping: this key goes after its output, not into the middle of it.
            var replay = Injector.Key((ushort)k.vkCode, false);
            injector.Enqueue(() => Injector.SendNow(replay, Injector.Key((ushort)k.vkCode, true)));
            return (IntPtr)1;
        }
        return Native.CallNextHookEx(keyboardHook, nCode, wParam, lParam);
    }

    void Reset()
    {
        buffer.Clear();
        lastAutoWord = null;
    }

    bool IsExcluded
    {
        get
        {
            foreach (var app in settings.ExcludedApps)
                if (app.Equals(FrontExe, StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }
    }

    /// Returns true when the key must not reach the app (Flipix retypes it itself).
    bool KeyDown(Native.KBDLLHOOKSTRUCT k)
    {
        uint vk = k.vkCode;
        if (IsModifier(vk)) { ModifierDown(vk); return false; }
        OtherInput();
        if (IsExcluded || Native.IsDown(0x11) || Native.IsDown(0x12) || Native.IsDown(0x5B) || Native.IsDown(0x5C))
        {
            Reset();
            return false;
        }
        if (vk == 0x08)  // Backspace
        {
            if (buffer.Count > 0) buffer.RemoveAt(buffer.Count - 1);
            lastAutoWord = null;
            return false;
        }
        // Enter, Tab, Esc, arrows, Home/End, Page Up/Down, Insert, Delete: the word is over.
        if (vk is 0x0D or 0x09 or 0x1B or (>= 0x21 and <= 0x2E))
        {
            Reset();
            return false;
        }
        var layout = KeyboardLayout.Current();
        if (Pair == null || !Pair.Contains(layout) || Native.PasswordFocused())
        {
            Reset();
            return false;
        }
        var stroke = new Stroke(k.scanCode, (k.flags & Native.LLKHF_EXTENDED) != 0, Native.IsDown(0x10),
                                (Native.GetKeyState(0x14) & 1) != 0, layout);
        string text = stroke.Text;
        if (!stroke.IsSpace && (text.Length == 0 || text[0] < 0x20 || text[0] == 0x7F)) return false;  // types nothing
        lastAutoWord = null;
        if (stroke.IsSpace && settings.AutoConvert && AutoConvert(stroke)) return true;
        buffer.Add(stroke);
        WatchMouse();
        if (buffer.Count > MaxStrokes) buffer.RemoveRange(0, buffer.Count - MaxStrokes);
        return false;
    }

    bool KeyUp(Native.KBDLLHOOKSTRUCT k)
    {
        uint vk = k.vkCode;
        if (!IsModifier(vk)) return false;
        heldModifier = 0;
        bool tap = modifierDown == vk && Environment.TickCount64 - modifierDownTime < 500 && !OthersHeld(vk);
        modifierDown = null;
        if (!tap || IsExcluded) return false;
        if (!IsTrigger(vk)) return false;
        // Alt alone opens the app's menu and Win alone the Start menu. A dummy key between press and
        // release (vk 0xE8 is unassigned) makes Windows treat it as a shortcut and do nothing.
        bool mask = vk is 0xA4 or 0xA5 or 0x5B or 0x5C;
        if (mask)
            Injector.SendNow(Injector.Key(0xE8, false), Injector.Key(0xE8, true), Injector.Key((ushort)vk, true));
        ModifierTapped(vk);
        return mask;
    }

    // MARK: Modifier taps

    static bool OthersHeld(uint vk)
    {
        foreach (uint m in Modifiers)
            if (m != vk && Native.IsDown((int)m)) return true;
        return false;
    }

    bool IsTrigger(uint vk) => settings.Convert.Uses(vk) || settings.Switch.Uses(vk) || settings.Case.Uses(vk);

    void ModifierDown(uint vk)
    {
        if (heldModifier == vk) return;  // auto-repeat
        heldModifier = vk;
        modifierDown = OthersHeld(vk) ? null : vk;  // pressed alone, not as part of a chord
        modifierDownTime = Environment.TickCount64;
        if (IsTrigger(vk)) WatchMouse();
    }

    /// A key press or click between taps: it was a shortcut, not a gesture.
    void OtherInput()
    {
        modifierDown = null;
        lastTapVk = null;
        pendingSingle?.Cancel();
        pendingSingle = null;
    }

    void ModifierTapped(uint vk)
    {
        var actions = new (Gesture Gesture, Action Run)[]
        {
            (settings.Convert, ConvertTriggered),
            (settings.Switch, SwitchTriggered),
            (settings.Case, CaseTriggered),
        }.Where(a => a.Gesture.Uses(vk)).ToList();
        if (actions.Count == 0) return;

        long now = Environment.TickCount64;
        bool isDouble = lastTapVk == vk && now - lastTapTime < TapWindowMs;
        var doubleAction = actions.FirstOrDefault(a => a.Gesture.Double);
        if (isDouble && doubleAction.Run != null)
        {
            pendingSingle?.Cancel();
            pendingSingle = null;
            lastTapVk = null;
            doubleAction.Run();
            return;
        }
        lastTapVk = vk;
        lastTapTime = now;
        var single = actions.FirstOrDefault(a => !a.Gesture.Double);
        if (single.Run == null) return;
        if (doubleAction.Run != null)
        {
            // The same key also has a double-tap action: wait to see whether a second tap follows.
            var cts = new CancellationTokenSource();
            pendingSingle = cts;
            Task.Delay(TapWindowMs, cts.Token).ContinueWith(t =>
            {
                if (t.IsCanceled) return;
                ui.Post(_ =>
                {
                    if (cts.IsCancellationRequested) return;
                    pendingSingle = null;
                    lastTapVk = null;
                    single.Run();
                }, null);
            });
        }
        else single.Run();
    }

    // MARK: Actions

    void Inject(Action<Injector> job)
    {
        injecting++;
        injector.Enqueue(() =>
        {
            try { job(injector); }
            finally { ui.Post(_ => injecting--, null); }
        });
    }

    void Select(KeyboardLayout layout)
    {
        if (layout.Hkl == KeyboardLayout.Current().Hkl) return;
        layout.Select();
        ui.Post(_ => LayoutChanged?.Invoke(), null);
    }

    /// Range of the last word (or the whole phrase) in the buffer, without the trailing spaces.
    (int Start, int End)? LastWordRange(bool wholePhrase)
    {
        int end = buffer.Count;
        while (end > 0 && buffer[end - 1].IsSpace) end--;
        if (end == 0) return null;
        int start = end;
        if (wholePhrase)
        {
            start = 0;
            while (start < end && buffer[start].IsSpace) start++;
        }
        else
            while (start > 0 && !buffer[start - 1].IsSpace) start--;
        return (start, end);
    }

    public void ConvertTriggered()
    {
        if (Pair == null) return;
        if (LastWordRange(settings.WholePhrase) is { } range)
        {
            var text = new System.Text.StringBuilder();
            for (int i = range.Start; i < buffer.Count; i++)
            {
                var to = Pair.Other(buffer[i].Layout);
                text.Append(buffer[i].TextIn(to));
                buffer[i].Layout = to;
            }
            int deleteCount = buffer.Count - range.Start;
            if (lastAutoWord != null && settings.LearnFromUndo && !settings.NeverWords.Contains(lastAutoWord))
            {
                settings.NeverWords.Add(lastAutoWord);
                settings.Save();
            }
            lastAutoWord = null;
            Select(buffer[range.End - 1].Layout);
            string output = text.ToString();
            Inject(inj =>
            {
                inj.WaitForModifiers();
                inj.Tap(Injector.VK_BACK, deleteCount);
                inj.Type(output);
            });
            return;
        }
        ConvertSelection();
    }

    /// No typed word to fix: convert the selection, or the word before the caret.
    void ConvertSelection()
    {
        if (flipper == null || Pair == null) return;
        var pair = Pair;
        var flip = flipper;
        var current = KeyboardLayout.Current();
        bool smart = settings.SmartSelection;
        Inject(inj =>
        {
            inj.WaitForModifiers();
            string? text = inj.CopySelection();
            if (text == null)
            {
                inj.Tap(Injector.VK_LEFT, 1, Injector.VK_CONTROL, Injector.VK_SHIFT);  // Ctrl+Shift+Left selects the previous word
                Injector.Pause(40);
                text = inj.CopySelection();
            }
            if (text == null) return;
            string flipped = text;
            ui.Send(_ =>
            {
                flipped = flip.Flip(text, current, smart ? checker : null);
                if (flip.DirectionOf(flipped) is { } dir) Select(dir == TextFlipper.Direction.ToSecond ? pair.First : pair.Second);
            }, null);
            if (flipped != text) inj.ReplaceSelection(flipped);
        });
    }

    public void SwitchTriggered()
    {
        if (Pair == null) return;
        Select(Pair.Other(KeyboardLayout.Current()));
    }

    public void CaseTriggered()
    {
        if (LastWordRange(settings.WholePhrase) is { } range)
        {
            string old = string.Concat(buffer.Skip(range.Start).Take(range.End - range.Start).Select(s => s.Text));
            string updated = Casing.Next(old);
            if (updated.Length != range.End - range.Start) return;
            for (int i = range.Start; i < range.End; i++)
                if (buffer[i].Text != updated[i - range.Start].ToString())
                    buffer[i].Shift = !buffer[i].Shift;  // keeps the buffer in step with the screen for a later conversion
            string tail = string.Concat(buffer.Skip(range.End).Select(s => s.Text));
            int deleteCount = buffer.Count - range.Start;
            Inject(inj =>
            {
                inj.WaitForModifiers();
                inj.Tap(Injector.VK_BACK, deleteCount);
                inj.Type(updated + tail);
            });
            return;
        }
        Inject(inj =>
        {
            inj.WaitForModifiers();
            if (inj.CopySelection() is { } text) inj.ReplaceSelection(Casing.Next(text));
        });
    }

    /// Auto-fix at Space: the word goes back in the other layout followed by the space.
    bool AutoConvert(Stroke space)
    {
        if (Pair == null || LastWordRange(false) is not { } range || range.End != buffer.Count) return false;
        var word = buffer.GetRange(range.Start, range.End - range.Start);
        var from = word[0].Layout;
        if (word.Count < 2 || word.Any(s => s.Layout.Hkl != from.Hkl)) return false;
        var to = Pair.Other(from);
        string typed = string.Concat(word.Select(s => s.Text));
        string converted = string.Concat(word.Select(s => s.TextIn(to)));
        string key = WordChecker.Core(typed).ToLowerInvariant();
        string result = WordChecker.Core(converted);
        if (key.Length == 0 || settings.NeverWords.Any(w => w.Equals(key, StringComparison.OrdinalIgnoreCase)
                                                            || w.Equals(result, StringComparison.OrdinalIgnoreCase))) return false;
        bool always = settings.AlwaysWords.Any(w => w.Equals(key, StringComparison.OrdinalIgnoreCase));
        if (!always && !checker.IsMistyped(typed, from, converted, to)) return false;

        foreach (var s in word) s.Layout = to;
        buffer.Add(new Stroke(space.Scan, false, false, false, to));
        lastAutoWord = key;
        Select(to);
        int count = word.Count;
        Inject(inj =>
        {
            inj.Tap(Injector.VK_BACK, count);
            inj.Type(converted + " ");
        });
        return true;
    }
}

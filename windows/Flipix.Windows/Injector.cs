using System.Collections.Concurrent;
using System.Runtime.InteropServices;

namespace Flipix;

/// Sends synthetic key presses: Backspace, the converted text, selection and clipboard shortcuts.
/// Every event carries `Marker`, so Flipix's own hook lets them through untouched.
/// Jobs run one after another on a separate STA thread (the clipboard needs STA).
sealed class Injector
{
    public static readonly IntPtr Marker = (IntPtr)0x464C4950;  // "FLIP"
    public const ushort VK_BACK = 0x08, VK_TAB = 0x09, VK_RETURN = 0x0D, VK_SHIFT = 0x10, VK_CONTROL = 0x11, VK_LEFT = 0x25;
    readonly BlockingCollection<Action> jobs = new();

    public Injector()
    {
        var thread = new Thread(() =>
        {
            foreach (var job in jobs.GetConsumingEnumerable())
            {
                try { job(); } catch { }
            }
        }) { IsBackground = true, Name = "Flipix inject" };
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
    }

    public void Enqueue(Action job) => jobs.Add(job);

    static bool IsExtended(ushort vk) => vk is >= 0x21 and <= 0x2E;  // PgUp…Delete, arrows

    public static Native.INPUT Key(ushort vk, bool up) => new()
    {
        type = 1,
        u = new Native.InputUnion
        {
            ki = new Native.KEYBDINPUT
            {
                wVk = vk,
                wScan = (ushort)Native.MapVirtualKeyEx(vk, 0, IntPtr.Zero),
                dwFlags = (up ? Native.KEYEVENTF_KEYUP : 0) | (IsExtended(vk) ? Native.KEYEVENTF_EXTENDEDKEY : 0),
                dwExtraInfo = Marker,
            },
        },
    };

    static Native.INPUT Unicode(char c, bool up) => new()
    {
        type = 1,
        u = new Native.InputUnion
        {
            ki = new Native.KEYBDINPUT
            {
                wScan = c,
                dwFlags = Native.KEYEVENTF_UNICODE | (up ? Native.KEYEVENTF_KEYUP : 0),
                dwExtraInfo = Marker,
            },
        },
    };

    public static void SendNow(params Native.INPUT[] inputs) =>
        Native.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Native.INPUT>());

    /// Waits, but keeps answering Windows (Join does that on an STA thread, Sleep does not). After Flipix has put
    /// the clipboard back it owns it, and the next Ctrl+C in any app waits for an answer from this very thread.
    public static void Pause(int ms) => Thread.CurrentThread.Join(ms);

    void Send(params Native.INPUT[] inputs)
    {
        SendNow(inputs);
        Pause(3);
    }

    public void Tap(ushort vk, int times = 1, params ushort[] modifiers)
    {
        for (int i = 0; i < times; i++)
        {
            var list = new List<Native.INPUT>();
            foreach (var m in modifiers) list.Add(Key(m, false));
            list.Add(Key(vk, false));
            list.Add(Key(vk, true));
            foreach (var m in modifiers.Reverse()) list.Add(Key(m, true));
            Send(list.ToArray());
        }
    }

    public void Type(string text)
    {
        var chunk = new List<Native.INPUT>();
        void Flush()
        {
            if (chunk.Count == 0) return;
            Send(chunk.ToArray());
            chunk.Clear();
        }
        foreach (char c in text)
        {
            if (c == '\r') continue;
            if (c == '\n') { Flush(); Tap(VK_RETURN); continue; }
            if (c == '\t') { Flush(); Tap(VK_TAB); continue; }
            chunk.Add(Unicode(c, false));
            chunk.Add(Unicode(c, true));
            if (chunk.Count >= 40 && !char.IsHighSurrogate(c)) Flush();
        }
        Flush();
    }

    /// Waits until the user has let go of every modifier (at most half a second).
    public void WaitForModifiers()
    {
        for (int i = 0; i < 50; i++)
        {
            if (!new[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }.Any(Native.IsDown)) return;
            Pause(10);
        }
    }

    // MARK: Selection through the clipboard

    /// Copies the selection with Ctrl+C and puts the clipboard back afterwards. Null when nothing got copied.
    public string? CopySelection()
    {
        var saved = SaveClipboard();
        uint before = Native.GetClipboardSequenceNumber();
        Tap('C', 1, VK_CONTROL);
        string? text = null;
        bool changed = false;
        for (int i = 0; i < 40; i++)
        {
            Pause(10);
            if (Native.GetClipboardSequenceNumber() != before) { changed = true; break; }
        }
        if (changed)
        {
            Pause(20);
            try { text = Clipboard.ContainsText() ? Clipboard.GetText() : null; } catch { }
            RestoreClipboard(saved);
        }
        return string.IsNullOrEmpty(text) ? null : text;
    }

    /// Replaces the current selection with `text` and selects the new text again,
    /// so another trigger press converts it back.
    public void ReplaceSelection(string text)
    {
        if (text.Length > 400) { Paste(text); return; }
        Type(text);
        Tap(VK_LEFT, new System.Globalization.StringInfo(text.Replace("\r\n", "\n")).LengthInTextElements, VK_SHIFT);
    }

    void Paste(string text)
    {
        var saved = SaveClipboard();
        var data = new DataObject(DataFormats.UnicodeText, text);
        // Not into the clipboard history and not to other devices through the Microsoft account.
        foreach (var format in new[] { "CanUploadToCloudClipboard", "CanIncludeInClipboardHistory", "ExcludeClipboardContentFromMonitorProcessing" })
            data.SetData(format, false, new MemoryStream(new byte[4]));
        try { Clipboard.SetDataObject(data, true, 5, 50); } catch { return; }
        Tap('V', 1, VK_CONTROL);
        Pause(400);
        RestoreClipboard(saved);
    }

    static DataObject? SaveClipboard()
    {
        try
        {
            var data = Clipboard.GetDataObject();
            if (data == null) return null;
            var copy = new DataObject();
            foreach (var format in data.GetFormats(false))
            {
                try
                {
                    var value = data.GetData(format, false);
                    if (value != null) copy.SetData(format, false, value);
                }
                catch { }
            }
            return copy;
        }
        catch { return null; }
    }

    static void RestoreClipboard(DataObject? saved)
    {
        try
        {
            if (saved == null || saved.GetFormats().Length == 0) Clipboard.Clear();
            else Clipboard.SetDataObject(saved, true, 5, 50);
        }
        catch { }
    }
}

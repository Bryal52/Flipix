using System.Runtime.InteropServices;

/// Types into its own window like a person would while the real Flipix.exe is running, and looks at what comes out.
static class LiveTyping
{
    [StructLayout(LayoutKind.Sequential)] struct Input { public uint Type; public Key K; public long Pad; }
    [StructLayout(LayoutKind.Sequential)] struct Key { public ushort Vk, Scan; public uint Flags, Time; public IntPtr Extra; }
    [DllImport("user32.dll")] static extern uint SendInput(uint n, Input[] inputs, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);

    static void Press(ushort vk, bool up)
    {
        var i = new Input { Type = 1, K = new Key { Vk = vk, Scan = (ushort)MapVirtualKey(vk, 0), Flags = (up ? 2u : 0) | (vk is >= 0x21 and <= 0x2E ? 1u : 0) } };
        SendInput(1, [i], Marshal.SizeOf<Input>());
        Wait(15);
    }
    static void Tap(ushort vk) { Press(vk, false); Press(vk, true); }
    static void Type(string keys) { foreach (char c in keys) Tap(c == ' ' ? (ushort)0x20 : char.ToUpperInvariant(c)); }
    static void DoubleAlt() { for (int n = 0; n < 2; n++) { Tap(0xA4); Wait(60); } }
    static void Wait(int ms)
    {
        long end = Environment.TickCount64 + ms;
        do { Application.DoEvents(); Thread.Sleep(1); } while (Environment.TickCount64 < end);
    }

    public static int Run()
    {
        int result = 1;
        var thread = new Thread(() => result = Test());
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();
        return result;
    }

    static int Test()
    {
        int failures = 0;
        var english = InputLanguage.InstalledInputLanguages.Cast<InputLanguage>().FirstOrDefault(l => l.Culture.TwoLetterISOLanguageName == "en");
        Console.WriteLine("layouts: " + string.Join(", ", InputLanguage.InstalledInputLanguages.Cast<InputLanguage>().Select(l => l.Culture.Name)));
        using var form = new Form { Text = "Flipix test", Size = new Size(500, 200), TopMost = true, StartPosition = FormStartPosition.CenterScreen };
        var box = new TextBox { Dock = DockStyle.Top };
        var secret = new TextBox { Dock = DockStyle.Bottom, UseSystemPasswordChar = true };
        form.Controls.AddRange([box, secret]);
        form.Show();
        SetForegroundWindow(form.Handle);
        form.Activate();
        Wait(700);
        Console.WriteLine($"     in front: {GetForegroundWindow() == form.Handle}");

        void Expect(string name, TextBox field, string want, Action act)
        {
            field.Clear();
            field.Focus();
            InputLanguage.CurrentInputLanguage = english!;
            Tap(0x1B);
            Wait(150);
            act();
            long start = Environment.TickCount64;
            while (field.Text != want && Environment.TickCount64 - start < 2500) Wait(5);
            long took = Environment.TickCount64 - start;
            Wait(150);
            bool ok = field.Text == want;
            if (!ok) failures++;
            Console.WriteLine($"{(ok ? "ok  " : "FAIL")} {name}: «{field.Text}»{(ok ? $" ({took} ms)" : $" ≠ «{want}»")}");
        }
        Expect("last word", box, "hello привет", () => { Type("hello ghbdtn"); DoubleAlt(); });
        Expect("and back", box, "ghbdtn", () => { Type("ghbdtn"); DoubleAlt(); Wait(500); DoubleAlt(); });
        Expect("selection through the clipboard", box, "привет", () =>
        {
            Clipboard.SetText("mine");
            box.Text = "ghbdtn";
            box.SelectAll();
            DoubleAlt();
        });
        Wait(300);
        bool kept = Clipboard.GetText() == "mine";
        if (!kept) failures++;
        Console.WriteLine($"{(kept ? "ok  " : "FAIL")} clipboard is back");
        string big = string.Concat(Enumerable.Repeat("ghbdtn ", 80)), bigResult = string.Concat(Enumerable.Repeat("привет ", 80));
        Expect("selection of two words", box, "привет привет ", () => { box.Text = "ghbdtn ghbdtn "; box.SelectAll(); DoubleAlt(); });
        Expect("long selection is pasted", box, bigResult, () => { box.Text = big; box.SelectAll(); DoubleAlt(); });
        Expect("click forgets the word", box, "ghbdtn", () =>
        {
            Type("ghbdtn");
            var at = box.PointToScreen(new Point(box.Width - 5, box.Height / 2));
            Cursor.Position = at;
            mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0);
            Wait(100);
            Tap(0xA4);  // a single Alt does nothing
        });
        Expect("password box is left alone", secret, "ghbdtn ", () => Type("ghbdtn "));
        Type("ghbdtn");
        return failures == 0 ? 0 : 1;
    }

    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, uint data, nint extra);
}

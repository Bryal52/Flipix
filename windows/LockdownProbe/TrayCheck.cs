using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

/// Looks at a running Flipix from outside: is its icon in the tray, what does it ask, which window is open.
static class TrayCheck
{
    [StructLayout(LayoutKind.Sequential)] struct IconId { public int Size; public nint Hwnd; public uint Id; public Guid Guid; }
    delegate bool EnumProc(nint hwnd, nint p);
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref IconId id, out Rectangle rect);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, nint p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint hwnd, out int pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint hwnd);
    [DllImport("user32.dll")] static extern bool GetWindowRect(nint hwnd, out Rectangle ltrb);
    [DllImport("user32.dll")] static extern bool PostMessage(nint hwnd, int msg, nint w, nint l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(nint hwnd, StringBuilder s, int n);

    static List<nint> Windows(int pid)
    {
        var all = new List<nint>();
        EnumWindows((h, _) => { GetWindowThreadProcessId(h, out int p); if (p == pid) all.Add(h); return true; }, 0);
        return all;
    }

    static string Class(nint h) { var s = new StringBuilder(200); GetClassName(h, s, 200); return s.ToString(); }

    /// 1: the icon is in the tray, 0: it is not.
    public static int Icon(int pid)
    {
        foreach (var h in Windows(pid))
            for (uint n = 0; n < 10; n++)
            {
                var id = new IconId { Size = Marshal.SizeOf<IconId>(), Hwnd = h, Id = n };
                if (Shell_NotifyIconGetRect(ref id, out _) == 0) return 1;
            }
        return 0;
    }

    /// Presses a button (6 yes, 7 no) in the question Flipix shows. 0: there was one.
    public static int Answer(int pid, int button, string picture)
    {
        var dialog = Find(pid, h => Class(h) == "#32770");
        if (dialog == 0) return 1;
        Thread.Sleep(500);
        Save(dialog, picture);
        PostMessage(dialog, 0x111, button, 0);
        Thread.Sleep(1000);
        return 0;
    }

    /// 0: the settings window is on the screen.
    public static int Settings(int pid, string picture)
    {
        var form = Find(pid, h => Class(h).StartsWith("WindowsForms") && GetWindowRect(h, out var r) && r.Width - r.X > 400);
        if (form == 0) return 1;
        Thread.Sleep(700);
        Save(form, picture);
        return 0;
    }

    static nint Find(int pid, Func<nint, bool> match)
    {
        for (int i = 0; i < 50; i++, Thread.Sleep(100))
            foreach (var h in Windows(pid))
                if (IsWindowVisible(h) && match(h)) return h;
        return 0;
    }

    static void Save(nint hwnd, string path)
    {
        GetWindowRect(hwnd, out var r);  // a RECT: Width and Height hold right and bottom
        using var bmp = new Bitmap(r.Width - r.X, r.Height - r.Y);
        using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(r.X, r.Y, 0, 0, bmp.Size);
        bmp.Save(path, ImageFormat.Png);
    }
}

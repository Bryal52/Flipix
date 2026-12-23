using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Reflection;
using Microsoft.Win32;

namespace Flipix;

/// Tray icons drawn in code: the Flipix mark (F and its faint mirror image) and layout flags.
static class Icons
{
    public static readonly Color Violet = Color.FromArgb(124, 58, 237);

    /// Light taskbar → dark icons, dark taskbar → white icons.
    public static bool LightTaskbar
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            return key?.GetValue("SystemUsesLightTheme") is int v && v == 1;
        }
    }

    public static Color Foreground => LightTaskbar ? Color.Black : Color.White;

    public static Icon App => new(Assembly.GetExecutingAssembly().GetManifestResourceStream("flipix.ico")!);

    static Graphics Canvas(Bitmap bmp)
    {
        var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        return g;
    }

    static GraphicsPath LetterF()
    {
        var path = new GraphicsPath();
        FontFamily family;
        try { family = new FontFamily("Segoe UI Black"); }
        catch { family = new FontFamily(GenericFontFamilies.SansSerif); }
        path.AddString("F", family, (int)FontStyle.Regular, 100, PointF.Empty, StringFormat.GenericTypographic);
        return path;
    }

    public static Bitmap Mark(int size, Color color, bool paused)
    {
        var bmp = new Bitmap(size, size);
        using var g = Canvas(bmp);
        using var f = LetterF();
        var b = f.GetBounds();
        float scale = size * 0.78f / b.Height;
        float gap = size * 0.05f, axis = size / 2f, top = (size - b.Height * scale) / 2f;
        int alpha = paused ? 90 : 255;
        using (var right = (GraphicsPath)f.Clone())
        using (var m = new Matrix())
        {
            m.Translate(axis + gap, top);
            m.Scale(scale, scale);
            m.Translate(-b.Left, -b.Top);
            right.Transform(m);
            using var brush = new SolidBrush(Color.FromArgb(alpha, color));
            g.FillPath(brush, right);
        }
        using (var left = (GraphicsPath)f.Clone())
        using (var m = new Matrix())
        {
            m.Translate(axis - gap, top);
            m.Scale(-scale, scale);
            m.Translate(-b.Left, -b.Top);
            left.Transform(m);
            using var brush = new SolidBrush(Color.FromArgb(alpha * 38 / 100, color));
            g.FillPath(brush, left);
        }
        return bmp;
    }

    static GraphicsPath Rounded(RectangleF r, float radius)
    {
        var p = new GraphicsPath();
        float d = radius * 2;
        p.AddArc(r.Left, r.Top, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Top, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.Left, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    /// Flag of the layout's language. Mono: white parts solid, colours as shades of transparency.
    public static Bitmap Flag(string language, int size, bool mono, Color color, bool paused)
    {
        var bmp = new Bitmap(size, size);
        using var g = Canvas(bmp);
        float w = size - 2, h = size * 0.66f;
        var box = new RectangleF(1, (size - h) / 2, w, h);
        int a = paused ? 90 : 255;
        Color Shade(Color real, float monoAlpha) => mono ? Color.FromArgb((int)(a * monoAlpha), color) : Color.FromArgb(a, real);
        using var shape = Rounded(box, size / 9f);
        g.SetClip(shape);
        void Fill(RectangleF r, Color c) { using var br = new SolidBrush(c); g.FillRectangle(br, r); }
        switch (language)
        {
            case "ru":
                float sh = box.Height / 3;
                Fill(new RectangleF(box.Left, box.Top, box.Width, sh), Shade(Color.White, 1f));
                Fill(new RectangleF(box.Left, box.Top + sh, box.Width, sh), Shade(Color.FromArgb(0, 57, 166), 0.6f));
                Fill(new RectangleF(box.Left, box.Top + 2 * sh, box.Width, box.Height - 2 * sh), Shade(Color.FromArgb(213, 43, 30), 0.3f));
                break;
            case "en":
                int n = 7;
                float stripe = box.Height / n;
                for (int i = 0; i < n; i++)
                    Fill(new RectangleF(box.Left, box.Top + i * stripe, box.Width, stripe),
                         i % 2 == 0 ? Shade(Color.FromArgb(178, 34, 52), 0.3f) : Shade(Color.White, 1f));
                var canton = new RectangleF(box.Left, box.Top, box.Width * 0.45f, stripe * 4);
                Fill(canton, Shade(Color.FromArgb(60, 59, 110), 0.6f));
                float dot = Math.Max(1f, size / 16f);
                for (int row = 0; row < 2; row++)
                    for (int col = 0; col < 3; col++)
                        Fill(new RectangleF(canton.Left + canton.Width * (col + 0.5f) / 3 - dot / 2,
                                            canton.Top + canton.Height * (row + 0.5f) / 2 - dot / 2, dot, dot), Shade(Color.White, 1f));
                break;
            default:
                using (var font = new Font("Segoe UI", size * 0.36f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var br = new SolidBrush(Color.FromArgb(a, color)))
                {
                    var text = language.ToUpperInvariant();
                    var s = g.MeasureString(text, font);
                    g.DrawString(text, font, br, (size - s.Width) / 2, (size - s.Height) / 2);
                }
                break;
        }
        g.ResetClip();
        using var pen = new Pen(Color.FromArgb(a * 85 / 100, mono ? color : Color.Gray), Math.Max(1f, size / 20f));
        g.DrawPath(pen, shape);
        return bmp;
    }

    public static Icon ToIcon(Bitmap bmp)
    {
        IntPtr h = bmp.GetHicon();
        var icon = (Icon)Icon.FromHandle(h).Clone();
        Native.DestroyIcon(h);
        return icon;
    }

    /// Small violet coffee cup for the menu item.
    public static Bitmap Coffee(int size)
    {
        var bmp = new Bitmap(size, size);
        using var g = Canvas(bmp);
        g.ScaleTransform(size / 32f, size / 32f);
        using var brush = new SolidBrush(Violet);
        using var cup = new GraphicsPath();
        cup.AddLines(new[] { new PointF(6, 14), new PointF(22, 14), new PointF(20.6f, 25) });
        cup.AddBezier(20.6f, 25, 20.4f, 27, 19, 28, 17.2f, 28);
        cup.AddLine(17.2f, 28, 10.8f, 28);
        cup.AddBezier(10.8f, 28, 9, 28, 7.6f, 27, 7.4f, 25);
        cup.CloseFigure();
        g.FillPath(brush, cup);
        using var pen = new Pen(Violet, 2.4f) { StartCap = LineCap.Round, EndCap = LineCap.Round };
        g.DrawArc(pen, 19, 16, 8, 8, -90, 180);
        pen.Width = 1.7f;
        foreach (float x in new[] { 10.5f, 14f, 17.5f })
            g.DrawBezier(pen, x, 11.5f, x - 2, 9, x + 2, 7, x, 4.5f);
        return bmp;
    }
}

/// A scaled picture. The standard PictureBox can load from the web and drags the network library in.
sealed class Picture : Control
{
    readonly Image image;

    public Picture(Image image, int size)
    {
        this.image = image;
        Size = new Size(size, size);
        SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false);
        BackColor = Color.Transparent;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        e.Graphics.DrawImage(image, ClientRectangle);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) image.Dispose();
        base.Dispose(disposing);
    }
}

using System.Drawing.Drawing2D;
using System.Reflection;
using System.Text.Json;

namespace Flipix;

sealed record DonateCard(string brand, string number);
sealed record DonateData(string image, string holder, List<DonateCard> cards);

/// "Support the author" window: the kitten, a thank-you note and the bank cards from donate.json.
sealed class DonateForm : Form
{
    public DonateForm()
    {
        Text = "Поддержать Flipix";
        Icon = Icons.App;
        Font = SystemFonts.MessageBoxFont;
        AutoScaleMode = AutoScaleMode.Dpi;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.White;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;

        var asm = Assembly.GetExecutingAssembly();
        DonateData? data = null;
        try { data = JsonSerializer.Deserialize(asm.GetManifestResourceStream("donate.json")!, Json.Default.DonateData); } catch { }

        var col = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Padding = new Padding(28, 18, 28, 16),
        };
        // The kitten: Resources/donate/kitten.png, replaceable with any picture of the same name.
        var kitten = new PictureBox
        {
            Image = Image.FromStream(asm.GetManifestResourceStream("kitten.png")!), SizeMode = PictureBoxSizeMode.Zoom,
            Size = new Size(190, 190), Anchor = AnchorStyles.None,
        };
        var title = new Label
        {
            Text = "Спасибо, что пользуетесь Flipix!", AutoSize = true, Anchor = AnchorStyles.None,
            Font = new Font(Font.FontFamily, 15, FontStyle.Bold),
        };
        var note = new Label
        {
            Text = "Донат совершенно необязателен — Flipix бесплатный и всегда таким будет. Если хотите угостить меня кофе, "
                   + "вот мои карты. Спасибо!",
            AutoSize = true, MaximumSize = new Size(560, 0), ForeColor = Color.DimGray, TextAlign = ContentAlignment.MiddleCenter,
            Anchor = AnchorStyles.None, Margin = new Padding(3, 6, 3, 18),
        };
        var cards = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Anchor = AnchorStyles.None };
        foreach (var card in data?.cards ?? new())
        {
            var cardCol = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Margin = new Padding(11, 0, 11, 0) };
            cardCol.Controls.Add(new CardView(card.brand, card.number, data!.holder));
            var copy = new Button { Text = "Скопировать номер", AutoSize = true, Anchor = AnchorStyles.None, Margin = new Padding(3, 8, 3, 3) };
            copy.Click += async (_, _) =>
            {
                try { Clipboard.SetText(card.number); } catch { return; }
                copy.Text = "Скопировано ✓";
                await Task.Delay(1600);
                if (!copy.IsDisposed) copy.Text = "Скопировать номер";
            };
            cardCol.Controls.Add(copy);
            cards.Controls.Add(cardCol);
        }
        var close = new Button
        {
            Text = "Закрыть", AutoSize = true, Anchor = AnchorStyles.Right, FlatStyle = FlatStyle.Flat, BackColor = Icons.Violet,
            ForeColor = Color.White, Padding = new Padding(12, 2, 12, 2), Margin = new Padding(3, 16, 3, 3),
        };
        close.FlatAppearance.BorderSize = 0;
        close.Click += (_, _) => Close();
        AcceptButton = close;
        CancelButton = close;
        col.Controls.AddRange(new Control[] { kitten, title, note, cards, close });
        Controls.Add(col);
    }
}

/// A bank card drawn like the real thing: Visa blue, Mastercard dark with its two circles.
sealed class CardView : Control
{
    readonly string brand, number, holder;

    public CardView(string brand, string number, string holder)
    {
        this.brand = brand;
        this.number = number;
        this.holder = holder;
        Size = new Size(330, 208);
        DoubleBuffered = true;
        BackColor = Color.White;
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

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        float s = Width / 330f;
        g.ScaleTransform(s, s);
        var r = new RectangleF(4, 2, 322, 196);
        bool visa = brand == "visa";

        for (int i = 6; i >= 1; i--)  // shadow
        {
            using var shadow = Rounded(new RectangleF(r.X - i * 0.4f, r.Y + i * 0.8f, r.Width + i * 0.8f, r.Height + i * 0.6f), 16);
            using var sb = new SolidBrush(Color.FromArgb(8, 0, 0, 0));
            g.FillPath(sb, shadow);
        }
        using var shape = Rounded(r, 16);
        using (var bg = new LinearGradientBrush(r, visa ? Color.FromArgb(26, 31, 113) : Color.FromArgb(40, 40, 44),
                                               visa ? Color.FromArgb(48, 86, 196) : Color.FromArgb(18, 18, 20), 35f))
            g.FillPath(bg, shape);
        using (var sheen = new LinearGradientBrush(new RectangleF(r.X, r.Y, r.Width, r.Height / 2 + 1),
                                                  Color.FromArgb(34, 255, 255, 255), Color.FromArgb(0, 255, 255, 255), 90f))
        {
            g.SetClip(shape);
            g.FillRectangle(sheen, r.X, r.Y, r.Width, r.Height / 2);
            g.ResetClip();
        }

        // chip
        var chip = new RectangleF(r.X + 24, r.Y + 58, 44, 34);
        using (var chipPath = Rounded(chip, 6))
        using (var chipBrush = new LinearGradientBrush(chip, Color.FromArgb(236, 205, 130), Color.FromArgb(196, 158, 80), 90f))
            g.FillPath(chipBrush, chipPath);
        using (var chipPen = new Pen(Color.FromArgb(140, 150, 115, 50), 1))
        {
            g.DrawLine(chipPen, chip.Left, chip.Top + 17, chip.Right, chip.Top + 17);
            g.DrawLine(chipPen, chip.Left + 22, chip.Top, chip.Left + 22, chip.Bottom);
        }

        // brand mark
        if (visa)
        {
            using var font = new Font("Segoe UI", 26, FontStyle.Bold | FontStyle.Italic, GraphicsUnit.Pixel);
            using var white = new SolidBrush(Color.White);
            var size = g.MeasureString("VISA", font);
            g.DrawString("VISA", font, white, r.Right - 20 - size.Width, r.Y + 16);
        }
        else
        {
            var c = new PointF(r.Right - 58, r.Y + 36);
            using var red = new SolidBrush(Color.FromArgb(235, 0, 27));
            using var orange = new SolidBrush(Color.FromArgb(230, 247, 158, 27));
            g.FillEllipse(red, c.X - 20, c.Y - 20, 40, 40);
            g.FillEllipse(orange, c.X + 4, c.Y - 20, 40, 40);
        }

        string grouped = string.Join(" ", Enumerable.Range(0, (number.Length + 3) / 4)
            .Select(i => number.Substring(i * 4, Math.Min(4, number.Length - i * 4))));
        using (var mono = new Font("Consolas", 20, FontStyle.Regular, GraphicsUnit.Pixel))
        using (var brush = new SolidBrush(Color.FromArgb(240, 255, 255, 255)))
            g.DrawString(grouped, mono, brush, r.X + 22, r.Y + 112);
        using (var small = new Font("Segoe UI", 13, FontStyle.Bold, GraphicsUnit.Pixel))
        using (var brush = new SolidBrush(Color.FromArgb(200, 255, 255, 255)))
            g.DrawString(holder, small, brush, r.X + 22, r.Bottom - 42);
    }
}

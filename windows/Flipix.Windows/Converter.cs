using System.Runtime.InteropServices;
using System.Text;

namespace Flipix;

/// One typed key, kept only in memory until the word is finished or the cursor moves.
sealed class Stroke
{
    public uint Scan;
    public bool Extended, Shift, CapsLock;
    public KeyboardLayout Layout;

    public Stroke(uint scan, bool extended, bool shift, bool capsLock, KeyboardLayout layout)
    {
        Scan = scan; Extended = extended; Shift = shift; CapsLock = capsLock; Layout = layout;
    }

    public bool IsSpace => Scan == 0x39;
    public string Text => TextIn(Layout);
    public string TextIn(KeyboardLayout other) => IsSpace ? " " : other.Character(Scan, Extended, Shift, CapsLock);
}

/// Converts already typed text between the two layouts by characters (for selections).
sealed class TextFlipper
{
    public LayoutPair Pair { get; }
    readonly Dictionary<char, char> firstToSecond = new(), secondToFirst = new();

    public TextFlipper(LayoutPair pair)
    {
        Pair = pair;
        foreach (bool shift in new[] { false, true })
            for (uint scan = 0x02; scan <= 0x35; scan++)
            {
                if (scan is 0x0E or 0x0F or 0x1C or 0x1D or 0x2A) continue;  // Backspace, Tab, Enter, Ctrl, Shift
                string a = pair.First.Character(scan, false, shift), b = pair.Second.Character(scan, false, shift);
                if (a.Length != 1 || b.Length != 1 || a == b || a[0] < 0x20 || b[0] < 0x20) continue;
                firstToSecond.TryAdd(a[0], b[0]);
                secondToFirst.TryAdd(b[0], a[0]);
            }
    }

    public enum Direction { ToSecond, ToFirst }

    /// Which way a piece of text should go: from the script it is written in to the other one.
    public Direction? DirectionOf(string text)
    {
        int a = 0, b = 0;
        foreach (char c in text)
        {
            bool inA = firstToSecond.ContainsKey(c), inB = secondToFirst.ContainsKey(c);
            if (inA && !inB) a++;
            if (inB && !inA) b++;
        }
        if (a == b) return null;
        return a > b ? Direction.ToSecond : Direction.ToFirst;
    }

    public string Convert(string text, Direction dir)
    {
        var map = dir == Direction.ToSecond ? firstToSecond : secondToFirst;
        var sb = new StringBuilder(text.Length);
        foreach (char c in text) sb.Append(map.TryGetValue(c, out var m) ? m : c);
        return sb.ToString();
    }

    /// Flips every word to the other script, each word by its own script; ambiguous words follow the majority.
    /// With a checker, only words that are wrong in their own language and right in the other one change.
    public string Flip(string text, KeyboardLayout current, WordChecker? checker = null)
    {
        var fallback = DirectionOf(text) ?? (current.Hkl == Pair.First.Hkl ? Direction.ToSecond : Direction.ToFirst);
        bool smartChanged = false;
        string ConvertWord(string word, bool smart)
        {
            var dir = DirectionOf(word) ?? fallback;
            string converted = Convert(word, dir);
            if (!smart || checker == null) return converted;
            var from = dir == Direction.ToSecond ? Pair.First : Pair.Second;
            var to = dir == Direction.ToSecond ? Pair.Second : Pair.First;
            if (checker.IsMistyped(word, from, converted, to)) { smartChanged = true; return converted; }
            return word;
        }
        bool smart = checker != null;
        string result = MapWords(text, w => ConvertWord(w, smart));
        // Nothing looked mistyped: the user still asked for a conversion, so flip everything.
        if (smart && !smartChanged) return MapWords(text, w => ConvertWord(w, false));
        return result;
    }

    static string MapWords(string text, Func<string, string> transform)
    {
        var sb = new StringBuilder();
        var word = new StringBuilder();
        foreach (char c in text)
        {
            if (char.IsWhiteSpace(c))
            {
                if (word.Length > 0) { sb.Append(transform(word.ToString())); word.Clear(); }
                sb.Append(c);
            }
            else word.Append(c);
        }
        if (word.Length > 0) sb.Append(transform(word.ToString()));
        return sb.ToString();
    }
}

/// Spelling checks with the Windows spell checker (offline, Windows 8+).
sealed class WordChecker
{
    readonly ISpellCheckerFactory? factory;
    readonly Dictionary<string, ISpellChecker?> checkers = new();
    static readonly Dictionary<string, HashSet<string>> ShortWords = new()
    {
        ["ru"] = new() { "не", "на", "по", "то", "мы", "вы", "он", "да", "за", "из", "от", "до", "же", "ли", "бы", "ну", "но",
                         "как", "так", "что", "уже", "ты", "я", "их", "её", "ее", "со", "во", "ко", "об", "оно", "она", "они" },
        ["en"] = new() { "is", "in", "it", "to", "of", "on", "at", "be", "we", "he", "me", "my", "an", "as", "by", "do", "go",
                         "if", "no", "or", "so", "up", "us", "am", "hi", "ok" },
    };

    public WordChecker()
    {
        try { factory = (ISpellCheckerFactory)new SpellCheckerFactoryClass(); } catch { factory = null; }
    }

    ISpellChecker? For(KeyboardLayout layout)
    {
        string key = layout.Culture.Name;
        if (checkers.TryGetValue(key, out var cached)) return cached;
        ISpellChecker? found = null;
        if (factory != null)
            foreach (var tag in new[] { layout.Culture.Name, layout.Language, layout.Language == "en" ? "en-US" : layout.Language + "-" + layout.Language.ToUpperInvariant() })
            {
                try
                {
                    if (!string.IsNullOrEmpty(tag) && factory.IsSupported(tag)) { found = factory.CreateSpellChecker(tag); break; }
                }
                catch { }
            }
        checkers[key] = found;
        return found;
    }

    public bool Supports(KeyboardLayout layout) => For(layout) != null;

    /// Null when Windows has no dictionary for this language.
    public bool? IsWord(string word, KeyboardLayout layout)
    {
        var checker = For(layout);
        if (checker == null) return null;
        try
        {
            var errors = checker.Check(word);
            int hr = errors.Next(out var error);
            if (error != IntPtr.Zero) Marshal.Release(error);
            Marshal.ReleaseComObject(errors);
            return hr != 0;  // S_FALSE: no spelling errors
        }
        catch { return null; }
    }

    /// Letters in the middle, punctuation at the edges cut off: "ghbdtn?" → "ghbdtn".
    public static string Core(string word)
    {
        int start = 0, end = word.Length - 1;
        while (start <= end && !char.IsLetter(word[start])) start++;
        while (end >= start && !char.IsLetter(word[end])) end--;
        return start > end ? "" : word.Substring(start, end - start + 1);
    }

    /// True when `typed` is not a word of its layout's language but `converted` is a word of the other one.
    public bool IsMistyped(string typed, KeyboardLayout from, string converted, KeyboardLayout to)
    {
        string typedCore = Core(typed), convertedCore = Core(converted);
        if (typedCore.Length == 0 || convertedCore.Length == 0 || typed.Any(char.IsDigit)) return false;
        if (!convertedCore.All(c => char.IsLetter(c) || c == '-' || c == '\'')) return false;
        if (convertedCore.Length < 2) return false;
        if (convertedCore.Length == 2 && !(ShortWords.TryGetValue(to.Language, out var set) && set.Contains(convertedCore.ToLowerInvariant())))
            return false;
        if (IsWord(typedCore, from) != false) return false;
        return IsWord(convertedCore, to) == true;
    }
}

[ComImport, Guid("7AB36653-1796-484B-BDFA-E74F1DB7C1DC")]
class SpellCheckerFactoryClass { }

[ComImport, Guid("8E018A9D-2415-4677-BF08-794EA61F94BB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISpellCheckerFactory
{
    void GetSupportedLanguages(out IntPtr value);
    [return: MarshalAs(UnmanagedType.Bool)] bool IsSupported([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
    ISpellChecker CreateSpellChecker([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
}

[ComImport, Guid("B6FD0B71-E2BC-4653-8D05-F197E412770B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISpellChecker
{
    void GetLanguageTag(out IntPtr value);
    IEnumSpellingError Check([MarshalAs(UnmanagedType.LPWStr)] string text);
}

[ComImport, Guid("803E3BD4-2828-4410-8290-418D1D73C762"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IEnumSpellingError
{
    [PreserveSig] int Next(out IntPtr value);
}

static class Casing
{
    /// lower → Capitalized → UPPER → lower.
    public static string Next(string text)
    {
        var letters = new string(text.Where(char.IsLetter).ToArray());
        if (letters.Length == 0) return text;
        if (letters == letters.ToLowerInvariant())
        {
            int i = text.ToList().FindIndex(char.IsLetter);
            return text[..i] + char.ToUpperInvariant(text[i]) + text[(i + 1)..];
        }
        if (letters == letters.ToUpperInvariant()) return text.ToLowerInvariant();
        return text.ToUpperInvariant();
    }
}

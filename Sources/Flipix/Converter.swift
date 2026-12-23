import AppKit

/// One typed key, kept only in memory until the word is finished or the cursor moves.
struct Stroke {
    var keyCode: UInt16
    var shift: Bool
    var capsLock: Bool
    var layout: KeyboardLayout

    var isSpace: Bool { keyCode == 49 }
    var text: String { isSpace ? " " : layout.character(keyCode: keyCode, shift: shift, capsLock: capsLock) }

    func text(in other: KeyboardLayout) -> String {
        isSpace ? " " : other.character(keyCode: keyCode, shift: shift, capsLock: capsLock)
    }
}

/// Converts already typed text between the two layouts by characters (for selections).
struct TextFlipper {
    let pair: LayoutPair
    private var firstToSecond: [Character: Character] = [:]
    private var secondToFirst: [Character: Character] = [:]

    init(pair: LayoutPair) {
        self.pair = pair
        // Main block keys first so they win over the keypad for the same character.
        let codes = Array(0...50) + Array(51...127).filter { !(65...92).contains($0) }
        for shift in [false, true] {
            for code in codes where ![36, 48, 49, 51, 53].contains(code) {
                let a = pair.first.character(keyCode: UInt16(code), shift: shift)
                let b = pair.second.character(keyCode: UInt16(code), shift: shift)
                guard a.count == 1, b.count == 1, let ca = a.first, let cb = b.first, ca != cb,
                      Self.printable(ca), Self.printable(cb) else { continue }
                if firstToSecond[ca] == nil { firstToSecond[ca] = cb }
                if secondToFirst[cb] == nil { secondToFirst[cb] = ca }
            }
        }
    }

    private static func printable(_ c: Character) -> Bool {
        guard let s = c.unicodeScalars.first else { return false }
        return s.value >= 0x20 && s.value != 0x7f
    }

    enum Direction { case toSecond, toFirst }

    /// Which way a piece of text should go: from the script it is written in to the other one.
    func direction(of text: String) -> Direction? {
        var a = 0, b = 0
        for c in text {
            let inA = firstToSecond[c] != nil, inB = secondToFirst[c] != nil
            if inA && !inB { a += 1 }
            if inB && !inA { b += 1 }
        }
        if a == b { return nil }
        return a > b ? .toSecond : .toFirst
    }

    func convert(_ text: String, _ direction: Direction) -> String {
        let map = direction == .toSecond ? firstToSecond : secondToFirst
        return String(text.map { map[$0] ?? $0 })
    }

    /// Flips every word to the other script, each word by its own script; ambiguous words follow the majority.
    /// With `checker`, only words that are wrong in their own language and right in the other one change.
    func flip(_ text: String, current: KeyboardLayout, checker: WordChecker? = nil) -> String {
        let fallback = direction(of: text) ?? (current.id == pair.first.id ? .toSecond : .toFirst)
        var smartChanged = false
        func convertWord(_ word: String, smart: Bool) -> String {
            let dir = direction(of: word) ?? fallback
            let converted = convert(word, dir)
            guard smart, let checker else { return converted }
            let from = dir == .toSecond ? pair.first : pair.second
            let to = dir == .toSecond ? pair.second : pair.first
            if checker.isMistyped(word, typedIn: from, converted: converted, convertedIn: to) {
                smartChanged = true
                return converted
            }
            return word
        }
        let smart = checker != nil
        let result = mapWords(text) { convertWord($0, smart: smart) }
        // Nothing looked mistyped: the user still asked for a conversion, so flip everything.
        if smart && !smartChanged { return mapWords(text) { convertWord($0, smart: false) } }
        return result
    }

    private func mapWords(_ text: String, _ transform: (String) -> String) -> String {
        var out = "", word = ""
        for c in text {
            if c.isWhitespace {
                if !word.isEmpty { out += transform(word); word = "" }
                out.append(c)
            } else {
                word.append(c)
            }
        }
        if !word.isEmpty { out += transform(word) }
        return out
    }
}

/// Spelling checks with the macOS built-in dictionaries (offline).
final class WordChecker {
    private let spell = NSSpellChecker.shared
    private lazy var languages = Set(spell.availableLanguages)
    private let shortWords: [String: Set<String>] = [
        "ru": ["не", "на", "по", "то", "мы", "вы", "он", "да", "за", "из", "от", "до", "же", "ли", "бы", "ну", "но",
               "как", "так", "что", "уже", "ты", "я", "их", "её", "ее", "со", "во", "ко", "об", "оно", "она", "они"],
        "en": ["is", "in", "it", "to", "of", "on", "at", "be", "we", "he", "me", "my", "an", "as", "by", "do", "go",
               "if", "no", "or", "so", "up", "us", "am", "hi", "ok"],
    ]

    func isWord(_ word: String, language: String) -> Bool {
        let lang = languages.contains(language) ? language : String(language.prefix(2))
        let range = spell.checkSpelling(of: word, startingAt: 0, language: lang, wrap: false,
                                        inSpellDocumentWithTag: 0, wordCount: nil)
        return range.location == NSNotFound
    }

    /// Letters in the middle, punctuation at the edges cut off: "ghbdtn?" → "ghbdtn".
    static func core(_ word: String) -> String {
        let scalars = Array(word.unicodeScalars)
        guard let start = scalars.firstIndex(where: { CharacterSet.letters.contains($0) }),
              let end = scalars.lastIndex(where: { CharacterSet.letters.contains($0) }) else { return "" }
        var s = String.UnicodeScalarView()
        s.append(contentsOf: scalars[start...end])
        return String(s)
    }

    /// True when `typed` is not a word of its layout's language but `converted` is a word of the other one.
    func isMistyped(_ typed: String, typedIn from: KeyboardLayout, converted: String, convertedIn to: KeyboardLayout) -> Bool {
        let typedCore = Self.core(typed), convertedCore = Self.core(converted)
        guard !typedCore.isEmpty, !convertedCore.isEmpty,
              !typed.contains(where: \.isNumber),
              convertedCore.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) || $0 == "-" || $0 == "'" }) else { return false }
        let toLang = String(to.language.prefix(2)), fromLang = String(from.language.prefix(2))
        let length = convertedCore.count
        if length < 2 { return false }
        if length == 2 && !(shortWords[toLang]?.contains(convertedCore.lowercased()) ?? false) { return false }
        if isWord(typedCore, language: fromLang) { return false }
        return isWord(convertedCore, language: toLang)
    }
}

/// lower → Capitalized → UPPER → lower.
func nextCase(_ text: String) -> String {
    let letters = text.filter(\.isLetter)
    guard !letters.isEmpty else { return text }
    if letters == letters.lowercased() {
        guard let i = text.firstIndex(where: \.isLetter) else { return text }
        return text[..<i] + text[i].uppercased() + text[text.index(after: i)...]
    }
    if letters == letters.uppercased() { return text.lowercased() }
    return text.uppercased()
}

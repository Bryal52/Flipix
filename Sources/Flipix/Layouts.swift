import Carbon
import Foundation

/// One keyboard layout enabled in System Settings (ABC, Russian – PC, …).
final class KeyboardLayout {
    let id: String
    let name: String
    let language: String
    let source: TISInputSource
    private let layoutData: Data

    init?(source: TISInputSource) {
        guard let id = Self.string(source, kTISPropertyInputSourceID),
              let dataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        self.id = id
        self.source = source
        name = Self.string(source, kTISPropertyLocalizedName) ?? id
        layoutData = Unmanaged<CFData>.fromOpaque(dataPtr).takeUnretainedValue() as Data
        if let langPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages),
           let langs = Unmanaged<CFArray>.fromOpaque(langPtr).takeUnretainedValue() as? [String],
           let first = langs.first {
            language = first
        } else {
            language = "en"
        }
    }

    /// Two-letter label for the menu bar: EN, RU, UK…
    var shortName: String { String(language.prefix(2)).uppercased() }

    var isCyrillic: Bool { ["ru", "uk", "be", "bg", "sr", "mk", "kk", "ky", "tg", "mn"].contains(String(language.prefix(2))) }

    /// The character this key produces in this layout (dead keys disabled).
    func character(keyCode: UInt16, shift: Bool, capsLock: Bool = false) -> String {
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        // Carbon modifier bits shifted down by 8: shiftKey (1 << 9) → 2, alphaLock (1 << 10) → 4.
        let modifiers: UInt32 = (shift ? 2 : 0) | (capsLock ? 4 : 0)
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return UCKeyTranslate(base.assumingMemoryBound(to: UCKeyboardLayout.self), keyCode,
                                  UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "" }
        return String(utf16CodeUnits: chars, count: length)
    }

    func select() {
        TISSelectInputSource(source)
    }

    // MARK: - System lists

    static func enabled() -> [KeyboardLayout] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                      kTISPropertyInputSourceIsSelectCapable as String: true] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.compactMap(KeyboardLayout.init)
    }

    static func current() -> KeyboardLayout? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }
        return KeyboardLayout(source: source)
    }

    private static func string(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }
}

/// The two layouts Flipix converts between.
struct LayoutPair {
    let first: KeyboardLayout
    let second: KeyboardLayout

    /// Picks the configured layouts, falling back to the first Latin and the first Cyrillic one.
    static func resolve(firstID: String, secondID: String) -> LayoutPair? {
        let all = enabledLayouts()
        guard all.count >= 2 else { return nil }
        let a = all.first { $0.id == firstID } ?? all.first { !$0.isCyrillic } ?? all[0]
        let b = all.first { $0.id == secondID && $0.id != a.id }
            ?? all.first { $0.isCyrillic && $0.id != a.id }
            ?? all.first { $0.id != a.id }!
        return LayoutPair(first: a, second: b)
    }

    static func enabledLayouts() -> [KeyboardLayout] { KeyboardLayout.enabled() }

    func other(than layout: KeyboardLayout) -> KeyboardLayout {
        layout.id == first.id ? second : first
    }

    func contains(_ layout: KeyboardLayout) -> Bool {
        layout.id == first.id || layout.id == second.id
    }
}

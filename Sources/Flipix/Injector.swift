import AppKit
import ApplicationServices

/// Sends synthetic key presses: Backspace, the converted text, selection and clipboard shortcuts.
/// Every event carries `marker`, so Flipix's own tap lets them through untouched.
final class Injector {
    static let marker: Int64 = 0x464C_4950  // "FLIP"
    let queue = DispatchQueue(label: "com.umid.flipix.inject")
    private let source = CGEventSource(stateID: .privateState)
    private let delay: useconds_t = 2500

    private func post(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, text: [UniChar]? = nil) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        // Flags are set explicitly: a still-held Option would turn Backspace into "delete word".
        e.flags = flags
        if let text { e.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
        e.setIntegerValueField(.eventSourceUserData, value: Injector.marker)
        e.post(tap: .cghidEventTap)
        usleep(delay)
    }

    func tap(_ code: CGKeyCode, flags: CGEventFlags = [], times: Int = 1) {
        for _ in 0..<times {
            post(code, down: true, flags: flags)
            post(code, down: false, flags: flags)
        }
    }

    func type(_ text: String) {
        var chunk: [UniChar] = []
        func flush() {
            guard !chunk.isEmpty else { return }
            post(0, down: true, flags: [], text: chunk)
            post(0, down: false, flags: [], text: chunk)
            chunk.removeAll()
        }
        for c in text {
            if c == "\n" || c == "\r\n" || c == "\r" { flush(); tap(36); continue }
            if c == "\t" { flush(); tap(48); continue }
            let units = Array(String(c).utf16)
            if chunk.count + units.count > 20 { flush() }
            chunk += units
        }
        flush()
    }

    /// Waits until the user has let go of every modifier (at most half a second).
    func waitForModifiers() {
        let mask: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        for _ in 0..<50 where !CGEventSource.flagsState(.hidSystemState).intersection(mask).isEmpty {
            usleep(10_000)
        }
    }

    // MARK: - Deleting the typed word

    /// The focused element; an app that hangs is given up on quickly instead of after the default six seconds.
    private func focusedField() -> AXUIElement? {
        var focused: CFTypeRef?
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else { return nil }
        let field = element as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.5)
        return field
    }

    /// Position of the caret when nothing is selected.
    private func caret(in field: AXUIElement) -> Int? {
        var value: CFTypeRef?
        var range = CFRange()
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cfRange, &range), range.length == 0, range.location >= 0 else { return nil }
        return range.location
    }

    /// Text from `start` up to the caret, when the app exposes it. A long document is asked for just that
    /// piece; a short field (Spotlight, a chat) gives its whole value, which more apps support.
    private func textBeforeCaret(from start: Int) -> String? {
        guard let field = focusedField(), let caret = caret(in: field), caret >= start else { return nil }
        var value: CFTypeRef?
        if start > 0 {
            var range = CFRange(location: start, length: caret - start)
            guard let argument = AXValueCreate(.cfRange, &range),
                  AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                             argument, &value) == .success else { return nil }
            return value as? String
        }
        guard AXUIElementCopyAttributeValue(field, kAXValueAttribute as CFString, &value) == .success,
              let text = value as? NSString, caret <= text.length else { return nil }
        return text.substring(to: caret)
    }

    /// Deletes `typed` (`count` keys typed just before the caret) with Backspace. Some fields drop a
    /// Backspace (Spotlight does), so when the app shows its text the result is checked and finished off.
    func deleteBackward(count: Int, typed: String) {
        var start = 0
        if let field = focusedField(), let caret = caret(in: field), caret > 2000 {
            start = caret - typed.utf16.count - 50
        }
        let before = textBeforeCaret(from: start)
        tap(51, times: count)
        guard let before, before.hasSuffix(typed) else { return }
        let target = String(before.dropLast(typed.count))
        var previous: String?
        for _ in 0..<12 {
            usleep(25_000)
            guard let now = textBeforeCaret(from: start) else { return }
            if now == target { return }
            // Act only on a settled field that still holds a letter or two of the word, never guess more.
            if now == previous, now.hasPrefix(target), now.count - target.count <= 2 {
                tap(51, times: now.count - target.count)
                previous = nil
                continue
            }
            previous = now
        }
    }

    // MARK: - Selection

    /// Selected text of the focused field through Accessibility; nil when the app does not tell.
    private func selectedTextAX() -> String? {
        var value: CFTypeRef?
        guard let field = focusedField(),
              AXUIElementCopyAttributeValue(field, kAXSelectedTextAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    /// Copies the selection with ⌘C and puts the clipboard back afterwards. Nil when nothing got copied.
    private func selectedTextByCopy() -> String? {
        let pb = NSPasteboard.general
        let saved = saveClipboard(pb)
        let before = pb.changeCount
        tap(8, flags: .maskCommand)  // C
        var text: String?
        for _ in 0..<40 {
            usleep(10_000)
            if pb.changeCount != before { text = pb.string(forType: .string); break }
        }
        if pb.changeCount != before { restoreClipboard(pb, saved) }
        return text
    }

    func selectedText() -> String? {
        if let ax = selectedTextAX(), !ax.isEmpty { return ax }
        return selectedTextByCopy().flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Replaces the current selection with `text` and selects the new text again,
    /// so another trigger press converts it back.
    func replaceSelection(with text: String) {
        if text.count > 400 {
            paste(text)
            return
        }
        type(text)
        tap(123, flags: .maskShift, times: text.count)  // Shift+Left
    }

    private func paste(_ text: String) {
        let pb = NSPasteboard.general
        let saved = saveClipboard(pb)
        pb.prepareForNewContents(with: .currentHostOnly)  // not to the iPhone through Universal Clipboard
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pb.writeObjects([item])
        tap(9, flags: .maskCommand)  // V
        usleep(400_000)
        restoreClipboard(pb, saved)
    }

    private func saveClipboard(_ pb: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pb.pasteboardItems ?? []).map { item in
            var types: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { types[type] = item.data(forType: type) }
            return types
        }
    }

    private func restoreClipboard(_ pb: NSPasteboard, _ items: [[NSPasteboard.PasteboardType: Data]]) {
        // macOS does not tell whether the contents were meant for this Mac only (a password manager's are),
        // so what is put back never goes to other devices through Universal Clipboard.
        pb.prepareForNewContents(with: .currentHostOnly)
        let objects = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        if !objects.isEmpty { pb.writeObjects(objects) }
    }
}

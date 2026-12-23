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

    /// Text before the caret in the focused field, when the app exposes it and nothing is selected.
    private func textBeforeCaret() -> String? {
        var focused: CFTypeRef?, value: CFTypeRef?, range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString,
                                            &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else { return nil }
        let field = element as! AXUIElement
        guard AXUIElementCopyAttributeValue(field, kAXValueAttribute as CFString, &value) == .success,
              let text = value as? String,
              AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range, CFGetTypeID(range) == AXValueGetTypeID() else { return nil }
        var caret = CFRange()
        guard AXValueGetValue(range as! AXValue, .cfRange, &caret), caret.length == 0,
              caret.location <= (text as NSString).length else { return nil }
        return (text as NSString).substring(to: caret.location)
    }

    /// Deletes `typed` (`count` keys typed just before the caret) with Backspace. Some fields drop a
    /// Backspace (Spotlight does), so when the app shows its text the result is checked and finished off.
    func deleteBackward(count: Int, typed: String) {
        let before = textBeforeCaret()
        tap(51, times: count)
        guard let before, before.hasSuffix(typed) else { return }
        let target = String(before.dropLast(typed.count))
        var previous: String?
        for _ in 0..<12 {
            usleep(25_000)
            guard let now = textBeforeCaret() else { return }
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
    func selectedTextAX() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    /// Copies the selection with ⌘C and puts the clipboard back afterwards. Nil when nothing got copied.
    func selectedTextByCopy() -> String? {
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
        pb.clearContents()
        let objects = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        if !objects.isEmpty { pb.writeObjects(objects) }
    }
}

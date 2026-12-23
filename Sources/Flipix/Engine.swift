import AppKit
import ApplicationServices
import Carbon

/// Watches the keyboard, remembers the word being typed and fixes it on a trigger or automatically.
/// Nothing typed ever leaves memory: the buffer holds at most `maxStrokes` keys and is cleared
/// on every click, cursor move, shortcut or app switch.
final class Engine {
    private let settings = Settings.shared
    private let injector = Injector()
    private let checker = WordChecker()
    private var tap: CFMachPort?
    private var retryTimer: Timer?

    private(set) var pair: LayoutPair?
    private var flipper: TextFlipper?
    private(set) var currentLayout: KeyboardLayout?

    private var buffer: [Stroke] = []
    private let maxStrokes = 120
    private var lastAutoWord: String?  // set right after an auto-fix, so undoing it can teach Flipix
    private var frontBundleID: String?
    private var injecting = 0  // jobs queued on the injector; user keys typed meanwhile are queued behind them

    // Modifier taps
    private var modifierDown: UInt16?
    private var modifierDownTime: TimeInterval = 0
    private var lastTapCode: UInt16?
    private var lastTapTime: TimeInterval = 0
    private var pendingSingle: DispatchWorkItem?
    private let tapWindow: TimeInterval = 0.4

    var onLayoutChange: (() -> Void)?
    var isRunning: Bool { tap != nil }

    init() {
        reloadLayouts()
        frontBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(inputSourceChanged),
                        name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        dnc.addObserver(self, selector: #selector(enabledSourcesChanged),
                        name: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    func reloadLayouts() {
        pair = LayoutPair.resolve(firstID: settings.firstLayoutID, secondID: settings.secondLayoutID)
        flipper = pair.map(TextFlipper.init)
        currentLayout = KeyboardLayout.current()
        buffer.removeAll()
    }

    @objc private func inputSourceChanged() {
        currentLayout = KeyboardLayout.current()
        onLayoutChange?()
    }

    @objc private func enabledSourcesChanged() {
        reloadLayouts()
        onLayoutChange?()
    }

    @objc private func appActivated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if settings.perAppLayout, app?.bundleIdentifier != Bundle.main.bundleIdentifier {
            var map = settings.appLayouts
            if let previous = frontBundleID, previous != Bundle.main.bundleIdentifier, let layout = KeyboardLayout.current() {
                map[previous] = layout.id
                settings.appLayouts = map
            }
            if let id = app?.bundleIdentifier, let stored = map[id],
               let layout = KeyboardLayout.enabled().first(where: { $0.id == stored }), layout.id != currentLayout?.id {
                layout.select()
            }
        }
        frontBundleID = app?.bundleIdentifier
        reset()
    }

    // MARK: - Event tap

    /// Starts listening; keeps retrying every two seconds until Accessibility is granted.
    func start() {
        guard tap == nil else { return }
        if createTap() { return }
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if self.createTap() {
                timer.invalidate()
                self.onLayoutChange?()
            }
        }
    }

    private func createTap() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: { _, type, event, refcon in
            let engine = Unmanaged<Engine>.fromOpaque(refcon!).takeUnretainedValue()
            return engine.handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        if event.getIntegerValueField(.eventSourceUserData) == Injector.marker { return pass }
        guard settings.enabled else { return pass }

        switch type {
        case .flagsChanged:
            flagsChanged(event)
            return pass
        case .keyDown:
            if keyDown(event) == false { return nil }
            if injecting > 0, let copy = event.copy() {
                // Flipix is still retyping: this key goes after its output, not into the middle of it.
                copy.setIntegerValueField(.eventSourceUserData, value: Injector.marker)
                injector.queue.async { copy.post(tap: .cghidEventTap) }
                return nil
            }
            return pass
        default:  // mouse click: the caret may have moved anywhere
            otherInput()
            reset()
            return pass
        }
    }

    private func reset() {
        buffer.removeAll(keepingCapacity: true)
        lastAutoWord = nil
    }

    private var isExcluded: Bool {
        guard let id = frontBundleID else { return false }
        return settings.excludedApps.contains(id)
    }

    private static let wordEnds: Set<UInt16> = [36, 76, 48, 53, 123, 124, 125, 126, 115, 119, 116, 121, 117, 71]

    /// Returns false when the key must not reach the app (Flipix retypes it itself).
    private func keyDown(_ event: CGEvent) -> Bool {
        otherInput()
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        if isExcluded || !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty {
            reset()
            return true
        }
        if code == 51 {  // Backspace
            if !buffer.isEmpty { buffer.removeLast() }
            lastAutoWord = nil
            return true
        }
        // Return, Tab, Esc, arrows, Home/End, Page Up/Down, Forward Delete, F-keys: the word is over.
        guard !Self.wordEnds.contains(code), let layout = currentLayout, let pair, pair.contains(layout) else {
            reset()
            return true
        }
        let stroke = Stroke(keyCode: code, shift: flags.contains(.maskShift), capsLock: flags.contains(.maskAlphaShift),
                            layout: layout)
        guard stroke.isSpace || (stroke.text.unicodeScalars.first.map { $0.value >= 0x20 && $0.value != 0x7f } ?? false) else {
            return true  // a key that types nothing
        }
        lastAutoWord = nil
        if stroke.isSpace, settings.autoConvert, autoConvert(space: stroke) { return false }
        buffer.append(stroke)
        if buffer.count > maxStrokes { buffer.removeFirst(buffer.count - maxStrokes) }
        return true
    }

    // MARK: - Modifier taps

    private static let deviceMasks: [UInt16: UInt64] = [58: 0x20, 61: 0x40, 56: 0x02, 60: 0x04, 59: 0x01, 62: 0x2000,
                                                        55: 0x08, 54: 0x10]

    private func flagsChanged(_ event: CGEvent) {
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let raw = event.flags.rawValue
        let held = raw & 0x207F
        guard let mask = Self.deviceMasks[code] else {
            modifierDown = nil
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if raw & mask != 0 {
            modifierDown = held == mask ? code : nil  // pressed alone, not as part of a chord
            modifierDownTime = now
        } else {
            if modifierDown == code, held == 0, now - modifierDownTime < 0.5 { modifierTapped(code, at: now) }
            modifierDown = nil
        }
    }

    /// A key press or click between taps: it was a shortcut, not a gesture.
    private func otherInput() {
        modifierDown = nil
        lastTapCode = nil
        pendingSingle?.cancel()
        pendingSingle = nil
    }

    private func modifierTapped(_ code: UInt16, at now: TimeInterval) {
        guard !isExcluded else { return }
        let actions: [(Gesture, () -> Void)] = [
            (settings.convertGesture, { [weak self] in self?.convertTriggered() }),
            (settings.switchGesture, { [weak self] in self?.switchTriggered() }),
            (settings.caseGesture, { [weak self] in self?.caseTriggered() }),
        ].filter { $0.0.keyCodes.contains(code) }
        guard !actions.isEmpty else { return }

        let isDouble = lastTapCode == code && now - lastTapTime < tapWindow
        if isDouble, let action = actions.first(where: { $0.0.double }) {
            pendingSingle?.cancel()
            pendingSingle = nil
            lastTapCode = nil
            action.1()
            return
        }
        lastTapCode = code
        lastTapTime = now
        guard let single = actions.first(where: { !$0.0.double }) else { return }
        if actions.contains(where: { $0.0.double }) {
            // The same key also has a double-tap action: wait to see whether a second tap follows.
            let work = DispatchWorkItem { [weak self] in
                self?.pendingSingle = nil
                self?.lastTapCode = nil
                single.1()
            }
            pendingSingle = work
            DispatchQueue.main.asyncAfter(deadline: .now() + tapWindow, execute: work)
        } else {
            single.1()
        }
    }

    // MARK: - Actions

    private func inject(_ job: @escaping (Injector) -> Void) {
        injecting += 1
        let injector = self.injector
        injector.queue.async {
            job(injector)
            DispatchQueue.main.async { self.injecting -= 1 }
        }
    }

    private func select(_ layout: KeyboardLayout) {
        guard layout.id != currentLayout?.id else { return }
        layout.select()
        currentLayout = layout
        onLayoutChange?()
    }

    /// Range of the last word (or the whole phrase) in the buffer, plus where the trailing spaces begin.
    private func lastWordRange(wholePhrase: Bool) -> (start: Int, end: Int)? {
        var end = buffer.count
        while end > 0 && buffer[end - 1].isSpace { end -= 1 }
        guard end > 0 else { return nil }
        var start = end
        if wholePhrase {
            start = 0
            while start < end && buffer[start].isSpace { start += 1 }
        } else {
            while start > 0 && !buffer[start - 1].isSpace { start -= 1 }
        }
        return (start, end)
    }

    func convertTriggered() {
        guard let pair else { return }
        if let range = lastWordRange(wholePhrase: settings.wholePhrase) {
            let typed = buffer[range.start...].map(\.text).joined()
            var text = ""
            for i in range.start..<buffer.count {
                let to = pair.other(than: buffer[i].layout)
                text += buffer[i].text(in: to)
                buffer[i].layout = to
            }
            let deleteCount = buffer.count - range.start
            if let learned = lastAutoWord, settings.learnFromUndo, !settings.neverWords.contains(learned) {
                settings.neverWords.append(learned)
            }
            lastAutoWord = nil
            select(buffer[range.end - 1].layout)
            inject { injector in
                injector.waitForModifiers()
                injector.deleteBackward(count: deleteCount, typed: typed)
                injector.type(text)
            }
            return
        }
        convertSelection()
    }

    /// No typed word to fix: convert the selection, or the word before the caret.
    private func convertSelection() {
        guard let flipper, let pair else { return }
        let current = currentLayout ?? pair.first
        let smart = settings.smartSelection
        enableElectronAccessibility()
        inject { [weak self] injector in
            injector.waitForModifiers()
            var text = injector.selectedText()
            if text == nil {
                injector.tap(123, flags: [.maskAlternate, .maskShift])  // Option+Shift+Left selects the previous word
                usleep(40_000)
                text = injector.selectedText()
            }
            guard let text, !text.isEmpty else { return }
            var flipped = ""
            DispatchQueue.main.sync {
                flipped = flipper.flip(text, current: current, checker: smart ? self?.checker : nil)
                if let dir = flipper.direction(of: flipped) {
                    self?.select(dir == .toSecond ? pair.first : pair.second)
                }
            }
            if flipped != text { injector.replaceSelection(with: flipped) }
        }
    }

    func switchTriggered() {
        guard let pair else { return }
        select(pair.other(than: currentLayout ?? pair.second))
    }

    func caseTriggered() {
        if let range = lastWordRange(wholePhrase: settings.wholePhrase) {
            let old = buffer[range.start..<range.end].map(\.text).joined()
            let typed = buffer[range.start...].map(\.text).joined()
            let new = Array(nextCase(old))
            guard new.count == range.end - range.start else { return }
            for (offset, i) in (range.start..<range.end).enumerated() where buffer[i].text != String(new[offset]) {
                buffer[i].shift.toggle()  // keeps the buffer in step with the screen for a later conversion
            }
            let tail = buffer[range.end...].map(\.text).joined()
            let deleteCount = buffer.count - range.start
            inject { injector in
                injector.waitForModifiers()
                injector.deleteBackward(count: deleteCount, typed: typed)
                injector.type(String(new) + tail)
            }
            return
        }
        enableElectronAccessibility()
        inject { injector in
            injector.waitForModifiers()
            guard let text = injector.selectedText(), !text.isEmpty else { return }
            injector.replaceSelection(with: nextCase(text))
        }
    }

    /// Auto-fix at Space: the word goes back in the other layout followed by the space.
    private func autoConvert(space: Stroke) -> Bool {
        guard let pair, let range = lastWordRange(wholePhrase: false), range.end == buffer.count else { return false }
        let word = Array(buffer[range.start..<range.end])
        let from = word[0].layout
        guard word.count >= 2, word.allSatisfy({ $0.layout.id == from.id }) else { return false }
        let to = pair.other(than: from)
        let typed = word.map(\.text).joined()
        let converted = word.map { $0.text(in: to) }.joined()
        let key = WordChecker.core(typed).lowercased()
        let result = WordChecker.core(converted).lowercased()
        guard !key.isEmpty, !settings.neverWords.contains(where: { [key, result].contains($0.lowercased()) }) else { return false }
        let always = settings.alwaysWords.contains { $0.lowercased() == key }
        guard always || checker.isMistyped(typed, typedIn: from, converted: converted, convertedIn: to) else { return false }

        for i in range.start..<range.end { buffer[i].layout = to }
        buffer.append(Stroke(keyCode: space.keyCode, shift: false, capsLock: false, layout: to))
        lastAutoWord = key
        select(to)
        let count = word.count
        inject { injector in
            injector.deleteBackward(count: count, typed: typed)
            injector.type(converted + " ")
        }
        return true
    }

    /// Chromium/Electron apps expose the selected text only after being asked for accessibility.
    private func enableElectronAccessibility() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
}

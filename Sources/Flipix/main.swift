import AppKit

/// Checks of the conversion logic against the layouts enabled on this Mac (no permissions needed).
func selfTest() -> Int32 {
    var failures = 0
    func check(_ name: String, _ got: String, _ want: String) {
        let ok = got == want
        if !ok { failures += 1 }
        print("\(ok ? "ok  " : "FAIL") \(name): «\(got)»\(ok ? "" : " ≠ «\(want)»")")
    }
    guard let pair = LayoutPair.resolve(firstID: "", secondID: "") else {
        print("FAIL need two keyboard layouts")
        return 1
    }
    print("layouts: \(pair.first.name) [\(pair.first.language)] ⇄ \(pair.second.name) [\(pair.second.language)]")

    var keys: [Character: (UInt16, Bool)] = [:]
    for shift in [false, true] {
        for code in UInt16(0)..<UInt16(51) {
            if let c = pair.first.character(keyCode: code, shift: shift).first, keys[c] == nil { keys[c] = (code, shift) }
        }
    }
    func strokes(_ s: String) -> [Stroke] {
        s.map { c in
            c == " " ? Stroke(keyCode: 49, shift: false, capsLock: false, layout: pair.first)
                : Stroke(keyCode: keys[c]!.0, shift: keys[c]!.1, capsLock: false, layout: pair.first)
        }
    }
    check("keys → second layout", strokes("Ghbdtn vbh").map { $0.text(in: pair.second) }.joined(), "Привет мир")
    check("caps lock", Stroke(keyCode: keys["g"]!.0, shift: false, capsLock: true, layout: pair.first).text(in: pair.second), "П")

    let flipper = TextFlipper(pair: pair)
    check("flip to second", flipper.flip("Ghbdtn? vbh!", current: pair.first), "Привет, мир!")
    check("flip to first", flipper.flip("руддщ цщкдв", current: pair.second), "hello world")
    check("flip mixed", flipper.flip("ghbdtn руддщ", current: pair.first), "привет hello")
    let checker = WordChecker()
    check("smart flip", flipper.flip("hello ghbdtn? руддщ", current: pair.first, checker: checker), "hello привет, hello")
    check("smart flip, all correct", flipper.flip("hello", current: pair.first, checker: checker), "руддщ")

    func auto(_ word: String) -> String {
        let s = strokes(word)
        let converted = s.map { $0.text(in: pair.second) }.joined()
        return checker.isMistyped(word, typedIn: pair.first, converted: converted, convertedIn: pair.second) ? converted : word
    }
    check("auto ghbdtn", auto("ghbdtn"), "привет")
    check("auto rfr", auto("rfr"), "как")
    check("auto yt", auto("yt"), "не")
    check("auto hello", auto("hello"), "hello")
    check("auto iPhone", auto("iPhone"), "iPhone")
    check("auto ok", auto("ok"), "ok")
    check("auto Vjcrdf", auto("Vjcrdf"), "Москва")

    check("case 1", nextCase("привет"), "Привет")
    check("case 2", nextCase("Привет"), "ПРИВЕТ")
    check("case 3", nextCase("ПРИВЕТ"), "привет")

    print(failures == 0 ? "all passed" : "\(failures) failed")
    return failures == 0 ? 0 : 1
}

/// Renders the settings tabs and menu bar badges to PNG files (screen capture is not available here).
func snapshot(to dir: String) {
    let delegate = AppDelegate()
    NSApp.delegate = delegate
    let sw = SettingsWindow(engine: delegate.engine) {}
    sw.reload()
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func save(_ view: NSView, _ name: String) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    for (i, name) in ["general", "exceptions", "about"].enumerated() {
        sw.tabs.selectTabViewItem(at: i)
        sw.window.layoutIfNeeded()
        save(sw.window.contentView!.superview ?? sw.window.contentView!, name)
    }
    let donate = DonateWindow()
    donate.window.layoutIfNeeded()
    save(donate.window.contentView!.superview ?? donate.window.contentView!, "donate")
    let icons = [("menubar", StatusIcon.make(paused: false)), ("menubar-paused", StatusIcon.make(paused: true)),
                 ("flag-ru", StatusIcon.flag(language: "ru", paused: false)),
                 ("flag-en", StatusIcon.flag(language: "en", paused: false))]
    for (name, img) in icons {
        let view = NSImageView(frame: NSRect(origin: .zero, size: NSSize(width: img.size.width * 4, height: img.size.height * 4)))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = img
        save(view, name)
    }
}

// First of all, before any other code: no network for this process, ever. Refuse to run without that.
guard Lockdown.close() else {
    if CommandLine.arguments.count > 1 {  // --selftest and --snapshot: no window
        print("FAIL network lockdown")
        exit(1)
    }
    let alert = NSAlert()
    alert.messageText = "Flipix не запущен"
    alert.informativeText = "macOS не дала закрыть программе доступ в интернет, а без этого Flipix не работает."
    alert.runModal()
    exit(1)
}

let app = NSApplication.shared
let args = CommandLine.arguments
if args.contains("--selftest") {
    exit(selfTest())
} else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    app.setActivationPolicy(.accessory)
    snapshot(to: args[i + 1])
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

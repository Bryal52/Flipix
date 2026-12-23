import AppKit
import CoreText
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let engine = Engine()
    private let settings = Settings.shared
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindow?
    private var donateWindow: DonateWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.toolTip = "Flipix"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        engine.onLayoutChange = { [weak self] in self?.updateIcon() }
        updateIcon()

        if !AXIsProcessTrusted() {
            // Shows the system prompt that leads to Privacy & Security → Accessibility.
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        engine.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.offerToQuitRuSwitcher() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    // MARK: - Menu bar

    func updateIcon() {
        guard let button = statusItem?.button else { return }
        let layout = engine.currentLayout
        button.toolTip = "Flipix" + (layout.map { " · \($0.name)" } ?? "")
        let paused = !settings.enabled || !engine.isRunning
        button.title = ""
        button.image = nil
        switch (settings.menuIcon, layout) {
        case ("flagColor", let layout?): button.title = flag(for: layout)
        case ("flagMono", let layout?): button.image = StatusIcon.flag(language: layout.language, paused: paused)
        default: button.image = StatusIcon.make(paused: paused)
        }
    }

    private func flag(for layout: KeyboardLayout) -> String {
        let flags = ["ru": "🇷🇺", "en": "🇺🇸", "uk": "🇺🇦", "be": "🇧🇾", "kk": "🇰🇿", "de": "🇩🇪", "fr": "🇫🇷", "es": "🇪🇸",
                     "it": "🇮🇹", "uz": "🇺🇿", "tr": "🇹🇷", "pl": "🇵🇱"]
        return flags[String(layout.language.prefix(2))] ?? layout.shortName
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !engine.isRunning {
            let warn = NSMenuItem(title: "Нужен доступ «Универсальный доступ»…", action: #selector(openAccessibility), keyEquivalent: "")
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            menu.addItem(warn)
            menu.addItem(.separator())
        }
        let trigger = NSMenuItem(title: "Исправить: \(settings.convertGesture.title)", action: nil, keyEquivalent: "")
        trigger.isEnabled = false
        menu.addItem(trigger)
        menu.addItem(.separator())
        menu.addItem(item("Включён", #selector(toggleEnabled), on: settings.enabled))
        menu.addItem(item("Автоисправление при наборе", #selector(toggleAuto), on: settings.autoConvert))
        if let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, id != Bundle.main.bundleIdentifier,
           let name = NSWorkspace.shared.frontmostApplication?.localizedName {
            let excluded = settings.excludedApps.contains(id)
            let ex = item("Не работать в «\(name)»", #selector(toggleFrontExcluded(_:)), on: excluded)
            ex.representedObject = id
            menu.addItem(ex)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",").target = self
        let donate = menu.addItem(withTitle: "Поддержать автора ☕", action: #selector(showDonate), keyEquivalent: "")
        donate.target = self
        donate.image = coffeeIcon()
        menu.addItem(.separator())
        menu.addItem(withTitle: "Выйти из Flipix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func item(_ title: String, _ action: Selector, on: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        updateIcon()
    }

    @objc private func toggleAuto() {
        settings.autoConvert.toggle()
        settingsWindow?.reload()
    }

    @objc private func toggleFrontExcluded(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var apps = settings.excludedApps
        if let i = apps.firstIndex(of: id) { apps.remove(at: i) } else { apps.append(id) }
        settings.excludedApps = apps
        settingsWindow?.reload()
    }

    @objc func openAccessibility() {
        // Flipix may not open links or other apps (Lockdown.swift), System Settings included.
        let alert = NSAlert()
        alert.messageText = "Как выдать доступ"
        alert.informativeText = "Системные настройки → Конфиденциальность и безопасность → Универсальный доступ → включи Flipix. "
            + "Перезапускать программу не нужно."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(engine: engine) { [weak self] in self?.updateIcon() }
            settingsWindow?.window.delegate = self
        }
        settingsWindow?.reload()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.window.makeKeyAndOrderFront(nil)
    }

    @objc func showDonate() {
        if donateWindow == nil {
            donateWindow = DonateWindow()
            donateWindow?.window.delegate = self
        }
        donateWindow?.show()
    }

    /// A closed window gives its memory back; the next opening builds it anew.
    func windowWillClose(_ notification: Notification) {
        let closed = notification.object as? NSWindow
        DispatchQueue.main.async { [self] in
            if closed === settingsWindow?.window { settingsWindow = nil }
            if closed === donateWindow?.window { donateWindow = nil }
        }
    }

    // MARK: - RuSwitcher

    /// Two layout fixers at once would both react to the same keys.
    private func offerToQuitRuSwitcher() {
        guard !settings.ruSwitcherAsked,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: "com.ruswitcher.app").first else { return }
        settings.ruSwitcherAsked = true
        let alert = NSAlert()
        alert.messageText = "RuSwitcher тоже запущен"
        alert.informativeText = "Две программы будут исправлять одни и те же слова и мешать друг другу. Закрыть RuSwitcher? "
            + "Не забудь убрать его из автозапуска (Системные настройки → Основные → Объекты входа)."
        alert.addButton(withTitle: "Закрыть RuSwitcher")
        alert.addButton(withTitle: "Оставить")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { other.terminate() }
    }
}

/// Monochrome menu bar mark, the app icon in miniature: a solid F and its faint mirror image.
/// Deliberately shows no layout code, so it can't be mistaken for the system input menu.
enum StatusIcon {
    static func make(paused: Bool) -> NSImage {
        let size = NSSize(width: 22, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            var font = NSFont.systemFont(ofSize: 15, weight: .black)
            if let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: 15) ?? font }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: "F", attributes: [.font: font]))
            let f = CGMutablePath()
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                var glyph = CGGlyph()
                CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
                if let p = CTFontCreatePathForGlyph(runFont, glyph, nil) { f.addPath(p) }
            }
            let b = f.boundingBoxOfPath
            let axis = rect.midX, gap: CGFloat = 1.2
            let dy = rect.midY - b.midY
            var right = CGAffineTransform(translationX: axis + gap - b.minX, y: dy)
            var left = CGAffineTransform(translationX: axis - gap + b.minX, y: dy).scaledBy(x: -1, y: 1)
            let alpha: CGFloat = paused ? 0.35 : 1
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.38 * alpha).cgColor)
            ctx.addPath(f.copy(using: &left)!)
            ctx.fillPath()
            ctx.setFillColor(NSColor.black.withAlphaComponent(alpha).cgColor)
            ctx.addPath(f.copy(using: &right)!)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension StatusIcon {
    /// Monochrome flag of the layout's language for the menu bar: white parts solid, colours as shades of transparency.
    static func flag(language: String, paused: Bool) -> NSImage {
        let lang = String(language.prefix(2))
        let image = NSImage(size: NSSize(width: 22, height: 16), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let box = rect.insetBy(dx: 1, dy: 2)
            let a: CGFloat = paused ? 0.35 : 1
            func fill(_ r: CGRect, _ alpha: CGFloat) {
                ctx.setFillColor(NSColor.black.withAlphaComponent(alpha * a).cgColor)
                ctx.fill(r)
            }
            let shape = CGPath(roundedRect: box, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            ctx.setBlendMode(.copy)
            switch lang {
            case "ru":  // white, blue, red
                let h = box.height / 3
                fill(CGRect(x: box.minX, y: box.minY + 2 * h, width: box.width, height: h), 1)
                fill(CGRect(x: box.minX, y: box.minY + h, width: box.width, height: h), 0.6)
                fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: h), 0.3)
            case "en":  // red and white stripes, blue canton with stars
                let n = 7, h = box.height / CGFloat(n)
                for i in 0..<n {
                    fill(CGRect(x: box.minX, y: box.minY + CGFloat(i) * h, width: box.width, height: h), i % 2 == 0 ? 0.3 : 1)
                }
                let canton = CGRect(x: box.minX, y: box.maxY - 4 * h, width: box.width * 0.45, height: 4 * h)
                fill(canton, 0.6)
                for row in 0..<2 {
                    for col in 0..<3 {
                        let x = canton.minX + canton.width * (CGFloat(col) + 0.5) / 3
                        let y = canton.minY + canton.height * (CGFloat(row) + 0.5) / 2
                        fill(CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2), 1)
                    }
                }
            default:
                break
            }
            ctx.restoreGState()
            ctx.addPath(shape)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.85 * a).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
            if lang != "ru" && lang != "en" {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .bold),
                                                            .foregroundColor: NSColor.black.withAlphaComponent(a)]
                let text = lang.uppercased() as NSString
                let s = text.size(withAttributes: attrs)
                text.draw(at: NSPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2), withAttributes: attrs)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

enum LaunchAtLogin {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Flipix: launch at login: \(error)")
        }
    }
}

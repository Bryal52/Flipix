import AppKit

/// Preferences: triggers and options, exceptions, about & privacy.
final class SettingsWindow: NSObject, NSTextViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let window: NSWindow
    let tabs = NSTabView()
    private let engine: Engine
    private let settings = Settings.shared
    private let onChange: () -> Void

    private let layout1 = NSPopUpButton()
    private let layout2 = NSPopUpButton()
    private let convertRow = GestureRow(allowOff: false)
    private let switchRow = GestureRow(allowOff: true)
    private let caseRow = GestureRow(allowOff: true)
    private var checks: [(NSButton, ReferenceWritableKeyPath<Settings, Bool>)] = []
    private let launchCheck = NSButton(checkboxWithTitle: "Запускать при входе в систему", target: nil, action: nil)
    private let iconPopup = NSPopUpButton()
    private let iconKinds = ["mark", "flagMono", "flagColor"]
    private let appsTable = NSTableView()
    private let neverText = NSTextView()
    private let alwaysText = NSTextView()
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: "Как выдать доступ", target: nil, action: nil)

    init(engine: Engine, onChange: @escaping () -> Void) {
        self.engine = engine
        self.onChange = onChange
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Flipix"
        window.isReleasedWhenClosed = false
        window.center()

        tabs.addTabViewItem(tab("Основное", generalView()))
        tabs.addTabViewItem(tab("Исключения", exceptionsView()))
        tabs.addTabViewItem(tab("О программе", aboutView()))
        window.contentView = tabs
    }

    private func tab(_ title: String, _ view: NSView) -> NSTabViewItem {
        let item = NSTabViewItem()
        item.label = title
        item.view = view
        return item
    }

    // MARK: - General

    private func generalView() -> NSView {
        for popup in [layout1, layout2] {
            popup.target = self
            popup.action = #selector(layoutChanged)
        }
        let arrows = NSTextField(labelWithString: "⇄")
        arrows.font = .systemFont(ofSize: 15, weight: .medium)
        let layouts = NSStackView(views: [layout1, arrows, layout2])

        for row in [convertRow, switchRow, caseRow] { row.onChange = { [weak self] in self?.gesturesChanged() } }

        let grid = NSGridView(views: [
            [label("Раскладки:"), layouts],
            [label("Исправить раскладку:"), convertRow.view],
            [NSGridCell.emptyContentView, hint("Нажми клавишу отдельно, без других клавиш. Исправляется последнее слово, "
                                               + "а если что-то выделено — выделенный текст. Повторное нажатие возвращает как было.")],
            [label("Сменить раскладку:"), switchRow.view],
            [label("Сменить регистр:"), caseRow.view],
            [NSGridCell.emptyContentView, hint("слово → Слово → СЛОВО → слово")],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        for row in [2, 5] { grid.row(at: row).topPadding = -6 }

        let options: [(String, ReferenceWritableKeyPath<Settings, Bool>, String?)] = [
            ("Автоматически исправлять раскладку при наборе", \.autoConvert,
             "Слово, набранное не в той раскладке, исправляется после пробела, если его нет в словаре macOS, "
             + "а в другой раскладке оно есть. Отменить — тем же сочетанием, что и «Исправить»."),
            ("Запоминать отменённые автоисправления", \.learnFromUndo, "Такое слово попадёт в «Никогда не исправлять»."),
            ("Исправлять всю фразу, а не только последнее слово", \.wholePhrase, nil),
            ("Умная конвертация выделенного", \.smartSelection,
             "В выделенном тексте меняются только слова, набранные не в той раскладке; правильные остаются как есть."),
            ("Запоминать раскладку для каждого приложения", \.perAppLayout, nil),
        ]
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        for (title, key, help) in options {
            let check = NSButton(checkboxWithTitle: title, target: self, action: #selector(optionChanged(_:)))
            checks.append((check, key))
            column.addArrangedSubview(check)
            if let help {
                let h = hint(help)
                column.addArrangedSubview(indented(h))
                column.setCustomSpacing(10, after: column.arrangedSubviews.last!)
            }
        }
        column.setCustomSpacing(16, after: column.arrangedSubviews.last!)
        launchCheck.target = self
        launchCheck.action = #selector(launchChanged)
        iconPopup.addItems(withTitles: ["Знак Flipix", "Флаг раскладки, белый", "Флаг раскладки, цветной"])
        iconPopup.target = self
        iconPopup.action = #selector(iconChanged)
        column.addArrangedSubview(launchCheck)
        column.addArrangedSubview(NSStackView(views: [label("Значок в строке меню:"), iconPopup]))

        return page([grid, separator(), column])
    }

    // MARK: - Exceptions

    private func exceptionsView() -> NSView {
        let col = NSTableColumn(identifier: .init("app"))
        appsTable.addTableColumn(col)
        appsTable.headerView = nil
        appsTable.rowHeight = 24
        appsTable.dataSource = self
        appsTable.delegate = self
        appsTable.style = .inset
        let appsScroll = scroll(appsTable, height: 130)

        let add = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: "Добавить")!, target: self,
                           action: #selector(addApp))
        let remove = NSButton(image: NSImage(systemSymbolName: "minus", accessibilityDescription: "Убрать")!, target: self,
                              action: #selector(removeApp))
        for b in [add, remove] { b.bezelStyle = .smallSquare; b.widthAnchor.constraint(equalToConstant: 26).isActive = true }
        let buttons = NSStackView(views: [add, remove])
        buttons.spacing = 0

        for tv in [neverText, alwaysText] {
            tv.delegate = self
            tv.font = .systemFont(ofSize: 13)
            tv.isRichText = false
            tv.isAutomaticSpellingCorrectionEnabled = false
            tv.isAutomaticTextReplacementEnabled = false
            tv.isAutomaticQuoteSubstitutionEnabled = false
            tv.textContainerInset = NSSize(width: 4, height: 6)
        }
        let never = vstack([label("Никогда не исправлять:"), scrollText(neverText)])
        let always = vstack([label("Всегда исправлять:"), scrollText(alwaysText)])
        let words = NSStackView(views: [never, always])
        words.distribution = .fillEqually
        words.spacing = 16

        return page([label("Не работать в приложениях:"), appsScroll, buttons,
                     hint("Здесь Flipix не следит за набором вообще. Текущее приложение можно добавить и из меню в строке меню."),
                     separator(), words,
                     hint("По одному слову в строке. Пиши слово так, как оно набирается: например, «ghbdtn» "
                          + "в «Всегда исправлять» превратится в «привет».")])
    }

    private func scroll(_ table: NSTableView, height: CGFloat) -> NSScrollView {
        let s = NSScrollView()
        s.documentView = table
        s.hasVerticalScroller = true
        s.borderType = .bezelBorder
        s.heightAnchor.constraint(equalToConstant: height).isActive = true
        return s
    }

    private func scrollText(_ tv: NSTextView) -> NSScrollView {
        let s = NSTextView.scrollableTextView()
        let old = s.documentView as! NSTextView
        tv.frame = old.frame
        tv.autoresizingMask = old.autoresizingMask
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = true
        s.documentView = tv
        s.borderType = .bezelBorder
        s.heightAnchor.constraint(equalToConstant: 170).isActive = true
        return s
    }

    func numberOfRows(in tableView: NSTableView) -> Int { settings.excludedApps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = settings.excludedApps[row]
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
        let cell = NSTableCellView()
        let icon = NSImageView(image: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(named: NSImage.applicationIconName)!)
        icon.translatesAutoresizingMaskIntoConstraints = false
        let text = NSTextField(labelWithString: name)
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(icon)
        cell.addSubview(text)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [self] response in
            guard response == .OK else { return }
            var apps = settings.excludedApps
            for url in panel.urls {
                if let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) { apps.append(id) }
            }
            settings.excludedApps = apps
            appsTable.reloadData()
        }
    }

    @objc private func removeApp() {
        let row = appsTable.selectedRow
        guard row >= 0 else { return }
        settings.excludedApps.remove(at: row)
        appsTable.reloadData()
    }

    func textDidChange(_ notification: Notification) {
        func lines(_ tv: NSTextView) -> [String] {
            tv.string.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if notification.object as? NSTextView === neverText { settings.neverWords = lines(neverText) }
        if notification.object as? NSTextView === alwaysText { settings.alwaysWords = lines(alwaysText) }
    }

    // MARK: - About

    private func aboutView() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true
        let name = NSTextField(labelWithString: "Flipix")
        name.font = .systemFont(ofSize: 26, weight: .bold)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let sub = NSTextField(labelWithString: "Версия \(version) · исправляет текст, набранный не в той раскладке")
        sub.textColor = .secondaryLabelColor
        let header = NSStackView(views: [icon, vstack([name, sub], spacing: 2)])
        header.spacing = 16

        let privacy = NSTextField(wrappingLabelWithString: """
        • Ни одного обращения к сети: нет проверки обновлений, статистики, аналитики и «облака». Доступ в интернет закрыт на уровне ядра macOS сразу при запуске, и сама программа вернуть его не может.
        • Набранное хранится только в памяти: последние ~120 нажатий текущей фразы. Буфер стирается при щелчке мышью, стрелках, Enter, сочетаниях клавиш и смене приложения.
        • Ничего не пишется на диск, кроме настроек (~/Library/Preferences/com.umid.flipix.plist): писать другие файлы Flipix запрещает сама macOS.
        • Поля паролей macOS скрывает от всех программ — Flipix их не видит.
        • Словари — встроенная проверка орфографии macOS, она работает без интернета.
        • Буфер обмена трогается, только если приложение не отдаёт выделенный текст напрямую, и сразу возвращается как было.
        """)
        privacy.preferredMaxLayoutWidth = 520

        permissionButton.target = NSApp.delegate
        permissionButton.action = #selector(AppDelegate.openAccessibility)
        let permission = NSStackView(views: [permissionLabel, permissionButton])
        permission.spacing = 10

        let title = label("Приватность")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let donate = NSButton(title: "Поддержать автора ☕", target: NSApp.delegate, action: #selector(AppDelegate.showDonate))
        return page([header, separator(), title, privacy, separator(), permission, donate])
    }

    // MARK: - State

    func reload() {
        let all = KeyboardLayout.enabled()
        let pair = engine.pair
        for (popup, selected) in [(layout1, pair?.first.id), (layout2, pair?.second.id)] {
            popup.removeAllItems()
            for l in all {
                popup.addItem(withTitle: l.name)
                popup.lastItem?.representedObject = l.id
            }
            if let i = all.firstIndex(where: { $0.id == selected }) { popup.selectItem(at: i) }
        }
        convertRow.gesture = settings.convertGesture
        switchRow.gesture = settings.switchGesture
        caseRow.gesture = settings.caseGesture
        for (check, key) in checks { check.state = settings[keyPath: key] ? .on : .off }
        checks.first { $0.1 == \.learnFromUndo }?.0.isEnabled = settings.autoConvert
        launchCheck.state = LaunchAtLogin.isOn ? .on : .off
        iconPopup.selectItem(at: iconKinds.firstIndex(of: settings.menuIcon) ?? 0)
        appsTable.reloadData()
        if window.firstResponder !== neverText { neverText.string = settings.neverWords.joined(separator: "\n") }
        if window.firstResponder !== alwaysText { alwaysText.string = settings.alwaysWords.joined(separator: "\n") }
        let trusted = AXIsProcessTrusted()
        permissionLabel.stringValue = trusted ? "✅ Доступ «Универсальный доступ» выдан" : "⚠️ Нет доступа «Универсальный доступ» — Flipix не видит клавиатуру"
        permissionButton.isHidden = trusted
    }

    @objc private func layoutChanged() {
        settings.firstLayoutID = layout1.selectedItem?.representedObject as? String ?? ""
        settings.secondLayoutID = layout2.selectedItem?.representedObject as? String ?? ""
        engine.reloadLayouts()
        reload()
        onChange()
    }

    private func gesturesChanged() {
        settings.convertGesture = convertRow.gesture
        settings.switchGesture = switchRow.gesture
        settings.caseGesture = caseRow.gesture
    }

    @objc private func optionChanged(_ sender: NSButton) {
        guard let key = checks.first(where: { $0.0 === sender })?.1 else { return }
        settings[keyPath: key] = sender.state == .on
        reload()
    }

    @objc private func launchChanged() {
        LaunchAtLogin.set(launchCheck.state == .on)
        launchCheck.state = LaunchAtLogin.isOn ? .on : .off
    }

    @objc private func iconChanged() {
        settings.menuIcon = iconKinds[max(0, iconPopup.indexOfSelectedItem)]
        onChange()
    }

    // MARK: - Building blocks

    private func page(_ views: [NSView]) -> NSView {
        let stack = vstack(views, spacing: 12)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        let container = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ])
        for v in views where v is NSScrollView || v is NSBox || (v as? NSStackView)?.distribution == .fillEqually {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }
        return container
    }

    private func vstack(_ views: [NSView], spacing: CGFloat = 6) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = spacing
        return s
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private func hint(_ text: String) -> NSTextField {
        let h = NSTextField(wrappingLabelWithString: text)
        h.font = .systemFont(ofSize: 11)
        h.textColor = .secondaryLabelColor
        h.preferredMaxLayoutWidth = 400
        return h
    }

    private func indented(_ view: NSView) -> NSView {
        let s = NSStackView(views: [view])
        s.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        return s
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }
}

/// Key + side + "double" for one action.
final class GestureRow {
    let view: NSStackView
    var onChange: (() -> Void)?
    private let keyPopup = NSPopUpButton()
    private let sidePopup = NSPopUpButton()
    private let doubleCheck = NSButton(checkboxWithTitle: "двойное нажатие", target: nil, action: nil)
    private let keys: [Gesture.Key]

    init(allowOff: Bool) {
        keys = allowOff ? Gesture.Key.allCases : Gesture.Key.allCases.filter { $0 != .off }
        let names: [Gesture.Key: String] = [.off: "Выключено", .option: "⌥ Option", .shift: "⇧ Shift",
                                            .control: "⌃ Control", .command: "⌘ Command"]
        keyPopup.addItems(withTitles: keys.map { names[$0]! })
        sidePopup.addItems(withTitles: ["любой", "левый", "правый"])
        view = NSStackView(views: [keyPopup, sidePopup, doubleCheck])
        view.spacing = 8
        for control in [keyPopup, sidePopup, doubleCheck] as [NSControl] {
            control.target = self
            control.action = #selector(changed)
        }
    }

    var gesture: Gesture {
        get {
            Gesture(key: keys[max(0, keyPopup.indexOfSelectedItem)], side: Gesture.Side.allCases[max(0, sidePopup.indexOfSelectedItem)],
                    double: doubleCheck.state == .on)
        }
        set {
            keyPopup.selectItem(at: keys.firstIndex(of: newValue.key) ?? 0)
            sidePopup.selectItem(at: Gesture.Side.allCases.firstIndex(of: newValue.side) ?? 0)
            doubleCheck.state = newValue.double ? .on : .off
            updateEnabled()
        }
    }

    private func updateEnabled() {
        let on = gesture.key != .off
        sidePopup.isEnabled = on
        doubleCheck.isEnabled = on
    }

    @objc private func changed() {
        updateEnabled()
        onChange?()
    }
}

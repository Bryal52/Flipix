import AppKit

/// "Support the author" window: the kitten, a thank-you note and the bank cards from donate.json.
final class DonateWindow: NSObject {
    let window: NSWindow
    static let accent = NSColor(srgbRed: 124 / 255, green: 58 / 255, blue: 237 / 255, alpha: 1)  // Flipix violet

    private struct Data: Decodable {
        struct Card: Decodable { let brand: String; let number: String }
        let image: String
        let holder: String
        let cards: [Card]
    }

    override init() {
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Поддержать Flipix"
        window.isReleasedWhenClosed = false

        var dir = Bundle.main.resourceURL!.appendingPathComponent("donate")
        if !FileManager.default.fileExists(atPath: dir.path) {  // running from .build during development
            dir = URL(fileURLWithPath: "Resources/donate")
        }
        let data = (try? Foundation.Data(contentsOf: dir.appendingPathComponent("donate.json")))
            .flatMap { try? JSONDecoder().decode(Data.self, from: $0) }

        // The kitten: Resources/donate/kitten.png, replaceable with any picture of the same name.
        let kitten = NSImageView(image: NSImage(contentsOf: dir.appendingPathComponent(data?.image ?? "kitten.png")) ?? NSImage())
        kitten.imageScaling = .scaleProportionallyUpOrDown
        kitten.widthAnchor.constraint(equalToConstant: 190).isActive = true
        kitten.heightAnchor.constraint(equalToConstant: 190).isActive = true

        let title = NSTextField(labelWithString: "Спасибо, что пользуетесь Flipix!")
        title.font = .systemFont(ofSize: 18, weight: .bold)
        let note = NSTextField(wrappingLabelWithString: "Донат совершенно необязателен — Flipix бесплатный и всегда таким будет. "
                               + "Если хотите угостить меня кофе, вот мои карты. Спасибо!")
        note.alignment = .center
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 560

        let cards = NSStackView()
        cards.spacing = 22
        for card in data?.cards ?? [] {
            let view = CardView(brand: card.brand, number: card.number, holder: data?.holder ?? "")
            let copy = NSButton(title: "Скопировать номер", target: self, action: #selector(copyNumber(_:)))
            copy.identifier = NSUserInterfaceItemIdentifier(card.number)
            let column = NSStackView(views: [view, copy])
            column.orientation = .vertical
            column.spacing = 8
            cards.addArrangedSubview(column)
        }

        let close = NSButton(title: "Закрыть", target: window, action: #selector(NSWindow.performClose(_:)))
        close.keyEquivalent = "\r"
        close.bezelColor = Self.accent
        let buttons = NSStackView(views: [NSView(), close])
        buttons.distribution = .fill

        let stack = NSStackView(views: [kitten, title, note, cards, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(22, after: note)
        stack.setCustomSpacing(18, after: cards)
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 28, bottom: 18, right: 28)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        cards.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        window.contentView = stack
        window.center()
    }

    @objc private func copyNumber(_ sender: NSButton) {
        guard let number = sender.identifier?.rawValue else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(number, forType: .string)
        sender.title = "Скопировано ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { sender.title = "Скопировать номер" }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

/// A bank card drawn like the real thing: Visa blue, Mastercard dark with its two circles.
final class CardView: NSView {
    private let brand: String, number: String, holder: String

    init(brand: String, number: String, holder: String) {
        self.brand = brand
        self.number = number
        self.holder = holder
        super.init(frame: NSRect(x: 0, y: 0, width: 330, height: 208))
        widthAnchor.constraint(equalToConstant: 330).isActive = true
        heightAnchor.constraint(equalToConstant: 208).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 4, dy: 0).divided(atDistance: bounds.height - 10, from: .minYEdge).slice.offsetBy(dx: 0, dy: 2)
        let visa = brand == "visa"
        let shape = NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        NSColor.black.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        let bg = visa ? NSGradient(starting: NSColor(srgbRed: 26 / 255, green: 31 / 255, blue: 113 / 255, alpha: 1),
                                   ending: NSColor(srgbRed: 48 / 255, green: 86 / 255, blue: 196 / 255, alpha: 1))!
            : NSGradient(starting: NSColor(white: 0.16, alpha: 1), ending: NSColor(white: 0.07, alpha: 1))!
        bg.draw(in: shape, angle: 35)
        NSGradient(starting: NSColor.white.withAlphaComponent(0.13), ending: NSColor.white.withAlphaComponent(0))!
            .draw(in: shape, angle: 90)

        // chip
        let chipRect = NSRect(x: r.minX + 24, y: r.minY + 58, width: 44, height: 34)
        NSGradient(starting: NSColor(srgbRed: 236 / 255, green: 205 / 255, blue: 130 / 255, alpha: 1),
                   ending: NSColor(srgbRed: 196 / 255, green: 158 / 255, blue: 80 / 255, alpha: 1))!
            .draw(in: NSBezierPath(roundedRect: chipRect, xRadius: 6, yRadius: 6), angle: 90)
        NSColor(srgbRed: 150 / 255, green: 115 / 255, blue: 50 / 255, alpha: 0.55).setStroke()
        let chipLines = NSBezierPath()
        chipLines.move(to: NSPoint(x: chipRect.minX, y: chipRect.midY))
        chipLines.line(to: NSPoint(x: chipRect.maxX, y: chipRect.midY))
        chipLines.move(to: NSPoint(x: chipRect.midX, y: chipRect.minY))
        chipLines.line(to: NSPoint(x: chipRect.midX, y: chipRect.maxY))
        chipLines.lineWidth = 1
        chipLines.stroke()

        // brand mark
        if visa {
            let font = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 34, weight: .heavy), toHaveTrait: .italicFontMask)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .kern: 1]
            let s = ("VISA" as NSString).size(withAttributes: attrs)
            ("VISA" as NSString).draw(at: NSPoint(x: r.maxX - 20 - s.width, y: r.minY + 14), withAttributes: attrs)
        } else {
            let c = NSPoint(x: r.maxX - 58, y: r.minY + 36)
            NSColor(srgbRed: 235 / 255, green: 0, blue: 27 / 255, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 20, y: c.y - 20, width: 40, height: 40)).fill()
            NSColor(srgbRed: 247 / 255, green: 158 / 255, blue: 27 / 255, alpha: 0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x + 4, y: c.y - 20, width: 40, height: 40)).fill()
        }

        let grouped = stride(from: 0, to: number.count, by: 4).map { i -> String in
            let start = number.index(number.startIndex, offsetBy: i)
            return String(number[start..<(number.index(start, offsetBy: 4, limitedBy: number.endIndex) ?? number.endIndex)])
        }.joined(separator: " ")
        (grouped as NSString).draw(at: NSPoint(x: r.minX + 24, y: r.minY + 112), withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .regular), .kern: 0.5,
            .foregroundColor: NSColor.white.withAlphaComponent(0.95),
        ])
        (holder as NSString).draw(at: NSPoint(x: r.minX + 24, y: r.maxY - 42), withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold), .kern: 1.6,
            .foregroundColor: NSColor.white.withAlphaComponent(0.8),
        ])
    }
}

/// Small violet coffee cup for the menu item.
func coffeeIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
        let c = DonateWindow.accent
        let s: CGFloat = 0.5  // drawn on a 32 grid
        let cup = NSBezierPath()
        cup.move(to: NSPoint(x: 6 * s, y: 14 * s))
        cup.line(to: NSPoint(x: 22 * s, y: 14 * s))
        cup.line(to: NSPoint(x: 20.6 * s, y: 25 * s))
        cup.curve(to: NSPoint(x: 17.2 * s, y: 28 * s), controlPoint1: NSPoint(x: 20.4 * s, y: 27 * s), controlPoint2: NSPoint(x: 19 * s, y: 28 * s))
        cup.line(to: NSPoint(x: 10.8 * s, y: 28 * s))
        cup.curve(to: NSPoint(x: 7.4 * s, y: 25 * s), controlPoint1: NSPoint(x: 9 * s, y: 28 * s), controlPoint2: NSPoint(x: 7.6 * s, y: 27 * s))
        cup.close()
        c.setFill()
        cup.fill()
        c.setStroke()
        let handle = NSBezierPath()
        handle.appendArc(withCenter: NSPoint(x: 23 * s, y: 20 * s), radius: 4 * s, startAngle: -90, endAngle: 90)
        handle.lineWidth = 2.4 * s
        handle.lineCapStyle = .round
        handle.stroke()
        for x: CGFloat in [10.5, 14, 17.5] {  // steam
            let steam = NSBezierPath()
            steam.move(to: NSPoint(x: x * s, y: 11.5 * s))
            steam.curve(to: NSPoint(x: x * s, y: 4.5 * s), controlPoint1: NSPoint(x: (x - 2) * s, y: 9 * s),
                        controlPoint2: NSPoint(x: (x + 2) * s, y: 7 * s))
            steam.lineWidth = 1.7 * s
            steam.lineCapStyle = .round
            steam.stroke()
        }
        return true
    }
    return image
}

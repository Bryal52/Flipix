import Foundation

/// A modifier key tapped on its own: Option, Shift, Control or Command, either side or just one.
struct Gesture: Equatable {
    enum Key: String, CaseIterable { case off, option, shift, control, command }
    enum Side: String, CaseIterable { case any, left, right }

    var key: Key
    var side: Side
    var double: Bool

    static let off = Gesture(key: .off, side: .any, double: false)

    /// Hardware key codes of the modifier: left first, right second.
    var keyCodes: [UInt16] {
        switch key {
        case .off: return []
        case .option: return side == .left ? [58] : side == .right ? [61] : [58, 61]
        case .shift: return side == .left ? [56] : side == .right ? [60] : [56, 60]
        case .control: return side == .left ? [59] : side == .right ? [62] : [59, 62]
        case .command: return side == .left ? [55] : side == .right ? [54] : [55, 54]
        }
    }

    var title: String {
        guard key != .off else { return "выключено" }
        let name = ["option": "⌥ Option", "shift": "⇧ Shift", "control": "⌃ Control", "command": "⌘ Command"][key.rawValue]!
        let sideName = side == .left ? "левый " : side == .right ? "правый " : ""
        return (double ? "дважды " : "") + sideName + name
    }
}

/// A preference kept in memory, so reading it on every key press costs nothing; a change is saved at once.
@propertyWrapper struct Saved<Value: Equatable> {
    private let key: String
    private var value: Value

    init(wrappedValue: Value, _ key: String) {
        self.key = key
        value = UserDefaults.standard.object(forKey: key) as? Value ?? wrappedValue
    }

    var wrappedValue: Value {
        get { value }
        set {
            guard newValue != value else { return }
            value = newValue
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }
}

/// All preferences, stored in the app's own defaults (com.umid.flipix).
final class Settings {
    static let shared = Settings()

    var convertGesture = Settings.load("convert", Gesture(key: .option, side: .any, double: true)) {
        didSet { Settings.save(convertGesture, "convert") }
    }
    var switchGesture = Settings.load("switch", .off) { didSet { Settings.save(switchGesture, "switch") } }
    var caseGesture = Settings.load("case", .off) { didSet { Settings.save(caseGesture, "case") } }

    @Saved("enabled") var enabled = true
    @Saved("autoConvert") var autoConvert = false
    @Saved("learnFromUndo") var learnFromUndo = true
    @Saved("wholePhrase") var wholePhrase = false
    @Saved("smartSelection") var smartSelection = false
    @Saved("perAppLayout") var perAppLayout = false
    /// Menu bar icon: "mark" (Flipix), "flagMono" (white flag of the layout), "flagColor" (emoji flag).
    @Saved("menuIcon") var menuIcon = "mark"
    @Saved("ruSwitcherAsked") var ruSwitcherAsked = false

    @Saved("layout1") var firstLayoutID = ""
    @Saved("layout2") var secondLayoutID = ""

    @Saved("excludedApps") var excludedApps: [String] = []
    @Saved("neverWords") var neverWords: [String] = []
    @Saved("alwaysWords") var alwaysWords: [String] = []
    @Saved("appLayouts") var appLayouts: [String: String] = [:]

    private static func load(_ name: String, _ fallback: Gesture) -> Gesture {
        let d = UserDefaults.standard
        guard let key = d.string(forKey: name + ".key").flatMap(Gesture.Key.init) else { return fallback }
        return Gesture(key: key, side: d.string(forKey: name + ".side").flatMap(Gesture.Side.init) ?? .any,
                       double: d.bool(forKey: name + ".double"))
    }

    private static func save(_ g: Gesture, _ name: String) {
        let d = UserDefaults.standard
        d.set(g.key.rawValue, forKey: name + ".key")
        d.set(g.side.rawValue, forKey: name + ".side")
        d.set(g.double, forKey: name + ".double")
    }
}

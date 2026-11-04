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

/// All preferences, stored in the app's own defaults (com.umid.flipix).
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    private func gesture(_ name: String, _ fallback: Gesture) -> Gesture {
        guard let key = d.string(forKey: name + ".key").flatMap(Gesture.Key.init) else { return fallback }
        return Gesture(key: key, side: d.string(forKey: name + ".side").flatMap(Gesture.Side.init) ?? .any,
                       double: d.bool(forKey: name + ".double"))
    }

    private func setGesture(_ g: Gesture, _ name: String) {
        d.set(g.key.rawValue, forKey: name + ".key")
        d.set(g.side.rawValue, forKey: name + ".side")
        d.set(g.double, forKey: name + ".double")
    }

    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        d.object(forKey: key) == nil ? fallback : d.bool(forKey: key)
    }

    var convertGesture: Gesture {
        get { gesture("convert", Gesture(key: .option, side: .any, double: true)) }
        set { setGesture(newValue, "convert") }
    }
    var switchGesture: Gesture {
        get { gesture("switch", .off) }
        set { setGesture(newValue, "switch") }
    }
    var caseGesture: Gesture {
        get { gesture("case", .off) }
        set { setGesture(newValue, "case") }
    }

    var enabled: Bool { get { bool("enabled", true) } set { d.set(newValue, forKey: "enabled") } }
    var autoConvert: Bool { get { bool("autoConvert", false) } set { d.set(newValue, forKey: "autoConvert") } }
    var learnFromUndo: Bool { get { bool("learnFromUndo", true) } set { d.set(newValue, forKey: "learnFromUndo") } }
    var wholePhrase: Bool { get { bool("wholePhrase", false) } set { d.set(newValue, forKey: "wholePhrase") } }
    var smartSelection: Bool { get { bool("smartSelection", false) } set { d.set(newValue, forKey: "smartSelection") } }
    var perAppLayout: Bool { get { bool("perAppLayout", false) } set { d.set(newValue, forKey: "perAppLayout") } }
    /// Menu bar icon: "mark" (Flipix), "flagMono" (white flag of the layout), "flagColor" (emoji flag).
    var menuIcon: String { get { d.string(forKey: "menuIcon") ?? "mark" } set { d.set(newValue, forKey: "menuIcon") } }
    var ruSwitcherAsked: Bool { get { bool("ruSwitcherAsked", false) } set { d.set(newValue, forKey: "ruSwitcherAsked") } }

    var firstLayoutID: String { get { d.string(forKey: "layout1") ?? "" } set { d.set(newValue, forKey: "layout1") } }
    var secondLayoutID: String { get { d.string(forKey: "layout2") ?? "" } set { d.set(newValue, forKey: "layout2") } }

    var excludedApps: [String] { get { d.stringArray(forKey: "excludedApps") ?? [] } set { d.set(newValue, forKey: "excludedApps") } }
    var neverWords: [String] { get { d.stringArray(forKey: "neverWords") ?? [] } set { d.set(newValue, forKey: "neverWords") } }
    var alwaysWords: [String] { get { d.stringArray(forKey: "alwaysWords") ?? [] } set { d.set(newValue, forKey: "alwaysWords") } }
    var appLayouts: [String: String] {
        get { d.dictionary(forKey: "appLayouts") as? [String: String] ?? [:] }
        set { d.set(newValue, forKey: "appLayouts") }
    }
}

import Foundation
import CoreGraphics

/// How a grab-anywhere drag is armed. This is *activation* (input config), not a mode —
/// it decides whether Flingdows takes over a drag, independent of what the physics then does.
enum FlingModifier: String, CaseIterable {
    case off
    case shift           // ⇧
    case option          // ⌥
    case control         // ⌃
    case shiftCommand    // ⇧⌘
    case controlOption   // ⌃⌥
    case commandOption   // ⌘⌥

    var label: String {
        switch self {
        case .off:           return "Off (title bar only)"
        case .shift:         return "\u{21E7} Shift"
        case .option:        return "\u{2325} Option"
        case .control:       return "\u{2303} Control"
        case .shiftCommand:  return "\u{21E7}\u{2318} Shift-Command"
        case .controlOption: return "\u{2303}\u{2325} Control-Option"
        case .commandOption: return "\u{2318}\u{2325} Command-Option"
        }
    }

    /// Every flag that must be present for grab-anywhere to arm. A chord requires all of
    /// its bits, so two-key combos almost never collide with an app's own drag gestures —
    /// single-modifier drags (⌥-select, etc.) pass straight through untouched.
    var requiredFlags: CGEventFlags? {
        switch self {
        case .off:           return nil
        case .shift:         return .maskShift
        case .option:        return .maskAlternate
        case .control:       return .maskControl
        case .shiftCommand:  return [.maskShift, .maskCommand]
        case .controlOption: return [.maskControl, .maskAlternate]
        case .commandOption: return [.maskCommand, .maskAlternate]
        }
    }
}

class Settings {
    static let shared = Settings()

    struct Param {
        let key: String
        let label: String
        let min: Double
        let max: Double
        let defaultValue: Double
    }

    // Exposed parameters
    static let flingStrength = Param(key: "flingStrength", label: "Fling Strength", min: 0.3, max: 3.0, defaultValue: 1.0)
    static let friction      = Param(key: "friction",      label: "Friction",       min: 0.5, max: 8.0, defaultValue: 2.5)
    static let edgeStiffness = Param(key: "edgeStiffness", label: "Edge Stiffness", min: 50,  max: 800, defaultValue: 300)
    static let elasticity    = Param(key: "elasticity",    label: "Elasticity",     min: 0.0, max: 1.0, defaultValue: 0.5)

    static let all: [Param] = [flingStrength, friction, edgeStiffness, elasticity]

    private init() {}

    // Grab-anywhere activation chord. Defaults to ⇧⌘ — a two-key combo no app binds to a
    // mouse drag, so single-modifier app gestures (⌥-block-select, etc.) keep working.
    private let grabModifierKey = "grabModifier"
    var grabModifier: FlingModifier {
        get { FlingModifier(rawValue: UserDefaults.standard.string(forKey: grabModifierKey) ?? "") ?? .shiftCommand }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: grabModifierKey) }
    }

    func value(for param: Param) -> Double {
        let ud = UserDefaults.standard
        return ud.object(forKey: param.key) != nil ? ud.double(forKey: param.key) : param.defaultValue
    }

    func set(_ value: Double, for param: Param) {
        UserDefaults.standard.set(value, forKey: param.key)
    }

    func reset() {
        for p in Settings.all {
            UserDefaults.standard.removeObject(forKey: p.key)
        }
    }

    // Convenience accessors for the physics engine
    var flingStrength: CGFloat { CGFloat(value(for: Settings.flingStrength)) }
    var friction: CGFloat      { CGFloat(value(for: Settings.friction)) }
    var edgeStiffness: CGFloat { CGFloat(value(for: Settings.edgeStiffness)) }

    /// Elasticity 0..1 maps to spring damping: 1.0 = low damping (bouncy), 0.0 = high damping (no overshoot)
    var springDamping: CGFloat {
        let e = CGFloat(value(for: Settings.elasticity))
        // Map elasticity 0..1 to damping 40..5 (inverted: more elastic = less damping)
        return 40.0 - e * 35.0
    }
}

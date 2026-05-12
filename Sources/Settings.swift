import Foundation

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

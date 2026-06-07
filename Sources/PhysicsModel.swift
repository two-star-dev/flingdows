import Cocoa

struct PhysicsState {
    var position: CGPoint
    var velocity: CGPoint
}

struct PhysicsParameters {
    let friction: CGFloat
    let edgeStiffness: CGFloat
    let springDamping: CGFloat
}

enum PhysicsModel {
    /// `offscreenAllowance` is the fraction of the window allowed to slide past a screen edge
    /// before the elastic edge force kicks in — a "give" zone so flings overshoot loosely
    /// instead of bouncing the instant any pixel leaves the screen. The spring still pulls
    /// toward the screen edge, so the window's resting equilibrium stays on-screen.
    static func step(
        state: PhysicsState,
        size: CGSize,
        bounds: CGRect,
        dt: CGFloat,
        parameters: PhysicsParameters,
        offscreenAllowance: CGFloat = 0
    ) -> PhysicsState {
        var next = state
        var fx = -parameters.friction * next.velocity.x
        var fy = -parameters.friction * next.velocity.y

        let allowX = size.width * offscreenAllowance
        let allowY = size.height * offscreenAllowance

        applySpring(edge: bounds.minX, pos: next.position.x, isMin: true, allowance: allowX, f: &fx, vel: next.velocity.x, parameters: parameters)
        applySpring(edge: bounds.maxX, pos: next.position.x + size.width, isMin: false, allowance: allowX, f: &fx, vel: next.velocity.x, parameters: parameters)
        applySpring(edge: bounds.minY, pos: next.position.y, isMin: true, allowance: allowY, f: &fy, vel: next.velocity.y, parameters: parameters)
        applySpring(edge: bounds.maxY, pos: next.position.y + size.height, isMin: false, allowance: allowY, f: &fy, vel: next.velocity.y, parameters: parameters)

        next.velocity.x += fx * dt
        next.velocity.y += fy * dt
        next.position.x += next.velocity.x * dt
        next.position.y += next.velocity.y * dt
        return next
    }

    private static func applySpring(
        edge: CGFloat,
        pos: CGFloat,
        isMin: Bool,
        allowance: CGFloat,
        f: inout CGFloat,
        vel: CGFloat,
        parameters: PhysicsParameters
    ) {
        if isMin {
            guard pos < edge - allowance else { return }
            f += parameters.edgeStiffness * (edge - pos) - parameters.springDamping * vel
        } else {
            guard pos > edge + allowance else { return }
            f += -(parameters.edgeStiffness * (pos - edge)) - parameters.springDamping * vel
        }
    }
}

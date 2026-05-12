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
    static func step(
        state: PhysicsState,
        size: CGSize,
        bounds: CGRect,
        dt: CGFloat,
        parameters: PhysicsParameters
    ) -> PhysicsState {
        var next = state
        var fx = -parameters.friction * next.velocity.x
        var fy = -parameters.friction * next.velocity.y

        applySpring(edge: bounds.minX, pos: next.position.x, isMin: true, f: &fx, vel: next.velocity.x, parameters: parameters)
        applySpring(edge: bounds.maxX, pos: next.position.x + size.width, isMin: false, f: &fx, vel: next.velocity.x, parameters: parameters)
        applySpring(edge: bounds.minY, pos: next.position.y, isMin: true, f: &fy, vel: next.velocity.y, parameters: parameters)
        applySpring(edge: bounds.maxY, pos: next.position.y + size.height, isMin: false, f: &fy, vel: next.velocity.y, parameters: parameters)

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
        f: inout CGFloat,
        vel: CGFloat,
        parameters: PhysicsParameters
    ) {
        if isMin {
            guard pos < edge else { return }
            f += parameters.edgeStiffness * (edge - pos) - parameters.springDamping * vel
        } else {
            guard pos > edge else { return }
            f += -(parameters.edgeStiffness * (pos - edge)) - parameters.springDamping * vel
        }
    }
}

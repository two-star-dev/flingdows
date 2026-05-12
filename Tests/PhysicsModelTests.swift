import Cocoa

@main
struct PhysicsModelTests {
    static func main() {
        let params = PhysicsParameters(friction: 2.5, edgeStiffness: 300, springDamping: 20)
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 200, height: 100)

        let outsideRight = PhysicsState(position: CGPoint(x: 850, y: 100), velocity: CGPoint(x: 500, y: 0))
        let rightStep = PhysicsModel.step(state: outsideRight, size: size, bounds: bounds, dt: 1.0 / 60.0, parameters: params)
        precondition(rightStep.velocity.x < outsideRight.velocity.x)

        let outsideLeft = PhysicsState(position: CGPoint(x: -50, y: 100), velocity: CGPoint(x: -500, y: 0))
        let leftStep = PhysicsModel.step(state: outsideLeft, size: size, bounds: bounds, dt: 1.0 / 60.0, parameters: params)
        precondition(leftStep.velocity.x > outsideLeft.velocity.x)

        let inside = PhysicsState(position: CGPoint(x: 400, y: 300), velocity: CGPoint(x: 300, y: 0))
        let insideStep = PhysicsModel.step(state: inside, size: size, bounds: bounds, dt: 1.0 / 60.0, parameters: params)
        precondition(insideStep.velocity.x < inside.velocity.x)
        precondition(insideStep.position.x > inside.position.x)

        print("PhysicsModelTests passed")
    }
}

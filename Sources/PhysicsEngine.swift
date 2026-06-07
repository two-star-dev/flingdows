import Cocoa

class PhysicsEngine {
    private var window: AXUIElement?
    private var position: CGPoint = .zero
    private var velocity: CGPoint = .zero
    private var windowSize: CGSize = .zero
    private(set) var windowID: CGWindowID = 0

    private var timer: DispatchSourceTimer?
    private var lastTime: TimeInterval = 0
    private(set) var isRunning = false

    // Read live from Settings so sliders take effect immediately
    private var airResistance: CGFloat { Settings.shared.friction }
    private var springK: CGFloat { Settings.shared.edgeStiffness }
    private var springDamping: CGFloat { Settings.shared.springDamping }
    private let minSpeed: CGFloat = 3.0
    private let settleThreshold: CGFloat = 0.5
    private let offscreenAllowance: CGFloat = 1.0 / 3.0   // window may slide ⅓ off before the edge resists

    func fling(windowID: CGWindowID, window: AXUIElement, position: CGPoint, size: CGSize, velocity: CGPoint) {
        self.windowID = windowID
        self.window = window
        self.position = position
        self.velocity = velocity
        self.windowSize = size
        self.lastTime = CACurrentMediaTime()
        self.isRunning = true

        timer = DispatchSource.makeTimerSource(queue: .main)
        timer?.schedule(deadline: .now(), repeating: .milliseconds(8)) // ~120 Hz
        timer?.setEventHandler { [weak self] in self?.step() }
        timer?.resume()
    }

    func stop() {
        isRunning = false
        timer?.cancel()
        timer = nil
    }

    // MARK: - Physics step

    private func step() {
        guard isRunning else { return }

        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTime, 1.0 / 30.0)) // cap dt to avoid explosion
        lastTime = now
        guard dt > 0 else { return }

        let bounds = screenBounds()

        let parameters = PhysicsParameters(
            friction: airResistance,
            edgeStiffness: springK,
            springDamping: springDamping
        )
        let next = PhysicsModel.step(
            state: PhysicsState(position: position, velocity: velocity),
            size: windowSize,
            bounds: bounds,
            dt: dt,
            parameters: parameters,
            offscreenAllowance: offscreenAllowance
        )
        position = next.position
        velocity = next.velocity

        guard setWindowPosition(position) else { return }

        // --- Stop condition ---
        // Settle once the window is slow AND no longer past the ⅓ give-zone. Excluding the
        // give-zone keeps the overshoot apex (where speed momentarily hits ~0 while the window
        // is flung far off-screen) from prematurely ending the bounce. On settle we always
        // clamp fully on-screen so a window never comes to rest hanging off an edge.
        let speed = hypot(velocity.x, velocity.y)
        let allowX = windowSize.width * offscreenAllowance
        let allowY = windowSize.height * offscreenAllowance
        let beyondGiveZone =
            position.x < bounds.minX - allowX - settleThreshold
            || position.x + windowSize.width > bounds.maxX + allowX + settleThreshold
            || position.y < bounds.minY - allowY - settleThreshold
            || position.y + windowSize.height > bounds.maxY + allowY + settleThreshold

        if speed < minSpeed && !beyondGiveZone {
            position.x = max(bounds.minX, min(position.x, bounds.maxX - windowSize.width))
            position.y = max(bounds.minY, min(position.y, bounds.maxY - windowSize.height))
            _ = setWindowPosition(position)
            stop()
        }
    }

    // MARK: - Window position

    @discardableResult
    private func setWindowPosition(_ pos: CGPoint) -> Bool {
        guard let window = window else { return false }
        var p = pos
        guard let val = AXValueCreate(.cgPoint, &p) else { return false }
        let result = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, val)
        if result != .success {
            print("[Flingdows] AX move failed with error \(result.rawValue); stopping fling")
            stop()
            return false
        }
        return true
    }

    // MARK: - Screen bounds (AX coordinate system)

    /// Returns the visible bounds of the screen containing the window center,
    /// in the AX coordinate system (origin = top-left of main display).
    private func screenBounds() -> CGRect {
        let center = CGPoint(
            x: position.x + windowSize.width / 2,
            y: position.y + windowSize.height / 2
        )

        return CoordinateSpace.nearestVisibleAXRect(to: center, displays: NSScreen.displayFrames)
    }
}

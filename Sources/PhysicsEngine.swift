import Cocoa

class PhysicsEngine {
    private var window: AXUIElement?
    private var position: CGPoint = .zero
    private var velocity: CGPoint = .zero
    private var windowSize: CGSize = .zero

    private var timer: DispatchSourceTimer?
    private var lastTime: TimeInterval = 0
    private(set) var isRunning = false

    // Read live from Settings so sliders take effect immediately
    private var airResistance: CGFloat { Settings.shared.friction }
    private var springK: CGFloat { Settings.shared.edgeStiffness }
    private var springDamping: CGFloat { Settings.shared.springDamping }
    private let minSpeed: CGFloat = 3.0
    private let settleThreshold: CGFloat = 0.5

    func fling(window: AXUIElement, position: CGPoint, size: CGSize, velocity: CGPoint) {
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

        // --- Accumulate forces ---

        // Air resistance (always active)
        var fx: CGFloat = -airResistance * velocity.x
        var fy: CGFloat = -airResistance * velocity.y

        // Elastic spring at each screen edge
        applySpring(edge: bounds.minX, pos: position.x,
                     isMin: true, f: &fx, vel: velocity.x)
        applySpring(edge: bounds.maxX, pos: position.x + windowSize.width,
                     isMin: false, f: &fx, vel: velocity.x)
        applySpring(edge: bounds.minY, pos: position.y,
                     isMin: true, f: &fy, vel: velocity.y)
        applySpring(edge: bounds.maxY, pos: position.y + windowSize.height,
                     isMin: false, f: &fy, vel: velocity.y)

        // Semi-implicit Euler integration (velocity first, then position)
        velocity.x += fx * dt
        velocity.y += fy * dt
        position.x += velocity.x * dt
        position.y += velocity.y * dt

        setWindowPosition(position)

        // --- Stop condition ---
        let speed = hypot(velocity.x, velocity.y)
        let inBounds =
            position.x >= bounds.minX - settleThreshold
            && position.x + windowSize.width <= bounds.maxX + settleThreshold
            && position.y >= bounds.minY - settleThreshold
            && position.y + windowSize.height <= bounds.maxY + settleThreshold

        if speed < minSpeed && inBounds {
            // Snap to valid position and stop
            position.x = max(bounds.minX, min(position.x, bounds.maxX - windowSize.width))
            position.y = max(bounds.minY, min(position.y, bounds.maxY - windowSize.height))
            setWindowPosition(position)
            stop()
        }
    }

    // MARK: - Spring force

    /// Applies a spring-damper force when `pos` crosses `edge`.
    /// For min edges (left/top): activates when pos < edge.
    /// For max edges (right/bottom): activates when pos > edge.
    private func applySpring(edge: CGFloat, pos: CGFloat, isMin: Bool,
                             f: inout CGFloat, vel: CGFloat) {
        if isMin {
            guard pos < edge else { return }
            let overshoot = edge - pos
            f += springK * overshoot - springDamping * vel
        } else {
            guard pos > edge else { return }
            let overshoot = pos - edge
            f += -(springK * overshoot) - springDamping * vel
        }
    }

    // MARK: - Window position

    private func setWindowPosition(_ pos: CGPoint) {
        guard let window = window else { return }
        var p = pos
        guard let val = AXValueCreate(.cgPoint, &p) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, val)
    }

    // MARK: - Screen bounds (AX coordinate system)

    /// Returns the visible bounds of the screen containing the window center,
    /// in the AX coordinate system (origin = top-left of main display).
    private func screenBounds() -> CGRect {
        let center = CGPoint(
            x: position.x + windowSize.width / 2,
            y: position.y + windowSize.height / 2
        )

        let mainHeight = NSScreen.screens.first?.frame.height ?? 900

        var best: CGRect?
        var bestDist: CGFloat = .greatestFiniteMagnitude

        for screen in NSScreen.screens {
            let vf = screen.visibleFrame
            // Convert from NSScreen coords (bottom-left origin) to AX coords (top-left origin)
            let axRect = CGRect(
                x: vf.minX,
                y: mainHeight - vf.maxY,
                width: vf.width,
                height: vf.height
            )

            if axRect.contains(center) { return axRect }

            let dx = max(axRect.minX - center.x, 0, center.x - axRect.maxX)
            let dy = max(axRect.minY - center.y, 0, center.y - axRect.maxY)
            let d = hypot(dx, dy)
            if d < bestDist { bestDist = d; best = axRect }
        }

        return best ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
    }
}

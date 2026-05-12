import Cocoa
import ApplicationServices

class EventTap {
    var isEnabled = true

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activeEngines: [PhysicsEngine] = []

    // Drag tracking state — uses CGWindowList (always works) instead of AX (needs permissions)
    private var trackedWindowID: CGWindowID = 0
    private var trackedPID: pid_t = 0
    private var initialMousePos: CGPoint = .zero
    private var initialWindowPos: CGPoint = .zero
    private var samples: [(pos: CGPoint, time: TimeInterval)] = []

    // Polling timer for mouse position during drag
    private var pollTimer: DispatchSourceTimer?

    func start() {
        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, userInfo -> Unmanaged<CGEvent>? in
            let self_ = Unmanaged<EventTap>.fromOpaque(userInfo!).takeUnretainedValue()
            self_.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        var port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        )

        if port == nil {
            print("[Flingdows] HID tap failed, trying session tap...")
            port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .listenOnly,
                eventsOfInterest: mask,
                callback: callback,
                userInfo: selfPtr
            )
        }

        guard let port = port else {
            print("[Flingdows] ERROR: Could not create event tap.")
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Event Tap Failed"
                alert.informativeText = "Flingdows could not install its event listener.\n\nMake sure accessibility is enabled in System Settings > Privacy & Security > Accessibility.\n\nYou may need to remove and re-add Flingdows, then relaunch."
                alert.alertStyle = .critical
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
            return
        }

        tap = port
        runLoopSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        print("[Flingdows] Event tap installed. AXIsProcessTrusted=\(AXIsProcessTrusted())")
    }

    // MARK: - Event routing

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = tap {
                CGEvent.tapEnable(tap: tap, enable: true)
                print("[Flingdows] Re-enabled event tap.")
            }
            return
        }
        guard isEnabled else { return }

        switch type {
        case .leftMouseDown:    mouseDown(event)
        case .leftMouseUp:      mouseUp(event)
        default: break
        }
    }

    // MARK: - Mouse handlers

    private func mouseDown(_ event: CGEvent) {
        // Clean up finished engines but let active ones keep running
        activeEngines.removeAll { !$0.isRunning }
        stopPolling()

        trackedWindowID = 0
        trackedPID = 0
        samples = []

        let mouse = currentMouseLocation()
        initialMousePos = mouse

        // Find window under cursor using CGWindowList (always works, no AX needed)
        guard let (windowID, pid, frame) = windowInfoUnderMouse(mouse) else {
            print("[Flingdows] mouseDown: no window under cursor")
            return
        }

        trackedWindowID = windowID
        trackedPID = pid
        initialWindowPos = frame.origin
        print("[Flingdows] mouseDown: tracking windowID=\(windowID) pid=\(pid) at (\(Int(frame.origin.x)), \(Int(frame.origin.y)))")

        startPolling()
    }

    private func mouseUp(_ event: CGEvent) {
        stopPolling()

        guard trackedWindowID != 0 else { return }

        let windowID = trackedWindowID
        let pid = trackedPID
        trackedWindowID = 0
        trackedPID = 0

        // Get current window position from CGWindowList
        guard let currentFrame = frameForWindow(windowID) else {
            print("[Flingdows] mouseUp: can't find window \(windowID)")
            return
        }

        let finalPos = currentFrame.origin
        let mouseUp = currentMouseLocation()
        let mouseDelta = CGPoint(x: mouseUp.x - initialMousePos.x, y: mouseUp.y - initialMousePos.y)
        let windowDelta = CGPoint(x: finalPos.x - initialWindowPos.x, y: finalPos.y - initialWindowPos.y)

        let mouseDist = hypot(mouseDelta.x, mouseDelta.y)
        let windowDist = hypot(windowDelta.x, windowDelta.y)

        print("[Flingdows] mouseUp: mouseDist=\(Int(mouseDist)) windowDist=\(Int(windowDist)) samples=\(samples.count)")

        if mouseDist < 10 || windowDist < 5 {
            print("[Flingdows] Not a drag (too small)")
            return
        }

        let drift = hypot(mouseDelta.x - windowDelta.x, mouseDelta.y - windowDelta.y)
        if drift > max(mouseDist * 0.5, 40) {
            print("[Flingdows] Not a window drag (drift=\(Int(drift)))")
            return
        }

        let rawVel = computeVelocity()
        let strength = Settings.shared.flingStrength
        let vel = CGPoint(x: rawVel.x * strength, y: rawVel.y * strength)
        let speed = hypot(vel.x, vel.y)

        if speed < 80 {
            print("[Flingdows] Release too slow (speed=\(Int(speed)))")
            return
        }

        // Now we need an AXUIElement to move the window. Try multiple methods.
        guard let axWindow = resolveAXWindow(pid: pid, windowID: windowID, frame: currentFrame) else {
            print("[Flingdows] Could not get AX handle — cannot fling (is accessibility enabled?)")
            return
        }

        print("[Flingdows] FLING! velocity=(\(Int(vel.x)), \(Int(vel.y))) speed=\(Int(speed))")
        let engine = PhysicsEngine()
        engine.fling(window: axWindow, position: finalPos, size: currentFrame.size, velocity: vel)
        activeEngines.append(engine)
    }

    // MARK: - Polling

    private func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(8))
        timer.setEventHandler { [weak self] in self?.pollSample() }
        timer.resume()
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func pollSample() {
        let mouse = currentMouseLocation()
        let now = ProcessInfo.processInfo.systemUptime
        samples.append((pos: mouse, time: now))
        if samples.count > 15 { samples.removeFirst() }
    }

    private func currentMouseLocation() -> CGPoint {
        let ns = NSEvent.mouseLocation
        let mainHeight = NSScreen.screens.first?.frame.height ?? 900
        return CGPoint(x: ns.x, y: mainHeight - ns.y)
    }

    // MARK: - Velocity

    private func computeVelocity() -> CGPoint {
        let recent = Array(samples.suffix(6))
        guard recent.count >= 2,
              let first = recent.first,
              let last = recent.last else { return .zero }

        let dt = last.time - first.time
        guard dt > 0.005 else { return .zero }

        return CGPoint(
            x: (last.pos.x - first.pos.x) / dt,
            y: (last.pos.y - first.pos.y) / dt
        )
    }

    // MARK: - CGWindowList helpers

    /// Find the window under the mouse. Returns (windowID, pid, frame) or nil.
    private func windowInfoUnderMouse(_ mouse: CGPoint) -> (CGWindowID, pid_t, CGRect)? {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let myPID = ProcessInfo.processInfo.processIdentifier

        for info in infoList {
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"], let y = boundsDict["Y"],
                  let w = boundsDict["Width"], let h = boundsDict["Height"],
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = info[kCGWindowNumber as String] as? CGWindowID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer >= 0, layer <= 8,  // normal + some system windows
                  w > 50, h > 50           // skip tiny UI elements (toolbars, popups)
            else { continue }

            let frame = CGRect(x: x, y: y, width: w, height: h)
            guard frame.contains(mouse) else { continue }
            if pid == myPID { continue }

            let name = info[kCGWindowOwnerName as String] as? String ?? "?"
            print("[Flingdows] Found: \(name) windowID=\(windowID) pid=\(pid)")
            return (windowID, pid, frame)
        }
        return nil
    }

    /// Get the current frame of a window by its CGWindowID.
    private func frameForWindow(_ windowID: CGWindowID) -> CGRect? {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionIncludingWindow], windowID
        ) as? [[String: Any]], let info = infoList.first,
              let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
              let x = boundsDict["X"], let y = boundsDict["Y"],
              let w = boundsDict["Width"], let h = boundsDict["Height"]
        else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    // MARK: - AX resolution (only needed for moving)

    /// Try every method we have to get a movable AXUIElement for the target window.
    private func resolveAXWindow(pid: pid_t, windowID: CGWindowID, frame: CGRect) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)

        // Method 1: Focused window of the target app
        if let win = axAttribute(appElement, kAXFocusedWindowAttribute) as! AXUIElement? {
            print("[Flingdows] AX: got focused window for pid=\(pid)")
            return win
        }

        // Method 2: Main window of the target app
        if let win = axAttribute(appElement, kAXMainWindowAttribute) as! AXUIElement? {
            print("[Flingdows] AX: got main window for pid=\(pid)")
            return win
        }

        // Method 3: Enumerate windows, match by position
        if let axWindows = axAttribute(appElement, kAXWindowsAttribute) as? [AXUIElement] {
            // Try matching by position
            for axWin in axWindows {
                if let pos = axPosition(axWin) {
                    if abs(pos.x - frame.origin.x) < 10 && abs(pos.y - frame.origin.y) < 10 {
                        print("[Flingdows] AX: matched window by position")
                        return axWin
                    }
                }
            }
            // Fall back to first window that has a position attribute (is movable)
            for axWin in axWindows {
                if axPosition(axWin) != nil {
                    print("[Flingdows] AX: using first movable window from list (\(axWindows.count) windows)")
                    return axWin
                }
            }
        }

        // Method 4: Use the frontmost app (by mouseUp time, the clicked app should be frontmost)
        if let frontApp = NSWorkspace.shared.frontmostApplication, frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let frontElement = AXUIElementCreateApplication(frontApp.processIdentifier)
            if let win = axAttribute(frontElement, kAXFocusedWindowAttribute) as! AXUIElement? {
                print("[Flingdows] AX: got focused window from frontmost app (\(frontApp.localizedName ?? "?"))")
                return win
            }
            if let win = axAttribute(frontElement, kAXMainWindowAttribute) as! AXUIElement? {
                print("[Flingdows] AX: got main window from frontmost app (\(frontApp.localizedName ?? "?"))")
                return win
            }
        }

        // Method 5: Element at mouse position, walk up to window
        let mouse = currentMouseLocation()
        if let win = axWindowAtPosition(Float(mouse.x), Float(mouse.y)) {
            print("[Flingdows] AX: found window via element-at-mouse-position")
            return win
        }

        // Method 6: Element at window center, walk up to window
        if let win = axWindowAtPosition(Float(frame.midX), Float(frame.midY)) {
            print("[Flingdows] AX: found window via element-at-window-center")
            return win
        }

        // Log what we know for debugging
        var roleVal: AnyObject?
        AXUIElementCopyAttributeValue(appElement, kAXRoleAttribute as CFString, &roleVal)
        let role = (roleVal as? String) ?? "nil"
        print("[Flingdows] AX: all methods failed for pid=\(pid) appRole=\(role)")
        return nil
    }

    // MARK: - AX utility helpers

    private func axAttribute(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if result != .success {
            print("[Flingdows] AX: \(attribute) failed with error \(result.rawValue)")
        }
        return result == .success ? value : nil
    }

    private func axPosition(_ element: AXUIElement) -> CGPoint? {
        guard let val = axAttribute(element, kAXPositionAttribute) else { return nil }
        var pt = CGPoint.zero
        AXValueGetValue(val as! AXValue, .cgPoint, &pt)
        return pt
    }

    private func axWindowAtPosition(_ x: Float, _ y: Float) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, x, y, &element) == .success,
              let el = element else { return nil }

        // Walk up to find a window
        var current = el
        for _ in 0..<15 {
            var role: AnyObject?
            AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &role)
            let roleStr = (role as? String) ?? ""
            if roleStr == kAXWindowRole || roleStr == "AXSheet" {
                return current
            }
            var parent: AnyObject?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success
            else { break }
            current = (parent as! AXUIElement)
        }
        return nil
    }
}

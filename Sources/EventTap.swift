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
    private let snapPreview = SnapPreviewController()
    private var snapTracker = SnapTracker()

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
        snapTracker.reset()
        snapPreview.hide()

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
        stopEngines(for: windowID)
        print("[Flingdows] mouseDown: tracking windowID=\(windowID) pid=\(pid) at (\(Int(frame.origin.x)), \(Int(frame.origin.y)))")

        startPolling()
    }

    private func mouseUp(_ event: CGEvent) {
        stopPolling()

        guard trackedWindowID != 0 else {
            clearSnapPreview()
            return
        }

        let windowID = trackedWindowID
        let pid = trackedPID
        trackedWindowID = 0
        trackedPID = 0

        // Get current window position from CGWindowList
        guard let currentFrame = frameForWindow(windowID) else {
            print("[Flingdows] mouseUp: can't find window \(windowID)")
            clearSnapPreview()
            return
        }

        let releaseSnap = snapDetection(for: currentFrame, timestamp: ProcessInfo.processInfo.systemUptime)
        clearSnapPreview()

        if let releaseSnap, releaseSnap.isArmed {
            guard let axWindow = resolveAXWindow(pid: pid, windowID: windowID, frame: currentFrame) else {
                print("[Flingdows] Could not get AX handle — cannot snap (is accessibility enabled?)")
                return
            }

            print("[Flingdows] SNAP \(releaseSnap.target.zone) to \(releaseSnap.target.rect)")
            _ = setWindowFrame(releaseSnap.target.rect, window: axWindow)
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
        engine.fling(windowID: windowID, window: axWindow, position: finalPos, size: currentFrame.size, velocity: vel)
        activeEngines.append(engine)
    }

    private func stopEngines(for windowID: CGWindowID) {
        for engine in activeEngines where engine.windowID == windowID {
            engine.stop()
        }
        activeEngines.removeAll { !$0.isRunning }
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
        updateSnapPreview(timestamp: now)
    }

    private func currentMouseLocation() -> CGPoint {
        let ns = NSEvent.mouseLocation
        return CoordinateSpace.appKitMouseToAX(ns, displays: NSScreen.displayFrames)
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

    // MARK: - Snap preview

    private func updateSnapPreview(timestamp: TimeInterval) {
        guard trackedWindowID != 0,
              let frame = frameForWindow(trackedWindowID),
              let detection = snapDetection(for: frame, timestamp: timestamp)
        else {
            clearSnapPreview()
            return
        }

        snapPreview.show(target: detection.target, progress: detection.progress)
    }

    private func snapDetection(for frame: CGRect, timestamp: TimeInterval) -> SnapDetection? {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let bounds = CoordinateSpace.nearestVisibleAXRect(to: center, displays: NSScreen.displayFrames)
        return snapTracker.update(windowFrame: frame, displayBounds: bounds, timestamp: timestamp)
    }

    private func clearSnapPreview() {
        snapTracker.reset()
        snapPreview.hide()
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

        let focusedWindow = axElementAttribute(appElement, kAXFocusedWindowAttribute)
        let mainWindow = axElementAttribute(appElement, kAXMainWindowAttribute)

        // Method 1: enumerate target app windows and match the CGWindow frame.
        if let axWindows = axElementArrayAttribute(appElement, kAXWindowsAttribute) {
            let candidates = axWindows.map { axWin in
                AXWindowCandidate(
                    element: axWin,
                    position: axPosition(axWin),
                    size: axSize(axWin),
                    isFocused: focusedWindow.map { CFEqual(axWin, $0) } ?? false,
                    isMain: mainWindow.map { CFEqual(axWin, $0) } ?? false
                )
            }

            if let candidate = WindowIdentity.bestCandidate(candidates, targetFrame: frame) {
                print("[Flingdows] AX: matched dragged window by frame windowID=\(windowID)")
                return candidate.element
            }
        }

        // Method 2: focused/main windows are acceptable only if their frame still matches the dragged CG window.
        for (label, win) in [("focused", focusedWindow), ("main", mainWindow)] {
            guard let win else { continue }
            let score = WindowIdentity.frameScore(
                candidatePosition: axPosition(win),
                candidateSize: axSize(win),
                targetFrame: frame
            )
            if score <= 24 {
                print("[Flingdows] AX: matched \(label) window by frame score=\(Int(score))")
                return win
            }
        }

        // Method 3: Element at mouse position, walk up to a window owned by the same process.
        let mouse = currentMouseLocation()
        if let win = axWindowAtPosition(Float(mouse.x), Float(mouse.y), pid: pid) {
            print("[Flingdows] AX: found window via element-at-mouse-position")
            return win
        }

        // Method 4: Element at window center, walk up to a window owned by the same process.
        if let win = axWindowAtPosition(Float(frame.midX), Float(frame.midY), pid: pid) {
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

    @discardableResult
    private func setWindowFrame(_ frame: CGRect, window: AXUIElement) -> Bool {
        var size = frame.size
        var position = frame.origin

        guard let sizeValue = AXValueCreate(.cgSize, &size),
              let positionValue = AXValueCreate(.cgPoint, &position)
        else { return false }

        let sizeResult = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        if sizeResult != .success {
            print("[Flingdows] AX snap resize failed with error \(sizeResult.rawValue)")
            return false
        }

        let positionResult = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        if positionResult != .success {
            print("[Flingdows] AX snap move failed with error \(positionResult.rawValue)")
            return false
        }

        return true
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

    private func axElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        axAttribute(element, attribute) as! AXUIElement?
    }

    private func axElementArrayAttribute(_ element: AXUIElement, _ attribute: String) -> [AXUIElement]? {
        axAttribute(element, attribute) as? [AXUIElement]
    }

    private func axPosition(_ element: AXUIElement) -> CGPoint? {
        guard let val = axAttribute(element, kAXPositionAttribute),
              CFGetTypeID(val) == AXValueGetTypeID()
        else { return nil }
        var pt = CGPoint.zero
        guard AXValueGetValue(val as! AXValue, .cgPoint, &pt) else { return nil }
        return pt
    }

    private func axSize(_ element: AXUIElement) -> CGSize? {
        guard let val = axAttribute(element, kAXSizeAttribute),
              CFGetTypeID(val) == AXValueGetTypeID()
        else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(val as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private func axWindowAtPosition(_ x: Float, _ y: Float, pid: pid_t) -> AXUIElement? {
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
                return axElement(current, belongsTo: pid) ? current : nil
            }
            var parent: AnyObject?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success
            else { break }
            guard let parentElement = parent as! AXUIElement? else { break }
            current = parentElement
        }
        return nil
    }

    private func axElement(_ element: AXUIElement, belongsTo pid: pid_t) -> Bool {
        var ownerPID: pid_t = 0
        guard AXUIElementGetPid(element, &ownerPID) == .success else { return false }
        return ownerPID == pid
    }
}

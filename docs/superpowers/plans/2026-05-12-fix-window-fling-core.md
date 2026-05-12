# Fix Window Fling Core Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Flingdows reliably identify the dragged macOS window, fling that exact window with stable edge physics, and provide a repeatable local build/run path.

**Architecture:** Split pure geometry/physics decisions away from macOS APIs so the risky logic can be tested with `swiftc` command-line tests. Keep AppKit, CoreGraphics, and Accessibility calls in thin adapters, while the event tap coordinates drag state and physics engines.

**Tech Stack:** Swift 5.10, Cocoa/AppKit, ApplicationServices Accessibility APIs, CoreGraphics event taps, shell build scripts, lightweight XCTest-free command-line test executables.

---

## File Structure

- Modify `Sources/EventTap.swift`: route mouse events, track drags, resolve the target AX window, stop existing engines for the same target.
- Modify `Sources/PhysicsEngine.swift`: run physics, apply bounds, verify AX window moves succeeded.
- Modify `Sources/Settings.swift`: no functional change expected; keep settings API stable.
- Create `Sources/CoordinateSpace.swift`: shared conversions between AppKit, CGWindowList, AX, and screen visible bounds.
- Create `Sources/WindowIdentity.swift`: value types for CG/AX window identity and frame matching.
- Create `Sources/PhysicsModel.swift`: pure spring/friction integration used by `PhysicsEngine`.
- Create `Tests/CoordinateSpaceTests.swift`: command-line assertions for multi-display coordinate conversion.
- Create `Tests/WindowIdentityTests.swift`: command-line assertions for selecting the correct AX candidate.
- Create `Tests/PhysicsModelTests.swift`: command-line assertions for edge bounce and settling behavior.
- Modify `build.sh`: make signing configurable and produce a valid app bundle.
- Create `script/build_and_run.sh`: repeatable kill/build/run/verify entrypoint.
- Create `.codex/environments/environment.toml`: Codex Run action wired to `script/build_and_run.sh`.

---

### Task 0: Repository and Build Baseline

**Files:**
- Modify: `build.sh`
- Create: `script/build_and_run.sh`
- Create: `.codex/environments/environment.toml`

- [ ] **Step 1: Initialize git if needed**

Run:

```bash
git rev-parse --is-inside-work-tree || git init
```

Expected: either `true` or a new repository initialized at `/Users/olly/Warp/Flingdows`.

- [ ] **Step 2: Make `build.sh` deterministic and certificate-agnostic**

Replace the signing section with:

```bash
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    codesign --force --options runtime \
        --entitlements Flingdows.entitlements \
        --sign "$SIGN_IDENTITY" \
        "$APP_BUNDLE"
fi
```

Also add at the top after `set -e`:

```bash
set -u
set -o pipefail
```

- [ ] **Step 3: Add repeatable build/run script**

Create `script/build_and_run.sh`:

```bash
#!/bin/bash
set -euo pipefail

APP_NAME="Flingdows"
APP_BUNDLE="build/${APP_NAME}.app"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    pkill -x "$APP_NAME"
    sleep 0.3
fi

./build.sh

case "${1:-}" in
    --verify)
        /usr/bin/open -n "$APP_BUNDLE"
        sleep 1
        pgrep -x "$APP_NAME" >/dev/null
        echo "Verified ${APP_NAME} is running"
        ;;
    *)
        /usr/bin/open -n "$APP_BUNDLE"
        ;;
esac
```

- [ ] **Step 4: Make scripts executable**

Run:

```bash
chmod +x build.sh script/build_and_run.sh
```

Expected: command exits 0.

- [ ] **Step 5: Add Codex Run action**

Create `.codex/environments/environment.toml`:

```toml
[[actions]]
name = "Run"
command = "./script/build_and_run.sh"
```

- [ ] **Step 6: Verify app bundle builds**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache ./build.sh
```

Expected: `build/Flingdows.app/Contents/MacOS/Flingdows` exists and `codesign -dv build/Flingdows.app` does not report an invalid bundle.

- [ ] **Step 7: Commit**

Run:

```bash
git add build.sh script/build_and_run.sh .codex/environments/environment.toml
git commit -m "chore: add repeatable build and run path"
```

---

### Task 1: Coordinate Conversion Test Seam

**Files:**
- Create: `Sources/CoordinateSpace.swift`
- Create: `Tests/CoordinateSpaceTests.swift`
- Modify: `Sources/EventTap.swift`
- Modify: `Sources/PhysicsEngine.swift`

- [ ] **Step 1: Add pure coordinate helpers**

Create `Sources/CoordinateSpace.swift`:

```swift
import Cocoa

struct DisplayFrame {
    let frame: CGRect
    let visibleFrame: CGRect
}

enum CoordinateSpace {
    static func appKitMouseToAX(_ point: CGPoint, displays: [DisplayFrame]) -> CGPoint {
        let union = displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        return CGPoint(x: point.x, y: union.maxY - point.y)
    }

    static func visibleAXRects(displays: [DisplayFrame]) -> [CGRect] {
        let union = displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        return displays.map { display in
            CGRect(
                x: display.visibleFrame.minX,
                y: union.maxY - display.visibleFrame.maxY,
                width: display.visibleFrame.width,
                height: display.visibleFrame.height
            )
        }
    }

    static func nearestVisibleAXRect(to point: CGPoint, displays: [DisplayFrame]) -> CGRect {
        let rects = visibleAXRects(displays: displays)
        return rects.min { lhs, rhs in
            distance(from: point, to: lhs) < distance(from: point, to: rhs)
        } ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }
}

extension NSScreen {
    static var displayFrames: [DisplayFrame] {
        screens.map { DisplayFrame(frame: $0.frame, visibleFrame: $0.visibleFrame) }
    }
}
```

- [ ] **Step 2: Add failing coordinate tests**

Create `Tests/CoordinateSpaceTests.swift`:

```swift
import Cocoa

func assertEqual(_ actual: CGPoint, _ expected: CGPoint, file: StaticString = #file, line: UInt = #line) {
    precondition(abs(actual.x - expected.x) < 0.001 && abs(actual.y - expected.y) < 0.001, "\(actual) != \(expected)", file: file, line: line)
}

func assertEqual(_ actual: CGRect, _ expected: CGRect, file: StaticString = #file, line: UInt = #line) {
    precondition(abs(actual.origin.x - expected.origin.x) < 0.001, "\(actual) != \(expected)", file: file, line: line)
    precondition(abs(actual.origin.y - expected.origin.y) < 0.001, "\(actual) != \(expected)", file: file, line: line)
    precondition(abs(actual.size.width - expected.size.width) < 0.001, "\(actual) != \(expected)", file: file, line: line)
    precondition(abs(actual.size.height - expected.size.height) < 0.001, "\(actual) != \(expected)", file: file, line: line)
}

let displays = [
    DisplayFrame(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                 visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 850)),
    DisplayFrame(frame: CGRect(x: -1280, y: 120, width: 1280, height: 720),
                 visibleFrame: CGRect(x: -1280, y: 120, width: 1280, height: 720))
]

assertEqual(CoordinateSpace.appKitMouseToAX(CGPoint(x: -100, y: 800), displays: displays),
            CGPoint(x: -100, y: 100))

let rects = CoordinateSpace.visibleAXRects(displays: displays)
assertEqual(rects[0], CGRect(x: 0, y: 25, width: 1440, height: 850))
assertEqual(rects[1], CGRect(x: -1280, y: 60, width: 1280, height: 720))

let nearest = CoordinateSpace.nearestVisibleAXRect(to: CGPoint(x: -300, y: 100), displays: displays)
assertEqual(nearest, CGRect(x: -1280, y: 60, width: 1280, height: 720))

print("CoordinateSpaceTests passed")
```

- [ ] **Step 3: Run coordinate tests**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/CoordinateSpace.swift Tests/CoordinateSpaceTests.swift -framework Cocoa -o /private/tmp/CoordinateSpaceTests && /private/tmp/CoordinateSpaceTests
```

Expected: `CoordinateSpaceTests passed`.

- [ ] **Step 4: Use helpers in `EventTap.currentMouseLocation()`**

Replace the method body with:

```swift
let ns = NSEvent.mouseLocation
return CoordinateSpace.appKitMouseToAX(ns, displays: NSScreen.displayFrames)
```

- [ ] **Step 5: Use helpers in `PhysicsEngine.screenBounds()`**

Replace the loop in `screenBounds()` with:

```swift
CoordinateSpace.nearestVisibleAXRect(to: center, displays: NSScreen.displayFrames)
```

- [ ] **Step 6: Verify full typecheck**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc -typecheck Sources/*.swift -framework Cocoa -framework ApplicationServices
```

Expected: exits 0.

- [ ] **Step 7: Commit**

Run:

```bash
git add Sources/CoordinateSpace.swift Tests/CoordinateSpaceTests.swift Sources/EventTap.swift Sources/PhysicsEngine.swift
git commit -m "fix: use unified display coordinate conversion"
```

---

### Task 2: Correct AX Window Resolution

**Files:**
- Create: `Sources/WindowIdentity.swift`
- Create: `Tests/WindowIdentityTests.swift`
- Modify: `Sources/EventTap.swift`

- [ ] **Step 1: Add window matching model**

Create `Sources/WindowIdentity.swift`:

```swift
import Cocoa

struct AXWindowCandidate {
    let element: AXUIElement
    let position: CGPoint?
    let size: CGSize?
    let isFocused: Bool
    let isMain: Bool
}

enum WindowIdentity {
    static func frameScore(candidatePosition: CGPoint?, candidateSize: CGSize?, targetFrame: CGRect) -> CGFloat {
        guard let position = candidatePosition else { return .greatestFiniteMagnitude }
        let positionDelta = hypot(position.x - targetFrame.origin.x, position.y - targetFrame.origin.y)
        guard let size = candidateSize else { return positionDelta }
        let sizeDelta = hypot(size.width - targetFrame.width, size.height - targetFrame.height)
        return positionDelta + sizeDelta * 0.25
    }

    static func bestCandidateIndex(positions: [CGPoint?], sizes: [CGSize?], targetFrame: CGRect, tolerance: CGFloat = 24) -> Int? {
        var bestIndex: Int?
        var bestScore = CGFloat.greatestFiniteMagnitude

        for index in positions.indices {
            let score = frameScore(candidatePosition: positions[index], candidateSize: sizes[index], targetFrame: targetFrame)
            if score < bestScore {
                bestScore = score
                bestIndex = index
            }
        }

        return bestScore <= tolerance ? bestIndex : nil
    }
}
```

- [ ] **Step 2: Add window identity tests**

Create `Tests/WindowIdentityTests.swift`:

```swift
import Cocoa

let target = CGRect(x: 100, y: 120, width: 800, height: 600)
let positions: [CGPoint?] = [
    CGPoint(x: 500, y: 500),
    CGPoint(x: 102, y: 118),
    CGPoint(x: 100, y: 400)
]
let sizes: [CGSize?] = [
    CGSize(width: 400, height: 300),
    CGSize(width: 798, height: 602),
    CGSize(width: 800, height: 600)
]

precondition(WindowIdentity.bestCandidateIndex(positions: positions, sizes: sizes, targetFrame: target) == 1)

let noMatch = WindowIdentity.bestCandidateIndex(
    positions: [CGPoint(x: 300, y: 300)],
    sizes: [CGSize(width: 800, height: 600)],
    targetFrame: target,
    tolerance: 24
)
precondition(noMatch == nil)

print("WindowIdentityTests passed")
```

- [ ] **Step 3: Run window identity tests**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/WindowIdentity.swift Tests/WindowIdentityTests.swift -framework Cocoa -framework ApplicationServices -o /private/tmp/WindowIdentityTests && /private/tmp/WindowIdentityTests
```

Expected: `WindowIdentityTests passed`.

- [ ] **Step 4: Prefer exact frame match before focused/main fallback**

In `resolveAXWindow(pid:windowID:frame:)`, move `kAXWindowsAttribute` enumeration before focused/main lookup. Match using both `kAXPositionAttribute` and `kAXSizeAttribute`. Only use focused/main if its frame score is within tolerance.

Add helper:

```swift
private func axSize(_ element: AXUIElement) -> CGSize? {
    guard let val = axAttribute(element, kAXSizeAttribute),
          CFGetTypeID(val) == AXValueGetTypeID() else { return nil }
    var size = CGSize.zero
    guard AXValueGetValue(val as! AXValue, .cgSize, &size) else { return nil }
    return size
}
```

Update `axPosition(_:)` to check the type and return value:

```swift
private func axPosition(_ element: AXUIElement) -> CGPoint? {
    guard let val = axAttribute(element, kAXPositionAttribute),
          CFGetTypeID(val) == AXValueGetTypeID() else { return nil }
    var pt = CGPoint.zero
    guard AXValueGetValue(val as! AXValue, .cgPoint, &pt) else { return nil }
    return pt
}
```

- [ ] **Step 5: Remove unsafe different-app fallback**

Delete the frontmost-app fallback unless `frontApp.processIdentifier == pid`. Never return an AX window from a different process than the tracked CG window.

- [ ] **Step 6: Verify typecheck**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc -typecheck Sources/*.swift -framework Cocoa -framework ApplicationServices
```

Expected: exits 0.

- [ ] **Step 7: Commit**

Run:

```bash
git add Sources/WindowIdentity.swift Tests/WindowIdentityTests.swift Sources/EventTap.swift
git commit -m "fix: resolve the dragged accessibility window"
```

---

### Task 3: Physics Model and Movement Failure Handling

**Files:**
- Create: `Sources/PhysicsModel.swift`
- Create: `Tests/PhysicsModelTests.swift`
- Modify: `Sources/PhysicsEngine.swift`

- [ ] **Step 1: Extract pure physics step**

Create `Sources/PhysicsModel.swift`:

```swift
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
    static func step(state: PhysicsState, size: CGSize, bounds: CGRect, dt: CGFloat, parameters: PhysicsParameters) -> PhysicsState {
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

    private static func applySpring(edge: CGFloat, pos: CGFloat, isMin: Bool, f: inout CGFloat, vel: CGFloat, parameters: PhysicsParameters) {
        if isMin {
            guard pos < edge else { return }
            f += parameters.edgeStiffness * (edge - pos) - parameters.springDamping * vel
        } else {
            guard pos > edge else { return }
            f += -(parameters.edgeStiffness * (pos - edge)) - parameters.springDamping * vel
        }
    }
}
```

- [ ] **Step 2: Add physics tests**

Create `Tests/PhysicsModelTests.swift`:

```swift
import Cocoa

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
```

- [ ] **Step 3: Run physics tests**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/PhysicsModel.swift Tests/PhysicsModelTests.swift -framework Cocoa -o /private/tmp/PhysicsModelTests && /private/tmp/PhysicsModelTests
```

Expected: `PhysicsModelTests passed`.

- [ ] **Step 4: Use `PhysicsModel` in `PhysicsEngine.step()`**

Replace force accumulation and integration in `PhysicsEngine.step()` with:

```swift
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
    parameters: parameters
)
position = next.position
velocity = next.velocity
```

- [ ] **Step 5: Stop when AX refuses movement**

Change `setWindowPosition` to return `Bool`:

```swift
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
```

In `step()`, replace `setWindowPosition(position)` with:

```swift
guard setWindowPosition(position) else { return }
```

- [ ] **Step 6: Verify typecheck and tests**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/CoordinateSpace.swift Tests/CoordinateSpaceTests.swift -framework Cocoa -o /private/tmp/CoordinateSpaceTests && /private/tmp/CoordinateSpaceTests
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/WindowIdentity.swift Tests/WindowIdentityTests.swift -framework Cocoa -framework ApplicationServices -o /private/tmp/WindowIdentityTests && /private/tmp/WindowIdentityTests
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc Sources/PhysicsModel.swift Tests/PhysicsModelTests.swift -framework Cocoa -o /private/tmp/PhysicsModelTests && /private/tmp/PhysicsModelTests
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc -typecheck Sources/*.swift -framework Cocoa -framework ApplicationServices
```

Expected: all three tests print `passed`; typecheck exits 0.

- [ ] **Step 7: Commit**

Run:

```bash
git add Sources/PhysicsModel.swift Tests/PhysicsModelTests.swift Sources/PhysicsEngine.swift
git commit -m "fix: handle physics and accessibility move failures"
```

---

### Task 4: Prevent Competing Engines for One Window

**Files:**
- Modify: `Sources/PhysicsEngine.swift`
- Modify: `Sources/EventTap.swift`

- [ ] **Step 1: Track the CG window id in each engine**

Add to `PhysicsEngine`:

```swift
private(set) var windowID: CGWindowID = 0
```

Change `fling` signature to:

```swift
func fling(windowID: CGWindowID, window: AXUIElement, position: CGPoint, size: CGSize, velocity: CGPoint)
```

At the start of `fling`, set:

```swift
self.windowID = windowID
```

- [ ] **Step 2: Stop existing engine on mouse down**

In `mouseDown(_:)`, after resolving `windowID`, add:

```swift
stopEngines(for: windowID)
```

Add helper to `EventTap`:

```swift
private func stopEngines(for windowID: CGWindowID) {
    for engine in activeEngines where engine.windowID == windowID {
        engine.stop()
    }
    activeEngines.removeAll { !$0.isRunning }
}
```

- [ ] **Step 3: Pass `windowID` into new fling**

Change:

```swift
engine.fling(window: axWindow, position: finalPos, size: currentFrame.size, velocity: vel)
```

to:

```swift
engine.fling(windowID: windowID, window: axWindow, position: finalPos, size: currentFrame.size, velocity: vel)
```

- [ ] **Step 4: Verify typecheck**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache swiftc -typecheck Sources/*.swift -framework Cocoa -framework ApplicationServices
```

Expected: exits 0.

- [ ] **Step 5: Commit**

Run:

```bash
git add Sources/PhysicsEngine.swift Sources/EventTap.swift
git commit -m "fix: stop competing flings for the same window"
```

---

### Task 5: Runtime Smoke Test

**Files:**
- Modify only if runtime logs reveal a concrete issue.

- [ ] **Step 1: Build and launch**

Run:

```bash
CLANG_MODULE_CACHE_PATH=/private/tmp/flingdows-clang-cache ./script/build_and_run.sh --verify
```

Expected: `Verified Flingdows is running`.

- [ ] **Step 2: Accessibility permission check**

Launch from the app bundle and ensure macOS Privacy & Security > Accessibility grants access to `Flingdows.app`, not a raw binary path.

- [ ] **Step 3: Manual behavior checklist**

Verify:

- Dragging a single-window app flings that window.
- Dragging a non-focused window in a multi-window app flings the dragged window, not the focused one.
- Dragging while a previous fling is still moving stops the previous motion cleanly.
- Flinging into left, right, top, and bottom screen bounds decelerates and springs back.
- On a second display, mouse tracking and bounds detection still match the visible screen.

- [ ] **Step 4: Capture runtime failures**

If a failure occurs, collect logs with:

```bash
/usr/bin/log stream --style compact --predicate 'process == "Flingdows"'
```

Expected: AX move failures are printed and the relevant fling stops instead of running forever.

- [ ] **Step 5: Final commit**

Run:

```bash
git status --short
git add Sources Tests build.sh script .codex
git commit -m "test: verify window fling runtime behavior"
```

Only commit if `git status --short` contains changes from this task.

---

## Self-Review

- Spec coverage: the plan addresses wrong-window AX resolution, multi-display coordinate bugs, ignored AX move failures, competing physics engines, brittle build signing, and repeatable verification.
- Placeholder scan: no `TBD`, no unspecified test-writing steps, and each code change includes concrete snippets.
- Type consistency: `CoordinateSpace`, `WindowIdentity`, `PhysicsModel`, `PhysicsEngine.windowID`, and the updated `fling(windowID:window:position:size:velocity:)` signature are consistent across tasks.

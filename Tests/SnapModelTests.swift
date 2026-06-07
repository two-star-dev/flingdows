import Cocoa

func assertClose(_ actual: CGFloat, _ expected: CGFloat, file: StaticString = #file, line: UInt = #line) {
    precondition(abs(actual - expected) < 0.001, "\(actual) != \(expected)", file: file, line: line)
}

func assertEqual(_ actual: CGRect, _ expected: CGRect, file: StaticString = #file, line: UInt = #line) {
    assertClose(actual.origin.x, expected.origin.x, file: file, line: line)
    assertClose(actual.origin.y, expected.origin.y, file: file, line: line)
    assertClose(actual.size.width, expected.size.width, file: file, line: line)
    assertClose(actual.size.height, expected.size.height, file: file, line: line)
}

@main
struct SnapModelTests {
    static func main() {
        let bounds = CGRect(x: 0, y: 25, width: 1440, height: 850)   // minX 0, maxX 1440, minY 25, maxY 875
        let params = SnapParameters(edgeTriggerDistance: 30, cornerTriggerDistance: 120, sideHoldDuration: 0.35, cornerPreviewDuration: 0.16)

        assertEqual(
            SnapModel.targetRect(for: .topLeftQuarter, in: bounds),
            CGRect(x: 0, y: 25, width: 720, height: 425)
        )
        assertEqual(
            SnapModel.targetRect(for: .bottomRightQuarter, in: bounds),
            CGRect(x: 720, y: 450, width: 720, height: 425)
        )
        assertEqual(
            SnapModel.targetRect(for: .rightHalf, in: bounds),
            CGRect(x: 720, y: 25, width: 720, height: 850)
        )
        assertEqual(SnapModel.targetRect(for: .maximize, in: bounds), bounds)

        // Locked-point detection: which corner/edge the point sits in decides the zone.
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 10, y: 30), in: bounds, parameters: params)?.zone == .topLeftQuarter)
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 1432, y: 860), in: bounds, parameters: params)?.zone == .bottomRightQuarter)
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 720, y: 450), in: bounds, parameters: params) == nil)         // dead center
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 720, y: 30), in: bounds, parameters: params)?.zone == .maximize)  // top center
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 5, y: 450), in: bounds, parameters: params)?.zone == .leftHalf)    // left middle
        precondition(SnapModel.candidate(forPoint: CGPoint(x: 1438, y: 450), in: bounds, parameters: params)?.zone == .rightHalf) // right middle

        var tracker = SnapTracker()
        let leftPoint = CGPoint(x: 5, y: 450)
        let firstSide = tracker.update(point: leftPoint, displayBounds: bounds, timestamp: 10, parameters: params)
        precondition(firstSide?.target.zone == .leftHalf)
        precondition(firstSide?.isArmed == false)   // halves need the hold
        assertClose(firstSide?.progress ?? -1, 0)

        let heldSide = tracker.update(point: leftPoint, displayBounds: bounds, timestamp: 10.35, parameters: params)
        precondition(heldSide?.target.zone == .leftHalf)
        precondition(heldSide?.isArmed == true)
        assertClose(heldSide?.progress ?? -1, 1)

        let corner = tracker.update(point: CGPoint(x: 10, y: 30), displayBounds: bounds, timestamp: 11, parameters: params)
        precondition(corner?.target.zone == .topLeftQuarter)
        precondition(corner?.isArmed == true)       // corners arm instantly

        let topFirst = tracker.update(point: CGPoint(x: 720, y: 30), displayBounds: bounds, timestamp: 12, parameters: params)
        precondition(topFirst?.target.zone == .maximize)
        precondition(topFirst?.isArmed == false)    // maximize is a non-corner edge → needs the hold

        print("SnapModelTests passed")
    }
}

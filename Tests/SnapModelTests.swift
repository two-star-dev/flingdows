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
        let bounds = CGRect(x: 0, y: 25, width: 1440, height: 850)
        let params = SnapParameters(edgeTriggerDistance: 18, cornerTriggerDistance: 96, sideHoldDuration: 0.35, cornerPreviewDuration: 0.16)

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

        let topLeftFrame = CGRect(x: 8, y: 30, width: 500, height: 300)
        precondition(SnapModel.candidate(for: topLeftFrame, in: bounds, parameters: params)?.zone == .topLeftQuarter)

        let bottomRightFrame = CGRect(x: 940, y: 560, width: 500, height: 310)
        precondition(SnapModel.candidate(for: bottomRightFrame, in: bounds, parameters: params)?.zone == .bottomRightQuarter)

        let centeredFrame = CGRect(x: 400, y: 250, width: 500, height: 300)
        precondition(SnapModel.candidate(for: centeredFrame, in: bounds, parameters: params) == nil)

        var tracker = SnapTracker()
        let sideFrame = CGRect(x: 4, y: 240, width: 500, height: 300)
        let firstSide = tracker.update(windowFrame: sideFrame, displayBounds: bounds, timestamp: 10, parameters: params)
        precondition(firstSide?.target.zone == .leftHalf)
        precondition(firstSide?.isArmed == false)
        assertClose(firstSide?.progress ?? -1, 0)

        let heldSide = tracker.update(windowFrame: sideFrame, displayBounds: bounds, timestamp: 10.35, parameters: params)
        precondition(heldSide?.target.zone == .leftHalf)
        precondition(heldSide?.isArmed == true)
        assertClose(heldSide?.progress ?? -1, 1)

        let cornerFrame = CGRect(x: 4, y: 28, width: 500, height: 300)
        let corner = tracker.update(windowFrame: cornerFrame, displayBounds: bounds, timestamp: 11, parameters: params)
        precondition(corner?.target.zone == .topLeftQuarter)
        precondition(corner?.isArmed == true)
        assertClose(corner?.progress ?? -1, 0)

        print("SnapModelTests passed")
    }
}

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

@main
struct CoordinateSpaceTests {
    static func main() {
        let displays = [
            DisplayFrame(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                         visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 850)),
            DisplayFrame(frame: CGRect(x: -1280, y: 120, width: 1280, height: 720),
                         visibleFrame: CGRect(x: -1280, y: 120, width: 1280, height: 720))
        ]

        assertEqual(
            CoordinateSpace.appKitMouseToAX(CGPoint(x: -100, y: 800), displays: displays),
            CGPoint(x: -100, y: 100)
        )

        let rects = CoordinateSpace.visibleAXRects(displays: displays)
        assertEqual(rects[0], CGRect(x: 0, y: 25, width: 1440, height: 850))
        assertEqual(rects[1], CGRect(x: -1280, y: 60, width: 1280, height: 720))

        let nearest = CoordinateSpace.nearestVisibleAXRect(to: CGPoint(x: -300, y: 100), displays: displays)
        assertEqual(nearest, CGRect(x: -1280, y: 60, width: 1280, height: 720))

        let appKitRect = CoordinateSpace.axRectToAppKitScreenRect(
            CGRect(x: 0, y: 25, width: 720, height: 425),
            displays: displays
        )
        assertEqual(appKitRect, CGRect(x: 0, y: 450, width: 720, height: 425))

        print("CoordinateSpaceTests passed")
    }
}

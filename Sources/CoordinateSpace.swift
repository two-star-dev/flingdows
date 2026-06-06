import Cocoa

struct DisplayFrame {
    let frame: CGRect
    let visibleFrame: CGRect
}

enum CoordinateSpace {
    static func appKitMouseToAX(_ point: CGPoint, displays: [DisplayFrame]) -> CGPoint {
        let union = displayUnion(displays)
        return CGPoint(x: point.x, y: union.maxY - point.y)
    }

    static func visibleAXRects(displays: [DisplayFrame]) -> [CGRect] {
        let union = displayUnion(displays)
        return displays.map { display in
            CGRect(
                x: display.visibleFrame.minX,
                y: union.maxY - display.visibleFrame.maxY,
                width: display.visibleFrame.width,
                height: display.visibleFrame.height
            )
        }
    }

    static func axRectToAppKitScreenRect(_ rect: CGRect, displays: [DisplayFrame]) -> CGRect {
        let union = displayUnion(displays)
        return CGRect(
            x: rect.minX,
            y: union.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    static func nearestVisibleAXRect(to point: CGPoint, displays: [DisplayFrame]) -> CGRect {
        let rects = visibleAXRects(displays: displays)
        return rects.min { lhs, rhs in
            distance(from: point, to: lhs) < distance(from: point, to: rhs)
        } ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
    }

    private static func displayUnion(_ displays: [DisplayFrame]) -> CGRect {
        displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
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

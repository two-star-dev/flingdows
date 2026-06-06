import Cocoa

enum SnapZone: Equatable {
    case leftHalf
    case rightHalf
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter

    var isCorner: Bool {
        switch self {
        case .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter:
            return true
        case .leftHalf, .rightHalf:
            return false
        }
    }
}

struct SnapParameters {
    let edgeTriggerDistance: CGFloat
    let cornerTriggerDistance: CGFloat
    let sideHoldDuration: TimeInterval
    let cornerPreviewDuration: TimeInterval

    static let `default` = SnapParameters(
        edgeTriggerDistance: 18,
        cornerTriggerDistance: 96,
        sideHoldDuration: 0.35,
        cornerPreviewDuration: 0.16
    )
}

struct SnapTarget: Equatable {
    let zone: SnapZone
    let displayBounds: CGRect

    var rect: CGRect {
        SnapModel.targetRect(for: zone, in: displayBounds)
    }
}

struct SnapDetection: Equatable {
    let target: SnapTarget
    let progress: CGFloat
    let isArmed: Bool
}

struct SnapTracker {
    private var activeTarget: SnapTarget?
    private var targetStartedAt: TimeInterval?

    mutating func update(
        windowFrame: CGRect,
        displayBounds: CGRect,
        timestamp: TimeInterval,
        parameters: SnapParameters = .default
    ) -> SnapDetection? {
        guard let target = SnapModel.candidate(for: windowFrame, in: displayBounds, parameters: parameters) else {
            reset()
            return nil
        }

        if activeTarget != target {
            activeTarget = target
            targetStartedAt = timestamp
        }

        let elapsed = max(0, timestamp - (targetStartedAt ?? timestamp))
        let duration = target.zone.isCorner ? parameters.cornerPreviewDuration : parameters.sideHoldDuration
        let progress = duration <= 0 ? 1 : min(1, CGFloat(elapsed / duration))
        let isArmed = target.zone.isCorner || elapsed + 0.000_001 >= parameters.sideHoldDuration

        return SnapDetection(target: target, progress: progress, isArmed: isArmed)
    }

    mutating func reset() {
        activeTarget = nil
        targetStartedAt = nil
    }
}

enum SnapModel {
    static func candidate(for windowFrame: CGRect, in displayBounds: CGRect, parameters: SnapParameters = .default) -> SnapTarget? {
        let horizontal = horizontalEdge(for: windowFrame, in: displayBounds, triggerDistance: parameters.edgeTriggerDistance)
        let vertical = verticalEdge(for: windowFrame, in: displayBounds, triggerDistance: parameters.cornerTriggerDistance)

        switch (horizontal, vertical) {
        case (.left?, .top?):
            return SnapTarget(zone: .topLeftQuarter, displayBounds: displayBounds)
        case (.left?, .bottom?):
            return SnapTarget(zone: .bottomLeftQuarter, displayBounds: displayBounds)
        case (.right?, .top?):
            return SnapTarget(zone: .topRightQuarter, displayBounds: displayBounds)
        case (.right?, .bottom?):
            return SnapTarget(zone: .bottomRightQuarter, displayBounds: displayBounds)
        case (.left?, nil):
            return SnapTarget(zone: .leftHalf, displayBounds: displayBounds)
        case (.right?, nil):
            return SnapTarget(zone: .rightHalf, displayBounds: displayBounds)
        default:
            return nil
        }
    }

    static func targetRect(for zone: SnapZone, in bounds: CGRect) -> CGRect {
        let halfWidth = bounds.width / 2
        let halfHeight = bounds.height / 2

        switch zone {
        case .leftHalf:
            return CGRect(x: bounds.minX, y: bounds.minY, width: halfWidth, height: bounds.height)
        case .rightHalf:
            return CGRect(x: bounds.midX, y: bounds.minY, width: halfWidth, height: bounds.height)
        case .topLeftQuarter:
            return CGRect(x: bounds.minX, y: bounds.minY, width: halfWidth, height: halfHeight)
        case .topRightQuarter:
            return CGRect(x: bounds.midX, y: bounds.minY, width: halfWidth, height: halfHeight)
        case .bottomLeftQuarter:
            return CGRect(x: bounds.minX, y: bounds.midY, width: halfWidth, height: halfHeight)
        case .bottomRightQuarter:
            return CGRect(x: bounds.midX, y: bounds.midY, width: halfWidth, height: halfHeight)
        }
    }

    private static func horizontalEdge(for frame: CGRect, in bounds: CGRect, triggerDistance: CGFloat) -> HorizontalEdge? {
        let touchesLeft = frame.minX <= bounds.minX + triggerDistance
        let touchesRight = frame.maxX >= bounds.maxX - triggerDistance

        switch (touchesLeft, touchesRight) {
        case (true, false):
            return .left
        case (false, true):
            return .right
        case (true, true):
            let leftDistance = abs(frame.minX - bounds.minX)
            let rightDistance = abs(bounds.maxX - frame.maxX)
            return leftDistance <= rightDistance ? .left : .right
        case (false, false):
            return nil
        }
    }

    private static func verticalEdge(for frame: CGRect, in bounds: CGRect, triggerDistance: CGFloat) -> VerticalEdge? {
        let touchesTop = frame.minY <= bounds.minY + triggerDistance
        let touchesBottom = frame.maxY >= bounds.maxY - triggerDistance

        switch (touchesTop, touchesBottom) {
        case (true, false):
            return .top
        case (false, true):
            return .bottom
        case (true, true):
            let topDistance = abs(frame.minY - bounds.minY)
            let bottomDistance = abs(bounds.maxY - frame.maxY)
            return topDistance <= bottomDistance ? .top : .bottom
        case (false, false):
            return nil
        }
    }
}

private enum HorizontalEdge {
    case left
    case right
}

private enum VerticalEdge {
    case top
    case bottom
}

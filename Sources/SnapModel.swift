import Cocoa

enum SnapZone: Equatable {
    case leftHalf
    case rightHalf
    case maximize
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter

    var isCorner: Bool {
        switch self {
        case .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter:
            return true
        case .leftHalf, .rightHalf, .maximize:
            return false
        }
    }
}

struct SnapParameters {
    let edgeTriggerDistance: CGFloat
    let cornerTriggerDistance: CGFloat
    let sideHoldDuration: TimeInterval
    let cornerPreviewDuration: TimeInterval

    // Distances are measured from the locked grab point to the screen edges.
    // edgeTriggerDistance: how close the point must get to an edge to arm a half / maximize.
    // cornerTriggerDistance: size of the corner box that arms a quarter.
    static let `default` = SnapParameters(
        edgeTriggerDistance: 30,
        cornerTriggerDistance: 120,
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

    /// `point` is the locked grab point in AX/display coordinates — the spot on the window
    /// that was under the cursor when it was caught, which stays under the cursor as it moves.
    mutating func update(
        point: CGPoint,
        displayBounds: CGRect,
        timestamp: TimeInterval,
        parameters: SnapParameters = .default
    ) -> SnapDetection? {
        guard let target = SnapModel.candidate(forPoint: point, in: displayBounds, parameters: parameters) else {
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
    /// Decide the snap zone from where the locked grab point sits relative to the display:
    /// corner boxes win first (quarters), then the top edge maximizes, then the left/right
    /// edges give halves. Everything else (the broad middle) is no-snap.
    static func candidate(forPoint p: CGPoint, in bounds: CGRect, parameters: SnapParameters = .default) -> SnapTarget? {
        let edge = parameters.edgeTriggerDistance
        let corner = parameters.cornerTriggerDistance

        let nearLeftEdge = p.x <= bounds.minX + edge
        let nearRightEdge = p.x >= bounds.maxX - edge
        let nearTopEdge = p.y <= bounds.minY + edge

        let inLeftColumn = p.x <= bounds.minX + corner
        let inRightColumn = p.x >= bounds.maxX - corner
        let inTopRow = p.y <= bounds.minY + corner
        let inBottomRow = p.y >= bounds.maxY - corner

        func target(_ zone: SnapZone) -> SnapTarget { SnapTarget(zone: zone, displayBounds: bounds) }

        if inLeftColumn && inTopRow { return target(.topLeftQuarter) }
        if inRightColumn && inTopRow { return target(.topRightQuarter) }
        if inLeftColumn && inBottomRow { return target(.bottomLeftQuarter) }
        if inRightColumn && inBottomRow { return target(.bottomRightQuarter) }
        if nearTopEdge { return target(.maximize) }
        if nearLeftEdge { return target(.leftHalf) }
        if nearRightEdge { return target(.rightHalf) }
        return nil
    }

    static func targetRect(for zone: SnapZone, in bounds: CGRect) -> CGRect {
        let halfWidth = bounds.width / 2
        let halfHeight = bounds.height / 2

        switch zone {
        case .maximize:
            return bounds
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
}

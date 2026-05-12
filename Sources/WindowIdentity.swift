import Cocoa
import ApplicationServices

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

    static func bestCandidateIndex(
        positions: [CGPoint?],
        sizes: [CGSize?],
        targetFrame: CGRect,
        tolerance: CGFloat = 24
    ) -> Int? {
        var bestIndex: Int?
        var bestScore = CGFloat.greatestFiniteMagnitude

        for index in positions.indices {
            let size = sizes.indices.contains(index) ? sizes[index] : nil
            let score = frameScore(candidatePosition: positions[index], candidateSize: size, targetFrame: targetFrame)
            if score < bestScore {
                bestScore = score
                bestIndex = index
            }
        }

        return bestScore <= tolerance ? bestIndex : nil
    }

    static func bestCandidate(_ candidates: [AXWindowCandidate], targetFrame: CGRect, tolerance: CGFloat = 24) -> AXWindowCandidate? {
        let positions = candidates.map(\.position)
        let sizes = candidates.map(\.size)
        guard let index = bestCandidateIndex(positions: positions, sizes: sizes, targetFrame: targetFrame, tolerance: tolerance) else {
            return nil
        }
        return candidates[index]
    }
}

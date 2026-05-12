import Cocoa

@main
struct WindowIdentityTests {
    static func main() {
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
    }
}

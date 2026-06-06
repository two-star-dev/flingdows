import Cocoa

final class SnapPreviewController {
    private var window: NSWindow?
    private var previewView: SnapPreviewView?
    private var currentTarget: SnapTarget?

    func show(target: SnapTarget, progress: CGFloat) {
        let frame = CoordinateSpace.axRectToAppKitScreenRect(target.rect, displays: NSScreen.displayFrames)

        if window == nil || currentTarget != target {
            makeWindow(frame: frame)
            currentTarget = target
        } else if window?.frame != frame {
            window?.setFrame(frame, display: true)
        }

        previewView?.progress = progress
        window?.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
        previewView?.progress = 0
        currentTarget = nil
    }

    private func makeWindow(frame: CGRect) {
        window?.orderOut(nil)

        let view = SnapPreviewView(frame: CGRect(origin: .zero, size: frame.size))
        let overlay = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.isReleasedWhenClosed = false
        overlay.level = .statusBar
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        overlay.contentView = view

        window = overlay
        previewView = view
    }
}

private final class SnapPreviewView: NSView {
    var progress: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let clamped = max(0, min(progress, 1))
        guard clamped > 0 else { return }

        let eased = 1 - pow(1 - clamped, 3)
        let insetX = max(8, min(24, bounds.width * 0.025))
        let insetY = max(8, min(24, bounds.height * 0.025))
        let target = bounds.insetBy(dx: insetX, dy: insetY)
        let width = target.width * eased
        let height = target.height * eased
        let fillRect = CGRect(
            x: target.midX - width / 2,
            y: target.midY - height / 2,
            width: width,
            height: height
        )

        let radius = min(16, min(fillRect.width, fillRect.height) / 6)
        let path = NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius)

        NSColor.controlAccentColor.withAlphaComponent(0.24).setFill()
        path.fill()

        if clamped > 0.65 {
            NSColor.controlAccentColor.withAlphaComponent(0.72).setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }
}

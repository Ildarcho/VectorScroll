import AppKit

@MainActor
final class MarkerView: NSView {
    var horizontal = false { didSet { needsDisplay = true } }
    var direction = CGPoint.zero {
        didSet { if oldValue != direction { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let mint = NSColor(srgbRed: 0.33, green: 1, blue: 0.83, alpha: 1)
        let disc = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
        NSColor(srgbRed: 0.09, green: 0.1, blue: 0.20, alpha: 0.72).setFill()
        disc.fill()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        disc.lineWidth = 0.8
        disc.stroke()
        mint.setFill()
        NSBezierPath(ovalIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)).fill()
        func chevron(_ x: CGFloat, _ y: CGFloat) {
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: c.x + 7*x - 3.5*y, y: c.y + 7*y + 3.5*x))
            arrow.line(to: CGPoint(x: c.x + 10*x, y: c.y + 10*y))
            arrow.line(to: CGPoint(x: c.x + 7*x + 3.5*y, y: c.y + 7*y - 3.5*x))
            arrow.lineWidth = 1.5
            arrow.lineJoinStyle = .round
            arrow.lineCapStyle = .round
            ((direction.x*x - direction.y*y) > 0 ? mint : NSColor.white).setStroke()
            arrow.stroke()
        }
        chevron(0, 1)
        chevron(0, -1)
        if horizontal { chevron(-1, 0); chevron(1, 0) }
    }
}

@MainActor
final class Marker {
    let view = MarkerView(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: view.bounds, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.contentView = view
    }

    func show(at point: CGPoint, horizontal: Bool, opacity: Double = 0.45) {
        panel.alphaValue = min(1, max(0.1, opacity))
        view.horizontal = horizontal
        view.direction = .zero
        panel.setFrameOrigin(NSPoint(x: point.x - view.frame.midX, y: point.y - view.frame.midY))
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

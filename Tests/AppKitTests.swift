import AppKit

// In-process checks only. Never invoke a service or post to the global event stream.
@main @MainActor
struct AppKitTests {
    private final class Document: NSView {
        override var isFlipped: Bool { true }
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.installMainMenu(settingsItem: NSMenuItem(title: "Настройки…", action: nil, keyEquivalent: ","))
        app.finishLaunching()
        checksServicesMenu(app)
        checkDocumentMotion()
        print("AppKit: all checks passed")
    }

    static func checksServicesMenu(_ app: NSApplication) {
        guard let application = app.mainMenu?.items.first?.submenu,
              let services = app.servicesMenu else {
            preconditionFailure("Services menu is not registered with AppKit")
        }
        // Available services and their key equivalents depend on the user's Mac.
        precondition(application.items.contains { $0.submenu === services },
                     "The system Services menu is missing from the application menu")
    }

    static func checkDocumentMotion() {
        let size = CGRect(x: 0, y: 0, width: 300, height: 240)
        let window = NSWindow(contentRect: size, styleMask: .borderless, backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: size)
        window.contentView = scroll
        scroll.documentView = Document(frame: CGRect(x: 0, y: 0, width: 2_000, height: 2_000))
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.contentView.scroll(to: CGPoint(x: 500, y: 500))
        window.layoutIfNeeded()
        let settings = ScrollSettings(horizontal: true)
        var engine = ScrollEngine()
        let samples: [(Double, Double)] = [(0, 110), (0, -110), (-110, 0), (110, 0)]
        for (dx, dy) in samples {
            let from = scroll.contentView.bounds.origin
            let step = engine.step(dx: dx, dy: dy, elapsed: 0.02, settings: settings)
            guard let cg = ScrollEvent.make(x: step.x, y: step.y),
                  let event = NSEvent(cgEvent: cg) else { fatalError("Missing scroll event") }
            precondition(event.hasPreciseScrollingDeltas)
            scroll.scrollWheel(with: event)
            // AppKit applies wheel input on the next display update.
            let expected = CGPoint(x: from.x + CGFloat(step.x), y: from.y + CGFloat(step.y))
            let deadline = Date(timeIntervalSinceNow: 1)
            while scroll.contentView.bounds.origin != expected && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
            let to = scroll.contentView.bounds.origin
            let movement = CGPoint(x: to.x - from.x, y: to.y - from.y)
            precondition(movement.x == CGFloat(step.x) && movement.y == CGFloat(step.y),
                         "Requested \(step), observed \(movement)")
        }
        withExtendedLifetime(window) {}
    }
}

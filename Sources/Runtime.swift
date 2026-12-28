import AppKit
import Combine
import OSLog

struct Preferences: Equatable {
    var enabled = true
    var button = 5
    var shortcut = Shortcut.letterS
    var motion = ScrollSettings()
    var opacity = 0.45

    init() {}

    init(from storage: UserDefaults) {
        guard storage.bool(forKey: "configured") else { return }
        enabled = storage.bool(forKey: "enabled")
        let savedButton = storage.integer(forKey: "button")
        button = [0, 3, 4, 5].contains(savedButton) ? savedButton : 5
        shortcut = Shortcut(rawValue: storage.integer(forKey: "shortcut")) ?? .letterS
        func number(_ key: String, _ allowed: ClosedRange<Double>, _ fallback: Double) -> Double {
            let value = storage.double(forKey: key)
            return allowed.contains(value) ? value : fallback
        }
        opacity = number("opacity", 0.1...1, 0.45)
        motion = ScrollSettings(speed: number("speed", 0.25...3, 1),
                                deadZone: number("deadZone", 0...40, 10),
                                exponent: number("exponent", 1...2.5, 1.65),
                                horizontal: storage.bool(forKey: "horizontal"),
                                reverseX: storage.bool(forKey: "reverseX"),
                                reverseY: storage.bool(forKey: "reverseY"))
    }

    func store(in storage: UserDefaults) {
        storage.set(enabled, forKey: "enabled")
        storage.set(button, forKey: "button")
        storage.set(shortcut.rawValue, forKey: "shortcut")
        storage.set(opacity, forKey: "opacity")
        storage.set(motion.speed, forKey: "speed")
        storage.set(motion.deadZone, forKey: "deadZone")
        storage.set(motion.exponent, forKey: "exponent")
        storage.set(motion.horizontal, forKey: "horizontal")
        storage.set(motion.reverseX, forKey: "reverseX")
        storage.set(motion.reverseY, forKey: "reverseY")
        storage.set(true, forKey: "configured")
    }
}

@MainActor
final class Runtime: ObservableObject {
    enum CheckState { case idle, checking, finished }
    enum SetupStatus { case checking, needsAccess, denied, paused, needsTrigger, ready }

    @Published var preferences: Preferences {
        didSet {
            guard oldValue != preferences else { return }
            preferences.store(in: .standard)
            if oldValue.enabled != preferences.enabled || oldValue.button != preferences.button ||
                oldValue.shortcut != preferences.shortcut {
                reconnect()
            }
        }
    }
    @Published private(set) var access = false
    @Published private(set) var checkState = CheckState.idle
    @Published private(set) var issues: [String] = []
    @Published private(set) var running = false
    @Published private(set) var requested = false
    @Published private(set) var mouseReady = false
    @Published private(set) var shortcutReady = false
    @Published private(set) var relaunching = false
    @Published private(set) var installedCopyRunning = false
    var setupStatus: SetupStatus {
        if checkState == .checking { return .checking }
        if !access { return checkState == .finished ? .denied : .needsAccess }
        if !preferences.enabled { return .paused }
        return issues.isEmpty ? .ready : .needsTrigger
    }

    var showSettings: () -> Void = {}
    private let hasAccess: () -> Bool
    private let triggers = Triggers()
    private var permissionWatch: DispatchSourceTimer?
    private let logger = Logger(subsystem: "local.vectorscroll.mac", category: "setup")
    private lazy var marker = Marker()
    private var engine = ScrollEngine()
    private var timer: DispatchSourceTimer?
    private var lastTick = 0.0
    private var accessCheck = 0.0
    private var lastKeyStop = -1.0
    private var startActivity: Activity?
    private var anchor = CGPoint.zero

    init(preferences: Preferences = Preferences(from: .standard),
         hasAccess: @escaping () -> Bool = CGPreflightPostEventAccess) {
        self.preferences = preferences
        self.hasAccess = hasAccess
        triggers.toggle = { [weak self] in self?.toggle(at: $0) }
        triggers.stop = { [weak self] in self?.stop() }
        triggers.mouseDisabled = { [weak self] in
            self?.mouseReady = false
            self?.issues = ["macOS отключила перехват кнопки мыши. Подключите её повторно."]
        }
    }

    func requestAccess() {
        requested = true
        _ = CGRequestPostEventAccess()
        reconnect()
        checkState = .finished
    }

    func checkConnection() async {
        guard checkState != .checking else { return }
        checkState = .checking
        reconnect()
        // Keep feedback perceptible even when the synchronous probe returns immediately.
        try? await Task.sleep(for: .milliseconds(400))
        checkState = .finished
    }

    func refresh() {
        guard !relaunching else { return }
        if installedCopyRunning {
            if !Installation.installedCopyRunning { reconnect() }
            return
        }
        if access != hasAccess() || (mouseReady && !triggers.hasMouseTap) {
            reconnect()
            if checkState == .idle { checkState = .finished }
        }
    }

    func reconnect() {
        guard !relaunching else { return }
        stop()
        access = hasAccess()
        permissionWatch?.cancel()
        permissionWatch = nil
        installedCopyRunning = Installation.installedCopyRunning
        if installedCopyRunning {
            triggers.remove()
            issues = ["Прокруткой управляет копия в «Программах»."]
        } else if preferences.enabled {
            // Carbon registers just this shortcut. It can notify the user even before
            // macOS grants the separate privilege to synthesize scroll events.
            let button = access ? preferences.button : 0
            if button == 0 && preferences.shortcut == .none && preferences.button != 0 {
                triggers.remove()
                issues = []
            } else {
                issues = triggers.install(button: button, shortcut: preferences.shortcut)
            }
            if !access {
                let watch = DispatchSource.makeTimerSource(queue: .main)
                watch.schedule(deadline: .now() + 1, repeating: .seconds(2), leeway: .milliseconds(300))
                watch.setEventHandler { [weak self] in self?.refresh() }
                permissionWatch = watch
                watch.resume()
            }
        } else {
            triggers.remove()
            issues = []
        }
        mouseReady = triggers.hasMouseTap
        shortcutReady = triggers.hasShortcut
        logger.notice("PostEvent=\(self.access, privacy: .public) mouse=\(self.mouseReady, privacy: .public) shortcut=\(self.shortcutReady, privacy: .public) installed=\(Installation.installed(Bundle.main.bundleURL), privacy: .public)")
    }

    func beginRelaunch() -> Bool {
        guard !relaunching else { return false }
        relaunching = true
        shutdown()
        return true
    }

    func cancelRelaunch() {
        relaunching = false
        reconnect()
    }

    func shutdown() {
        stop()
        permissionWatch?.cancel()
        permissionWatch = nil
        triggers.remove()
        mouseReady = false
        shortcutReady = false
    }

    private func toggle(at location: CGPoint?) {
        if running { stop(); return }
        let now = ProcessInfo.processInfo.systemUptime
        // A second hotkey may have been counted before its Carbon callback.
        if location == nil && now - lastKeyStop < 0.10 { return }
        guard preferences.enabled, let primary = NSScreen.screens.first else { return }
        refresh()
        guard access else {
            showSettings()
            return
        }
        // Only the marker needs a Quartz-to-AppKit coordinate conversion.
        anchor = location.map { CGPoint(x: $0.x, y: primary.frame.maxY - $0.y) } ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? primary
        marker.show(at: anchor, horizontal: preferences.motion.horizontal, opacity: preferences.opacity)
        startActivity = Activity.sample(countOther: !mouseReady)
        lastTick = ProcessInfo.processInfo.systemUptime
        accessCheck = lastTick
        running = true
        let clock = DispatchSource.makeTimerSource(queue: .main)
        let hz = min(max(screen.maximumFramesPerSecond, 60), 120)
        clock.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / hz),
                       leeway: .milliseconds(1))
        clock.setEventHandler { [weak self] in self?.tick() }
        timer = clock
        clock.resume()
    }

    private func tick() {
        guard running, let startActivity else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let activity = Activity.sample(countOther: !mouseReady)
        if activity != startActivity || now - lastTick > 0.5 {
            if activity.keys != startActivity.keys { lastKeyStop = now }
            stop()
            return
        }
        if now - accessCheck >= 1 {
            accessCheck = now
            refresh()
            guard running else { return }
        }
        let pointer = NSEvent.mouseLocation
        let dx = pointer.x - anchor.x
        let dy = anchor.y - pointer.y
        let settings = preferences.motion
        let delta = engine.step(dx: dx, dy: dy, elapsed: now - lastTick, settings: settings)
        lastTick = now
        func sign(_ value: Double) -> CGFloat {
            abs(value) <= settings.deadZone ? 0 : (value > 0 ? 1 : -1)
        }
        marker.view.direction = CGPoint(x: settings.horizontal ? sign(dx) : 0, y: sign(dy))
        ScrollEvent.make(x: delta.x, y: delta.y)?.post(tap: .cgSessionEventTap)
    }

    func stop() {
        guard running else { return }
        timer?.cancel()
        timer = nil
        marker.hide()
        engine.reset()
        startActivity = nil
        running = false
    }
}

import AppKit
import Carbon.HIToolbox

enum Shortcut: Int, CaseIterable {
    case none, letterS, space, letterV

    var title: String {
        switch self {
        case .none: "Нет"
        case .letterS: "⌃⌥ S"
        case .space: "⌃⌥ Пробел"
        case .letterV: "⌃⌥ V"
        }
    }

    var key: Int? {
        switch self {
        case .none: nil
        case .letterS: kVK_ANSI_S
        case .space: kVK_Space
        case .letterV: kVK_ANSI_V
        }
    }
}

// CGMouseButton is zero-based. Do not intercept the primary or secondary button.
struct SideButton {
    enum Action: Equatable { case pass, toggle, consume, stopAndPass }
    private var held: Set<Int64> = []
    var hasHeldButtons: Bool { !held.isEmpty }

    mutating func process(button: Int64, type: CGEventType, selection: Int) -> Action {
        switch type {
        case .otherMouseDown:
            if held.contains(button) { return .consume }
            guard (3...5).contains(selection), button == selection - 1 else {
                return .stopAndPass
            }
            held.insert(button)
            return .toggle
        case .otherMouseUp:
            return held.remove(button) == nil ? .pass : .consume
        case .otherMouseDragged where held.contains(button):
            return .consume
        default:
            return .pass
        }
    }
}

// Counts, never key codes, text, or a stream of global keyboard events.
struct Activity: Equatable {
    let keys: UInt32
    let left: UInt32
    let right: UInt32
    let other: UInt32

    static func sample(countOther: Bool) -> Self {
        func count(_ type: CGEventType) -> UInt32 {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: type)
        }
        return Self(keys: count(.keyDown), left: count(.leftMouseDown),
                    right: count(.rightMouseDown), other: countOther ? count(.otherMouseDown) : 0)
    }
}

@MainActor
final class Triggers {
    var toggle: (CGPoint?) -> Void = { _ in }
    var stop: () -> Void = {}
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var chosen = 0
    private var sideButton = SideButton()
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var shortcutDown = false

    var mouseDisabled: () -> Void = {}
    private var generation = 0
    var hasShortcut: Bool { hotKey != nil && handler != nil }
    var hasMouseTap: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func install(button: Int, shortcut: Shortcut) -> [String] {
        // Reinstall at the head of the chain on a connection check, unless we
        // still need the old tap to consume a release for a suppressed press.
        if (3...5).contains(button) && hasMouseTap && sideButton.hasHeldButtons {
            generation &+= 1
            chosen = button
            removeShortcut()
        } else {
            remove()
        }
        var issues = [String]()
        if button != 0 && tap == nil && !installMouse(button) {
            issues.append("Не удалось перехватить кнопку мыши. Проверьте доступ и перезапустите VectorScroll.")
        }
        if let key = shortcut.key, !installShortcut(key) {
            issues.append("Сочетание занято. Выберите другое.")
        }
        if button == 0 && shortcut == .none {
            issues.append("Выберите кнопку мыши или сочетание клавиш.")
        }
        return issues
    }

    func remove() {
        generation &+= 1
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
        sideButton = SideButton()
        removeShortcut()
    }

    private func removeShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        shortcutDown = false
    }

    private func installMouse(_ button: Int) -> Bool {
        guard (3...5).contains(button) else { return false }
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return .passUnretained(event) }
            let owner = Unmanaged<Triggers>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated { owner.tapDisabled(type) }
                return .passUnretained(event)
            }
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            let location = event.location
            let consumed = MainActor.assumeIsolated {
                owner.handle(type, button: button, location: location)
            }
            return consumed ? nil : .passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let runSource = CFMachPortCreateRunLoopSource(nil, port, 0) else { return false }
        chosen = button
        tap = port
        source = runSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard hasMouseTap else { remove(); return false }
        return true
    }

    // Keep AppKit work and permission checks out of the synchronous event tap.
    private func enqueue(_ action: @escaping @MainActor (Triggers) -> Void) {
        let version = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == version else { return }
            action(self)
        }
    }

    private func tapDisabled(_ type: CGEventType) {
        sideButton = SideButton()
        if let tap, type == .tapDisabledByTimeout { CGEvent.tapEnable(tap: tap, enable: true) }
        enqueue { owner in
            owner.stop()
            if !owner.hasMouseTap { owner.mouseDisabled() }
        }
    }

    private func handle(_ type: CGEventType, button: Int64, location: CGPoint) -> Bool {
        switch sideButton.process(button: button, type: type, selection: chosen) {
        case .pass: return false
        case .consume: return true
        case .stopAndPass:
            enqueue { $0.stop() }
            return false
        case .toggle:
            enqueue { $0.toggle(location) }
            return true
        }
    }

    private func installShortcut(_ key: Int) -> Bool {
        let pressed = UInt32(kEventHotKeyPressed)
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: pressed),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let callback: EventHandlerUPP = { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Triggers>.fromOpaque(context).takeUnretainedValue()
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated {
                if down && !owner.shortcutDown { owner.enqueue { $0.toggle(nil) } }
                owner.shortcutDown = down
            }
            return noErr
        }
        guard InstallEventHandler(GetApplicationEventTarget(), callback, 2, &types,
                                  Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else {
            return false
        }
        let result = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x56534352, id: 1),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKey)
        if result != noErr, let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
        return result == noErr
    }
}

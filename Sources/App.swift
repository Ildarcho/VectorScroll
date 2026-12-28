import AppKit
import SwiftUI

@main
@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let model = Runtime()
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var settingsFrame: NSRect?

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        // Every launch opens settings. Set the foreground policy before Launch Services activates us.
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = NSMenuItem(title: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        NSApp.installMainMenu(settingsItem: settings)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.up.and.down.circle",
                                     accessibilityDescription: "VectorScroll")
        item.button?.toolTip = "VectorScroll"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(interrupt), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(peerChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(peerChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupt),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        model.showSettings = { [weak self] in self?.showSettings() }
        model.reconnect()
        showSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presentWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { model.refresh() }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func interrupt() { model.stop() }
    @objc private func wake() { model.reconnect() }
    @objc private func peerChanged(_ event: Notification) {
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == Installation.identifier, app != .current,
              model.installedCopyRunning != Installation.installedCopyRunning else { return }
        model.reconnect()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refresh()
        menu.removeAllItems()
        if model.relaunching {
            menu.addItem(withTitle: "Перезапуск…", action: nil, keyEquivalent: "")
            return
        }
        func action(_ title: String, _ selector: Selector, key: String = "") {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            item.target = self
        }
        let status: String
        if model.installedCopyRunning { status = "Работает установленная копия" }
        else if !model.preferences.enabled { status = "На паузе" }
        else if !model.access { status = "Нет доступа к прокрутке" }
        else if !model.issues.isEmpty { status = "Проверьте настройки" }
        else { status = "Готово к работе" }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if !model.installedCopyRunning {
            action(model.preferences.enabled ? "Приостановить" : "Включить", #selector(toggleEnabled))
        }
        action("Настройки…", #selector(showSettings), key: ",")
        if !Installation.installed(Bundle.main.bundleURL) {
            action("Заменить установленную копию…", #selector(replace))
            action("Установить в «Программы»…", #selector(install))
        }
        if FileManager.default.fileExists(atPath: Installation.backups.path) {
            action("Показать резервные копии", #selector(showBackups))
        }
        action("Перезапустить", #selector(relaunch))
        menu.addItem(.separator())
        action("Завершить VectorScroll", #selector(quit), key: "q")
    }

    @objc private func toggleEnabled() {
        guard !model.relaunching else { return }
        model.preferences.enabled.toggle()
    }
    @objc private func install() { Installation.install(model: model) }
    @objc private func replace() { Installation.install(model: model, replacing: true) }
    @objc private func showBackups() { NSWorkspace.shared.open(Installation.backups) }
    @objc private func relaunch() { Installation.relaunch(model: model) }
    @objc private func quit() { NSApp.terminate(nil) }

    private func makeSettings() -> NSHostingView<SettingsView> {
        NSHostingView(rootView: SettingsView(model: model) { [weak self] in self?.expandPreview() })
    }

    @objc private func showSettings() {
        if let window, let frame = settingsFrame {
            settingsFrame = nil
            window.contentView = nil
            window.styleMask.remove(.resizable)
            let content = makeSettings()
            var restored = window.frameRect(forContentRect: NSRect(origin: .zero, size: content.fittingSize))
            restored.origin = NSPoint(x: frame.minX, y: frame.maxY - restored.height)
            window.setFrame(window.constrainFrameRect(restored, to: window.screen), display: false)
            window.contentView = content
        }
        presentWindow()
    }

    private func expandPreview() {
        guard let window, settingsFrame == nil, let screen = window.screen ?? NSScreen.main else { return }
        model.stop()
        settingsFrame = window.frame
        let preview = NSHostingView(rootView: ExpandedTestView(model: model) { [weak self] in self?.showSettings() })
        preview.sizingOptions = [.minSize]
        let available = screen.visibleFrame.insetBy(dx: 20, dy: 16)
        let width = min(available.width, 1050)
        let height = min(available.height, 980)
        let frame = NSRect(x: available.midX - width / 2, y: available.midY - height / 2,
                           width: width, height: height)
        window.contentView = nil
        window.styleMask.insert(.resizable)
        window.setFrame(frame.integral, display: false)
        window.contentView = preview
    }

    private func presentWindow() {
        model.stop()
        model.refresh()
        // Keep the Dock icon for the lifetime of the window, including minimization.
        if window == nil {
            NSApp.setActivationPolicy(.regular)
            let content = makeSettings()
            let settings = NSWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                                    styleMask: [.titled, .closable, .miniaturizable],
                                    backing: .buffered, defer: false)
            settings.title = "VectorScroll"
            settings.titleVisibility = .hidden
            settings.titlebarAppearsTransparent = true
            settings.isReleasedWhenClosed = false
            settings.isRestorable = false
            settings.collectionBehavior.formUnion([.fullScreenNone, .moveToActiveSpace])
            settings.delegate = self
            settings.contentView = content
            settings.center()
            window = settings
        }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        model.stop()
        settingsFrame = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}

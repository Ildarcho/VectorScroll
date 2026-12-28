import AppKit

extension NSApplication {
    func installMainMenu(settingsItem: NSMenuItem) {
        let main = NSMenu()
        let application = NSMenu(title: "VectorScroll")
        main.addItem(withTitle: application.title, action: nil, keyEquivalent: "").submenu = application
        application.addItem(settingsItem)
        application.addItem(.separator())
        let services = NSMenu(title: "Службы")
        application.addItem(withTitle: services.title, action: nil, keyEquivalent: "").submenu = services
        application.addItem(.separator())
        application.addItem(withTitle: "Скрыть VectorScroll", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        application.addItem(withTitle: "Завершить VectorScroll", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let windows = NSMenu(title: "Окно")
        main.addItem(withTitle: windows.title, action: nil, keyEquivalent: "").submenu = windows
        windows.addItem(withTitle: "Свернуть", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        mainMenu = main
        // AppKit supplies the available services and their user-assigned shortcuts.
        servicesMenu = services
    }
}

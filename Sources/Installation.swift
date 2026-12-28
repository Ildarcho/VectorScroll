import AppKit
import UniformTypeIdentifiers

enum Installation {
    // Foundation's home directory may point at our container. This URL is
    // only a suggestion for the Save dialog. It confers no write permission.
    static let personalFolder: URL = {
        guard let directory = getpwuid(getuid())?.pointee.pw_dir else {
            return URL(fileURLWithPath: "/Applications", isDirectory: true)
        }
        return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
            .appendingPathComponent("Applications", isDirectory: true)
    }()

    static var folders: [URL] {
        [personalFolder, URL(fileURLWithPath: "/Applications", isDirectory: true)]
    }

    static func installed(_ app: URL) -> Bool {
        let parent = app.deletingLastPathComponent().standardizedFileURL.path
        return folders.contains { $0.standardizedFileURL.path == parent }
    }

    static let filename = "VectorScroll.app"
    static let identifier = "local.vectorscroll.mac"

    enum Failure: LocalizedError {
        case wrongTarget, exists, invalidCopy, launchFailed, changed, stillRunning, restored
        case recovery(URL)

        var errorDescription: String? {
            switch self {
            case .wrongTarget: "Выберите VectorScroll.app в папке «Программы»."
            case .exists: "В этой папке уже есть VectorScroll.app. Нажмите «Заменить…» и выберите установленную копию."
            case .invalidCopy: "Не удалось проверить файлы VectorScroll. Распакуйте приложение заново или повторите сборку."
            case .launchFailed: "Не удалось запустить новую копию VectorScroll. Откройте приложение в Finder."
            case .changed: "Установленная копия изменилась. Выберите её ещё раз."
            case .stillRunning: "Закройте установленную копию VectorScroll через её меню → «Завершить VectorScroll» и повторите замену."
            case .restored: "Не удалось запустить обновление. Прежняя версия возвращена в «Программы»."
            case .recovery(let url): "Автоматический откат не удался. Предыдущая копия сохранена по пути \(url.path)."
            }
        }
    }

    struct Package: Equatable {
        let identifier: String
        let version: String
        let build: String
        let file: UInt64
        let device: UInt64

        var label: String { build.isEmpty ? version : "\(version) (\(build))" }
    }

    private static let executable = "Contents/MacOS/VectorScroll"

    // Read metadata from disk. Bundle(url:) can still carry the previous version after an exchange.
    static func inspect(_ app: URL) throws -> Package {
        let manager = FileManager.default
        func type(of url: URL) -> FileAttributeType? {
            try? manager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        }
        let binary = app.appendingPathComponent(executable)
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard type(of: app) == .typeDirectory,
              type(of: app.appendingPathComponent("Contents")) == .typeDirectory,
              type(of: app.appendingPathComponent("Contents/MacOS")) == .typeDirectory,
              type(of: info) == .typeRegular,
              type(of: binary) == .typeRegular,
              // App Sandbox denies execution inside a staging directory even for a 0755 binary.
              let mode = try? manager.attributesOfItem(atPath: binary.path)[.posixPermissions] as? NSNumber,
              mode.intValue & 0o100 != 0,
              let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleExecutable"] as? String == "VectorScroll",
              plist["CFBundlePackageType"] as? String == "APPL",
              let identifier = plist["CFBundleIdentifier"] as? String, !identifier.isEmpty,
              let attributes = try? manager.attributesOfItem(atPath: app.path),
              let file = attributes[.systemFileNumber] as? NSNumber,
              let device = attributes[.systemNumber] as? NSNumber
        else { throw Failure.invalidCopy }
        return Package(identifier: identifier, version: plist["CFBundleShortVersionString"] as? String ?? "—",
                       build: plist["CFBundleVersion"] as? String ?? "",
                       file: file.uint64Value, device: device.uint64Value)
    }

    @MainActor static var installedCopyRunning: Bool {
        guard Bundle.main.bundleIdentifier == identifier else { return false }
        // Prefer an installed copy, then the earliest launch. Both processes make the same choice.
        let owner = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { !$0.isTerminated && $0.bundleURL.map(installed) == true }
            .min {
                let left = ($0.launchDate ?? .distantFuture, $0.processIdentifier)
                let right = ($1.launchDate ?? .distantFuture, $1.processIdentifier)
                return left < right
            }
        return owner.map { $0 != .current } ?? false
    }

    static var existing: URL? {
        folders.map { $0.appendingPathComponent(filename, isDirectory: true) }
            .first { (try? inspect($0).identifier) == identifier }
    }

    static var backups: URL {
        URL.applicationSupportDirectory.appendingPathComponent("VectorScroll/Backups", isDirectory: true)
    }

    private static func checkPaths(_ source: URL, _ target: URL) throws {
        guard target.isFileURL, source.isFileURL, target.lastPathComponent == filename,
              source.resolvingSymlinksInPath().path != target.resolvingSymlinksInPath().path
        else { throw Failure.wrongTarget }
    }

    // Prepare the entire bundle on the destination volume before touching an existing copy.
    private static func stage(_ source: URL, for target: URL) throws -> URL {
        let manager = FileManager.default
        let original = try inspect(source)
        let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                        appropriateFor: target, create: true)
        let staged = directory.appendingPathComponent(filename, isDirectory: true)
        do {
            try manager.copyItem(at: source, to: staged)
            guard try inspect(staged).identifier == original.identifier,
                  manager.contentsEqual(atPath: source.path, andPath: staged.path)
            else { throw Failure.invalidCopy }
            return staged
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }

    static func copyBundle(from source: URL, to target: URL) throws {
        try checkPaths(source, target)
        let manager = FileManager.default
        guard !manager.fileExists(atPath: target.path) else { throw Failure.exists }
        let staged = try stage(source, for: target)
        defer { try? manager.removeItem(at: staged.deletingLastPathComponent()) }
        if renamex_np(staged.path, target.path, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            if code == EEXIST { throw Failure.exists }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    private static func exchange(_ first: URL, _ second: URL) throws {
        if renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    // Only the explicit replacement action may exchange a user-selected, previously inspected app.
    @MainActor static func replaceBundle(from source: URL, at target: URL, expected: Package,
                                         backups: URL, launch: () async throws -> Void) async throws {
        try checkPaths(source, target)
        guard expected.identifier == identifier, try inspect(source).identifier == identifier,
              try inspect(target) == expected else { throw Failure.changed }
        let manager = FileManager.default
        let staged = try stage(source, for: target)
        var cleanStage = true
        defer {
            if cleanStage { try? manager.removeItem(at: staged.deletingLastPathComponent()) }
        }
        let new = try inspect(staged)
        try manager.createDirectory(at: backups, withIntermediateDirectories: true)
        // The archive must survive cleanup of the temporary directory and stay out of Launch Services.
        let archive = backups.appendingPathComponent("VectorScroll-\(UUID().uuidString).app.archived")
        try manager.copyItem(at: target, to: archive)
        guard try inspect(target) == expected,
              manager.contentsEqual(atPath: archive.path, andPath: target.path) else { throw Failure.changed }
        guard runningCopies(at: target).isEmpty else { throw Failure.stillRunning }
        try exchange(staged, target)
        cleanStage = false
        do {
            guard try inspect(staged) == expected, try inspect(target) == new,
                  manager.contentsEqual(atPath: source.path, andPath: target.path),
                  manager.contentsEqual(atPath: archive.path, andPath: staged.path)
            else { throw Failure.changed }
            try await launch()
            cleanStage = true
        } catch {
            // If another installer won a race, never overwrite its result or remove the displaced item.
            guard (try? inspect(target)) == new, runningCopies(at: target).isEmpty,
                  (try? exchange(staged, target)) != nil,
                  (try? inspect(staged)) == new, (try? inspect(target)) == expected
            else { throw Failure.recovery(archive) }
            cleanStage = true
            throw Failure.restored
        }
    }

    @MainActor private static func runningCopies(at target: URL) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
            $0 != .current && !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path
        }
    }

    @MainActor static func install(model: Runtime, replacing: Bool = false) {
        guard !model.relaunching else { return }
        model.stop()
        let source = Bundle.main.bundleURL
        let destination = replacing ? existing : nil
        let previous = destination.flatMap { try? inspect($0) }
        guard !installed(source), let incoming = try? inspect(source), incoming.identifier == identifier else {
            NSAlert(error: Failure.invalidCopy).runModal()
            return
        }

        // The running download is the source. The Save panel grants access only to the destination.
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.nameFieldStringValue = filename
        panel.directoryURL = destination?.deletingLastPathComponent() ?? personalFolder
        panel.isExtensionHidden = false
        panel.canCreateDirectories = !replacing
        if let previous {
            panel.title = "Замена VectorScroll"
            panel.prompt = "Заменить"
            let same = previous.label == incoming.label
            let change = same ? "Переустановка \(incoming.label)" : "\(previous.label) → \(incoming.label)"
            panel.message = "\(change). Установленная копия закроется и будет сохранена. macOS может снова запросить доступ к прокрутке."
        } else {
            panel.title = "Установка VectorScroll"
            panel.prompt = "Установить"
            panel.message = "Выберите личную или общую папку «Программы». Сохраните имя VectorScroll.app."
        }
        guard panel.runModal() == .OK, let selected = panel.url else { return }
        guard installed(selected), selected.lastPathComponent == filename else {
            NSAlert(error: Failure.wrongTarget).runModal()
            return
        }
        if let destination, let previous {
            guard selected.standardizedFileURL.path == destination.standardizedFileURL.path else {
                NSAlert(error: Failure.wrongTarget).runModal()
                return
            }
            replace(model: model, selected: selected, expected: previous)
            return
        }
        do {
            try copyBundle(from: source, to: selected)
            relaunch(model: model, at: selected)
        } catch Failure.exists {
            // Access to an existing package may only become available through the Save panel.
            guard let previous = try? inspect(selected), previous.identifier == identifier else {
                NSAlert(error: Failure.wrongTarget).runModal()
                return
            }
            let alert = NSAlert()
            alert.messageText = "Заменить VectorScroll \(previous.label) на \(incoming.label)?"
            alert.informativeText = "\(selected.path)\n\nПрежняя версия закроется и будет сохранена. macOS может снова запросить доступ."
            alert.addButton(withTitle: "Заменить")
            alert.addButton(withTitle: "Отмена").keyEquivalent = "\u{1b}"
            if alert.runModal() == .alertFirstButtonReturn {
                replace(model: model, selected: selected, expected: previous)
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @MainActor private static func replace(model: Runtime, selected: URL, expected: Package) {
        guard model.beginRelaunch() else { return }
        Task { @MainActor in
            do {
                guard (try? inspect(selected)) == expected else { throw Failure.changed }
                let copies = runningCopies(at: selected)
                for copy in copies where !copy.terminate() && !copy.isTerminated {
                    throw Failure.stillRunning
                }
                for _ in 0..<40 {
                    if runningCopies(at: selected).isEmpty { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard runningCopies(at: selected).isEmpty else { throw Failure.stillRunning }
                try await replaceBundle(from: Bundle.main.bundleURL, at: selected, expected: expected,
                                        backups: backups) {
                    try await launch(selected)
                }
                NSApp.terminate(nil)
            } catch {
                model.cancelRelaunch()
                let alert = NSAlert()
                alert.messageText = "Замена не завершена"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "Закрыть")
                if FileManager.default.fileExists(atPath: backups.path) {
                    alert.addButton(withTitle: "Резервные копии")
                }
                if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(backups) }
            }
        }
    }

    @MainActor private static func launch(_ target: URL) async throws {
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.allowsRunningApplicationSubstitution = false
        options.activates = true
        let running = try await NSWorkspace.shared.openApplication(at: target, configuration: options)
        guard running != .current, !running.isTerminated,
              running.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path
        else { throw Failure.launchFailed }
        NSApp.yieldActivation(to: running)
        running.activate(from: .current, options: [])
    }

    @MainActor static func relaunch(model: Runtime, at target: URL = Bundle.main.bundleURL) {
        guard model.beginRelaunch() else { return }
        Task { @MainActor in
            do {
                try await launch(target)
                NSApp.terminate(nil)
            } catch {
                model.cancelRelaunch()
                NSAlert(error: error).runModal()
            }
        }
    }
}

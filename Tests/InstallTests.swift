import Combine
import Foundation

@main @MainActor
struct InstallTests {
    static func main() async throws {
        await reportsRepeatedChecks()
        await flagsMissingTrigger()
        preventsDuplicateRelaunches()
        try verifiesInstallation()
        try await replacesAndRestoresInstalledCopy()
        print("Installation: all checks passed")
    }

    static func reportsRepeatedChecks() async {
        // Avoid registering a real shortcut or mouse tap in the test session.
        var preferences = Preferences()
        preferences.enabled = false
        var granted = false
        let model = Runtime(preferences: preferences, hasAccess: { granted })
        var states: [Runtime.CheckState] = []
        let observer = model.$checkState.sink { states.append($0) }
        defer { observer.cancel() }
        for _ in 0..<2 {
            states.removeAll()
            await model.checkConnection()
            precondition(states == [.checking, .finished])
            precondition(model.setupStatus == .denied && !model.requested)
        }
        granted = true
        model.refresh()
        precondition(model.setupStatus == .paused)
        granted = false
        model.refresh()
        precondition(model.setupStatus == .denied)
    }

    static func flagsMissingTrigger() async {
        var preferences = Preferences()
        preferences.button = 0
        preferences.shortcut = .none
        let unconfigured = Runtime(preferences: preferences, hasAccess: { true })
        await unconfigured.checkConnection()
        precondition(unconfigured.setupStatus == .needsTrigger)
        precondition(!unconfigured.issues.isEmpty)
    }

    static func preventsDuplicateRelaunches() {
        var preferences = Preferences()
        preferences.enabled = false
        var granted = false
        let model = Runtime(preferences: preferences, hasAccess: { granted })
        precondition(model.beginRelaunch())
        precondition(!model.beginRelaunch())
        granted = true
        model.refresh()
        model.reconnect()
        precondition(!model.access && !model.mouseReady && !model.shortcutReady)
        model.cancelRelaunch()
        precondition(model.access && !model.relaunching)
        precondition(model.beginRelaunch())
        model.cancelRelaunch()
    }

    static func verifiesInstallation() throws {
        for folder in Installation.folders {
            precondition(Installation.installed(folder.appendingPathComponent("VectorScroll.app")))
        }
        let manager = FileManager.default
        let box = manager.temporaryDirectory.appendingPathComponent("VectorScroll-\(UUID().uuidString)")
        try manager.createDirectory(at: box, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: box) }
        let app = box.appendingPathComponent("VectorScroll.app")
        let fixture = box.appendingPathComponent("Source.app")
        let executable = fixture.appendingPathComponent("Contents/MacOS/VectorScroll")
        try manager.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Placeholder bytes only. No executable is launched by this test.
        try Data([1, 2, 3]).write(to: executable)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let incomplete = box.appendingPathComponent("Incomplete.app")
        try manager.copyItem(at: fixture, to: incomplete)
        do {
            try Installation.copyBundle(from: incomplete, to: app)
            preconditionFailure("An app without bundle metadata was accepted")
        } catch Installation.Failure.invalidCopy {}
        precondition(!manager.fileExists(atPath: app.path))
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "test.vectorscroll.fixture", "CFBundleExecutable": "VectorScroll",
            "CFBundlePackageType": "APPL"
        ], format: .xml, options: 0)
        try plist.write(to: fixture.appendingPathComponent("Contents/Info.plist"))
        precondition(!Installation.installed(app))
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: executable.path)
        do {
            try Installation.copyBundle(from: fixture, to: app)
            preconditionFailure("An app without executable permissions was accepted")
        } catch Installation.Failure.invalidCopy {}
        precondition(!manager.fileExists(atPath: app.path))
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        // A relative link may break on relocation. An absolute one may still point
        // outside the bundle even when both locations pass a byte comparison.
        let nested = box.appendingPathComponent("Nested")
        try manager.createDirectory(at: nested, withIntermediateDirectories: false)
        let linked = nested.appendingPathComponent("Linked.app")
        try manager.copyItem(at: fixture, to: linked)
        let link = linked.appendingPathComponent("Contents/MacOS/VectorScroll")
        try manager.moveItem(at: link, to: nested.appendingPathComponent("helper"))
        let linkTargets = ["../../../helper", executable.path]
        for destination in linkTargets {
            try manager.createSymbolicLink(atPath: link.path, withDestinationPath: destination)
            precondition(manager.isExecutableFile(atPath: link.path))
            do {
                try Installation.copyBundle(from: linked, to: app)
                preconditionFailure("An app with a linked executable was accepted")
            } catch Installation.Failure.invalidCopy {}
            precondition(!manager.fileExists(atPath: app.path), "Rejected copy blocks the next installation")
            try manager.removeItem(at: link)
        }
        try Installation.copyBundle(from: fixture, to: app)
        precondition(manager.contentsEqual(atPath: fixture.path, andPath: app.path))
        try Data([4, 5]).write(to: executable)
        do {
            try Installation.copyBundle(from: fixture, to: app)
            preconditionFailure("An existing app was overwritten")
        } catch Installation.Failure.exists {}
        let preserved = try Data(contentsOf: app.appendingPathComponent("Contents/MacOS/VectorScroll"))
        precondition(preserved == Data([1, 2, 3]))
        do {
            try Installation.copyBundle(from: fixture, to: box.appendingPathComponent("Wrong.app"))
            preconditionFailure("Unexpected target accepted")
        } catch Installation.Failure.wrongTarget {}
    }

    static func replacesAndRestoresInstalledCopy() async throws {
        let manager = FileManager.default
        let box = manager.temporaryDirectory.appendingPathComponent("Replacement-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: box) }
        let source = box.appendingPathComponent("Download.app")
        let target = box.appendingPathComponent(Installation.filename)
        let backups = box.appendingPathComponent("Backups")
        let binary = source.appendingPathComponent("Contents/MacOS/VectorScroll")
        let info = source.appendingPathComponent("Contents/Info.plist")
        try manager.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: binary)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        func writeMetadata(_ identifier: String, _ version: String) throws {
            let plist = try PropertyListSerialization.data(fromPropertyList: [
                "CFBundleIdentifier": identifier, "CFBundleExecutable": "VectorScroll",
                "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version
            ], format: .xml, options: 0)
            try plist.write(to: info)
        }
        try writeMetadata(Installation.identifier, "1.5")
        try Installation.copyBundle(from: source, to: target)
        let old = try Installation.inspect(target)
        try writeMetadata("test.other", "1.6")
        do {
            try await Installation.replaceBundle(from: source, at: target, expected: old, backups: backups) {
                preconditionFailure("Launched another application")
            }
            preconditionFailure("Unexpected bundle identifier accepted")
        } catch Installation.Failure.changed {}
        try writeMetadata(Installation.identifier, "1.6")
        try Data([2]).write(to: binary)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try await Installation.replaceBundle(from: source, at: target, expected: old, backups: backups) {
            precondition(manager.contentsEqual(atPath: source.path, andPath: target.path))
        }
        let current = try Installation.inspect(target)
        precondition(current.version == "1.6")
        let archives = try manager.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
        precondition(archives.count == 1)
        let saved = try Installation.inspect(archives[0])
        let bytes = try Data(contentsOf: archives[0].appendingPathComponent("Contents/MacOS/VectorScroll"))
        precondition(saved.version == old.version && bytes == Data([1]))
        do {
            try await Installation.replaceBundle(from: source, at: target, expected: old, backups: backups) {
                preconditionFailure("Launched a stale selection")
            }
            preconditionFailure("Replaced a bundle that changed after confirmation")
        } catch Installation.Failure.changed {}
        do {
            try await Installation.replaceBundle(from: archives[0], at: target, expected: current, backups: backups) {
                precondition(manager.contentsEqual(atPath: target.path, andPath: archives[0].path))
                throw Installation.Failure.launchFailed
            }
            preconditionFailure("Failed launch reported as successful")
        } catch Installation.Failure.restored {}
        let restored = try Installation.inspect(target)
        precondition(restored == current && manager.contentsEqual(atPath: source.path, andPath: target.path))
        try await Installation.replaceBundle(from: source, at: target, expected: restored, backups: backups) {
            precondition(manager.contentsEqual(atPath: source.path, andPath: target.path))
        }
    }
}

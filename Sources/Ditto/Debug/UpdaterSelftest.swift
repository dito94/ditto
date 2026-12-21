#if DEBUG
import Foundation

/// `Clawdio --updater-selftest`: tests semver comparison, URL allowlist, Ed25519 signing/verification,
/// and staged zip extraction/validation in an isolated temp folder.
enum UpdaterSelftest {
    static func run() -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var passed = true

        func check(_ name: String, _ ok: Bool, _ got: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(got.isEmpty ? "" : ": \(got)")")
            if !ok { passed = false }
        }

        // 1. Semver parsing & comparisons
        check("0.2.2 < 0.2.3", AppVersion("0.2.2")! < AppVersion("0.2.3")!)
        check("0.2.2 < 0.10.0", AppVersion("0.2.2")! < AppVersion("0.10.0")!)
        check("v0.3.0 == 0.3.0", AppVersion("v0.3.0")! == AppVersion("0.3.0")!)
        check("1.0.0 > 0.9.9", AppVersion("1.0.0")! > AppVersion("0.9.9")!)
        check("0.2.2 == 0.2.2", AppVersion("0.2.2")! == AppVersion("0.2.2")!)
        check("invalid version rejected", AppVersion("not-a-version") == nil)

        // 2. Download URL allowlist
        check("allows github.com https", UpdateCrypto.isAllowedDownloadURL(URL(string: "https://github.com/dito94/ditto/releases/download/v0.2.4/Ditto-0.2.4.zip")!))
        check("allows objects.githubusercontent.com https", UpdateCrypto.isAllowedDownloadURL(URL(string: "https://objects.githubusercontent.com/abc/Ditto.zip")!))
        check("rejects http github.com", !UpdateCrypto.isAllowedDownloadURL(URL(string: "http://github.com/dito94/ditto/Ditto.zip")!))
        check("rejects untrusted host", !UpdateCrypto.isAllowedDownloadURL(URL(string: "https://evil.example.com/Ditto.zip")!))

        // 3. Ed25519 sign & verify round-trip
        let keys = UpdateCrypto.generateKeypair()
        let otherKeys = UpdateCrypto.generateKeypair()
        let derivedPub = try? UpdateCrypto.publicKeyBase64(fromPrivateKeyBase64: keys.privateKeyBase64)
        check("derived public key matches", derivedPub == keys.publicKeyBase64)

        let fakeSHA = String(repeating: "ab", count: 32)
        let signature = try? UpdateCrypto.sign(version: "0.2.3", sha256: fakeSHA, privateKeyBase64: keys.privateKeyBase64)
        check("valid signature verifies", signature.map {
            UpdateCrypto.verify(version: "0.2.3", sha256: fakeSHA, signatureBase64: $0, publicKeyBase64: keys.publicKeyBase64)
        } ?? false)
        check("tampered version rejected", signature.map {
            !UpdateCrypto.verify(version: "0.2.4", sha256: fakeSHA, signatureBase64: $0, publicKeyBase64: keys.publicKeyBase64)
        } ?? false)
        check("tampered sha256 rejected", signature.map {
            !UpdateCrypto.verify(version: "0.2.3", sha256: String(repeating: "cd", count: 32), signatureBase64: $0, publicKeyBase64: keys.publicKeyBase64)
        } ?? false)
        check("wrong public key rejected", signature.map {
            !UpdateCrypto.verify(version: "0.2.3", sha256: fakeSHA, signatureBase64: $0, publicKeyBase64: otherKeys.publicKeyBase64)
        } ?? false)
        check("malformed base64 rejected", !UpdateCrypto.verify(version: "0.2.3", sha256: fakeSHA, signatureBase64: "!!!", publicKeyBase64: keys.publicKeyBase64))

        // 4. Staged zip extraction & bundle ID validation
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ditto-updater-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        func makeZippedApp(name: String, bundleID: String) -> URL? {
            let work = root.appendingPathComponent(name, isDirectory: true)
            let app = work.appendingPathComponent("Ditto.app", isDirectory: true)
            let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
            let plistURL = app.appendingPathComponent("Contents/Info.plist")
            let execURL = macos.appendingPathComponent("Ditto")
            let zipURL = work.appendingPathComponent("\(name).zip")
            do {
                try fm.createDirectory(at: macos, withIntermediateDirectories: true)
                try Data("#!/bin/sh\nexit 0\n".utf8).write(to: execURL)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
                let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "Ditto", "CFBundleShortVersionString": "0.2.3"]
                let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try plistData.write(to: plistURL)

                let zipProc = Process()
                zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                zipProc.arguments = ["-c", "-k", "--keepParent", app.path, zipURL.path]
                zipProc.standardOutput = FileHandle.nullDevice
                zipProc.standardError = FileHandle.nullDevice
                try zipProc.run()
                zipProc.waitUntilExit()
                return zipProc.terminationStatus == 0 ? zipURL : nil
            } catch {
                return nil
            }
        }

        if let goodZip = makeZippedApp(name: "good", bundleID: "dev.clawdio.notch") {
            let zipSHA = try? UpdateCrypto.sha256Hex(of: goodZip)
            check("sha256Hex non-empty", zipSHA?.count == 64)
            if let staged = try? UpdateStaging.extractAndValidate(archiveURL: goodZip) {
                check("valid zip extracted & validated", fm.isExecutableFile(atPath: staged.appendingPathComponent("Contents/MacOS/Ditto").path))
                try? fm.removeItem(at: staged.deletingLastPathComponent())
            } else {
                check("valid zip extracted & validated", false)
            }
            if let staged = try? UpdateStaging.extractAndValidate(archiveURL: goodZip, expectedVersion: "0.2.3") {
                check("announced version accepted", true)
                try? fm.removeItem(at: staged.deletingLastPathComponent())
            } else {
                check("announced version accepted", false)
            }
            do {
                let staged = try UpdateStaging.extractAndValidate(archiveURL: goodZip, expectedVersion: "0.2.4")
                try? fm.removeItem(at: staged.deletingLastPathComponent())
                check("another version than announced rejected", false)
            } catch {
                check("another version than announced rejected", true)
            }
        } else {
            check("created test zip", false)
        }

        if let badZip = makeZippedApp(name: "bad", bundleID: "com.evil.fake") {
            do {
                let staged = try UpdateStaging.extractAndValidate(archiveURL: badZip)
                try? fm.removeItem(at: staged.deletingLastPathComponent())
                check("wrong bundle ID zip rejected", false)
            } catch {
                check("wrong bundle ID zip rejected", true)
            }
        }

        // 5. Staged DMG mounting, extraction & bundle ID validation
        func makeDmgApp(name: String, bundleID: String) -> URL? {
            let work = root.appendingPathComponent("dmg-\(name)", isDirectory: true)
            let stage = work.appendingPathComponent("stage", isDirectory: true)
            let app = stage.appendingPathComponent("Ditto.app", isDirectory: true)
            let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
            let plistURL = app.appendingPathComponent("Contents/Info.plist")
            let execURL = macos.appendingPathComponent("Ditto")
            let dmgURL = work.appendingPathComponent("\(name).dmg")
            do {
                try fm.createDirectory(at: macos, withIntermediateDirectories: true)
                try Data("#!/bin/sh\nexit 0\n".utf8).write(to: execURL)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
                let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "Ditto", "CFBundleShortVersionString": "0.2.3"]
                let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try plistData.write(to: plistURL)

                let dmgProc = Process()
                dmgProc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                dmgProc.arguments = ["create", "-volname", "DittoTest", "-srcfolder", stage.path, "-fs", "HFS+", "-format", "UDZO", "-ov", dmgURL.path]
                dmgProc.standardOutput = FileHandle.nullDevice
                dmgProc.standardError = FileHandle.nullDevice
                try dmgProc.run()
                dmgProc.waitUntilExit()
                return dmgProc.terminationStatus == 0 ? dmgURL : nil
            } catch {
                return nil
            }
        }

        if let goodDmg = makeDmgApp(name: "good", bundleID: "dev.clawdio.notch") {
            if let staged = try? UpdateStaging.extractAndValidate(archiveURL: goodDmg) {
                check("valid dmg mounted & validated", fm.isExecutableFile(atPath: staged.appendingPathComponent("Contents/MacOS/Ditto").path))
                try? fm.removeItem(at: staged.deletingLastPathComponent())
            } else {
                check("valid dmg mounted & validated", false)
            }
        } else {
            check("created test dmg", false)
        }

        if let badDmg = makeDmgApp(name: "bad", bundleID: "com.evil.fake") {
            do {
                let staged = try UpdateStaging.extractAndValidate(archiveURL: badDmg)
                try? fm.removeItem(at: staged.deletingLastPathComponent())
                check("wrong bundle ID dmg rejected", false)
            } catch {
                check("wrong bundle ID dmg rejected", true)
            }
        }

        // 6. The relauncher: swaps the apps and opens the new one; when it can't, the old one is back and opened.
        // (Plain folders as apps, and an `open` of its own that only notes what it was asked to open.)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let opened = root.appendingPathComponent("opened.txt")
        try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try? Data("#!/bin/sh\necho \"$1\" >> '\(opened.path)'\n".utf8).write(to: bin.appendingPathComponent("open"))
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("open").path)

        func relaunch(_ name: String, installed: Bool, staged: Bool) -> (status: Int32, content: String?, opened: Bool, leftovers: [String]) {
            let place = root.appendingPathComponent("relaunch-\(name)", isDirectory: true)
            let staging = root.appendingPathComponent("staging-\(name)", isDirectory: true)
            let target = place.appendingPathComponent("Ditto.app", isDirectory: true)
            let fresh = staging.appendingPathComponent("Ditto.app", isDirectory: true)
            try? fm.createDirectory(at: place, withIntermediateDirectories: true)
            try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for (app, exists, text) in [(target, installed, "old"), (fresh, staged, "new")] where exists {
                try? fm.createDirectory(at: app, withIntermediateDirectories: true)
                try? Data(text.utf8).write(to: app.appendingPathComponent("which"))
            }
            try? fm.removeItem(at: opened)
            let gone = Process() // a pid that no longer runs
            gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
            guard (try? gone.run()) != nil else { return (-1, nil, false, []) }
            gone.waitUntilExit()
            let script = Process()
            script.executableURL = URL(fileURLWithPath: "/bin/sh")
            script.arguments = ["-c", UpdateStaging.relauncher, "ditto-updater", String(gone.processIdentifier), fresh.path, target.path, staging.path]
            script.environment = ["PATH": bin.path + ":/usr/bin:/bin"]
            script.standardError = FileHandle.nullDevice
            guard (try? script.run()) != nil else { return (-1, nil, false, []) }
            script.waitUntilExit()
            let asked = (try? String(contentsOf: opened, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            var left = ((try? fm.contentsOfDirectory(atPath: place.path)) ?? []).filter { $0 != "Ditto.app" }
            if fm.fileExists(atPath: staging.path) { left.append("staging") }
            return (script.terminationStatus, try? String(contentsOf: target.appendingPathComponent("which"), encoding: .utf8), asked == target.path, left)
        }
        let swapped = relaunch("swap", installed: true, staged: true)
        check("relauncher: new app in place and opened", swapped.status == 0 && swapped.content == "new" && swapped.opened && swapped.leftovers.isEmpty, "\(swapped)")
        let first = relaunch("first", installed: false, staged: true)
        check("relauncher: nothing installed yet", first.status == 0 && first.content == "new" && first.opened, "\(first)")
        let failed = relaunch("failed", installed: true, staged: false)
        check("relauncher: failed swap puts the old app back and opens it",
              failed.status == 1 && failed.content == "old" && failed.opened && failed.leftovers.isEmpty, "\(failed)")

        return (lines, passed)
    }
}
#endif

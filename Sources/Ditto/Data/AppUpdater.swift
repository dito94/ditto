import AppKit
import CryptoKit
import Foundation
import Observation

struct UpdateManifest: Codable, Equatable, Sendable {
    let version: String
    let url: String
    let sha256: String
    let signature: String
    let notes: String?
}

struct AppVersion: Comparable, Equatable {
    let components: [Int]

    init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = (trimmed.hasPrefix("v") || trimmed.hasPrefix("V")) ? String(trimmed.dropFirst()) : trimmed
        let parts = stripped.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var nums: [Int] = []
        for part in parts {
            // Strip any prerelease/build metadata suffix if present on the final segment (e.g. 0.2.3-rc1 -> 3).
            let digits = part.prefix(while: { $0.isNumber })
            guard !digits.isEmpty, let value = Int(digits) else { return nil }
            nums.append(value)
        }
        self.components = nums
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for i in 0..<count {
            let l = i < lhs.components.count ? lhs.components[i] : 0
            let r = i < rhs.components.count ? rhs.components[i] : 0
            if l != r { return l < r }
        }
        return false
    }
}

enum UpdateError: LocalizedError {
    case invalidManifest
    case untrustedURL
    case badStatus(Int)
    case shaMismatch
    case invalidSignature
    case extractFailed(String)
    case invalidBundle(String)
    case notWritable(String)

    var errorDescription: String? {
        switch self {
        case .invalidManifest: "Invalid update manifest"
        case .untrustedURL: "Untrusted update download URL"
        case .badStatus(let code): code == 404 ? "No releases published yet" : "HTTP \(code)"
        case .shaMismatch: "Download checksum mismatch"
        case .invalidSignature: "Update signature verification failed"
        case .extractFailed(let msg): "Failed to unpack update: \(msg)"
        case .invalidBundle(let msg): "Invalid app bundle: \(msg)"
        case .notWritable(let msg): msg
        }
    }
}

enum UpdateCrypto {
    static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = autoreleasepool { handle.readData(ofLength: 65_536) }
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalPayload(version: String, sha256: String) -> Data {
        Data("ditto-update-v1:\(version):\(sha256.lowercased())".utf8)
    }

    static func generateKeypair() -> (privateKeyBase64: String, publicKeyBase64: String) {
        let privateKey = Curve25519.Signing.PrivateKey()
        return (
            privateKey.rawRepresentation.base64EncodedString(),
            privateKey.publicKey.rawRepresentation.base64EncodedString()
        )
    }

    static func publicKeyBase64(fromPrivateKeyBase64 rawBase64: String) throws -> String {
        guard let raw = Data(base64Encoded: rawBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw UpdateError.invalidSignature
        }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        return key.publicKey.rawRepresentation.base64EncodedString()
    }

    static func sign(version: String, sha256: String, privateKeyBase64: String) throws -> String {
        guard let raw = Data(base64Encoded: privateKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw UpdateError.invalidSignature
        }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        let payload = canonicalPayload(version: version, sha256: sha256)
        let sig = try key.signature(for: payload)
        return sig.base64EncodedString()
    }

    static func verify(version: String, sha256: String, signatureBase64: String, publicKeyBase64: String) -> Bool {
        guard
            let pubData = Data(base64Encoded: publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
            let sigData = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
            let pubKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData)
        else { return false }
        let payload = canonicalPayload(version: version, sha256: sha256)
        return pubKey.isValidSignature(sigData, for: payload)
    }

    static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        let exact = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"]
        return exact.contains(host) || host.hasSuffix(".githubusercontent.com")
    }
}

enum UpdateStaging {
    /// Unpacks a downloaded archive and checks that what's inside is Ditto — and, given `expectedVersion`, the version the
    /// signed manifest announced: an older app under a newer number would be installed again at every check.
    static func extractAndValidate(archiveURL: URL, expectedBundleID: String = "dev.clawdio.notch", expectedVersion: String? = nil) throws -> URL {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("ditto-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        do {
            if archiveURL.pathExtension.lowercased() == "dmg" {
                let mountDir = stagingDir.appendingPathComponent("mnt", isDirectory: true)
                try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)
                defer {
                    ChildProcess.run("/usr/bin/hdiutil", ["detach", mountDir.path, "-force", "-quiet"])
                    try? fm.removeItem(at: mountDir)
                }

                let attach = Process()
                attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                attach.arguments = ["attach", archiveURL.path, "-mountpoint", mountDir.path, "-nobrowse", "-readonly", "-quiet"]
                attach.standardInput = FileHandle.nullDevice
                let errPipe = Pipe()
                attach.standardOutput = FileHandle.nullDevice
                attach.standardError = errPipe
                try attach.run()
                attach.waitUntilExit()
                if attach.terminationStatus != 0 {
                    let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "exit \(attach.terminationStatus)"
                    throw UpdateError.extractFailed(err.trimmingCharacters(in: .whitespacesAndNewlines))
                }

                let mountedApp = mountDir.appendingPathComponent("Ditto.app", isDirectory: true)
                let stagedApp = stagingDir.appendingPathComponent("Ditto.app", isDirectory: true)
                guard fm.fileExists(atPath: mountedApp.path) else {
                    throw UpdateError.invalidBundle("Ditto.app not found in DMG")
                }

                let copy = Process()
                copy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                copy.arguments = [mountedApp.path, stagedApp.path]
                copy.standardInput = FileHandle.nullDevice
                let copyErr = Pipe()
                copy.standardOutput = FileHandle.nullDevice
                copy.standardError = copyErr
                try copy.run()
                copy.waitUntilExit()
                if copy.terminationStatus != 0 {
                    let err = String(data: copyErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "exit \(copy.terminationStatus)"
                    throw UpdateError.extractFailed(err.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            } else {
                let unzip = Process()
                unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                unzip.arguments = ["-xk", archiveURL.path, stagingDir.path]
                unzip.standardInput = FileHandle.nullDevice
                let errPipe = Pipe()
                unzip.standardError = errPipe
                unzip.standardOutput = FileHandle.nullDevice
                try unzip.run()
                unzip.waitUntilExit()
                if unzip.terminationStatus != 0 {
                    let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "exit \(unzip.terminationStatus)"
                    throw UpdateError.extractFailed(err.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }

            let appURL = stagingDir.appendingPathComponent("Ditto.app", isDirectory: true)
            let executable = appURL.appendingPathComponent("Contents/MacOS/Ditto")
            let plistURL = appURL.appendingPathComponent("Contents/Info.plist")

            guard fm.fileExists(atPath: appURL.path), fm.isExecutableFile(atPath: executable.path) else {
                throw UpdateError.invalidBundle("Missing Ditto.app executable")
            }
            guard
                let plistData = try? Data(contentsOf: plistURL),
                let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                let bundleID = plist["CFBundleIdentifier"] as? String,
                bundleID == expectedBundleID
            else {
                throw UpdateError.invalidBundle("Unexpected bundle identifier")
            }
            if let expectedVersion {
                let version = plist["CFBundleShortVersionString"] as? String ?? "none"
                guard let found = AppVersion(version), found == AppVersion(expectedVersion) else {
                    throw UpdateError.invalidBundle("Version \(version) instead of \(expectedVersion)")
                }
            }

            // Strip quarantine attribute if present so relaunch isn't blocked.
            ChildProcess.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", appURL.path])

            return appURL
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    /// Puts the staged app in the installed one's place once Ditto (`$1`) has quit, and opens it. Whatever goes wrong,
    /// there is a Ditto in place and running again at the end. Arguments: pid, staged app, installed app, staging folder.
    static let relauncher = """
    PID="$1"
    STAGED="$2"
    TARGET="$3"
    STAGING_ROOT="$4"
    BACKUP="${TARGET}.backup.${PID}"
    i=0
    while kill -0 "$PID" 2>/dev/null; do
        # Still running after 15 s: never swap the app under it. It tries again at its next check.
        if [ "$i" -ge 60 ]; then rm -rf "$STAGING_ROOT"; exit 1; fi
        sleep 0.25
        i=$((i + 1))
    done
    STATUS=1
    rm -rf "$BACKUP"
    if [ ! -e "$TARGET" ] || mv "$TARGET" "$BACKUP"; then
        if mv "$STAGED" "$TARGET"; then
            STATUS=0
            rm -rf "$BACKUP"
        elif [ -e "$BACKUP" ]; then
            rm -rf "$TARGET"
            mv "$BACKUP" "$TARGET"
        fi
    fi
    rm -rf "$STAGING_ROOT"
    open "$TARGET"
    exit $STATUS
    """
}

@MainActor @Observable
final class AppUpdater {
    static let shared = AppUpdater()

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(UpdateManifest)
        case downloading
        case readyToInstall(UpdateManifest, URL)
        case installing
        case failed(String)
    }

    private enum Keys {
        static let autoUpdate = "clawdio.autoUpdate"
    }

    private(set) var status: Status = .idle
    private(set) var autoUpdate: Bool
    private(set) var lastChecked: Date?

    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var inFlight = false

    private init() {
        self.autoUpdate = UserDefaults.standard.object(forKey: Keys.autoUpdate) as? Bool ?? true
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    var repo: String {
        (Bundle.main.infoDictionary?["DittoUpdateRepo"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var publicKey: String {
        (Bundle.main.infoDictionary?["DittoUpdatePublicKey"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool {
        !repo.isEmpty && !publicKey.isEmpty
    }

    var pendingManifest: UpdateManifest? {
        switch status {
        case .available(let manifest), .readyToInstall(let manifest, _):
            manifest
        default:
            nil
        }
    }

    func setAutoUpdate(_ enabled: Bool) {
        autoUpdate = enabled
        UserDefaults.standard.set(enabled, forKey: Keys.autoUpdate)
    }

    func start() {
        guard isConfigured, loopTask == nil else { return }
        #if DEBUG
        if ProcessInfo.processInfo.environment["CLAWDIO_NO_USAGE"] != nil { return }
        #endif
        loopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                guard let self else { return }
                await self.check(userInitiated: false)
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    func check(userInitiated: Bool) async {
        guard isConfigured else {
            if userInitiated { status = .failed("Updates not configured") }
            return
        }
        guard !inFlight else { return }
        // One is downloaded already (macOS clears old temporary files: then it is fetched again).
        if case .readyToInstall(_, let stagedApp) = status {
            if FileManager.default.fileExists(atPath: stagedApp.path) {
                if !userInitiated, autoUpdate, !PomodoroStore.shared.isActive { applyStagedUpdate(stagedApp) }
                return
            }
            status = .idle
        }

        inFlight = true
        defer { inFlight = false }

        if userInitiated || status == .idle || status == .upToDate || isFailed {
            status = .checking
        }

        guard let feedURL = URL(string: "https://github.com/\(repo)/releases/latest/download/latest.json") else {
            status = .failed("Invalid update repository")
            return
        }

        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Ditto/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw UpdateError.invalidManifest
            }
            guard http.statusCode == 200 else {
                throw UpdateError.badStatus(http.statusCode)
            }

            let manifest = try JSONDecoder().decode(UpdateManifest.self, from: data)
            lastChecked = .now

            guard let remoteVer = AppVersion(manifest.version), let localVer = AppVersion(currentVersion) else {
                throw UpdateError.invalidManifest
            }
            guard remoteVer > localVer else {
                status = userInitiated ? .upToDate : .idle
                return
            }

            status = .available(manifest)
            if autoUpdate && !userInitiated {
                await downloadAndStage(manifest, applyWhenReady: true)
            }
        } catch {
            if userInitiated {
                status = .failed(error.localizedDescription)
            } else if pendingManifest == nil {
                status = .idle // (an update already found stays offered)
            }
        }
    }

    func installPending() async {
        switch status {
        case .readyToInstall(_, let stagedApp) where FileManager.default.fileExists(atPath: stagedApp.path):
            applyStagedUpdate(stagedApp)
        case .available(let manifest):
            guard !inFlight else { return }
            inFlight = true
            defer { inFlight = false }
            await downloadAndStage(manifest, applyWhenReady: true, forceApply: true)
        default:
            await check(userInitiated: true)
            if case .available(let manifest) = status {
                inFlight = true
                defer { inFlight = false }
                await downloadAndStage(manifest, applyWhenReady: true, forceApply: true)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    private func downloadAndStage(_ manifest: UpdateManifest, applyWhenReady: Bool, forceApply: Bool = false) async {
        guard let downloadURL = URL(string: manifest.url), UpdateCrypto.isAllowedDownloadURL(downloadURL) else {
            status = .failed(UpdateError.untrustedURL.localizedDescription)
            return
        }

        status = .downloading
        let pubKey = publicKey
        let fm = FileManager.default
        let ext = downloadURL.pathExtension.isEmpty ? "dmg" : downloadURL.pathExtension.lowercased()
        let tempArchive = fm.temporaryDirectory.appendingPathComponent("ditto-download-\(UUID().uuidString).\(ext)")

        do {
            var request = URLRequest(url: downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue("Ditto/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (downloadedURL, response) = try await URLSession.shared.download(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.badStatus(http.statusCode)
            }
            try? fm.removeItem(at: tempArchive)
            try fm.moveItem(at: downloadedURL, to: tempArchive)
            defer { try? fm.removeItem(at: tempArchive) }

            let stagedApp = try await Task.detached(priority: .utility) {
                let actualSHA = try UpdateCrypto.sha256Hex(of: tempArchive)
                guard actualSHA.caseInsensitiveCompare(manifest.sha256) == .orderedSame else {
                    throw UpdateError.shaMismatch
                }
                guard UpdateCrypto.verify(
                    version: manifest.version,
                    sha256: actualSHA,
                    signatureBase64: manifest.signature,
                    publicKeyBase64: pubKey
                ) else {
                    throw UpdateError.invalidSignature
                }
                return try UpdateStaging.extractAndValidate(archiveURL: tempArchive, expectedVersion: manifest.version)
            }.value

            status = .readyToInstall(manifest, stagedApp)
            if applyWhenReady && (forceApply || !PomodoroStore.shared.isActive) {
                applyStagedUpdate(stagedApp)
            }
        } catch {
            try? fm.removeItem(at: tempArchive)
            status = .failed(error.localizedDescription)
        }
    }

    private func applyStagedUpdate(_ stagedApp: URL) {
        let fm = FileManager.default
        let bundleURL = Bundle.main.bundleURL
        let targetURL: URL

        if bundleURL.path.hasSuffix(".app"),
           !bundleURL.path.contains("/AppTranslocation/"),
           fm.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path) {
            targetURL = bundleURL
        } else if fm.isWritableFile(atPath: "/Applications") {
            targetURL = URL(fileURLWithPath: "/Applications/Ditto.app")
        } else {
            status = .failed(UpdateError.notWritable("Move Ditto to /Applications to update").localizedDescription)
            return
        }

        status = .installing
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let stagingRoot = stagedApp.deletingLastPathComponent()

        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", UpdateStaging.relauncher, "ditto-updater", pid, stagedApp.path, targetURL.path, stagingRoot.path]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice

        do {
            try helper.run()
            NSApplication.shared.terminate(nil)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}

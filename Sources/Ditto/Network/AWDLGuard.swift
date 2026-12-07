import Darwin
import Foundation
import Observation
import SwiftUI

/// Ping guard (Settings → Ping guard, the game controller in the panel's footer): turns off `awdl0`, the AirDrop /
/// AirPlay / Handoff radio, whose channel hopping lag-spikes Wi-Fi while cloud gaming — what Ping Warden does.
///
/// How: lowering `awdl0` needs root and macOS keeps raising it again, so a tiny root helper (DittoAWDLHelper, a
/// LaunchDaemon installed once with the admin password the first time the switch is turned on) watches it and lowers it
/// again. Ditto says "block" by keeping a control file (its PID and executable path); the helper blocks only while that
/// file is there and that app is running, so a quit or a crash gives the radio back. Same technique as the MIT-licensed
/// oliverames/ping-warden and james-howard/AWDLControl (routing-socket monitor + SIOCSIFFLAGS); the code is our own.
@MainActor @Observable
final class AWDLGuard {
    static let shared = AWDLGuard()

    private(set) var enabled: Bool
    /// This Mac has an `awdl0`.
    private(set) var supported: Bool
    /// `awdl0` is down right now (by the helper or anything else).
    private(set) var blocked = false
    /// The helper is being checked or installed (the password dialog may be up).
    private(set) var installing = false
    /// The last install failed (not cancelled), for Settings.
    private(set) var installFailed = false

    nonisolated static let label = "dev.clawdio.notch.awdl-helper"
    nonisolated static let installedHelperPath = "/Library/PrivilegedHelperTools/\(label)"
    nonisolated static let plistPath = "/Library/LaunchDaemons/\(label).plist"
    nonisolated static let logPath = "/var/log/\(label).log"
    nonisolated static let expectedHelperVersion = 1
    nonisolated static let controlURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Clawdio/awdl-block")
    /// Green: the band's controller while it's on.
    nonisolated static let tint = Color(red: 0.46, green: 0.85, blue: 0.35)

    @ObservationIgnored private var started = false
    @ObservationIgnored private var loopTask: Task<Void, Never>?

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "clawdio.awdlGuard")
        supported = Self.interfaceDown() != nil
    }

    /// From `NotchController`: resumes if it was left on and the helper is still installed (never prompts at launch).
    func start() {
        guard !started else { return }
        started = true
        supported = Self.interfaceDown() != nil
        guard enabled else {
            Self.removeControlFile()
            return
        }
        let controlPath = Self.controlURL.path
        Task {
            let ready = await Task.detached { Self.helperReady(controlPath: controlPath) }.value
            guard enabled else { return }
            if ready, writeControlFile() {
                UsageModel.diag("awdl guard: resumed")
                watch()
            } else {
                enabled = false
                UserDefaults.standard.set(false, forKey: "clawdio.awdlGuard")
                UsageModel.diag("awdl guard: helper not ready at launch, shown off")
            }
        }
    }

    func setEnabled(_ on: Bool) {
        guard on != enabled, !installing else { return }
        guard on else {
            enabled = false
            UserDefaults.standard.set(false, forKey: "clawdio.awdlGuard")
            Self.removeControlFile()
            UsageModel.diag("awdl guard: off")
            watch()
            return
        }
        installing = true
        installFailed = false
        let controlPath = Self.controlURL.path
        let prompt = Strings(UserDefaults.standard.string(forKey: "clawdio.language").flatMap(AppLanguage.init(rawValue:)) ?? .system)(.awdlPrompt)
        Task {
            // The helper's directory watch needs the folder before it starts.
            try? FileManager.default.createDirectory(at: Self.controlURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            var outcome = InstallOutcome.installed
            let ready = await Task.detached { Self.helperReady(controlPath: controlPath) }.value
            if !ready {
                UsageModel.diag("awdl guard: installing the helper")
                outcome = await Task.detached { Self.install(controlPath: controlPath, prompt: prompt) }.value
            }
            installing = false
            switch outcome {
            case .installed:
                guard writeControlFile() else {
                    installFailed = true
                    return
                }
                enabled = true
                UserDefaults.standard.set(true, forKey: "clawdio.awdlGuard")
                UsageModel.diag("awdl guard: on")
                watch()
            case .cancelled:
                UsageModel.diag("awdl guard: install cancelled")
            case .failed(let message):
                installFailed = true
                UsageModel.diag("awdl guard: install failed: \(message)")
            }
        }
    }

    /// From `applicationWillTerminate`: the radio comes back; the setting stays, so it resumes next launch.
    func shutdown() {
        guard enabled else { return }
        Self.removeControlFile()
    }

    // MARK: Running

    /// Every 3 s while on (and a little after turning off, until the helper has given the radio back): is it down?
    private func watch() {
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            var lookAfterOff = 10
            while !Task.isCancelled, let self {
                let down = Self.interfaceDown() == true
                if down != self.blocked { self.blocked = down }
                if !self.enabled {
                    lookAfterOff -= 1
                    if !down || lookAfterOff <= 0 { return }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func writeControlFile() -> Bool {
        do {
            try Self.writeControlFile(at: Self.controlURL, pid: getpid(), executablePath: Bundle.main.executablePath ?? CommandLine.arguments[0])
            return true
        } catch {
            UsageModel.diag("awdl guard: control file not written: \(error.localizedDescription)")
            return false
        }
    }

    nonisolated static func removeControlFile() {
        try? FileManager.default.removeItem(at: controlURL)
    }

    // MARK: Pure pieces (selftest)

    nonisolated static func controlFileContents(pid: Int32, executablePath: String) -> String {
        "\(pid)\n\(executablePath)\n"
    }

    nonisolated static func parseControlFile(_ text: String) -> (pid: Int32, executablePath: String)? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 2, let pid = Int32(lines[0]), pid > 1, lines[1].hasPrefix("/") else { return nil }
        return (pid, String(lines[1]))
    }

    nonisolated static func writeControlFile(at url: URL, pid: Int32, executablePath: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(controlFileContents(pid: pid, executablePath: executablePath).utf8).write(to: url, options: .atomic)
    }

    nonisolated static func launchDaemonPlist(helperPath: String, controlPath: String) throws -> Data {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [helperPath, "--control", controlPath],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ProcessType": "Interactive", // not Background: it must react at once when macOS raises awdl0 again
            "StandardErrorPath": logPath,
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// 'single-quoted' for /bin/sh: safe for spaces, quotes, `$`, backslashes.
    nonisolated static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// A "double-quoted" AppleScript string literal.
    nonisolated static func appleScriptString(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// What runs as root: the helper and the plist put in place (root:wheel), the daemon (re)loaded. One line, so
    /// `do shell script` has no line endings to convert.
    nonisolated static func installScript(bundledHelper: String, stagedPlist: String) -> String {
        let plist = shellQuote(plistPath)
        let bootstrap = "/bin/launchctl bootstrap system \(plist)"
        return [
            "set -e",
            "/usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools",
            "/usr/bin/install -o root -g wheel -m 755 \(shellQuote(bundledHelper)) \(shellQuote(installedHelperPath))",
            "/usr/bin/install -o root -g wheel -m 644 \(shellQuote(stagedPlist)) \(plist)",
            "/bin/launchctl bootout system/\(label) 2>/dev/null || true",
            "/bin/sleep 1",
            // Right after a bootout, bootstrap can fail with error 5: once more after a moment.
            "\(bootstrap) || { /bin/sleep 2; \(bootstrap); }",
        ].joined(separator: "; ")
    }

    nonisolated static func appleScript(shellScript: String, prompt: String) -> String {
        "do shell script \(appleScriptString(shellScript)) with prompt \(appleScriptString(prompt)) with administrator privileges"
    }

    // MARK: System

    /// Whether `awdl0` is down; nil when there's none. No root needed.
    nonisolated static func interfaceDown() -> Bool? {
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return nil }
        defer { close(sock) }
        var request = ifreq()
        withUnsafeMutableBytes(of: &request.ifr_name) { name in
            for (i, byte) in "awdl0".utf8.enumerated() { name[i] = byte }
        }
        // SIOCGIFFLAGS (a macro Swift doesn't import).
        guard withUnsafeMutablePointer(to: &request, { ioctl(sock, UInt(0xc0206911), $0) }) == 0 else { return nil }
        return request.ifr_ifru.ifru_flags & Int16(IFF_UP) == 0
    }

    /// The helper in the app (Contents/Helpers), or beside the executable in a `swift build` run.
    nonisolated static func bundledHelperPath() -> String? {
        let inBundle = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DittoAWDLHelper").path
        if FileManager.default.isExecutableFile(atPath: inBundle) { return inBundle }
        let sibling = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
            .deletingLastPathComponent().appendingPathComponent("DittoAWDLHelper").path
        return FileManager.default.isExecutableFile(atPath: sibling) ? sibling : nil
    }

    /// Installed, the expected version (not the same bytes: rebuilds don't ask again), and watching this user's file.
    nonisolated static func helperReady(controlPath: String) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: installedHelperPath),
              let version = run(installedHelperPath, ["--version"]), version.status == 0,
              Int(version.output.trimmingCharacters(in: .whitespacesAndNewlines)) == expectedHelperVersion,
              let data = FileManager.default.contents(atPath: plistPath),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let arguments = plist["ProgramArguments"] as? [String]
        else { return false }
        return arguments.contains(controlPath)
    }

    enum InstallOutcome: Sendable {
        case installed, cancelled
        case failed(String)
    }

    /// Asks for the admin password (macOS's own dialog, through osascript) and installs the helper. Blocking: call it
    /// off the main actor.
    nonisolated static func install(controlPath: String, prompt: String) -> InstallOutcome {
        guard let helper = bundledHelperPath() else { return .failed("helper missing from the app") }
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: staged) }
        do {
            try launchDaemonPlist(helperPath: installedHelperPath, controlPath: controlPath).write(to: staged)
        } catch {
            return .failed("plist: \(error.localizedDescription)")
        }
        let script = appleScript(shellScript: installScript(bundledHelper: helper, stagedPlist: staged.path), prompt: prompt)
        guard let result = run("/usr/bin/osascript", ["-e", script]) else { return .failed("osascript did not run") }
        if result.status == 0 { return .installed }
        if result.error.contains("-128") || result.error.localizedCaseInsensitiveContains("User canceled") { return .cancelled }
        return .failed(result.error.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    nonisolated static func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String, error: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe(), error = Pipe()
        process.standardOutput = output
        process.standardError = error
        do { try process.run() } catch { return nil }
        let out = output.fileHandleForReading.readDataToEndOfFile()
        let err = error.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
    }
}

#if DEBUG
extension AWDLGuard {
    /// Sets in-memory `@Observable` preview state only (never writes control files, starts the helper, or mutates UserDefaults).
    /// Returns a closure that restores the previous in-memory values.
    @discardableResult
    func setDemoSnapshot(enabled: Bool, supported: Bool = true, blocked: Bool = true) -> () -> Void {
        let prevEnabled = self.enabled
        let prevSupported = self.supported
        let prevBlocked = self.blocked
        let prevInstalling = self.installing
        let prevFailed = self.installFailed
        self.enabled = enabled
        self.supported = supported
        self.blocked = blocked
        self.installing = false
        self.installFailed = false
        return {
            self.enabled = prevEnabled
            self.supported = prevSupported
            self.blocked = prevBlocked
            self.installing = prevInstalling
            self.installFailed = prevFailed
        }
    }
}
#endif

import Darwin
import Foundation

/// `Clawdio --awdl-selftest`: the ping guard's pieces without root — control file, LaunchDaemon plist, shell and
/// AppleScript quoting, the awdl0 flag read, then the helper itself (`--version`, and a `--dry-run` daemon driven by a
/// control file in a temp folder). Nothing is installed and no interface is changed.
enum AWDLSelftest {
    static func run() -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var passed = true
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
            passed = passed && ok
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ditto awdl self'test \(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let me = Bundle.main.executablePath ?? CommandLine.arguments[0]

        // Control file.
        let control = folder.appendingPathComponent("awdl-block")
        do {
            try AWDLGuard.writeControlFile(at: control, pid: getpid(), executablePath: me)
            let text = try String(contentsOf: control, encoding: .utf8)
            let parsed = AWDLGuard.parseControlFile(text)
            check("control file round-trip", parsed?.pid == getpid() && parsed?.executablePath == me, text.debugDescription)
        } catch {
            check("control file round-trip", false, "\(error)")
        }
        check("control file: PID 1 refused", AWDLGuard.parseControlFile("1\n/sbin/launchd\n") == nil)
        check("control file: relative path refused", AWDLGuard.parseControlFile("123\nDitto\n") == nil)

        // LaunchDaemon plist, with a space and an apostrophe in the control path.
        let nastyControl = "/Users/o'brien/Library/Application Support/Clawdio/awdl-block"
        if let data = try? AWDLGuard.launchDaemonPlist(helperPath: AWDLGuard.installedHelperPath, controlPath: nastyControl),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            check("plist parses back with the right ProgramArguments",
                  plist["ProgramArguments"] as? [String] == [AWDLGuard.installedHelperPath, "--control", nastyControl])
            check("plist: label, RunAtLoad, KeepAlive, Interactive, log",
                  plist["Label"] as? String == AWDLGuard.label && plist["RunAtLoad"] as? Bool == true
                    && plist["KeepAlive"] as? Bool == true && plist["ProcessType"] as? String == "Interactive"
                    && plist["StandardErrorPath"] as? String == AWDLGuard.logPath)
            check("plist is XML", String(decoding: data, as: UTF8.self).hasPrefix("<?xml"))
        } else {
            check("plist generated and parsed", false)
        }

        // Quoting: a path through /bin/sh, a string through AppleScript, the whole install script's syntax.
        let nasty = "/tmp/a b/it's \"quoted\" $HOME `id` \\ ; end"
        let shell = AWDLGuard.run("/bin/sh", ["-c", "printf %s \(AWDLGuard.shellQuote(nasty))"])
        check("shell quoting survives /bin/sh", shell?.output == nasty, shell?.output.debugDescription ?? "sh did not run")
        let osa = AWDLGuard.run("/usr/bin/osascript", ["-e", "return \(AWDLGuard.appleScriptString(nasty))"])
        check("AppleScript string survives osascript", osa?.output.trimmingCharacters(in: .newlines) == nasty,
              osa?.output.debugDescription ?? "osascript did not run")
        let script = AWDLGuard.installScript(bundledHelper: nasty, stagedPlist: folder.appendingPathComponent("staged.plist").path)
        let syntax = AWDLGuard.run("/bin/sh", ["-n", "-c", script])
        check("install script: sh syntax", syntax?.status == 0, syntax?.error ?? "")
        check("install script quotes the helper path", script.contains(AWDLGuard.shellQuote(nasty)))
        let compiled = folder.appendingPathComponent("install.scpt").path
        let osacompile = AWDLGuard.run("/usr/bin/osacompile", ["-o", compiled,
                                                               "-e", AWDLGuard.appleScript(shellScript: script, prompt: "Ditto's \"test\" prompt")])
        check("install AppleScript compiles (not run)", osacompile?.status == 0, osacompile?.error ?? "")

        // awdl0's flag, read like the app does, against getifaddrs.
        var fromList: Bool?
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0 {
            var cursor = list
            while let entry = cursor {
                if String(cString: entry.pointee.ifa_name) == "awdl0" { fromList = Int32(entry.pointee.ifa_flags) & IFF_UP == 0 }
                cursor = entry.pointee.ifa_next
            }
            freeifaddrs(list)
        }
        let down = AWDLGuard.interfaceDown()
        check("awdl0 flag read agrees with getifaddrs", down == fromList,
              down.map { $0 ? "awdl0 down" : "awdl0 up" } ?? "no awdl0")

        // The helper.
        guard let helper = AWDLGuard.bundledHelperPath() else {
            check("helper found beside the executable", false)
            return (lines, passed)
        }
        let version = AWDLGuard.run(helper, ["--version"])
        check("helper --version is \(AWDLGuard.expectedHelperVersion)",
              Int(version?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") == AWDLGuard.expectedHelperVersion)
        let refused = AWDLGuard.run(helper, ["--control", control.path])
        check("helper refuses --control without root or --dry-run", refused?.status == 1)

        // Dry-run daemon: block while a valid control file names a live app, allow once it's gone, clean exit on SIGTERM.
        try? FileManager.default.removeItem(at: control)
        let daemon = Process()
        daemon.executableURL = URL(fileURLWithPath: helper)
        daemon.arguments = ["--control", control.path, "--dry-run"]
        let pipe = Pipe()
        daemon.standardOutput = pipe
        daemon.standardError = pipe
        let output = Output()
        pipe.fileHandleForReading.readabilityHandler = { output.append($0.availableData) }
        do { try daemon.run() } catch {
            check("dry-run daemon starts", false, "\(error)")
            return (lines, passed)
        }
        check("dry-run daemon starts with intent allow", output.wait(for: "intent: allow", within: 3))
        try? AWDLGuard.writeControlFile(at: control, pid: getpid(), executablePath: me)
        let start = Date.now
        let blocked = output.wait(for: "intent: block", within: 3)
        check("control file written: intent block", blocked, String(format: "after %.2f s", Date.now.timeIntervalSince(start)))
        try? FileManager.default.removeItem(at: control)
        check("control file removed: intent allow again", output.wait(for: "intent: allow", within: 3, occurrence: 2))
        try? Data(AWDLGuard.controlFileContents(pid: 999_999, executablePath: me).utf8).write(to: control)
        Thread.sleep(forTimeInterval: 0.5)
        check("control file naming a dead PID: still allow", output.count(of: "intent: block") == 1)
        daemon.terminate()
        daemon.waitUntilExit()
        check("SIGTERM: clean exit 0", daemon.terminationReason == .exit && daemon.terminationStatus == 0,
              "status \(daemon.terminationStatus)")
        pipe.fileHandleForReading.readabilityHandler = nil
        lines.append("helper output:")
        lines += output.text.split(separator: "\n").map { "  " + $0 }
        return (lines, passed)
    }

    /// The daemon's output, as it comes.
    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }

        func append(_ chunk: Data) { lock.withLock { data.append(chunk) } }

        func count(of needle: String) -> Int { text.components(separatedBy: needle).count - 1 }

        func wait(for needle: String, within seconds: Double, occurrence: Int = 1) -> Bool {
            let start = Date.now
            while Date.now.timeIntervalSince(start) < seconds {
                if count(of: needle) >= occurrence { return true }
                Thread.sleep(forTimeInterval: 0.02)
            }
            return count(of: needle) >= occurrence
        }
    }
}

import Foundation

/// Codex's plan limits asked of Codex itself (2026-10-15). Its command-line tool's app-server answers
/// `account/rateLimits/read` with the account's usage right now — what the Codex app shows — whatever it was used on.
/// The rollouts (`CodexScanner`) only carry a reading after a Codex turn on this Mac: usage from the Codex app's cloud
/// tasks, the web or the phone never showed (the bar stayed at 0 % while Codex said 11 %). Codex looks after its own
/// sign-in: Ditto never opens its auth.json, and asks nothing else of it.
enum CodexAppServer {
    enum Outcome {
        case readings([CodexLimitReading])
        /// No Codex command-line tool on this Mac.
        case noCLI
        case failed(String)
    }

    /// Codex's command-line tool: the one bundled with the Codex app (updated with it), then standalone installs.
    static func candidates() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"),
            home.appendingPathComponent(".local/bin/codex"),
            URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
            URL(fileURLWithPath: "/usr/local/bin/codex"),
        ].filter { fm.isExecutableFile(atPath: $0.path) }
    }

    /// Starts `codex app-server`, says hello, asks for the rate limits, and stops it (stdin closed: it exits by itself;
    /// stopped at `timeout` otherwise). ~1 s, off the main thread.
    static func readLimits(binary: URL? = nil, timeout: TimeInterval = 15) async -> Outcome {
        guard let binary = binary ?? candidates().first else { return .noCLI }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: readBlocking(binary, timeout: timeout))
            }
        }
    }

    private static func readBlocking(_ binary: URL, timeout: TimeInterval) -> Outcome {
        let process = Process()
        process.executableURL = binary
        process.arguments = ["app-server"]
        process.currentDirectoryURL = ClaudeCLI.workingDirectory // Ditto's own empty folder: no project of yours in scope
        var environment = [
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
        ]
        // The same Codex home its sessions are read from.
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty { environment["CODEX_HOME"] = custom }
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"] { environment["TMPDIR"] = tmp }
        process.environment = environment
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try? FileManager.default.createDirectory(at: ClaudeCLI.workingDirectory, withIntermediateDirectories: true)
        do { try process.run() } catch { return .failed(error.localizedDescription) }

        // Stopped at the deadline whatever happens (the read below then ends: its pipe closes).
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        defer { deadline.cancel() }

        let requests: [[String: Any]] = [
            ["method": "initialize", "id": 1, "params": ["clientInfo": ["name": "ditto", "title": "Ditto", "version": "1.0"]]],
            ["method": "initialized"],
            ["method": "account/rateLimits/read", "id": 2],
        ]
        for request in requests {
            guard var line = try? JSONSerialization.data(withJSONObject: request, options: .withoutEscapingSlashes) else { continue }
            line.append(0x0A)
            try? input.fileHandleForWriting.write(contentsOf: line)
        }

        var buffer = Data()
        var answer: [String: Any]?
        let reader = output.fileHandleForReading
        while answer == nil {
            // (Pipe reads hand back autoreleased buffers: drained each time round, or they pile up.)
            let chunk = autoreleasepool { reader.availableData }
            if chunk.isEmpty { break } // it exited, or was stopped
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<end]
                buffer.removeSubrange(buffer.startIndex...end)
                guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                      (message["id"] as? NSNumber)?.intValue == 2 else { continue }
                answer = message
                break
            }
        }
        try? input.fileHandleForWriting.close() // end of input: the app-server exits
        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { process.waitUntilExit(); exited.signal() }
        if exited.wait(timeout: .now() + 3) == .timedOut { process.terminate() }

        guard let answer else { return .failed(process.isRunning ? "no answer" : "no answer (exit \(process.terminationStatus))") }
        guard let result = answer["result"] as? [String: Any] else {
            let message = (answer["error"] as? [String: Any])?["message"] as? String
            return .failed("error: \(message.map { String($0.prefix(120)) } ?? "?")")
        }
        return .readings(readings(from: result, at: .now))
    }

    /// `account/rateLimits/read`'s result: `rateLimitsByLimitId` (else `rateLimits`), each limit
    /// `{limitId, limitName, planType, primary, secondary}`, each window `{usedPercent, windowDurationMins, resetsAt}`
    /// (seconds since 1970) — the same figures as a rollout's `rate_limits`, named in camel case.
    static func readings(from result: [String: Any], at now: Date) -> [CodexLimitReading] {
        var limits = (result["rateLimitsByLimitId"] as? [String: Any])?.values.compactMap { $0 as? [String: Any] } ?? []
        if limits.isEmpty, let single = result["rateLimits"] as? [String: Any] { limits = [single] }
        return limits.compactMap { limit in
            guard let id = limit["limitId"] as? String else { return nil }
            let windows = ["primary", "secondary"].compactMap { key -> CodexLimitReading.Window? in
                guard let window = limit[key] as? [String: Any],
                      let used = (window["usedPercent"] as? NSNumber)?.doubleValue,
                      let minutes = (window["windowDurationMins"] as? NSNumber)?.intValue else { return nil }
                let resets = (window["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                return CodexLimitReading.Window(usedPercent: used, minutes: minutes, resetsAt: resets)
            }
            guard !windows.isEmpty else { return nil }
            return CodexLimitReading(limitId: id, name: limit["limitName"] as? String, plan: limit["planType"] as? String,
                                     windows: windows, readAt: now)
        }
        .sorted { $0.limitId < $1.limitId }
    }
}

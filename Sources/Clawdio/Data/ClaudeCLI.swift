import Foundation

/// The Claude Code command-line tool. Clawdio uses it to let Claude Code look after its own login — renew it, or
/// sign in again — exactly as it would in a terminal. Clawdio itself never reads or writes the refresh token.
enum ClaudeCLI {
    struct Result {
        let status: Int32
        let output: String
        let timedOut: Bool
    }

    /// Every Claude Code on this Mac, in the order to try them: a standalone install first (the `claude` command),
    /// then the copies bundled with the Claude desktop app, newest first. The desktop app replaces its copy on every
    /// update, hence the lookup on each call.
    static func candidates() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var found = [
            home.appendingPathComponent(".local/bin/claude"),
            home.appendingPathComponent(".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude"),
        ].filter { fm.isExecutableFile(atPath: $0.path) }

        // ~/Library/Application Support/Claude/claude-code/<version>/<build>/claude.app/Contents/MacOS/claude
        let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
        let versions = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let newestFirst = versions.sorted {
            $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending
        }
        for version in newestFirst {
            let builds = (try? fm.contentsOfDirectory(at: version, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            for build in builds {
                let binary = build.appendingPathComponent("claude.app/Contents/MacOS/claude")
                if fm.isExecutableFile(atPath: binary.path) { found.append(binary) }
            }
        }
        return found
    }

    static func locate() -> URL? { candidates().first }

    /// Folder the tool runs in: Clawdio's own and empty, so no project of yours is ever in scope.
    static var workingDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clawdio/login-renewal")
    }

    /// Runs `claude <arguments>` and waits for it (off the main thread). nil = Claude Code isn't installed.
    /// `binary`: one of `candidates()`; the first by default. `environment`: variables added for this run only.
    static func run(_ arguments: [String], timeout: TimeInterval, binary: URL? = nil, environment extra: [String: String] = [:]) async -> Result? {
        guard let binary = binary ?? locate() else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(binary, arguments, timeout: timeout, extra: extra))
            }
        }
    }

    /// Runs `claude <arguments>` inside a hidden terminal — for the commands that draw an interactive screen
    /// (`setup-token`). Stops as soon as `finished` recognises the screen it was waiting for, or at `timeout`.
    static func runInTerminal(_ arguments: [String], timeout: TimeInterval, finished: @escaping @Sendable (String) -> Bool) async -> Result? {
        guard let binary = locate() else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: runInTerminalBlocking(binary, arguments, timeout: timeout, finished: finished))
            }
        }
    }

    /// A clean environment: nothing inherited that could point Claude Code at another account or config.
    private static func environment(terminal: String = "dumb", extra: [String: String] = [:]) -> [String: String] {
        var environment = [
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TERM": terminal, "LANG": "en_US.UTF-8",
            "DISABLE_AUTOUPDATER": "1",
        ]
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"] { environment["TMPDIR"] = tmp }
        environment.merge(extra) { _, new in new }
        return environment
    }

    /// What the hidden terminal has shown so far.
    private final class Screen: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ bytes: UnsafeRawBufferPointer) { lock.lock(); data.append(contentsOf: bytes); lock.unlock() }
        var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data.suffix(400_000), as: UTF8.self) }
    }

    private static func runInTerminalBlocking(_ binary: URL, _ arguments: [String], timeout: TimeInterval, finished: (String) -> Bool) -> Result {
        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        // Wide enough that nothing printed (a long token) is ever wrapped onto two lines.
        var size = winsize(ws_row: 50, ws_col: 400, ws_xpixel: 0, ws_ypixel: 0)
        var primaryEnd: Int32 = -1
        var secondaryEnd: Int32 = -1
        guard openpty(&primaryEnd, &secondaryEnd, nil, nil, &size) == 0 else {
            return Result(status: -1, output: "could not open a terminal", timedOut: false)
        }
        let primary = primaryEnd
        let terminal = FileHandle(fileDescriptor: secondaryEnd, closeOnDealloc: false)
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment(terminal: "xterm-256color")
        process.standardInput = terminal
        process.standardOutput = terminal
        process.standardError = terminal

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch {
            close(primary); close(secondaryEnd)
            return Result(status: -1, output: error.localizedDescription, timedOut: false)
        }
        close(secondaryEnd) // the child keeps its own copy

        // Drain the terminal continuously, or the child would block once its buffer is full.
        let screen = Screen()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = buffer.withUnsafeMutableBytes { read(primary, $0.baseAddress, $0.count) }
                if count <= 0 { break }
                buffer.withUnsafeBytes { screen.append(UnsafeRawBufferPointer(rebasing: $0[..<count])) }
            }
            drained.signal()
        }

        let deadline = Date.now.addingTimeInterval(timeout)
        var exited = false
        var timedOut = false
        while true {
            if done.wait(timeout: .now() + 0.5) == .success { exited = true; break }
            if finished(screen.text) {
                Thread.sleep(forTimeInterval: 0.7) // let the rest of that screen arrive
                break
            }
            if Date.now >= deadline { timedOut = true; break }
        }
        if !exited {
            process.terminate()
            if done.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                done.wait()
            }
        }
        _ = drained.wait(timeout: .now() + 1) // the read ends by itself once the child has gone
        close(primary)
        return Result(status: process.terminationStatus, output: screen.text, timedOut: timedOut)
    }

    /// Waits for `process` (already running) up to `timeout`, then stops it. Returns true when it had to be stopped.
    /// Wall clock: `DispatchTime` stands still while the Mac sleeps, so a run caught by the lid closing would
    /// otherwise get its whole timeout again after waking.
    private static func wait(for process: Process, done: DispatchSemaphore, timeout: TimeInterval) -> Bool {
        guard done.wait(wallTimeout: .now() + timeout) == .timedOut else { return false }
        process.terminate()
        if done.wait(timeout: .now() + 3) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
            done.wait()
        }
        return true
    }

    private static func runBlocking(_ binary: URL, _ arguments: [String], timeout: TimeInterval, extra: [String: String]) -> Result {
        let fm = FileManager.default
        try? fm.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        // Output goes to a private file rather than a pipe: nothing to drain, so a chatty run can't block.
        let capture = fm.temporaryDirectory.appendingPathComponent("clawdio-claude-\(UUID().uuidString).out")
        fm.createFile(atPath: capture.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? fm.removeItem(at: capture) }
        guard let sink = try? FileHandle(forWritingTo: capture) else {
            return Result(status: -1, output: "could not capture output", timedOut: false)
        }
        defer { try? sink.close() }

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment(extra: extra)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = sink
        process.standardError = sink

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch {
            return Result(status: -1, output: error.localizedDescription, timedOut: false)
        }
        let timedOut = wait(for: process, done: done, timeout: timeout)
        let data = (try? Data(contentsOf: capture)) ?? Data()
        let text = String(decoding: data.prefix(200_000), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Result(status: process.terminationStatus, output: text, timedOut: timedOut)
    }
}

/// One tiny Claude Code request ("reply OK", smallest model, no tools, nothing saved). Any request makes Claude Code
/// renew its login first when the 8-hour access token has run out — that is the point. The reply also carries your
/// current 5-hour / weekly usage, which is read from it when present.
struct ClaudePing {
    enum Outcome: Equatable {
        case replied            // Claude answered: the login works (and was renewed if it had to be)
        case needsSignIn        // Claude Code says the sign-in itself is gone: only a new sign-in helps
        case noCLI              // Claude Code isn't installed
        case failed(String)     // offline, timeout…: try again later
    }

    let outcome: Outcome
    /// Usage read from the reply, when Claude Code reported it.
    let usage: UsageSnapshot?
    /// The usage event exactly as Claude Code printed it (diagnostics; contains no credentials).
    let rawUsageEvent: String?
    let seconds: TimeInterval

    private static let prompt = "Reply with the single word OK."

    /// Tries each Claude Code on this Mac until one answers (a copy can be broken or too old to be accepted).
    /// `pass`: Clawdio's year-long pass, sent in place of Claude Code's own sign-in (see `YearPass`).
    static func run(pass: String? = nil) async -> ClaudePing {
        let binaries = ClaudeCLI.candidates()
        var last = ClaudePing(outcome: .noCLI, usage: nil, rawUsageEvent: nil, seconds: 0)
        for binary in binaries {
            last = await run(with: binary, pass: pass)
            switch last.outcome {
            case .replied, .needsSignIn, .noCLI: return last
            case .failed(let why):
                // Timed out = most likely offline: another copy would not do better.
                if why == "timed out" { return last }
            }
        }
        return last
    }

    /// Lean first; if this version of Claude Code refuses one of the options, once more with only the essentials.
    private static func run(with binary: URL, pass: String?) async -> ClaudePing {
        let started = Date.now
        // The documented way to hand Claude Code a `setup-token` token: this variable, for this one run.
        let environment = pass.map { ["CLAUDE_CODE_OAUTH_TOKEN": $0] } ?? [:]
        let lean = [
            "-p", prompt, "--model", "haiku", "--output-format", "stream-json", "--verbose",
            "--no-session-persistence", "--tools", "", "--strict-mcp-config", "--disable-slash-commands", "--no-chrome",
            "--setting-sources", "project,local",
            "--system-prompt", "This is an automated connectivity check. Reply with the single word OK.",
        ]
        guard var result = await ClaudeCLI.run(lean, timeout: 90, binary: binary, environment: environment) else {
            return ClaudePing(outcome: .noCLI, usage: nil, rawUsageEvent: nil, seconds: 0)
        }
        if result.status != 0, !result.timedOut, result.output.range(of: "unknown option|error: option|error: unknown", options: [.regularExpression, .caseInsensitive]) != nil {
            let plain = ["-p", prompt, "--model", "haiku", "--output-format", "stream-json", "--verbose", "--no-session-persistence"]
            if let retry = await ClaudeCLI.run(plain, timeout: 120, binary: binary, environment: environment) { result = retry }
        }
        return parse(result, seconds: Date.now.timeIntervalSince(started))
    }

    private static func parse(_ result: ClaudeCLI.Result, seconds: TimeInterval) -> ClaudePing {
        var replied = false
        var errorText: String?
        var usage: UsageSnapshot?
        var rawEvent: String?
        for line in result.output.split(separator: "\n") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            switch object["type"] as? String {
            case "result":
                if object["is_error"] as? Bool == true {
                    errorText = object["result"] as? String ?? object["subtype"] as? String
                } else {
                    replied = true
                }
            case "rate_limit_event":
                rawEvent = String(line.prefix(1500))
                if let info = object["rate_limit_info"] as? [String: Any], let read = UsageSnapshot(rateLimitInfo: info) { usage = read }
            default:
                break
            }
        }

        let outcome: Outcome
        if replied {
            outcome = .replied
        } else {
            let text = errorText ?? result.output
            let lowered = text.lowercased()
            let refused = ["/login", "not logged in", "auth login", "login expired", "authentication_error", "invalid bearer", "token has expired", "token expired", "revoked"]
            if refused.contains(where: lowered.contains) {
                outcome = .needsSignIn
            } else if result.timedOut {
                outcome = .failed("timed out")
            } else {
                let firstLine = text.split(separator: "\n").first.map(String.init) ?? "exit \(result.status)"
                outcome = .failed(String(firstLine.prefix(160)))
            }
        }
        return ClaudePing(outcome: outcome, usage: usage, rawUsageEvent: rawEvent, seconds: seconds)
    }

    /// Signs in again through the browser (`claude auth login`): Claude Code opens the page and waits for you to approve.
    static func signIn() async -> Bool {
        guard let result = await ClaudeCLI.run(["auth", "login", "--claudeai"], timeout: 300) else { return false }
        return result.status == 0 && !result.timedOut
    }
}

extension UsageSnapshot {
    /// From Claude Code's `rate_limit_event` (`unifiedWindows`: usage per window as a fraction, 0.23 = 23 %).
    init?(rateLimitInfo info: [String: Any], at date: Date = .now) {
        guard let windows = info["unifiedWindows"] as? [String: Any] else { return nil }
        let rows: [UsageRow] = [("session", "Session", "five_hour"), ("weekly", "Semaine", "seven_day")].compactMap { id, title, key in
            guard let window = windows[key] as? [String: Any],
                  let value = (window["utilization"] as? NSNumber)?.doubleValue else { return nil }
            let resets = (window["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            // `status` ("allowed_warning", "rejected"…), when the window carries one: same use as the API's severity.
            return UsageRow(id: id, title: title, percent: value * 100, resetsAt: resets, severity: window["status"] as? String)
        }
        guard !rows.isEmpty else { return nil }
        self.init(rows: rows, plan: nil, fetchedAt: date)
    }
}

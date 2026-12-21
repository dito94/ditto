import Foundation

/// Clawdio's own year-long pass: the token `claude setup-token` creates — Anthropic's option for tools that run
/// unattended. It can only send messages (no account access), is valid for a year and never needs renewing.
///
/// It is the safety net under Claude Code's normal sign-in, which lasts about 30 days: when that sign-in has ended,
/// a ping sent with the pass still returns your usage, so nothing asks you to sign in again.
///
/// The pass lives in the macOS Keychain. It is written and read through `/usr/bin/security`, like Claude Code's own
/// login, so a rebuilt Clawdio can still read it without a Keychain prompt. It is never logged or displayed.
enum YearPass {
    private static let service = "Clawdio-year-pass"
    private static let accountKey = "clawdio.yearPass.account"

    /// The account Claude Code was signed in to when the pass was created (the pass itself can't tell: it may only
    /// send messages). nil = made before Clawdio kept track.
    static var account: ClaudeAccount? {
        get { UserDefaults.standard.data(forKey: accountKey).flatMap { try? JSONDecoder().decode(ClaudeAccount.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: accountKey)
            } else {
                UserDefaults.standard.removeObject(forKey: accountKey)
            }
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: String?
    nonisolated(unsafe) private static var cachedCreation: Date?
    nonisolated(unsafe) private static var cacheLoaded = false

    /// The pass, or nil when there is none.
    static func load() -> String? {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return cached
    }

    /// When the stored pass was created (the Keychain keeps the date).
    static var createdAt: Date? {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return cachedCreation
    }

    /// A pass is valid for one year.
    static var expiresAt: Date? { createdAt?.addingTimeInterval(365 * 86400) }

    /// Creates a pass: Claude Code opens the browser, you approve once, the token goes straight into the Keychain.
    static func create() async -> Bool {
        let result = await ClaudeCLI.runInTerminal(["setup-token"], timeout: 300) { screen in
            // Done once a whole token is on screen (something else is printed after it).
            let text = plainText(screen)
            guard let token = tokens(in: text).max(by: { $0.count < $1.count }), let range = text.range(of: token) else { return false }
            return range.upperBound < text.endIndex
        }
        guard let result else {
            UsageModel.diag("year pass: Claude Code not found")
            return false
        }
        let screen = plainText(result.output)
        guard let token = tokens(in: screen).max(by: { $0.count < $1.count }) else {
            UsageModel.diag("year pass: not created (\(result.timedOut ? "timed out waiting for the browser" : "exit \(result.status)")): \(lastLine(of: screen))")
            return false
        }
        guard save(token) else {
            UsageModel.diag("year pass: created, but the Keychain did not store it")
            return false
        }
        account = ClaudeAccount.current()
        UsageModel.diag("year pass: created and stored in the Keychain")
        return true
    }

    /// Deletes the stored pass (it stays valid at Anthropic until it expires or you revoke it there).
    static func remove() {
        lock.lock(); defer { lock.unlock() }
        _ = security(["delete-generic-password", "-s", service])
        account = nil
        cached = nil
        cachedCreation = nil
        cacheLoaded = true
    }

    // MARK: Keychain

    private static func loadIfNeeded() {
        guard !cacheLoaded else { return }
        let result = security(["find-generic-password", "-s", service, "-w"])
        // Asked once — except while the Keychain is locked and can't ask you (36, errSecInteractionNotAllowed), as at login:
        // then again next time. Never after another refusal: that would bring back a prompt you have just cancelled.
        cacheLoaded = result.status != 36
        let token = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, token.hasPrefix("sk-ant-") else { return }
        cached = token
        cachedCreation = storedDate()
    }

    /// Last-modified date of the Keychain item (`"mdat"<timedate>=…"20261005132249Z"`), without its secret.
    private static func storedDate() -> Date? {
        let attributes = String(decoding: security(["find-generic-password", "-s", service]).output, as: UTF8.self)
        guard let line = attributes.split(separator: "\n").first(where: { $0.contains("\"mdat\"") }),
              let match = line.range(of: "[0-9]{14}Z", options: .regularExpression) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyyMMddHHmmss'Z'"
        return format.date(from: String(line[match]))
    }

    private static func save(_ token: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard store(token, service: service) else { return false }
        cached = token
        cachedCreation = storedDate() ?? .now
        cacheLoaded = true
        return true
    }

    /// Writes `value` to the Keychain entry `service` and reads it back: stored, and readable without a prompt.
    private static func store(_ value: String, service: String) -> Bool {
        // Through `security -i` (commands read from its input), so the value never shows in a process's arguments.
        let command = "add-generic-password -U -s \(service) -a \"\(NSUserName())\" -l \"Clawdio year pass\" -w \(value)\n"
        guard security(["-i"], input: command).status == 0 else { return false }
        let check = security(["find-generic-password", "-s", service, "-w"])
        let stored = String(decoding: check.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return check.status == 0 && stored == value
    }

    /// `Clawdio --year-pass-selftest`: the same storage and screen-reading code, on a made-up value in an entry of
    /// its own (removed afterwards). Returns a line per check.
    static func selfTest() -> [String] {
        let dummy = "sk-ant-oat01-" + String(repeating: "Test_dummy-0123456789", count: 5)
        let entry = service + "-selftest"
        let stored = store(dummy, service: entry)
        let removed = security(["delete-generic-password", "-s", entry]).status == 0
        let gone = security(["find-generic-password", "-s", entry]).status != 0
        let screen = "\u{1B}7\u{1B}[r\u{1B}8\u{1B}[32m\u{2713}\u{1B}[3GLong-lived\u{1B}[14Gauthentication token created successfully!\u{1B}[39m\u{1B}[2B\u{1B}[1GYour\u{1B}[6GOAuth token (valid for 1 year):\u{1B}[2B\u{1B}[1G\u{1B}[33m\(dummy)\u{1B}[39m\u{1B}[2B\u{1B}[1GStore\u{1B}[7Gthis token securely."
        let read = tokens(in: plainText(screen)).max(by: { $0.count < $1.count }) == dummy
        return ["keychain store + read back: \(stored)", "test entry removed: \(removed && gone)", "token read from a terminal screen: \(read)"]
    }

    private static func security(_ arguments: [String], input: String? = nil) -> (status: Int32, output: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        let output = Pipe()
        let commands = ChildProcess.inputPipe()
        process.standardOutput = output
        process.standardError = Pipe()
        if input == nil { process.standardInput = FileHandle.nullDevice } else { process.standardInput = commands }
        do { try process.run() } catch { return (-1, Data()) }
        if let input {
            try? commands.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? commands.fileHandleForWriting.close()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    // MARK: Reading the terminal screen

    /// Terminal output with every colour or cursor code turned into a space. Claude Code moves the cursor where a
    /// plain program would print spaces or line breaks, so deleting the codes would glue neighbouring words — or the
    /// line after a token — together.
    static func plainText(_ raw: String) -> String {
        var text = raw
        for pattern in ["\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)", "\u{1B}\\[[0-9;?<>=]*[ -/]*[@-~]", "\u{1B}[ -/]*[0-~]"] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return text.replacingOccurrences(of: "\r", with: "\n")
    }

    private static func tokens(in text: String) -> [String] {
        guard let pattern = try? NSRegularExpression(pattern: "sk-ant-oat[0-9]{2}-[A-Za-z0-9_\\-]{40,}") else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: whole).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// Last line on the screen, for the log — with anything token- or link-like blanked out.
    private static func lastLine(of screen: String) -> String {
        let line = screen.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? "no output"
        let safe = line.replacingOccurrences(of: "sk-ant-[A-Za-z0-9_\\-]+", with: "[token]", options: .regularExpression)
            .replacingOccurrences(of: "https?://\\S+", with: "[link]", options: .regularExpression)
        return String(safe.prefix(160))
    }
}

/// Who Claude Code is signed in as, from `oauthAccount` in ~/.claude.json (identifiers, email and organisation
/// name only — no credential lives there).
struct ClaudeAccount: Codable, Equatable {
    let accountUuid: String?
    let organizationUuid: String?
    let email: String?
    let organization: String?

    /// "Acme (dito@acme.com)", or whichever part is known.
    var label: String {
        switch (organization, email) {
        case let (org?, mail?): "\(org) (\(mail))"
        case let (org?, nil): org
        case let (nil, mail?): mail
        default: "another account"
        }
    }

    func sameAccount(as other: ClaudeAccount) -> Bool {
        accountUuid == other.accountUuid && organizationUuid == other.organizationUuid
    }

    static func current() -> ClaudeAccount? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let account = root["oauthAccount"] as? [String: Any] else { return nil }
        return ClaudeAccount(
            accountUuid: account["accountUuid"] as? String,
            organizationUuid: account["organizationUuid"] as? String,
            email: account["emailAddress"] as? String,
            organization: account["organizationName"] as? String
        )
    }
}

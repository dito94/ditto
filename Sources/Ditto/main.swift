import AppKit
import SwiftUI

MainActor.assumeIsolated {
    let app = NSApplication.shared

    // `Clawdio --bench-mascot <character> [mood]`: draws one mascot in a small window placed off-screen for 25 s, so
    // its CPU can be measured from outside (`top -pid`). CLAWDIO_NO_FLATTEN=1 skips drawingGroup. Kept in release builds: it only runs with this flag.
    if let flag = CommandLine.arguments.firstIndex(of: "--bench-mascot"), flag + 1 < CommandLine.arguments.count,
       let character = AvatarCharacter(rawValue: CommandLine.arguments[flag + 1]) {
        // mood: working (default), idle, worried ("done, but…": the slump, then the odd sigh), or sulk (working, but
        // sulking after a meltdown: a still pose).
        let word = CommandLine.arguments.dropFirst(flag + 2).first
        let mood: AvatarMood = switch word {
        case "idle": .idle
        case "worried": .worried
        default: .working(.run)
        }
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 80, height: 80), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: AvatarView(scale: 1.75, mood: mood)
            .environment(\.avatarCharacter, character)
            .environment(\.mascotSulking, word == "sulk"))
        window.orderFrontRegardless()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(25))
            exit(0)
        }
        app.run()
    }
    #if DEBUG
    // `Clawdio --bench-notch <seconds>`: the whole app (notch, scanners, mascot) for that long, then it quits, so `top`
    // can measure it. Quit the installed Ditto first (one notch at a time) and set CLAWDIO_NO_USAGE=1 (no usage
    // requests). With CLAWDIO_PROBE=1 / CLAWDIO_CPU_OFF=… (`Probe`). Run it from an app bundle so it reads Ditto's settings.
    if let flag = CommandLine.arguments.firstIndex(of: "--bench-notch") {
        let seconds = CommandLine.arguments.dropFirst(flag + 1).first.flatMap(Double.init) ?? 60
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            exit(0)
        }
    }
    // `Clawdio --bench-logscan <transcript>`: what a minute's token-stats pass costs while that conversation grows — a
    // copy of it in a temp folder, read once, then 64 KB of its own lines appended and read again (incrementally), and
    // read whole as before 2026-10-15. Timings only; the copy is deleted.
    if let flag = CommandLine.arguments.firstIndex(of: "--bench-logscan"), flag + 1 < CommandLine.arguments.count {
        Task {
            let source = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
            let root = FileManager.default.temporaryDirectory.appending(path: "clawdio-bench-\(UUID().uuidString)")
            let file = root.appending(path: "project/session.jsonl")
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: source, to: file)
            func ms(_ start: DispatchTime) -> String { String(format: "%.1f ms", Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6) }
            let scanner = LogScanner(roots: [root])
            var start = DispatchTime.now()
            let first = await scanner.scan()
            print("first read (\((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0) bytes):", ms(start), "·", first.periodTokens, "tokens")
            // 64 KB of the transcript's own lines (records already counted: merged by key), appended.
            let data = (try? Data(contentsOf: source)) ?? Data()
            var tail = data.suffix(64_000)
            if let cut = tail.firstIndex(of: 0x0A) { tail = tail[(cut + 1)...] }
            let handle = try? FileHandle(forWritingTo: file)
            _ = try? handle?.seekToEnd()
            try? handle?.write(contentsOf: tail)
            try? handle?.close()
            start = DispatchTime.now()
            let grown = await scanner.scan()
            print("after 64 KB appended, incremental:", ms(start), "·", grown.periodTokens, "tokens")
            start = DispatchTime.now()
            let whole = await LogScanner(roots: [root]).scan()
            print("after 64 KB appended, whole file (before):", ms(start), "·", whole.periodTokens, "tokens")
            try? FileManager.default.removeItem(at: root) // (exit skips `defer`)
            exit(0)
        }
        app.run()
    }
    if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"), flag + 1 < CommandLine.arguments.count {
        let directory = CommandLine.arguments[flag + 1]
        Task { @MainActor in
            await Snapshot.run(outputDirectory: directory)
            exit(0)
        }
        app.run()
    }

    // `Clawdio --remind-selftest`: the approval reminder schedule on a simulated clock (no sessions read).
    if CommandLine.arguments.contains("--remind-selftest") {
        let lines = ApprovalReminders.selfTest()
        lines.forEach { print($0) }
        exit(lines.contains { $0.hasPrefix("FAIL") } ? 1 : 0)
    }

    // `Clawdio --pace-selftest`: the 5h pace forecast and limit alerts on made-up readings (nothing saved, no network).
    if CommandLine.arguments.contains("--pace-selftest") {
        let lines = LimitPace.selfTest()
        lines.forEach { print($0) }
        exit(lines.contains { $0.hasPrefix("FAIL") } ? 1 : 0)
    }

    // `Clawdio --pomodoro-selftest`: Pomodoro presets, timer ticks, pause/resume, transitions and stats.
    if CommandLine.arguments.contains("--pomodoro-selftest") {
        let (lines, passed) = PomodoroSelftest.run()
        lines.forEach { print($0) }
        exit(passed ? 0 : 1)
    }

    // `Clawdio --brightness-selftest`: extra brightness's rules, then HDR mode and a gamma table on this Mac's XDR display
    // (a 1.03× boost for half a second, handed back; the user's setting untouched).
    if CommandLine.arguments.contains("--brightness-selftest") {
        Task { @MainActor in
            let (lines, passed) = await BrightnessSelftest.run()
            lines.forEach { print($0) }
            exit(passed ? 0 : 1)
        }
        app.run()
    }

    // `Clawdio --awdl-selftest`: the ping guard's control file, plist, quoting and awdl0 read, then its helper's
    // --version and a --dry-run daemon in a temp folder (no root, nothing installed, no interface changed).
    if CommandLine.arguments.contains("--awdl-selftest") {
        let (lines, passed) = AWDLSelftest.run()
        lines.forEach { print($0) }
        exit(passed ? 0 : 1)
    }

    // `Clawdio --verdict-selftest`: "done, but…" verdicts of made-up turns (no transcript read).
    if CommandLine.arguments.contains("--verdict-selftest") {
        TurnJudge.selfTest().forEach { print($0) }
        exit(0)
    }

    // `Clawdio --task-start-selftest`: the turn timer's start on made-up transcripts in a temp folder (none of yours read).
    if CommandLine.arguments.contains("--task-start-selftest") {
        Task { let (lines, passed) = await TaskStartSelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Clawdio --codex-selftest`: Codex sessions and plan limits read from made-up rollouts in a temp folder (none of
    // yours read).
    if CommandLine.arguments.contains("--codex-selftest") {
        Task { let (lines, passed) = await CodexSelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Clawdio --antigravity-selftest`: Antigravity's conversations and token use read from made-up databases in a temp
    // folder (none of yours read).
    if CommandLine.arguments.contains("--antigravity-selftest") {
        Task { let (lines, passed) = await AntigravitySelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Clawdio --cloud-selftest`: cloud sessions in the token figures (`CloudUsage`) on made-up API answers (no request).
    if CommandLine.arguments.contains("--cloud-selftest") {
        Task { let (lines, passed) = await CloudSelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Clawdio --scan-cloud`: your Claude Code cloud sessions as Ditto counts them (live; numbers only).
    if CommandLine.arguments.contains("--scan-cloud") {
        Task { await CloudSelftest.scanLive(); exit(0) }
        app.run()
    }

    // `Clawdio --codex-limits`: asks Codex for its plan limits right now (`CodexAppServer`) and prints the figures.
    if CommandLine.arguments.contains("--codex-limits") {
        Task {
            switch await CodexAppServer.readLimits() {
            case .readings(let readings):
                for r in readings {
                    print(r.limitId, r.plan ?? "-", r.windows.map { "\($0.minutes) min \($0.usedPercent)% resets \($0.resetsAt.map { "\($0)" } ?? "-")" }.joined(separator: " · "))
                }
                exit(readings.isEmpty ? 1 : 0)
            case .noCLI: print("no Codex command-line tool found"); exit(1)
            case .failed(let why): print("failed:", why); exit(1)
            }
        }
        app.run()
    }

    // `Clawdio --updater-selftest`: semver, URL allowlist, Ed25519 sign/verify, and staged zip extraction.
    if CommandLine.arguments.contains("--updater-selftest") {
        let (lines, passed) = UpdaterSelftest.run()
        lines.forEach { print($0) }
        exit(passed ? 0 : 1)
    }

    // `Clawdio --updater-verify <latest.json> <archive-path> <public-key-base64>`: verifies a release manifest + dmg/zip pair.
    if let flag = CommandLine.arguments.firstIndex(of: "--updater-verify"), flag + 3 < CommandLine.arguments.count {
        let manifestPath = CommandLine.arguments[flag + 1]
        let archivePath = CommandLine.arguments[flag + 2]
        let pubKey = CommandLine.arguments[flag + 3]
        do {
            let manifestData = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
            let manifest = try JSONDecoder().decode(UpdateManifest.self, from: manifestData)
            let archiveURL = URL(fileURLWithPath: archivePath)
            let actualSHA = try UpdateCrypto.sha256Hex(of: archiveURL)
            guard actualSHA.caseInsensitiveCompare(manifest.sha256) == .orderedSame else {
                print("FAIL sha256 mismatch: manifest=\(manifest.sha256) actual=\(actualSHA)")
                exit(1)
            }
            guard UpdateCrypto.verify(version: manifest.version, sha256: actualSHA, signatureBase64: manifest.signature, publicKeyBase64: pubKey) else {
                print("FAIL invalid Ed25519 signature")
                exit(1)
            }
            let stagedApp = try UpdateStaging.extractAndValidate(archiveURL: archiveURL)
            try? FileManager.default.removeItem(at: stagedApp.deletingLastPathComponent())
            print("ok   verified v\(manifest.version) sha256=\(actualSHA)")
            exit(0)
        } catch {
            print("FAIL:", error.localizedDescription)
            exit(1)
        }
    }

    // `Ditto --antigravity-limits`: asks `agy usage --json` for Gemini's used quotas right now.
    if CommandLine.arguments.contains("--antigravity-limits") {
        Task {
            switch await AntigravityLimits.readLimits() {
            case .reading(let reading):
                let groups = AntigravityLimits.resolvedGroups(reading)
                for g in groups {
                    print(g.name, "(\(g.shortName)):", g.buckets.map { "\(AntigravityLimits.shortWindowLabel($0.window)) \(Int($0.usedPercent.rounded()))% used resets \($0.resetsAt.map { "\($0)" } ?? "-")" }.joined(separator: " · "))
                }
                exit(groups.isEmpty ? 1 : 0)
            case .noCLI: print("no Antigravity CLI (agy) found"); exit(1)
            case .failed(let why): print("failed:", why); exit(1)
            }
        }
        app.run()
    }

    // `Clawdio --usage-once`: one reading of Claude's usage API (Claude Code's sign-in), every window and limit it
    // reports: kind, percent, reset, severity. Numbers only; the token is never printed.
    if CommandLine.arguments.contains("--usage-once") {
        Task {
            guard let credentials = try? ClaudeCredentials.load() else { print("no Claude Code sign-in"); exit(1) }
            do {
                let r = try await UsageAPI.fetch(token: credentials.accessToken)
                func show(_ name: String, _ w: UsageResponse.Window?) {
                    print(name, w.map { "\($0.utilization.map { "\($0)%" } ?? "null") resets \($0.resetsAt.map { "\($0)" } ?? "-") severity \($0.severity ?? "-")" } ?? "absent")
                }
                show("five_hour", r.fiveHour)
                show("seven_day", r.sevenDay)
                show("seven_day_opus", r.sevenDayOpus)
                show("seven_day_sonnet", r.sevenDaySonnet)
                for limit in r.limits {
                    print("limit", limit.kind ?? "-", limit.percent.map { "\($0)%" } ?? "null", "resets", limit.resetsAt.map { "\($0)" } ?? "-",
                          "model", limit.scope?.model?.displayName ?? "-", "severity", limit.severity ?? "-")
                }
                exit(0)
            } catch {
                print("failed:", error.localizedDescription); exit(1)
            }
        }
        app.run()
    }

    // `Clawdio --reel-selftest`: the notch mascot's own layer — its frame plan, the keyframe animation, and (in a small
    // window shown for ~2 s at the bottom left of the screen) z-order, mask and clicks inside SwiftUI.
    if CommandLine.arguments.contains("--reel-selftest") {
        Task { let (lines, passed) = await ReelSelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Ditto --open-selftest`: a click on a task opens where it runs (nothing is really opened; a small window shows for
    // ~10 s at the bottom left of the screen to be clicked).
    if CommandLine.arguments.contains("--open-selftest") {
        Task { let (lines, passed) = await OpenSelftest.run(); lines.forEach { print($0) }; exit(passed ? 0 : 1) }
        app.run()
    }

    // `Ditto --qa-selftest [part/of]`: the notch, the hover card and the panel in a few hundred situations, read back from
    // their pictures (nothing shows on the screen; "0/4" does a quarter).
    if let flag = CommandLine.arguments.firstIndex(of: "--qa-selftest") {
        let split = (flag + 1 < CommandLine.arguments.count ? CommandLine.arguments[flag + 1] : "0/1").split(separator: "/").compactMap { Int($0) }
        Task {
            let (lines, passed) = await QASelftest.run(part: split.first ?? 0, of: max(split.last ?? 1, 1))
            lines.forEach { print($0) }
            exit(passed ? 0 : 1)
        }
        app.run()
    }

    // `Ditto --stress-selftest`: half a minute of everything at once in a small window: nothing stuck, no freeze, no leak.
    if CommandLine.arguments.contains("--stress-selftest") {
        Task {
            let (lines, passed) = await StressSelftest.run()
            lines.forEach { print($0) }
            exit(passed ? 0 : 1)
        }
        app.run()
    }

    // `Ditto --open-task <session id>`: what a click on that task does, for real.
    if let flag = CommandLine.arguments.firstIndex(of: "--open-task"), flag + 1 < CommandLine.arguments.count {
        var files = LiveStatusFiles()
        let id = CommandLine.arguments[flag + 1]
        guard let host = files.read()[id]?.host else { print("not running here"); exit(1) }
        var session = AgentSession(id: id, url: URL(fileURLWithPath: "/"), title: "", project: "", lastActivity: .now, state: .idle, pendingTool: nil, snippet: "")
        session.host = host
        print(SessionOpener.place(of: session).map { "\($0)" } ?? "nowhere", SessionOpener.open(session) ? "→ asked" : "→ not opened")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
        app.run()
    }

    // `Clawdio --make-icon <dir>`: the app icon drawn from the vector Clawd, as an iconset + preview (scripts/make-icon.sh).
    if let flag = CommandLine.arguments.firstIndex(of: "--make-icon"), flag + 1 < CommandLine.arguments.count {
        exit(IconMaker.run(outputDirectory: CommandLine.arguments[flag + 1]) ? 0 : 1)
    }

    // `Clawdio --scan-sessions [count] [days]`: what the scanner sees (ids, states, agents, timings; no titles or
    // prompts), of the `count` most recent conversations (12) written in the last `days` (7).
    if let flag = CommandLine.arguments.firstIndex(of: "--scan-sessions") {
        let numbers = CommandLine.arguments.dropFirst(flag + 1).prefix(2).compactMap { Int($0) }
        let limit = numbers.first ?? 12, days = numbers.dropFirst().first ?? 7
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        Task {
            let scanner = SessionScanner()
            for pass in 1...3 {
                if pass > 1 { try? await Task.sleep(for: .seconds(1)) }
                let start = Date.now
                let found = await scanner.scan(limit: limit, days: Double(days))
                print("pass \(pass): \(found.count) sessions in \(String(format: "%.2f", Date.now.timeIntervalSince(start) * 1000)) ms")
                for s in found where pass == 3 {
                    // Claude Code's status words and tool names only, never your text.
                    let status = s.liveStatus.map { $0.rawValue + (s.waitingFor.map { " (\($0))" } ?? "") } ?? "–"
                    print(" ", s.id.prefix(8), s.state, "agents:", s.runningAgents, s.waitingOnAgents ? "(waiting on them)" : "",
                          "status:", status, s.state == .needsApproval ? "ask: \(SessionStore.ask(for: s))" : "",
                          "active", Int(Date.now.timeIntervalSince(s.lastActivity)), "s ago", s.verdict.map { "turn: \($0.name)" } ?? "",
                          // When the current turn and the whole task (your newest prompt) began.
                          "turnStart:", s.turnStart.map { stamp.string(from: $0) } ?? "–", "taskStart:", s.taskStart.map { stamp.string(from: $0) } ?? "–")
                }
            }
            // Codex's threads the same way (ids, states, tool names, timings; never titles or text), and its plan limits.
            let codex = CodexScanner()
            for pass in 1...2 {
                if pass > 1 { try? await Task.sleep(for: .seconds(1)) }
                let start = Date.now
                let found = await codex.scan(limit: limit, days: Double(days))
                print("codex pass \(pass): \(found.sessions.count) threads in \(String(format: "%.2f", Date.now.timeIntervalSince(start) * 1000)) ms")
                guard pass == 2 else { continue }
                for s in found.sessions {
                    print(" ", s.id.prefix(14), s.state, "tool:", s.pendingTool ?? "–", "agents:", s.runningAgents, s.waitingOnAgents ? "(waiting on them)" : "",
                          s.state == .needsApproval ? "ask: \(SessionStore.ask(for: s))" : "",
                          "active", Int(Date.now.timeIntervalSince(s.lastActivity)), "s ago",
                          "turnStart:", s.turnStart.map { stamp.string(from: $0) } ?? "–", "taskStart:", s.taskStart.map { stamp.string(from: $0) } ?? "–")
                }
                for reading in found.limits {
                    print("  limit", reading.limitId, "plan", reading.plan ?? "?", "read", stamp.string(from: reading.readAt),
                          reading.windows.map { "\($0.minutes) min \(Int($0.usedPercent.rounded()))% resets \($0.resetsAt.map { stamp.string(from: $0) } ?? "?")" })
                }
            }
            // Claude Code's cloud sessions as the notch sees them (`CloudSessions`: ids, states, tools; never titles or text).
            let cloud = CloudSessions()
            let cloudStart = Date.now
            await cloud.read()
            let cloudFound = await cloud.current()
            print("cloud: \(cloudFound.count) sessions in \(String(format: "%.0f", Date.now.timeIntervalSince(cloudStart) * 1000)) ms")
            for s in cloudFound {
                print(" ", s.id.prefix(20), s.state, "tool:", s.pendingTool ?? "–", "live:", s.liveStatus.map { "\($0)" } ?? "–",
                      s.state == .needsApproval ? "ask: \(SessionStore.ask(for: s))" : "", "project:", s.project,
                      "active", Int(Date.now.timeIntervalSince(s.lastActivity)), "s ago", s.snippet.isEmpty ? "" : "(has a summary)")
            }
            // Antigravity's conversations (ids, states, tools, timings; never titles or text).
            let antigravity = AntigravityScanner()
            for pass in 1...2 {
                let start = Date.now
                let found = await antigravity.scan(limit: limit, days: Double(days))
                print("antigravity pass \(pass): \(found.count) conversations in \(String(format: "%.2f", Date.now.timeIntervalSince(start) * 1000)) ms")
                guard pass == 2 else { continue }
                for s in found {
                    print(" ", s.id.prefix(8), s.state, "tool:", s.pendingTool ?? "–", "agents:", s.runningAgents,
                          "active", Int(Date.now.timeIntervalSince(s.lastActivity)), "s ago",
                          "taskStart:", s.taskStart.map { stamp.string(from: $0) } ?? "–")
                }
            }
            // The token figures' other sources: calls, tokens and models per agent (no text).
            for agents in [AgentChoice(claude: false, codex: true), AgentChoice(claude: false, codex: false, antigravity: true)] {
                let start = Date.now
                let stats = await LogScanner().scan(agents: agents)
                print(agents.codex ? "codex" : "antigravity", "usage (30 days):", stats.periodTokens, "tokens,",
                      String(format: "$%.2f", stats.periodCost), "in", String(format: "%.0f ms", Date.now.timeIntervalSince(start) * 1000),
                      stats.models.map { "\($0.model)\($0.isPriced ? "" : "*") \($0.tokens)" })
            }
            exit(0)
        }
        app.run()
    }
    #endif

    // `Clawdio --status`: what the automatic refresh relies on (never any credential), then exit.
    if CommandLine.arguments.contains("--status") {
        let credentials = try? ClaudeCredentials.load()
        print("claude code:", ClaudeCLI.locate()?.path ?? "not found")
        print("signed in:", credentials != nil)
        print("access token until:", credentials?.expiresAt.map { "\($0)" } ?? "?")
        print("sign-in valid until:", credentials?.signInExpiresAt.map { "\($0)" } ?? "?")
        print("launch at login:", AppSettings().launchAtLogin ? "on" : "off")
        print("year pass:", YearPass.load() == nil ? "none" : "stored, valid until \(YearPass.expiresAt.map { "\($0)" } ?? "?")")
        exit(0)
    }

    // `Clawdio --launch-at-login`: same as the switch in Settings (registers the app as a login item), then exit.
    if CommandLine.arguments.contains("--launch-at-login") {
        let settings = AppSettings()
        settings.setLaunchAtLogin(true)
        print("launch at login:", settings.launchAtLogin ? "on" : "off", settings.launchError.map { "(\($0))" } ?? "")
        exit(settings.launchAtLogin ? 0 : 1)
    }

    // `Clawdio --year-pass-selftest`: checks the pass plumbing with a made-up value and a harmless command.
    if CommandLine.arguments.contains("--year-pass-selftest") {
        Task { @MainActor in
            YearPass.selfTest().forEach { print($0) }
            let result = await ClaudeCLI.runInTerminal(["auth", "status", "--text"], timeout: 30) { _ in false }
            let text = YearPass.plainText(result?.output ?? "")
            print("hidden terminal ran Claude Code:", result.map { "exit \($0.status), timed out \($0.timedOut), \($0.output.count) characters" } ?? "not found")
            print("its screen mentions the login:", text.contains("Login method") || text.contains("Not logged in"))
            if CommandLine.arguments.contains("--show-screen") {
                let visible = (result?.output ?? "").unicodeScalars.map { $0.value == 27 ? "<ESC>" : $0.value == 13 ? "<CR>" : $0.value == 10 ? "<LF>\n" : String($0) }.joined()
                print(visible.replacingOccurrences(of: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+", with: "[email]", options: .regularExpression))
            }
            exit(0)
        }
        app.run()
    }

    // `Clawdio --setup-year-pass`: creates the year-long pass (your browser opens for approval), stores it in the
    // Keychain, then checks it with one ping. Prints results only — never the pass itself.
    if CommandLine.arguments.contains("--setup-year-pass") {
        Task { @MainActor in
            let before = try? ClaudeCredentials.load()
            let created = await YearPass.create()
            print("year pass stored in the Keychain:", created)
            if created, let pass = YearPass.load() {
                print("pass valid until:", YearPass.expiresAt.map { "\($0)" } ?? "?")
                let ping = await ClaudePing.run(pass: pass)
                print("ping with the pass:", ping.outcome, String(format: "(%.1f s)", ping.seconds))
                print("usage read:", ping.usage?.rows.map { "\($0.id) \($0.percent)%" } ?? ["none"])
            }
            let after = try? ClaudeCredentials.load()
            print("claude code sign-in untouched:", before != nil && before?.accessToken == after?.accessToken,
                  "· valid until", after?.signInExpiresAt.map { "\($0)" } ?? "?")
            exit(created ? 0 : 1)
        }
        app.run()
    }

    // `Clawdio --ping-claude`: one Claude Code ping, result printed (never any credential), then exit.
    if CommandLine.arguments.contains("--ping-claude") {
        Task { @MainActor in
            print("claude code:", ClaudeCLI.locate()?.path ?? "not found")
            let before = try? ClaudeCredentials.load()
            let ping = await ClaudePing.run()
            let after = try? ClaudeCredentials.load()
            print("outcome:", ping.outcome, String(format: "(%.1f s)", ping.seconds))
            print("usage event:", ping.rawUsageEvent ?? "none")
            print("usage read:", ping.usage?.rows.map { "\($0.id) \($0.percent)% resets \($0.resetsAt.map { "\($0)" } ?? "?")" } ?? ["none"])
            print("access token until:", before?.expiresAt.map { "\($0)" } ?? "?", "→", after?.expiresAt.map { "\($0)" } ?? "?",
                  before?.accessToken == after?.accessToken ? "(unchanged)" : "(renewed)")
            print("sign-in valid until:", before?.signInExpiresAt.map { "\($0)" } ?? "?", "→", after?.signInExpiresAt.map { "\($0)" } ?? "?")
            exit(0)
        }
        app.run()
    }

    // `Clawdio --updater-keygen <private-key-path>`: generates (or loads) an Ed25519 release signing key and prints
    // its base64 public key.
    if let flag = CommandLine.arguments.firstIndex(of: "--updater-keygen"), flag + 1 < CommandLine.arguments.count {
        let keyURL = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
        do {
            if FileManager.default.fileExists(atPath: keyURL.path) {
                let priv = try String(contentsOf: keyURL, encoding: .utf8)
                print(try UpdateCrypto.publicKeyBase64(fromPrivateKeyBase64: priv))
            } else {
                try FileManager.default.createDirectory(at: keyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let pair = UpdateCrypto.generateKeypair()
                try Data(pair.privateKeyBase64.utf8).write(to: keyURL, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
                print(pair.publicKeyBase64)
            }
            exit(0)
        } catch {
            fputs("updater-keygen failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    // `Clawdio --updater-sign <private-key-path> <version> <zip-path>`: prints JSON {sha256, signature}.
    if let flag = CommandLine.arguments.firstIndex(of: "--updater-sign"), flag + 3 < CommandLine.arguments.count {
        let keyURL = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
        let version = CommandLine.arguments[flag + 2]
        let zipURL = URL(fileURLWithPath: CommandLine.arguments[flag + 3])
        do {
            let priv = try String(contentsOf: keyURL, encoding: .utf8)
            let sha = try UpdateCrypto.sha256Hex(of: zipURL)
            let sig = try UpdateCrypto.sign(version: version, sha256: sha, privateKeyBase64: priv)
            let json = try JSONSerialization.data(withJSONObject: ["sha256": sha, "signature": sig], options: [.sortedKeys])
            print(String(decoding: json, as: UTF8.self))
            exit(0)
        } catch {
            fputs("updater-sign failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // pas d'icône Dock, pas de menu bar propre
    app.run() // bloque ; `delegate` reste vivant tant que run() tourne
}

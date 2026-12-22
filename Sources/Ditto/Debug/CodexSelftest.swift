#if DEBUG
import Foundation

/// `Clawdio --codex-selftest`: Codex sessions (`CodexScanner`) and plan limits (`CodexLimits`, `UsageModel.notchBars`)
/// on made-up rollouts written to a temp folder laid out like ~/.codex/sessions/YYYY/MM/DD/rollout-….jsonl. None of
/// your rollouts is read. One line per check; the run fails if any check does.
@MainActor enum CodexSelftest {
    static func run() async -> (lines: [String], passed: Bool) {
        let base = FileManager.default.temporaryDirectory.appending(path: "clawdio-codex-selftest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        var out = Report()
        do {
            try await states(base: base.appending(path: "states"), &out)
            try await agents(base: base.appending(path: "agents"), &out)
            try await limits(base: base.appending(path: "limits"), &out)
            try await names(base: base.appending(path: "names"), &out)
            try await turns(base: base.appending(path: "turns"), &out)
            try await longTurn(base: base.appending(path: "long"), &out)
            try await incremental(base: base.appending(path: "incremental"), &out)
            try await processes(base: base.appending(path: "processes"), &out)
            try await history(base: base.appending(path: "history"), &out)
            try await appServer(base: base.appending(path: "app-server"), &out)
            rows(&out)
            notchBars(&out)
            notchRings(&out)
            asks(&out)
        } catch {
            out.check("writing the rollouts", false, "\(error)")
        }
        out.lines.append(out.failures == 0 ? "all \(out.count) checks passed" : "\(out.failures) of \(out.count) checks FAILED")
        return (out.lines, out.failures == 0)
    }

    /// Made-up Codex threads for the `--snapshot` captures, written as rollouts and read back by a `CodexScanner`: one
    /// working on a command, one asking to leave the sandbox, one whose reply waits, one waiting on its agents.
    static func demoSessions() async -> [AgentSession] {
        let base = FileManager.default.temporaryDirectory.appending(path: "clawdio-codex-demo-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appending(path: "sessions")
        let working = Rollout(root: root, cwd: "/Users/demo/projects/billing-api")
        working.turn(policy: "never")
        working.you("Make the retry budget configurable")
        working.call("exec")
        working.quiet = 4
        let asking = Rollout(root: root, cwd: "/Users/demo/projects/infra")
        asking.turn(policy: "on-request", reviewer: "user")
        asking.you("Upgrade the Postgres client")
        asking.call("exec", escalated: true)
        asking.quiet = 50
        let done = Rollout(root: root, cwd: "/Users/demo/projects/notch-app")
        done.turn(policy: "never")
        done.you("Round the corners of the icon")
        done.complete("Rounded the icon's corners and rebuilt the set.")
        done.quiet = 3
        let parent = Rollout(root: root, cwd: "/Users/demo/projects/docs")
        parent.turn(policy: "never")
        parent.you("Review the three guides")
        parent.call("spawn_agent", custom: false)
        parent.complete("Three reviewers are on it.")
        parent.quiet = 90
        let child = Rollout(root: root, parent: parent.thread, cwd: "/Users/demo/projects/docs")
        child.turn(policy: "never")
        child.you("Review the setup guide")
        child.call("exec")
        child.quiet = 6
        let names = [(working, "Configurable retry budget"), (asking, "Postgres client upgrade"), (done, "Round app icon"), (parent, "Guides review")]
        do {
            for r in [working, asking, done, parent, child] { try r.flush() }
            let index = names.map { #"{"id":"\#($0.0.thread)","thread_name":"\#($0.1)","updated_at":"2026-10-15T10:00:00Z"}"# }.joined(separator: "\n") + "\n"
            try Data(index.utf8).write(to: base.appending(path: "session_index.jsonl"))
        } catch {
            return []
        }
        return await scanner(base).scan().sessions
    }

    // MARK: Cases

    private static func scanner(_ base: URL, processes: @escaping @Sendable () -> Bool = { true }) -> CodexScanner {
        CodexScanner(root: base.appending(path: "sessions"), index: base.appending(path: "session_index.jsonl"), processes: processes)
    }

    /// One rollout per state, all read by one scan.
    private static func states(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        var cases: [(String, Rollout, AgentState, String?)] = []

        let working = Rollout(root: root)
        working.turn(policy: "never")
        working.you("fix the build")
        working.assistant("Looking at the failing target.", phase: "commentary")
        working.call("exec")
        working.quiet = 5
        cases.append(("a command running", working, .working, "Bash"))

        let done = Rollout(root: root)
        done.turn(policy: "never")
        done.you("rename the button")
        let doneCall = done.call("exec")
        done.output(doneCall)
        done.item("FileChange")
        done.assistant("Renamed it everywhere.", phase: "final_answer")
        done.complete("Renamed it everywhere.")
        done.quiet = 20
        cases.append(("finished: reply waits", done, .waitingReply, nil))

        let asking = Rollout(root: root)
        asking.turn(policy: "on-request", reviewer: "user")
        asking.you("install the deps")
        asking.call("exec", escalated: true)
        asking.quiet = 10
        cases.append(("command asking to leave the sandbox", asking, .needsApproval, "Bash"))

        let justAsked = Rollout(root: root)
        justAsked.turn(policy: "on-request", reviewer: "user")
        justAsked.you("install the deps")
        justAsked.call("exec", escalated: true)
        justAsked.quiet = 1
        cases.append(("…not yet after 1 s (it may run at once)", justAsked, .working, "Bash"))

        let reviewed = Rollout(root: root)
        reviewed.turn(policy: "on-request", reviewer: "auto_review")
        reviewed.you("install the deps")
        reviewed.call("exec", escalated: true)
        reviewed.quiet = 10
        cases.append(("…reviewed by Codex itself: working", reviewed, .working, "Bash"))

        let never = Rollout(root: root)
        never.turn(policy: "never")
        never.you("install the deps")
        never.call("exec", escalated: true)
        never.quiet = 10
        cases.append(("…approvals off: working", never, .working, "Bash"))

        let untrusted = Rollout(root: root)
        untrusted.turn(policy: "untrusted", reviewer: "user")
        untrusted.you("list files")
        untrusted.call("shell")
        untrusted.quiet = 20
        cases.append(("untrusted: a quiet command waits for you", untrusted, .needsApproval, "Bash"))

        let question = Rollout(root: root)
        question.turn(policy: "never")
        question.you("plan the release")
        let q = question.call("request_user_input_async", custom: false)
        question.output(q, custom: false)
        let more = question.call("exec")
        question.output(more)
        question.quiet = 4
        cases.append(("question to you, unanswered", question, .needsApproval, "AskUserQuestion"))

        let answered = Rollout(root: root)
        answered.turn(policy: "never")
        answered.you("plan the release")
        let a = answered.call("request_user_input_async", custom: false)
        answered.output(a, custom: false)
        answered.answer("ship on friday")
        answered.call("exec")
        answered.quiet = 4
        cases.append(("question answered: back to work", answered, .working, "Bash"))

        let event = Rollout(root: root)
        event.turn(policy: "never")
        event.you("deploy")
        event.call("exec")
        event.event("exec_approval_request")
        event.quiet = 3
        cases.append(("approval request Codex logged", event, .needsApproval, "Bash"))

        let eventDone = Rollout(root: root)
        eventDone.turn(policy: "never")
        eventDone.you("deploy")
        let approved = eventDone.call("exec")
        eventDone.event("exec_approval_request")
        eventDone.output(approved)
        eventDone.quiet = 3
        cases.append(("…approved: working", eventDone, .working, "Bash"))

        let stopped = Rollout(root: root)
        stopped.turn(policy: "never")
        stopped.you("long job")
        stopped.call("exec")
        stopped.aborted()
        stopped.quiet = 5
        cases.append(("stopped by you: idle", stopped, .idle, nil))

        let silent = Rollout(root: root)
        silent.turn(policy: "never")
        silent.you("long job")
        silent.call("exec")
        silent.quiet = 20 * 60
        cases.append(("open turn quiet 20 min: idle", silent, .idle, nil))

        let old = Rollout(root: root)
        old.turn(policy: "never")
        old.you("old")
        old.complete("Done long ago.")
        old.quiet = 40 * 60
        cases.append(("reply 40 min old: idle", old, .idle, nil))

        let edit = Rollout(root: root)
        edit.turn(policy: "never")
        edit.you("refactor")
        let e = edit.call("exec")
        edit.output(e)
        edit.item("FileChange")
        edit.call("wait", custom: false)
        edit.quiet = 2
        cases.append(("newest step a file change (then waiting on it): Edit", edit, .working, "Edit"))

        let huge = Rollout(root: root)
        huge.turn(policy: "on-request", reviewer: "user")
        huge.you("read the logs")
        let h = huge.call("exec", escalated: true)
        huge.output(h, bytes: 400_000)
        huge.quiet = 10
        cases.append(("huge output (not decoded) matched to its call", huge, .working, "Bash"))

        let opened = Rollout(root: root)
        opened.quiet = 5
        cases.append(("thread only opened: idle", opened, .idle, nil))

        // An old day's folder, written now (a thread taken up again), and a compressed rollout beside it.
        let resumed = Rollout(root: root, folderDaysAgo: 40)
        resumed.turn(policy: "never")
        resumed.you("pick this up again")
        resumed.call("exec")
        resumed.quiet = 3
        cases.append(("thread from 40 days ago taken up again", resumed, .working, "Bash"))

        for (_, rollout, _, _) in cases { try rollout.flush() }
        try Data([0x28, 0xB5, 0x2F, 0xFD, 0, 1, 2]).write(to: resumed.url.deletingLastPathComponent().appending(path: "rollout-2026-01-01T00-00-00-\(UUID().uuidString.lowercased()).jsonl.zst"))
        let scan = await scanner(base).scan(limit: 50)
        out.check("one session per rollout, the compressed one left out", scan.sessions.count == cases.count, "\(scan.sessions.count) of \(cases.count)")
        for (name, rollout, want, tool) in cases {
            guard let session = scan.sessions.first(where: { $0.id == "codex-" + rollout.thread }) else {
                out.check(name, false, "not found")
                continue
            }
            let toolOK = want == .idle || want == .waitingReply || session.pendingTool == tool
            out.check(name, session.state == want && toolOK && session.source == .codex,
                      "\(session.state), tool \(session.pendingTool ?? "–") (want \(want), \(tool ?? "–"))")
        }
        if let s = scan.sessions.first(where: { $0.id == "codex-" + working.thread }) {
            out.check("working: project from cwd", s.project == "demo-app", s.project)
            out.check("working: task starts at your message", s.taskStart == working.your(0), "\(String(describing: s.taskStart))")
            out.check("working: turn starts at task_started", s.turnStart == working.turnStarts.last)
            out.check("working: your prompt", s.prompt == "fix the build")
        }
        if let s = scan.sessions.first(where: { $0.id == "codex-" + done.thread }) {
            out.check("done: Codex's last words", s.snippet == "Renamed it everywhere.", s.snippet)
        }
    }

    /// Threads spawned by another count as its agents; auto-review threads are skipped.
    private static func agents(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let parent = Rollout(root: root)
        parent.turn(policy: "never")
        parent.you("research three options")
        let spawn = parent.call("spawn_agent", custom: false)
        parent.output(spawn, custom: false)
        parent.complete("I've started three agents.")
        parent.quiet = 30
        let child = Rollout(root: root, parent: parent.thread)
        child.turn(policy: "never")
        child.you("option one")
        child.call("exec")
        child.quiet = 4
        let finished = Rollout(root: root, parent: parent.thread)
        finished.turn(policy: "never")
        finished.you("option two")
        finished.complete("Option two is cheaper.")
        finished.quiet = 200
        let guardian = Rollout(root: root, guardian: true)
        guardian.turn(policy: "never")
        guardian.you("review this command")
        guardian.call("exec")
        guardian.quiet = 2
        for r in [parent, child, finished, guardian] { try r.flush() }

        let scan = await scanner(base).scan()
        out.check("agents: only the parent thread is listed", scan.sessions.map(\.id) == ["codex-" + parent.thread], "\(scan.sessions.count) sessions")
        if let s = scan.sessions.first {
            out.check("agents: parent working on its agents' behalf", s.state == .working && s.waitingOnAgents && s.runningAgents == 1,
                      "\(s.state), agents \(s.runningAgents), waiting \(s.waitingOnAgents)")
        }

        // The agent finishes: the parent hands over for 45 s, then its reply waits for you.
        child.complete("Option one is fastest.")
        child.quiet = 2
        try child.flush()
        let next = await scanner(base).scan()
        out.check("agents: last one just finished → held working (handover)", next.sessions.first?.state == .working)
        child.quiet = 60
        try child.flush()
        let later = await scanner(base).scan()
        out.check("agents: a minute later → the parent's reply waits", later.sessions.first?.state == .waitingReply,
                  "\(later.sessions.first.map { "\($0.state)" } ?? "none")")
    }

    /// `rate_limits` of `token_count` events: newest reading per limit, older layouts, null readings.
    private static func limits(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let a = Rollout(root: root)
        a.turn(policy: "never")
        a.you("one")
        a.tokens(primary: (15, 300, 3600), secondary: (40, 10080, 3 * 86400), plan: "plus")
        a.tokens(primary: (22, 300, 3500), secondary: (41, 10080, 3 * 86400), plan: "plus")
        a.tokensNull()
        a.complete("ok")
        a.quiet = 600
        let b = Rollout(root: root)
        b.turn(policy: "never")
        b.you("two")
        b.tokens(primary: (35, 300, 1200), secondary: (44, 10080, 3 * 86400), plan: "plus", stampOffset: -3000)
        b.complete("ok")
        b.quiet = 30
        let c = Rollout(root: root)
        c.turn(policy: "never")
        c.you("three")
        c.tokensOldLayout(used: 12, minutes: 300, resetsIn: 1800, limitID: "codex_other")
        c.complete("ok")
        c.quiet = 60
        for r in [a, b, c] { try r.flush() }
        let scan = await scanner(base).scan()
        let codex = scan.limits.first { $0.limitId == "codex" }
        out.check("limits: the newest reading wins across rollouts", codex?.windows.first?.usedPercent == 22,
                  "\(codex?.windows.map(\.usedPercent) ?? [])")
        out.check("limits: both windows, plan", codex?.windows.map(\.minutes) == [300, 10080] && codex?.plan == "plus")
        if let reset = codex?.windows.first?.resetsAt, let read = codex?.readAt {
            out.check("limits: resets_at read as seconds since 1970", abs(reset.timeIntervalSince(read) - 3500) < 2, "\(reset.timeIntervalSince(read))")
        } else {
            out.check("limits: resets_at read as seconds since 1970", false)
        }
        let other = scan.limits.first { $0.limitId == "codex_other" }
        if let reset = other?.windows.first?.resetsAt, let read = other?.readAt {
            out.check("limits: older layout (resets_in_seconds)", other?.windows.first?.usedPercent == 12 && abs(reset.timeIntervalSince(read) - 1800) < 2)
        } else {
            out.check("limits: older layout (resets_in_seconds)", false, "not read")
        }
    }

    /// Codex's own figures (`CodexAppServer`): its answer to `account/rateLimits/read` read like a rollout's reading
    /// and winning over an older one; a made-up app-server answering on stdin/stdout, and one that never answers.
    private static func appServer(base: URL, _ out: inout Report) async throws {
        let now = Date.now
        let limit: [String: Any] = [
            "limitId": "codex", "limitName": NSNull(), "planType": "go", "secondary": NSNull(),
            "primary": ["usedPercent": 11, "windowDurationMins": 43200, "resetsAt": Int(now.timeIntervalSince1970) + 86400],
            "credits": ["hasCredits": false, "unlimited": false, "balance": NSNull()],
        ]
        let other: [String: Any] = [
            "limitId": "codex_bengalfox", "limitName": "GPT-5.3-Codex-Spark", "planType": "pro",
            "primary": ["usedPercent": 3.5, "windowDurationMins": 300, "resetsAt": Int(now.timeIntervalSince1970) + 600],
            "secondary": ["usedPercent": 20, "windowDurationMins": 10080, "resetsAt": Int(now.timeIntervalSince1970) + 86400],
        ]
        let readings = CodexAppServer.readings(from: ["rateLimits": limit, "rateLimitsByLimitId": ["codex": limit, "codex_bengalfox": other]], at: now)
        let codex = readings.first { $0.limitId == "codex" }
        out.check("app-server: the plan's limit (Go, 30 days, 11 %)", codex?.plan == "go" && codex?.windows.count == 1
                    && codex?.windows.first?.usedPercent == 11 && codex?.windows.first?.minutes == 43200,
                  "\(String(describing: codex))")
        out.check("app-server: resetsAt read as seconds since 1970", codex?.windows.first?.resetsAt.map { abs($0.timeIntervalSince(now) - 86400) < 2 } ?? false)
        let spark = readings.first { $0.limitId == "codex_bengalfox" }
        out.check("app-server: a model's own limit, both windows, its name", spark?.name == "GPT-5.3-Codex-Spark"
                    && spark?.windows.map(\.minutes) == [300, 10080] && spark?.windows.first?.usedPercent == 3.5)
        out.check("app-server: older Codex (rateLimits only)", CodexAppServer.readings(from: ["rateLimits": limit], at: now).map(\.limitId) == ["codex"])
        out.check("app-server: nothing usable → no readings", CodexAppServer.readings(from: ["rateLimits": NSNull()], at: now).isEmpty
                    && CodexAppServer.readings(from: ["rateLimitsByLimitId": ["codex": ["limitId": "codex", "primary": NSNull()]]], at: now).isEmpty)
        // The rollout's reading (0 % at the first turn of the window) is older: Codex's own wins; an older one doesn't.
        let stale = CodexLimitReading(limitId: "codex", name: nil, plan: "go",
                                      windows: [.init(usedPercent: 0, minutes: 43200, resetsAt: now.addingTimeInterval(86400))], readAt: now.addingTimeInterval(-3600))
        let merged = CodexLimits.merge([stale], readings)
        out.check("app-server: newer than the rollout's 0 % → 11 % shows", CodexLimits.rows(merged, now: now).first?.percent == 11)
        out.check("app-server: an older rollout reading doesn't undo it", CodexLimits.merge(merged, [stale]).first { $0.limitId == "codex" }?.windows.first?.usedPercent == 11)

        // The plumbing, against made-up app-servers (shell scripts) in a temp folder.
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let answer = String(data: try JSONSerialization.data(withJSONObject: ["id": 2, "result": ["rateLimitsByLimitId": ["codex": limit]]]), encoding: .utf8)!
        let server = base.appending(path: "codex")
        try Data("""
        #!/bin/sh
        [ "$1" = app-server ] || exit 2
        while IFS= read -r line; do
          case "$line" in
            *'"initialize"'*) echo '{"id":1,"result":{"userAgent":"test"}}' ;;
            *rateLimits/read*) echo '{"method":"account/updated","params":{}}'; echo '\(answer)' ;;
          esac
        done
        """.utf8).write(to: server)
        let silent = base.appending(path: "silent")
        try Data("#!/bin/sh\ncat > /dev/null\n".utf8).write(to: silent)
        for file in [server, silent] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
        if case .readings(let live) = await CodexAppServer.readLimits(binary: server, timeout: 10) {
            out.check("app-server: asked and answered over stdin/stdout", live.first?.windows.first?.usedPercent == 11)
        } else {
            out.check("app-server: asked and answered over stdin/stdout", false)
        }
        let started = Date.now
        let hung = await CodexAppServer.readLimits(binary: silent, timeout: 1)
        var failed = false
        if case .failed = hung { failed = true }
        out.check("app-server: one that never answers is stopped at the timeout", failed && Date.now.timeIntervalSince(started) < 5,
                  "\(Date.now.timeIntervalSince(started)) s")
    }

    /// Titles from session_index.jsonl (newest line wins), else your first message.
    private static func names(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let named = Rollout(root: root)
        named.turn(policy: "never")
        named.you("<environment_context>cwd</environment_context>")
        named.you("make the icon round")
        named.complete("ok")
        named.quiet = 30
        let unnamed = Rollout(root: root)
        unnamed.turn(policy: "never")
        unnamed.environment()
        unnamed.you("tidy the readme\nand the licence")
        unnamed.complete("ok")
        unnamed.quiet = 40
        for r in [named, unnamed] { try r.flush() }
        let index = [
            ["id": named.thread, "thread_name": "Old name", "updated_at": "2026-10-01T10:00:00Z"],
            ["id": named.thread, "thread_name": "Round icon", "updated_at": "2026-10-02T10:00:00Z"],
        ].map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }.joined(separator: "\n") + "\n"
        try Data(index.utf8).write(to: base.appending(path: "session_index.jsonl"))
        let scan = await scanner(base).scan()
        out.check("names: from session_index.jsonl, newest line", scan.sessions.first { $0.id == "codex-" + named.thread }?.title == "Round icon")
        out.check("names: else your first message (context left out)", scan.sessions.first { $0.id == "codex-" + unnamed.thread }?.title == "tidy the readme and the licence",
                  scan.sessions.first { $0.id == "codex-" + unnamed.thread }?.title ?? "none")
    }

    /// The task: your message, across turns started by agents, mid-turn messages and answers.
    private static func turns(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let relay = Rollout(root: root)
        relay.turn(policy: "never")
        let task = relay.you("big task")
        relay.call("spawn_agent", custom: false)
        relay.complete("Agents started.")
        relay.turn(policy: "never") // an agent reporting back starts a turn with no message of yours
        relay.call("exec")
        relay.quiet = 3
        let steer = Rollout(root: root)
        steer.turn(policy: "never")
        let first = steer.you("first ask")
        steer.call("exec")
        steer.answer("also update the docs")
        steer.call("exec")
        steer.quiet = 3
        let next = Rollout(root: root)
        next.turn(policy: "never")
        next.you("earlier task")
        next.complete("done")
        next.turn(policy: "never")
        let newer = next.you("next task")
        next.call("exec")
        next.quiet = 3
        for r in [relay, steer, next] { try r.flush() }
        let scan = await scanner(base).scan()
        func session(_ r: Rollout) -> AgentSession? { scan.sessions.first { $0.id == "codex-" + r.thread } }
        out.check("task: a turn started by agents keeps your message's start", session(relay)?.taskStart == relay.your(task) && session(relay)?.turnStart == relay.turnStarts.last)
        out.check("task: a message sent mid-turn doesn't restart it", session(steer)?.taskStart == steer.your(first))
        out.check("task: a new message of yours starts a new task", session(next)?.taskStart == next.your(newer))

        // SessionStore keeps it across approvals (as for Claude Code).
        if let s = session(relay) {
            let store = SessionStore()
            store.trackTasks([s])
            out.check("store: working since your message", store.workingSince(s) == relay.your(task))
        }
    }

    /// A turn longer than the tail read: its approval settings and your message are found further back.
    private static func longTurn(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let long = Rollout(root: root)
        long.turn(policy: "on-request", reviewer: "user")
        let start = long.you("migrate everything")
        for _ in 0..<120 {
            let id = long.call("exec")
            long.output(id, bytes: 50_000)
        }
        long.call("exec", escalated: true)
        long.quiet = 8
        try long.flush()
        let scan = await scanner(base).scan()
        let s = scan.sessions.first
        out.check("long turn (\(long.size / 1_000_000) MB): approval settings found further back → needs you", s?.state == .needsApproval,
                  "\(s.map { "\($0.state)" } ?? "none")")
        out.check("long turn: your message found further back", s?.taskStart == long.your(start))
    }

    /// The same scanner across appends: the cache is refreshed by mtime/size; a new thread in today's folder between
    /// two full listings.
    private static func incremental(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let r = Rollout(root: root)
        r.turn(policy: "never")
        r.you("step one")
        r.call("exec")
        r.quiet = 2
        try r.flush()
        let codex = scanner(base)
        let first = await codex.scan()
        out.check("incremental: working", first.sessions.first?.state == .working)
        r.complete("Step one done.")
        r.quiet = 1
        try r.flush()
        let second = await codex.scan()
        out.check("incremental: then its reply waits", second.sessions.first?.state == .waitingReply)
        let fresh = Rollout(root: root)
        fresh.turn(policy: "never")
        fresh.you("new thread")
        fresh.call("exec")
        fresh.quiet = 1
        try fresh.flush()
        let third = await codex.scan()
        out.check("incremental: a new thread today is found before the next full listing", third.sessions.contains { $0.id == "codex-" + fresh.thread })
    }

    /// An open turn gone quiet with no Codex process left: idle.
    private static func processes(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let r = Rollout(root: root)
        r.turn(policy: "never")
        r.you("long build")
        r.call("exec")
        r.quiet = 120
        try r.flush()
        let up = await scanner(base, processes: { true }).scan()
        out.check("quiet 2 min, Codex running: still working", up.sessions.first?.state == .working)
        let gone = await scanner(base, processes: { false }).scan()
        out.check("quiet 2 min, no Codex process: idle", gone.sessions.first?.state == .idle)
        r.quiet = 20
        try r.flush()
        let recent = await scanner(base, processes: { false }).scan()
        out.check("quiet 20 s, no Codex process yet: still working", recent.sessions.first?.state == .working)
    }

    /// The conversation page: your messages and Codex's, context left out.
    private static func history(base: URL, _ out: inout Report) async throws {
        let root = base.appending(path: "sessions")
        let r = Rollout(root: root)
        r.turn(policy: "never")
        r.environment()
        r.you("what does this do?")
        r.assistant("Let me look.", phase: "commentary")
        r.assistant("It parses the logs.", phase: "final_answer")
        r.complete("It parses the logs.")
        try r.flush()
        let thread = await scanner(base).thread(for: r.url)
        out.check("history: you, then Codex (its messages joined)", thread.count == 2 && thread.first?.isUser == true
                  && thread.first?.text == "what does this do?" && thread.last?.text == "Let me look.\n\nIt parses the logs.",
                  "\(thread.count) messages")
    }

    // MARK: Rows, bars, lines

    private static func rows(_ out: inout Report) {
        let t = Strings()
        let now = Date.now
        let reading = CodexLimitReading(limitId: "codex", name: nil, plan: "prolite", windows: [
            .init(usedPercent: 41, minutes: 10080, resetsAt: now.addingTimeInterval(86400)),
            .init(usedPercent: 22, minutes: 300, resetsAt: now.addingTimeInterval(-60)),
        ], readAt: now.addingTimeInterval(-7200))
        let rows = CodexLimits.rows([reading], now: now)
        out.check("rows: shortest window first", rows.map(\.id) == ["codex/codex/300", "codex/codex/10080"], rows.map(\.id).joined(separator: ", "))
        out.check("rows: a window reset since the reading shows 0 %, no reset time", rows.first?.percent == 0 && rows.first?.resetsAt == nil)
        out.check("rows: titles", rows.map { CodexLimits.title(of: $0, t: t) } == ["Codex · 5 h", "Codex · Weekly"],
                  rows.map { CodexLimits.title(of: $0, t: t) }.joined(separator: ", "))
        out.check("every key has its words", L10n.allCases.allSatisfy { Strings.table[$0] != nil }, L10n.allCases.filter { Strings.table[$0] == nil }.map(\.rawValue).joined(separator: ", "))
        // Days away: the day, and the hour alone when it is a round one (resets come a second early).
        let calendar = Calendar.current
        let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 15))!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 9))!
        let said = [friday.addingTimeInterval(-1), friday.addingTimeInterval(40 * 60), monday.addingTimeInterval(3600)]
            .map { Strings.moment($0, now: monday).replacingOccurrences(of: "\u{202F}", with: " ") }
        out.check("a time days away names the day", said == ["Fri 3 PM", "Fri 3:40 PM", "10:00 AM"], said.joined(separator: ", "))
        out.check("rows: notch labels", rows.map { CodexLimits.shortLabel(ofRow: $0.id) } == ["5h", "7d"])
        out.check("rows: plan name", CodexLimits.planName("prolite") == "Pro Lite" && CodexLimits.planName("plus") == "Plus")
        // A 30-day window (as Codex reports for the Go plan): "Monthly", "30d" in the notch.
        let monthly = CodexLimits.rows([CodexLimitReading(limitId: "codex", name: nil, plan: "go", windows: [.init(usedPercent: 3, minutes: 43200, resetsAt: now.addingTimeInterval(86400))], readAt: now)])
        out.check("rows: a 30-day window", monthly.map { CodexLimits.title(of: $0, t: t) } == ["Codex · Monthly"] && monthly.map { CodexLimits.shortLabel(ofRow: $0.id) } == ["30d"])
        var newer = reading
        newer.readAt = now
        newer.windows[0].usedPercent = 50
        out.check("merge: newest reading per limit", CodexLimits.merge([reading], [newer]).first?.windows.first?.usedPercent == 50
                  && CodexLimits.merge([newer], [reading]).first?.windows.first?.usedPercent == 50)
    }

    private static func notchBars(_ out: inout Report) {
        let usage = UsageModel()
        let now = Date.now
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 42, resetsAt: now.addingTimeInterval(3600))], plan: nil, fetchedAt: now))
        usage.setDemoCodex([CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
            .init(usedPercent: 20, minutes: 300, resetsAt: now.addingTimeInterval(3600)),
            .init(usedPercent: 60, minutes: 10080, resetsAt: now.addingTimeInterval(86400)),
        ], readAt: now)])
        func describe(_ bars: [UsageModel.NotchBar]) -> String { bars.map { "\($0.label) \(Int($0.row?.percent ?? -1))" }.joined(separator: " / ") }
        usage.setAgents(.both)
        out.check("bars: both, Claude chosen → Claude, then Codex's shortest", describe(usage.notchBars(choice: "session")) == "5h 42 / 5h 20",
                  describe(usage.notchBars(choice: "session")))
        out.check("bars: both, Codex weekly chosen → it first, Claude under it", describe(usage.notchBars(choice: "codex/codex/10080")) == "7d 60 / 5h 42",
                  describe(usage.notchBars(choice: "codex/codex/10080")))
        out.check("bars: both, panel rows Claude then Codex", usage.rows.map(\.id) == ["session", "codex/codex/300", "codex/codex/10080"])
        usage.setAgents(.codexOnly)
        out.check("bars: Codex only → one Codex bar, even with Claude chosen", describe(usage.notchBars(choice: "session")) == "5h 20")
        out.check("bars: Codex only → no Claude row in the panel", usage.rows.map(\.id) == ["codex/codex/300", "codex/codex/10080"])
        usage.setAgents(.claudeOnly)
        out.check("bars: Claude only → Claude's 5h, whatever was chosen", describe(usage.notchBars(choice: "codex/codex/10080")) == "5h 42")
        out.check("bars: Claude only → no Codex row", usage.rows.map(\.id) == ["session"])
        usage.setAgents(.both)
        usage.setDemoCodex([])
        out.check("bars: no Codex reading yet → its bar shows –", usage.notchBars(choice: "session").last?.row == nil)

        // Two chosen (Settings → Notch bar): those two, in the chips' order, whatever else is followed.
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 42, resetsAt: now.addingTimeInterval(3600)),
                                           UsageRow(id: "weekly", title: "Weekly", percent: 13, resetsAt: now.addingTimeInterval(86400))],
                                    plan: nil, fetchedAt: now))
        usage.setDemoCodex([CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
            .init(usedPercent: 20, minutes: 300, resetsAt: now.addingTimeInterval(3600))], readAt: now)])
        usage.setAgents(.claudeOnly)
        out.check("bars: Claude 5h + 7d → both", describe(usage.notchBars(choice: "weekly,session")) == "5h 42 / 7d 13"
                    && usage.notchBarsArePair(choice: "session,weekly"), describe(usage.notchBars(choice: "session,weekly")))
        out.check("bars: 7d alone → 7d", describe(usage.notchBars(choice: "weekly")) == "7d 13" && !usage.notchBarsArePair(choice: "weekly"))
        usage.setAgents(.both)
        out.check("bars: both agents, 5h + 7d chosen → those two, Codex's in the panel",
                  describe(usage.notchBars(choice: "session,weekly")) == "5h 42 / 7d 13", describe(usage.notchBars(choice: "session,weekly")))
        out.check("bars: both agents, 7d + Codex 5h chosen", describe(usage.notchBars(choice: "weekly,codex/codex/300")) == "7d 13 / 5h 20")
        usage.setAgents(.codexOnly)
        out.check("bars: Codex only, 5h + 7d chosen → Codex's bar (one usable)", describe(usage.notchBars(choice: "session,weekly")) == "5h 20"
                    && !usage.notchBarsArePair(choice: "session,weekly"))
    }

    /// The rings (Settings → Limits → Rings): one per agent followed, each with its two windows.
    private static func notchRings(_ out: inout Report) {
        let usage = UsageModel()
        let now = Date.now
        func describe(_ rings: [NotchRing]) -> String {
            func window(_ w: NotchRing.Window) -> String { "\(w.label) \(w.percent.map { "\(Int($0))" } ?? "–")" }
            return rings.map { "\($0.agent.rawValue) \(window($0.main))" + ($0.other.map { " in \(window($0))" } ?? "") }.joined(separator: " / ")
        }
        let session = UsageRow(id: "session", title: "Session", percent: 42, resetsAt: now.addingTimeInterval(3600))
        let weekly = UsageRow(id: "weekly", title: "Weekly", percent: 13, resetsAt: now.addingTimeInterval(86400))
        let fable = UsageRow(id: "fable", title: "Fable", percent: 77, resetsAt: now.addingTimeInterval(86400))
        usage.setDemo(UsageSnapshot(rows: [session, weekly, fable], plan: nil, fetchedAt: now))
        usage.setDemoCodex([
            CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
                .init(usedPercent: 60, minutes: 10080, resetsAt: now.addingTimeInterval(86400)),
                .init(usedPercent: 20, minutes: 300, resetsAt: now.addingTimeInterval(3600))], readAt: now),
            CodexLimitReading(limitId: "spark", name: "Spark", plan: nil, windows: [.init(usedPercent: 99, minutes: 300, resetsAt: now.addingTimeInterval(3600))], readAt: now),
        ])
        usage.setDemoAntigravity(AntigravityQuotaReading(groups: [.init(id: "gemini", name: "Gemini Models", shortName: "Gemini", description: nil, buckets: [
            .init(id: "gemini-5h", window: "5h", remainingPercent: 74, resetsAt: now.addingTimeInterval(3600)),
            .init(id: "gemini-weekly", window: "weekly", remainingPercent: 0, resetsAt: now.addingTimeInterval(86400))])], readAt: now))
        let all = AgentChoice(claude: true, codex: true, antigravity: true)
        usage.setAgents(all)
        out.check("rings: one per agent, 5 h outside, the week inside (no model's own limit)",
                  describe(usage.notchRings(lead: .short)) == "claude 5h 42 in 7d 13 / codex 5h 20 in 7d 60 / antigravity 5h 26 in 7d 100", describe(usage.notchRings(lead: .short)))
        out.check("rings: the week first", describe(usage.notchRings(lead: .long)) == "claude 7d 13 in 5h 42 / codex 7d 60 in 5h 20 / antigravity 7d 100 in 5h 26",
                  describe(usage.notchRings(lead: .long)))
        out.check("rings: the number is the used-up window's", usage.notchRings(lead: .short).map(\.shown) == [42, 20, 100])
        usage.setAgents(.codexOnly)
        out.check("rings: Codex only", describe(usage.notchRings(lead: .short)) == "codex 5h 20 in 7d 60")
        usage.setDemoCodex([])
        out.check("rings: no Codex reading yet → an empty ring", describe(usage.notchRings(lead: .short)) == "codex – –")
        usage.setAgents(.claudeOnly)
        usage.setDemo(UsageSnapshot(rows: [session], plan: nil, fetchedAt: now))
        out.check("rings: a plan without a weekly limit → no inner ring", describe(usage.notchRings(lead: .long)) == "claude 5h 42")

        // Drawing: the arc's length, and where the launch animation's dust lands on it.
        out.check("ring: 0 % and unknown draw nothing, 1 % a dot, 99 % leaves a gap, 100 % closes it",
                  UsageRing.sweep(nil) == 0 && UsageRing.sweep(0) == 0 && UsageRing.sweep(1) == 0.02 && UsageRing.sweep(50) == 0.5
                    && UsageRing.sweep(99) == 0.95 && UsageRing.sweep(100) == 1 && UsageRing.sweep(140) == 1)
        let bar = LaunchBar(frame: CGRect(x: 10, y: 10, width: 20, height: 20), label: "5h", percent: 50, agent: .claude, ring: true)
        let half = bar.tip(0.5), full = bar.tip(1)
        out.check("ring: the dust lands on the end of the arc", half.x > 28 && abs(half.y - 20) < 0.01 && full.y > 28 && abs(full.x - 20) < 0.01, "\(half) \(full)")

        // A turn that ends has its own agent's limits read again; a request, or a new turn, doesn't.
        let store = SessionStore()
        var ended: [AgentSource] = []
        store.onTurnEnded = { ended.append($0) }
        func thread(_ id: String, _ source: AgentSource, _ state: AgentState) -> AgentSession {
            var session = AgentSession(id: id, url: URL(fileURLWithPath: "/tmp/\(id).jsonl"), title: id, project: "demo", lastActivity: now,
                                       state: state, pendingTool: nil, snippet: "")
            session.source = source
            return session
        }
        store.setDemo([thread("a", .claude, .working), thread("b", .codex, .working), thread("c", .antigravity, .idle)], thread: [])
        store.testTransition(to: [thread("a", .claude, .needsApproval), thread("b", .codex, .waitingReply), thread("c", .antigravity, .working)])
        store.testTransition(to: [thread("a", .claude, .working), thread("b", .codex, .waitingReply), thread("c", .antigravity, .waitingReply)])
        out.check("limits read again when a turn ends, for that agent only", ended == [.codex, .antigravity], "\(ended)")

        // Names and forecasts used by the hover card, the panel and the alerts.
        let codexWeek = UsageRow(id: "codex/codex/10080", title: "", percent: 60, resetsAt: now.addingTimeInterval(4 * 86400))
        out.check("limits named for the bubble", UsageModel.limitName(weekly) == "Claude 7d" && UsageModel.limitName(fable) == "Fable"
                  && UsageModel.limitName(codexWeek) == "Codex 7d" && UsageModel.limitName(UsageRow(id: "antigravity/gemini-5h", title: "5h", percent: 1, resetsAt: nil)) == "Gemini 5h")
        out.check("forecast: Codex's week at 60 % after 3 days runs out", usage.forecast(codexWeek, now: now)?.runsOut == true)
        out.check("forecast: Claude's week uses its 7 days", usage.forecast(UsageRow(id: "weekly", title: "", percent: 30, resetsAt: now.addingTimeInterval(3.5 * 86400)), now: now)?.atReset == 60)
        usage.setAgents(all)
        usage.setDemo(UsageSnapshot(rows: [session, weekly, fable], plan: nil, fetchedAt: now))
        out.check("hover card: Claude's 5h and 7d, then Gemini's; no Fable", AgentLimits.all(usage).map { $0.windows.map(\.label).joined(separator: " ") } == ["5h 7d", "5h 7d"],
                  "\(AgentLimits.all(usage).map { $0.windows.map(\.label) })")
        usage.setDemoCodex([CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [.init(usedPercent: 10, minutes: 300, resetsAt: now.addingTimeInterval(3600)), .init(usedPercent: 20, minutes: 10080, resetsAt: now.addingTimeInterval(9e4))], readAt: now),
                            CodexLimitReading(limitId: "codex_other", name: "GPT-5.5-Codex", plan: "plus", windows: [.init(usedPercent: 30, minutes: 300, resetsAt: now.addingTimeInterval(3600)), .init(usedPercent: 40, minutes: 10080, resetsAt: now.addingTimeInterval(9e4))], readAt: now)])
        usage.setAgents(AgentChoice(claude: true, codex: true, antigravity: true))
        out.check("hover card: Codex's plan limit once, not a second 5h and 7d", AgentLimits.all(usage).first { $0.agent == .codex }?.windows.map(\.percent) == [10, 20])
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "", percent: 96, resetsAt: now.addingTimeInterval(-60)), weekly], plan: nil, fetchedAt: now.addingTimeInterval(-7200)))
        out.check("a 5h window that has reset since the reading: 0 % in the notch, the card and the panel",
                  usage.notchRings(lead: .short).first?.main.percent == 0 && AgentLimits.all(usage).first?.windows.first?.percent == 0
                  && usage.quotaPairs.first?.first?.percent == 0 && usage.quotaPairs.first?.first?.resetsAt == nil && usage.quotaPairs.first?.last?.percent == weekly.percent)
        usage.setAgents(all)
        usage.setDemo(UsageSnapshot(rows: [session, weekly, fable], plan: nil, fetchedAt: now))
        out.check("panel: Claude's two limits on one row, Fable only read", usage.quotaPairs.first?.map(\.id) == ["session", "weekly"]
                  && !usage.quotaPairs.joined().contains { $0.id == "fable" } && usage.rows.contains { $0.id == "fable" })
        let alert = LimitAlert(level: .warning, percent: 82, resetsAt: now.addingTimeInterval(7200), pace: PaceForecast(perHour: 20, fullAt: now.addingTimeInterval(3600), atReset: 100, resetsAt: now.addingTimeInterval(7200)))
        out.check("an alert says when it is full and when it resets", alert.detail.contains(" · full ~") && alert.detail.contains(" · resets "), alert.detail)
        out.check("the pace line too", alert.pace?.sentence("Claude 7d") { _ in "T" } == "Claude 7d full ~T · resets T")
        // The hover card's last lines: never that one limit lasts while another runs out.
        func window(_ id: String, _ label: String, fullIn: Double?, percent: Double = 50) -> AgentLimits.Window {
            .init(id: id, label: label, percent: percent, resetsAt: now.addingTimeInterval(9e4),
                  pace: percent >= 99.5 ? nil : PaceForecast(perHour: 1, fullAt: fullIn.map { now.addingTimeInterval($0) }, atReset: 64, resetsAt: now.addingTimeInterval(9e4)))
        }
        func lines(_ limits: [AgentLimits]) -> [String] { AgentLimits.forecasts(limits).map { $0.text { _ in "T" } } }
        let gemini = AgentLimits(agent: .antigravity, windows: [window("g5", "5h", fullIn: 60)])
        out.check("forecasts: the week runs out, so not that the 5 hours last",
                  lines([AgentLimits(agent: .claude, windows: [window("session", "5h", fullIn: nil), window("weekly", "7d", fullIn: 3600)])]) == ["7d full ~T · resets T"])
        out.check("forecasts: soonest first, with the agent's name", lines([AgentLimits(agent: .claude, windows: [window("session", "5h", fullIn: nil), window("weekly", "7d", fullIn: 3600)]), gemini])
                  == ["Gemini 5h full ~T · resets T", "Claude 7d full ~T · resets T"])
        out.check("forecasts: the week is used up, so not that the 5 hours last",
                  lines([AgentLimits(agent: .claude, windows: [window("session", "5h", fullIn: nil), window("weekly", "7d", fullIn: nil, percent: 100)])]) == ["7d used up · resets T"])
        out.check("forecasts: none runs out, the 5 hours last", lines([AgentLimits(agent: .claude, windows: [window("session", "5h", fullIn: nil), window("weekly", "7d", fullIn: nil)])])
                  == ["5h lasts at this pace · ~64% at reset"])
    }

    private static func asks(_ out: inout Report) {
        func session(_ tool: String?) -> AgentSession {
            AgentSession(id: "codex-x", url: URL(fileURLWithPath: "/tmp/x"), title: "", project: "", lastActivity: .now,
                         state: .needsApproval, pendingTool: tool, snippet: "", source: .codex)
        }
        out.check("ask: question", SessionStore.ask(for: session("AskUserQuestion")) == "I have a question for you!")
        out.check("ask: command", SessionStore.ask(for: session("Bash")) == "May I run this command?")
        out.check("ask: patch", SessionStore.ask(for: session("Edit")) == "May I edit these files?")
        out.check("tools: Codex calls as the mascot's tools", CodexScanner.tool(forCall: "apply_patch") == "Edit"
                  && CodexScanner.tool(forCall: "spawn_agent") == "Agent" && CodexScanner.tool(forCall: "wait") == nil
                  && CodexScanner.tool(forItem: "WebSearch") == "WebSearch" && AvatarActivity(tool: CodexScanner.tool(forCall: "exec")) == .run)
    }

    // MARK: Report

    private struct Report {
        var lines: [String] = []
        var count = 0
        var failures = 0
        mutating func check(_ name: String, _ ok: Bool, _ info: String = "") {
            count += 1
            if !ok { failures += 1 }
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(info.isEmpty || ok ? "" : " — \(info)")")
        }
    }

    // MARK: Rollout writer

    /// A made-up rollout, line by line, in Codex's layout. Each line is 2 s after the one before; `quiet` is how long
    /// ago the last one was written (the file's mtime).
    private final class Rollout {
        let url: URL
        let thread = UUID().uuidString.lowercased()
        var quiet: TimeInterval = 5
        private(set) var turnStarts: [Date] = []
        private(set) var yourMessages: [Date] = []
        private var lines: [[String: Any]] = []
        private var stamps: [Date] = []
        private var calls = 0
        private var mine = 0
        private var bigLines: [Int: Int] = [:]
        var size: Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }

        private let cwd: String

        init(root: URL, folderDaysAgo: Int = 0, parent: String? = nil, guardian: Bool = false, cwd: String = "/Users/test/projects/demo-app") {
            self.cwd = cwd
            let day = Calendar.current.date(byAdding: .day, value: -folderDaysAgo, to: .now)!
            let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: day)
            let folder = root.appending(path: String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!), directoryHint: .isDirectory)
            url = folder.appending(path: String(format: "rollout-%04d-%02d-%02dT%02d-%02d-%02d-", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!) + thread + ".jsonl")
            var source: Any = "vscode"
            if let parent { source = ["subagent": ["thread_spawn": ["parent_thread_id": parent, "depth": 1]]] }
            if guardian { source = ["subagent": ["other": "guardian"]] }
            add("session_meta", ["id": thread, "cwd": cwd, "source": source, "originator": "codex_work_desktop",
                                 "base_instructions": ["text": String(repeating: "You are Codex. ", count: 1500)]])
        }

        private func add(_ type: String, _ payload: [String: Any]) {
            lines.append(["type": type, "payload": payload])
        }

        func turn(policy: String, reviewer: String = "user") {
            add("event_msg", ["type": "thread_settings_applied", "thread_settings": ["approval_policy": policy, "approvals_reviewer": reviewer]])
            add("event_msg", ["type": "task_started", "turn_id": UUID().uuidString, "started_at": -1])
            add("turn_context", ["cwd": cwd, "approval_policy": policy, "approvals_reviewer": reviewer, "model": "gpt-5"])
        }

        /// Your message: its `UserMessage` item and the `user` message. Returns which of your messages it is (its time,
        /// `yourMessages[n]`, is known once written).
        @discardableResult
        func you(_ text: String) -> Int {
            add("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "id": UUID().uuidString, "content": [["type": "text", "text": text]]]])
            add("response_item", ["type": "message", "role": "user", "content": [["type": "input_text", "text": text]],
                                  "internal_chat_message_metadata_passthrough": ["content_item_kinds": ["user.text"]]])
            mine += 1
            return mine - 1
        }

        /// When your `n`th message was written (after `flush`).
        func your(_ n: Int) -> Date? { n < yourMessages.count ? yourMessages[n] : nil }

        /// Your answer to a question, or a message sent mid-turn: a user message with no item of its own.
        func answer(_ text: String) {
            add("response_item", ["type": "message", "role": "user", "content": [["type": "input_text", "text": text]],
                                  "internal_chat_message_metadata_passthrough": ["content_item_kinds": ["user.text"]]])
        }

        func environment() {
            add("response_item", ["type": "message", "role": "user", "content": [["type": "input_text", "text": "<environment_context><cwd>/x</cwd></environment_context>"]],
                                  "internal_chat_message_metadata_passthrough": ["content_item_kinds": ["environments.environment_context"]]])
        }

        func assistant(_ text: String, phase: String) {
            add("response_item", ["type": "message", "role": "assistant", "phase": phase, "content": [["type": "output_text", "text": text]]])
        }

        @discardableResult
        func call(_ name: String, escalated: Bool = false, custom: Bool = true) -> String {
            calls += 1
            let id = "call_\(calls)"
            let input = escalated ? "tools.exec_command({cmd: \"npm i\", sandbox_permissions: \"require_escalated\"})" : "tools.exec_command({cmd: \"ls\"})"
            if custom {
                add("response_item", ["type": "custom_tool_call", "name": name, "call_id": id, "input": input, "status": "completed"])
            } else {
                add("response_item", ["type": "function_call", "name": name, "call_id": id, "arguments": "{}"])
            }
            return id
        }

        func output(_ id: String, custom: Bool = true, bytes: Int = 0) {
            let text = bytes > 0 ? String(repeating: "x", count: bytes) : "ok"
            add("response_item", custom ? ["type": "custom_tool_call_output", "call_id": id, "output": [["type": "input_text", "text": text]]]
                                        : ["type": "function_call_output", "call_id": id, "output": text])
            if bytes > 0 { bigLines[lines.count - 1] = bytes }
        }

        func item(_ type: String) {
            add("event_msg", ["type": "item_completed", "item": ["type": type, "id": UUID().uuidString]])
        }

        func event(_ type: String) {
            add("event_msg", ["type": type, "call_id": "call_\(calls)"])
        }

        func complete(_ words: String) {
            add("event_msg", ["type": "task_complete", "last_agent_message": words, "turn_id": UUID().uuidString])
        }

        func aborted() {
            add("event_msg", ["type": "turn_aborted", "reason": "interrupted"])
        }

        func tokens(primary: (Double, Int, TimeInterval), secondary: (Double, Int, TimeInterval)?, plan: String, stampOffset: TimeInterval = 0) {
            func window(_ w: (Double, Int, TimeInterval)) -> [String: Any] {
                ["used_percent": w.0, "window_minutes": w.1, "resets_at": -w.2] // relative: made absolute in `flush`
            }
            var limits: [String: Any] = ["limit_id": "codex", "limit_name": NSNull(), "plan_type": plan, "primary": window(primary)]
            limits["secondary"] = secondary.map(window) ?? NSNull()
            add("event_msg", ["type": "token_count", "info": ["total_token_usage": ["total_tokens": 1000]], "rate_limits": limits, "_offset": stampOffset])
        }

        func tokensNull() {
            add("event_msg", ["type": "token_count", "info": NSNull(), "rate_limits": NSNull()])
        }

        func tokensOldLayout(used: Double, minutes: Int, resetsIn: TimeInterval, limitID: String) {
            add("event_msg", ["type": "token_count", "rate_limits": ["limit_id": limitID, "primary": ["used_percent": used, "window_minutes": minutes, "resets_in_seconds": resetsIn]]])
        }

        /// Writes the file: stamps 2 s apart ending `quiet` seconds ago, which is also the file's mtime.
        func flush() throws {
            let end = Date.now.addingTimeInterval(-quiet)
            let format = ISO8601DateFormatter()
            format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var text = ""
            turnStarts = []
            yourMessages = []
            for (index, var line) in lines.enumerated() {
                // Whole milliseconds, as the stamps are written.
                let stamp = Date(timeIntervalSince1970: (end.addingTimeInterval(-2 * Double(lines.count - 1 - index)).timeIntervalSince1970 * 1000).rounded() / 1000)
                line["timestamp"] = format.string(from: stamp)
                if var payload = line["payload"] as? [String: Any] {
                    if payload["type"] as? String == "task_started" {
                        let seconds = stamp.timeIntervalSince1970.rounded(.down)
                        payload["started_at"] = Int(seconds)
                        turnStarts.append(Date(timeIntervalSince1970: seconds))
                    }
                    if payload["type"] as? String == "item_completed", (payload["item"] as? [String: Any])?["type"] as? String == "UserMessage" {
                        yourMessages.append(stamp)
                    }
                    if payload["type"] as? String == "token_count", var limits = payload["rate_limits"] as? [String: Any] {
                        let offset = payload.removeValue(forKey: "_offset") as? TimeInterval ?? 0
                        let at = stamp.addingTimeInterval(offset)
                        line["timestamp"] = format.string(from: at)
                        for key in ["primary", "secondary"] {
                            if var window = limits[key] as? [String: Any], let relative = window["resets_at"] as? TimeInterval {
                                window["resets_at"] = Int((at.timeIntervalSince1970 - relative).rounded())
                                limits[key] = window
                            }
                        }
                        payload["rate_limits"] = limits
                    }
                    line["payload"] = payload
                }
                let data = try JSONSerialization.data(withJSONObject: line, options: [.sortedKeys])
                text += String(data: data, encoding: .utf8)! + "\n"
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: url.path)
        }
    }
}
#endif

import Darwin
import Foundation

/// Where Codex (OpenAI's coding agent: the `codex` CLI, the Codex app, the IDE extension) keeps what Ditto reads:
/// $CODEX_HOME (~/.codex by default)/sessions/YYYY/MM/DD/rollout-<local time>-<thread id>.jsonl, one file per thread,
/// and session_index.jsonl (the names threads were given). Nothing else in that folder is ever opened: not auth.json,
/// not its databases.
enum CodexPaths {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex", directoryHint: .isDirectory)
    }

    static var sessionsRoot: URL { home.appending(path: "sessions", directoryHint: .isDirectory) }
    static var sessionIndex: URL { home.appending(path: "session_index.jsonl") }

    /// Codex has run on this Mac: its sessions folder exists.
    static var isInstalled: Bool { FileManager.default.fileExists(atPath: sessionsRoot.path) }
}

/// Reads Codex's rollouts for the state of each thread, as `SessionScanner` does with Claude Code's transcripts: the
/// end of each recently written rollout, newest entry first. A rollout is a JSONL log of `session_meta` (first line:
/// thread id, cwd, who started it), `turn_context` (cwd, model, `approval_policy`, `approvals_reviewer`), `event_msg`
/// (`task_started` / `task_complete` / `turn_aborted` around each turn, `token_count` with the plan's `rate_limits`,
/// `item_completed` per finished step, `UserMessage` items for what you typed) and `response_item` (the model's
/// messages, tool calls and their outputs, matched by `call_id`).
/// - a turn under way (`task_started`, not yet complete) → working, with the step it is on for the mascot's prop;
/// - a question to you (`request_user_input`) not answered yet, an approval request Codex logged, or a command asking
///   to leave the sandbox (`require_escalated`) still waiting while approvals go to you (`approvals_reviewer` "user",
///   policy not "never") → needs you;
/// - `task_complete` → its reply waits for you; `turn_aborted` (you stopped it) → idle;
/// - quiet for 15 minutes, or for a minute with no Codex process left → idle.
/// Codex compresses rollouts it is done with (`.jsonl.zst`): those are not live and are never read.
/// Threads spawned by another (`session_meta.source.subagent.thread_spawn`) count as its agents, not as threads of
/// their own; Codex's auto-review threads (`guardian`) are skipped.
actor CodexScanner {
    // MARK: Summary of one rollout's end

    enum Phase: Equatable {
        /// No turn boundary in what was read.
        case unknown
        /// A turn under way.
        case open
        /// The last turn ended with an answer.
        case done
        /// You stopped the last turn.
        case aborted
    }

    struct Pending: Equatable {
        /// The call's own name ("exec", "shell", "apply_patch"…).
        let name: String
        /// It asks to run outside the sandbox (`sandbox_permissions: require_escalated`).
        let escalated: Bool
    }

    struct Summary: Equatable {
        var phase: Phase = .unknown
        /// The step the newest turn is on (newest call or finished item, as a Claude Code tool name for the mascot).
        var tool: String?
        /// The newest call of the open turn that has no output yet.
        var pending: Pending?
        /// A question to you (`request_user_input`) in the open turn, not answered yet.
        var question = false
        /// An approval request Codex logged (`exec_approval_request`…) with nothing after it yet.
        var approvalEvent: String?
        var turnStart: Date?
        /// When the task began: the first message of yours in the newest turn that has one (turns started by agents
        /// reporting back belong to the task before them).
        var taskStart: Date?
        var prompt: String?
        /// Codex's newest words, on one line.
        var snippet = ""
        var policy: String?
        var reviewer: String?
        var cwd: String?
        /// Newest `rate_limits` reading per limit id.
        var limits: [CodexLimitReading] = []
        /// Anything at all after the first line (a thread that was only opened has nothing to show).
        var hasActivity = false
    }

    private struct Cached {
        let modified: Date
        let size: Int
        let summary: Summary
    }

    /// What the first line (`session_meta`) says about the thread.
    struct Head: Equatable {
        let id: String
        let cwd: String?
        /// The thread that spawned this one, when it is a sub-agent.
        let parent: String?
        /// An auto-review thread (Codex's guardian reviewing a request): not shown.
        let skip: Bool
    }

    // MARK: State

    private let root: URL
    private let indexURL: URL
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
    /// Whether anything that can run a Codex turn is up (`CodexProcesses.anyRunning`); replaceable for the self-test.
    private let processCheck: @Sendable () -> Bool
    private var processSeen: (at: Date, running: Bool) = (.distantPast, true)

    private var cache: [URL: Cached] = [:]
    private var heads: [URL: Head] = [:]
    private var headTitles: [URL: String] = [:]
    /// Rollouts written since the cutoff, as of the last listing: each poll stats these and lists today's folders; the
    /// whole tree is listed every `fullListingEvery` (an old thread taken up again writes to its first day's folder).
    private var listed: [URL: (modified: Date, size: Int)] = [:]
    private var listedAt = Date.distantPast
    private static let fullListingEvery: TimeInterval = 30
    /// Thread names from session_index.jsonl, by thread id, and that file's mtime/size when read.
    private var names: [String: String] = [:]
    private var namesStamp: (Date, Int)?
    /// Approval settings and your prompt, when the tail doesn't reach them (a long turn): searched further back.
    private var deepPolicy: [URL: (file: UInt64, upTo: UInt64, value: Policy?)] = [:]
    private var deepPrompt: [URL: (file: UInt64, upTo: UInt64, value: Prompt?)] = [:]
    /// Newest reading per limit id seen in any rollout.
    private var readings: [String: CodexLimitReading] = [:]
    /// An agent's rollout untouched this long is not at work (as for Claude Code's agents).
    private static let agentSilence: TimeInterval = 900

    init() {
        root = CodexPaths.sessionsRoot
        indexURL = CodexPaths.sessionIndex
        processCheck = { CodexProcesses.anyRunning() }
    }

    #if DEBUG
    /// Self-tests: rollouts laid out like <root>/YYYY/MM/DD/rollout-….jsonl, names in `index`; `processes` stands in
    /// for the running-process check.
    init(root: URL, index: URL, processes: @escaping @Sendable () -> Bool = { true }) {
        self.root = root
        indexURL = index
        processCheck = processes
    }

    /// Self-tests: the summary the last scan settled on for thread `id`.
    func summary(ofThread id: String) -> Summary? {
        heads.first { $0.value.id == id }.flatMap { cache[$0.key]?.summary }
    }
    #endif

    // MARK: Scan

    /// The `limit` most recently active threads written in the last `days`, and the newest plan-limit readings.
    func scan(now: Date = .now, limit: Int = 12, days: Double = 7) -> (sessions: [AgentSession], limits: [CodexLimitReading]) {
        let cutoff = now.addingTimeInterval(-days * 86400)
        let files = rollouts(now: now, cutoff: cutoff)
        var threads: [(url: URL, modified: Date, size: Int, head: Head)] = []
        var agents: [String: [(url: URL, modified: Date, size: Int)]] = [:]
        for file in files {
            guard let head = head(of: file.url) else { continue }
            if head.skip { continue }
            if let parent = head.parent {
                agents[parent, default: []].append((file.url, file.modified, file.size))
            } else {
                threads.append((file.url, file.modified, file.size, head))
            }
        }

        // A thread's activity counts its agents' writes (while they work, its own rollout may not move).
        func activity(_ thread: (url: URL, modified: Date, size: Int, head: Head)) -> Date {
            max(thread.modified, agents[thread.head.id]?.map(\.modified).max() ?? thread.modified)
        }
        threads.sort { activity($0) > activity($1) }
        let chosen = Array(threads.prefix(limit))
        let names = threadNames()

        var sessions: [AgentSession] = []
        var live: Set<URL> = []
        for thread in chosen {
            let summary = summarize(thread.url, modified: thread.modified, size: thread.size)
            live.insert(thread.url)
            // Its agents still at work: written in the last 15 minutes, their own turn not over.
            var running = 0
            var lastFinish: Date?
            for agent in agents[thread.head.id] ?? [] where now.timeIntervalSince(agent.modified) < Self.agentSilence {
                let own = summarize(agent.url, modified: agent.modified, size: agent.size)
                live.insert(agent.url)
                if Self.isRunning(own, modified: agent.modified, now: now, alive: { self.alive(now: now) }) {
                    running += 1
                } else {
                    lastFinish = max(lastFinish ?? agent.modified, agent.modified)
                }
            }
            let own = Self.state(of: summary, modified: thread.modified, now: now, alive: { self.alive(now: now) })
            // The last agent has just finished and the thread hasn't reacted yet: hold on, as with Claude Code's agents.
            let handover = running == 0 && lastFinish.map { $0 > thread.modified && now.timeIntervalSince($0) < 45 } == true
            let waitingOnAgents = (running > 0 || handover) && own.state != .working && own.state != .needsApproval
            let title = names[thread.head.id] ?? firstPrompt(of: thread.url) ?? ""
            let project = (summary.cwd ?? thread.head.cwd).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Codex"
            sessions.append(AgentSession(
                id: "codex-" + thread.head.id,
                url: thread.url,
                title: title,
                project: project,
                lastActivity: activity(thread),
                state: waitingOnAgents ? .working : own.state,
                pendingTool: own.tool,
                snippet: summary.snippet,
                turnStart: summary.turnStart,
                taskStart: summary.taskStart,
                prompt: summary.prompt,
                runningAgents: running,
                waitingOnAgents: waitingOnAgents,
                ownActivity: thread.modified,
                source: .codex
            ))
        }

        // Plan limits: the newest reading of each limit among the rollouts read (cached ones included).
        for summary in cache.values.map(\.summary) {
            for reading in summary.limits where reading.readAt > readings[reading.limitId]?.readAt ?? .distantPast {
                readings[reading.limitId] = reading
            }
        }

        cache = cache.filter { live.contains($0.key) }
        deepPolicy = deepPolicy.filter { live.contains($0.key) }
        deepPrompt = deepPrompt.filter { live.contains($0.key) }
        let present = Set(files.map(\.url))
        heads = heads.filter { present.contains($0.key) }
        headTitles = headTitles.filter { live.contains($0.key) }
        return (sessions, readings.values.sorted { $0.limitId < $1.limitId })
    }

    /// An agent's rollout is still at work: its turn not over, written in the last 15 minutes (and Codex still running).
    private static func isRunning(_ summary: Summary, modified: Date, now: Date, alive: () -> Bool) -> Bool {
        let state = state(of: summary, modified: modified, now: now, alive: alive).state
        return state == .working || state == .needsApproval
    }

    /// Codex's word for nothing waiting: approvals off, or reviewed by Codex itself.
    private static func approvalsGoToYou(_ summary: Summary) -> Bool {
        guard let policy = summary.policy, policy != "never" else { return false }
        return summary.reviewer == nil || summary.reviewer == "user"
    }

    /// The thread's state from the end of its rollout, and the tool to show (the step it is on, or what it asks for).
    static func state(of summary: Summary, modified: Date, now: Date, alive: () -> Bool) -> (state: AgentState, tool: String?) {
        let quiet = now.timeIntervalSince(modified)
        if quiet > 30 * 60 { return (.idle, nil) }
        switch summary.phase {
        case .aborted:
            return (.idle, nil)
        case .done:
            return (.waitingReply, nil)
        case .unknown where !summary.hasActivity:
            return (.idle, nil)
        case .unknown, .open:
            if let event = summary.approvalEvent { return (.needsApproval, approvalTool(event)) }
            if summary.question { return (.needsApproval, "AskUserQuestion") }
            if let call = summary.pending, approvalsGoToYou(summary) {
                let asks = (call.escalated && quiet > 3)
                    || (summary.policy == "untrusted" && tool(forCall: call.name) == "Bash" && quiet > 15)
                if asks { return (.needsApproval, tool(forCall: call.name) ?? "Bash") }
            }
            // A long think or a long command writes nothing for minutes; 15 minutes of silence, as for Claude Code.
            if quiet > 900 { return (.idle, nil) }
            // Codex quit (or crashed) mid-turn: nothing left to finish it.
            if quiet > 60, !alive() { return (.idle, nil) }
            return (.working, summary.tool)
        }
    }

    /// Whether Codex still runs, looked up at most every 10 s, and only when a quiet open turn needs it.
    private func alive(now: Date) -> Bool {
        if now.timeIntervalSince(processSeen.at) < 10 { return processSeen.running }
        processSeen = (now, processCheck())
        return processSeen.running
    }

    private static let approvalEvents: Set<String> = [
        "exec_approval_request", "apply_patch_approval_request", "request_user_input", "elicitation_request", "request_permissions",
    ]

    private static func approvalTool(_ event: String) -> String {
        switch event {
        case "apply_patch_approval_request": "Edit"
        case "request_user_input": "AskUserQuestion"
        case "elicitation_request": "mcp__codex"
        default: "Bash"
        }
    }

    /// A Codex call as the Claude Code tool the mascot knows (`AvatarActivity`); nil for waiting on something already
    /// under way (the step before it stands).
    static func tool(forCall name: String) -> String? {
        switch name {
        case "exec", "shell", "exec_command", "write_stdin", "unified_exec", "local_shell", "container.exec", "js", "js_reset":
            return "Bash"
        case "apply_patch":
            return "Edit"
        case "view_image":
            return "Read"
        case "web_search", "web_search_preview":
            return "WebSearch"
        case "spawn_agent", "wait_agent", "send_message", "followup_task", "list_agents", "interrupt_agent", "close_agent",
             "resume_agent", "send_input", "create_thread", "wait_threads", "send_message_to_thread", "read_thread", "list_threads":
            return "Agent"
        case "request_user_input", "request_user_input_async":
            return "AskUserQuestion"
        case "update_plan":
            return "TodoWrite"
        case "wait", "sleep", "":
            return nil
        default:
            // MCP tools ("server__tool") and anything new: the mascot thinks (or browses, for a web tool).
            return name.contains("__") ? "mcp__" + name : name
        }
    }

    /// A finished step (`item_completed`) as a Claude Code tool name; nil for ones that say nothing of the work.
    static func tool(forItem type: String) -> String? {
        switch type {
        case "CommandExecution": "Bash"
        case "FileChange": "Edit"
        case "WebSearch": "WebSearch"
        case "ImageView": "Read"
        case "SubAgentActivity", "CollabAgentToolCall": "Agent"
        case "McpToolCall", "DynamicToolCall": "mcp__codex"
        default: nil
        }
    }

    private static func isQuestion(_ name: String) -> Bool { name.hasPrefix("request_user_input") }

    // MARK: Listing

    /// Rollouts (`.jsonl`, not the compressed `.jsonl.zst`) written since `cutoff`.
    private func rollouts(now: Date, cutoff: Date) -> [(url: URL, modified: Date, size: Int)] {
        var found: [URL: (modified: Date, size: Int)] = [:]
        if now.timeIntervalSince(listedAt) >= Self.fullListingEvery {
            listedAt = now
            for year in Self.folders(in: root) {
                for month in Self.folders(in: year) {
                    for day in Self.folders(in: month) { Self.add(day, since: cutoff, to: &found) }
                }
            }
        } else {
            // One stat per known rollout (a fresh one: URL objects cache what they were told).
            for url in listed.keys {
                var info = stat()
                guard stat(url.path, &info) == 0 else { continue } // compressed or deleted since
                let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9)
                if modified >= cutoff { found[url] = (modified, Int(info.st_size)) }
            }
            // New threads start in today's folder (local date); yesterday's too, around midnight.
            let calendar = Calendar.current
            for offset in [0, -1] {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let c = calendar.dateComponents([.year, .month, .day], from: day)
                guard let y = c.year, let m = c.month, let d = c.day else { continue }
                let folder = root.appending(path: String(format: "%04d/%02d/%02d", y, m, d), directoryHint: .isDirectory)
                Self.add(folder, since: cutoff, to: &found)
            }
        }
        listed = found
        return found.map { ($0.key, $0.value.modified, $0.value.size) }
    }

    private static func folders(in url: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }

    private static func add(_ folder: URL, since cutoff: Date, to found: inout [URL: (modified: Date, size: Int)]) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else { return }
        for url in items where url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("rollout-") {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), let modified = v.contentModificationDate, modified >= cutoff else { continue }
            found[url] = (modified, v.fileSize ?? 0)
        }
    }

    // MARK: Reading

    private func summarize(_ url: URL, modified: Date, size: Int) -> Summary {
        if let hit = cache[url], hit.modified == modified, hit.size == size { return hit.summary }
        var summary = Summary()
        var window = 256 << 10
        for _ in 0..<3 {
            guard let (data, wholeFile) = readTail(url, bytes: window) else { break }
            summary = readTurns(data, wholeFile: wholeFile)
            if summary.phase != .unknown || wholeFile { break }
            window *= 4 // one long turn: look further back for where it began
        }
        // A long turn: its approval settings and your prompt can sit further back than the tail.
        if summary.policy == nil, let policy = deepSearch(url, marker: Self.policyMarker, in: &deepPolicy, parse: policy(fromLine:)) {
            summary.policy = policy.policy
            summary.reviewer = policy.reviewer
            if summary.cwd == nil { summary.cwd = policy.cwd }
        }
        if summary.taskStart == nil, let prompt = deepSearch(url, marker: Self.userMessageMarker, in: &deepPrompt, parse: prompt(fromLine:)) {
            summary.taskStart = prompt.date
            if summary.prompt == nil { summary.prompt = prompt.text }
        }
        cache[url] = Cached(modified: modified, size: size, summary: summary)
        return summary
    }

    /// The end of a rollout, read newest first (see the type's notes).
    private func readTurns(_ data: Data, wholeFile: Bool) -> Summary {
        var s = Summary()
        var outputs: Set<String> = []
        // The newest turn boundary has been passed: what follows (going back) belongs to finished turns.
        var boundary = false
        // `task_started` entries passed: the newest turn is the stretch before the first.
        var starts = 0
        // Something newer than the current entry: a step of the model, a message of yours.
        var progressAfter = false
        var yoursAfter = false
        // The oldest message of yours since the last `task_started` passed (going back).
        var span: (date: Date, text: String?)?
        var pastBoundary = 0
        let lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
        for (index, raw) in lines.reversed().enumerated() {
            // The first line of the whole file is `session_meta`: not activity.
            if wholeFile, index == lines.count - 1 { break }
            if boundary {
                pastBoundary += 1
                if pastBoundary > 1500 { break }
            }
            let line = Data(raw)
            // A huge line (a tool's output, a step with images): its kind and call id from its first bytes.
            if line.count > Self.hugeLine {
                // Codex writes the type and call id before the output; the end is looked at too, should that change.
                for part in [line.prefix(4096), line.suffix(4096)] {
                    if part.range(of: Self.outputMarker) != nil || part.range(of: Self.customOutputMarker) != nil,
                       let id = Self.callID(in: line.prefix(4096)) ?? Self.callID(in: line.suffix(4096)) {
                        outputs.insert(id)
                        break
                    }
                }
                s.hasActivity = true
                if !boundary { progressAfter = true }
                continue
            }
            guard let entry = try? decoder.decode(Line.self, from: line) else { continue }
            let at = entry.timestamp.flatMap(Self.date)
            let p = entry.payload
            if entry.type != "session_meta" { s.hasActivity = true }

            switch (entry.type, p?.type) {
            case ("event_msg", "token_count"?):
                if let reading = p?.rateLimits?.reading(at: at), !s.limits.contains(where: { $0.limitId == reading.limitId }) {
                    s.limits.append(reading)
                }
            case ("turn_context", _):
                if s.policy == nil, let policy = p?.approvalPolicy {
                    s.policy = policy
                    s.reviewer = p?.approvalsReviewer
                }
                if s.cwd == nil { s.cwd = p?.cwd }
            case ("event_msg", "thread_settings_applied"?):
                if s.policy == nil, let policy = p?.threadSettings?.approvalPolicy {
                    s.policy = policy
                    s.reviewer = p?.threadSettings?.approvalsReviewer
                }
                if s.cwd == nil { s.cwd = p?.threadSettings?.cwd }
            case ("event_msg", "task_complete"?), ("event_msg", "turn_aborted"?):
                if !boundary {
                    boundary = true
                    // A message of yours or the model at work after it: the next turn has begun.
                    s.phase = progressAfter || yoursAfter ? .open : p?.type == "task_complete" ? .done : .aborted
                }
                if s.snippet.isEmpty, let words = p?.lastAgentMessage, !words.isEmpty { s.snippet = Self.oneLine(words, limit: 140) }
            case ("event_msg", "task_started"?):
                if !boundary {
                    boundary = true
                    s.phase = .open
                }
                if s.turnStart == nil { s.turnStart = p?.startedAt.map { Date(timeIntervalSince1970: $0) } ?? at }
                starts += 1
                if s.taskStart == nil, let first = span {
                    s.taskStart = first.date
                    s.prompt = first.text
                }
                span = nil
            case ("event_msg", "item_completed"?):
                if p?.item?.type == "UserMessage" {
                    yours(at, text: p?.item?.text)
                } else if !boundary {
                    progressAfter = true
                    if s.tool == nil, let type = p?.item?.type { s.tool = Self.tool(forItem: type) }
                }
            case ("event_msg", "user_message"?):
                // Older Codex: what you typed as an event of its own.
                yours(at, text: p?.message)
            case ("event_msg", let kind?) where Self.approvalEvents.contains(kind):
                if !boundary, !progressAfter, s.approvalEvent == nil { s.approvalEvent = kind }
            case ("response_item", "function_call"?), ("response_item", "custom_tool_call"?), ("response_item", "local_shell_call"?):
                let name = p?.name ?? (p?.type == "local_shell_call" ? "local_shell" : "")
                if !boundary {
                    if s.tool == nil { s.tool = Self.tool(forCall: name) }
                    if s.pending == nil, Self.tool(forCall: name) != nil, let id = p?.callId, !outputs.contains(id) {
                        s.pending = Pending(name: name, escalated: line.range(of: Self.escalationMarker) != nil)
                    }
                    progressAfter = true
                }
                if starts == 0, !boundary || s.phase == .open, !yoursAfter, Self.isQuestion(name) { s.question = true }
            case ("response_item", "function_call_output"?), ("response_item", "custom_tool_call_output"?), ("response_item", "local_shell_call_output"?):
                if let id = p?.callId { outputs.insert(id) }
                if !boundary { progressAfter = true }
            case ("response_item", "message"?):
                if p?.role == "assistant" {
                    if s.snippet.isEmpty, let words = p?.text, !words.isEmpty { s.snippet = Self.oneLine(words, limit: 140) }
                    if !boundary { progressAfter = true }
                } else if p?.role == "user", p?.isYours == true {
                    // Your answer to a question, or a message sent mid-turn (its `UserMessage` item, when there is one,
                    // carries the same moment).
                    yours(at, text: p?.yourText)
                }
            case ("response_item", "web_search_call"?):
                if !boundary {
                    if s.tool == nil { s.tool = "WebSearch" }
                    progressAfter = true
                }
            case ("response_item", _), ("compacted", _):
                if !boundary { progressAfter = true }
            default:
                break
            }
            if boundary, s.policy != nil, s.cwd != nil, !s.snippet.isEmpty, s.taskStart != nil, !s.limits.isEmpty { break }
        }
        // A whole file read back to its first turn: your first message counts even without a `task_started` before it.
        if s.taskStart == nil, wholeFile, let first = span {
            s.taskStart = first.date
            s.prompt = first.text
        }
        return s

        func yours(_ at: Date?, text: String?) {
            yoursAfter = true
            if !boundary { progressAfter = true }
            guard let at else { return }
            span = (at, text.flatMap(Self.realUserText).map { Self.oneLine($0, limit: 120) } ?? span?.text)
        }
    }

    // MARK: Heads, names, titles

    private func head(of url: URL) -> Head? {
        if let known = heads[url] { return known }
        guard let line = firstLine(of: url) else { return nil }
        let fallbackID = Self.threadID(fromFileName: url)
        guard let entry = try? decoder.decode(Line.self, from: line), entry.type == "session_meta", let p = entry.payload else {
            // Not a rollout we understand (an older layout): a thread of its own, named after its file.
            let head = Head(id: fallbackID, cwd: nil, parent: nil, skip: false)
            heads[url] = head
            return head
        }
        let skip = p.source?.isGuardian == true || p.threadSource == "guardian_review"
        let head = Head(id: p.id ?? fallbackID, cwd: p.cwd, parent: p.source?.parent, skip: skip)
        heads[url] = head
        return head
    }

    /// "rollout-2026-10-05T22-09-41-<uuid>.jsonl" → the uuid.
    private static func threadID(fromFileName url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        return name.count > 36 ? String(name.suffix(36)) : name
    }

    /// The first line, once complete (a rollout's `session_meta` carries Codex's instructions: tens of KB).
    private func firstLine(of url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        while data.count < 4 << 20 {
            guard let chunk = try? handle.read(upToCount: 256 << 10), !chunk.isEmpty else { return nil }
            if let newline = chunk.firstIndex(of: 0x0A) {
                data.append(chunk[chunk.startIndex..<newline])
                return data
            }
            data.append(chunk)
        }
        return nil
    }

    /// The names threads were given (session_index.jsonl: `{id, thread_name, updated_at}`, the newest line wins).
    private func threadNames() -> [String: String] {
        guard let v = try? indexURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let modified = v.contentModificationDate else { return names }
        let size = v.fileSize ?? 0
        if let stamp = namesStamp, stamp == (modified, size) { return names }
        // Fresh values next time: a URL object keeps the resource values it was given.
        var url = indexURL
        url.removeAllCachedResourceValues()
        guard size < 16 << 20, let data = try? Data(contentsOf: url) else { return names }
        var found: [String: String] = [:]
        for line in data.split(separator: 0x0A) {
            guard let entry = try? decoder.decode(IndexLine.self, from: Data(line)), let id = entry.id,
                  let name = entry.threadName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            found[id] = Self.oneLine(name, limit: 80)
        }
        names = found
        namesStamp = (modified, size)
        return names
    }

    /// No name given: your first message, as for Claude Code.
    private func firstPrompt(of url: URL) -> String? {
        if let known = headTitles[url] { return known }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 512 << 10) else { return nil }
        for raw in head.split(separator: 0x0A).dropFirst() {
            guard raw.count < Self.hugeLine, let entry = try? decoder.decode(Line.self, from: Data(raw)), let p = entry.payload else { continue }
            let text: String? = switch (entry.type, p.type) {
            case ("event_msg", "item_completed"?) where p.item?.type == "UserMessage": p.item?.text
            case ("event_msg", "user_message"?): p.message
            case ("response_item", "message"?) where p.role == "user" && p.isYours: p.yourText
            default: nil
            }
            guard let text, let real = Self.realUserText(text) else { continue }
            let title = Self.oneLine(real, limit: 60)
            headTitles[url] = title
            return title
        }
        return nil
    }

    // MARK: Searching further back

    struct Policy: Equatable {
        let policy: String
        let reviewer: String?
        let cwd: String?
    }

    struct Prompt: Equatable {
        let date: Date
        let text: String?
    }

    private static let policyMarker = Data("\"approval_policy\":\"".utf8)
    private static let userMessageMarker = Data("\"type\":\"UserMessage\"".utf8)

    private func policy(fromLine line: Data) -> Policy? {
        guard let entry = try? decoder.decode(Line.self, from: line), let p = entry.payload else { return nil }
        if entry.type == "turn_context", let policy = p.approvalPolicy {
            return Policy(policy: policy, reviewer: p.approvalsReviewer, cwd: p.cwd)
        }
        if p.type == "thread_settings_applied", let settings = p.threadSettings, let policy = settings.approvalPolicy {
            return Policy(policy: policy, reviewer: settings.approvalsReviewer, cwd: settings.cwd)
        }
        return nil
    }

    private func prompt(fromLine line: Data) -> Prompt? {
        guard let entry = try? decoder.decode(Line.self, from: line), entry.type == "event_msg", let p = entry.payload,
              p.type == "item_completed", p.item?.type == "UserMessage",
              let date = entry.timestamp.flatMap(Self.date) else { return nil }
        return Prompt(date: date, text: p.item?.text.flatMap(Self.realUserText).map { Self.oneLine($0, limit: 120) })
    }

    /// The newest line holding `marker` that `parse` accepts, searched backwards 1 MB at a time through the bytes added
    /// since the previous search (the older ones were searched then: their answer, remembered in `state`, stands). At
    /// most 32 MB a call; a line still being written is left for the next one.
    private func deepSearch<T>(_ url: URL, marker: Data, in state: inout [URL: (file: UInt64, upTo: UInt64, value: T?)],
                               parse: (Data) -> T?) -> T? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return state[url]?.value }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        var info = stat()
        let file = fstat(handle.fileDescriptor, &info) == 0 ? UInt64(info.st_ino) : 0
        let known = state[url].flatMap { $0.file == file && $0.upTo <= size ? $0 : nil }
        let span = UInt64(marker.count)
        let floor = (known?.upTo ?? 0) > span ? known!.upTo - span : 0
        let chunk: UInt64 = 1 << 20
        var end = size
        var read: UInt64 = 0
        while end > floor, read < 32 << 20 {
            let start = end > floor + chunk ? end - chunk : floor
            try? handle.seek(toOffset: start)
            guard let data = try? handle.read(upToCount: Int(min(end + span, size) - start)) else { break }
            read += end - start
            var upper = data.endIndex
            while let found = data.range(of: marker, options: .backwards, in: data.startIndex..<upper) {
                upper = found.lowerBound
                let at = start + UInt64(found.lowerBound - data.startIndex)
                guard let line = Self.line(around: at, in: handle, size: size) else { continue }
                if let value = parse(line) {
                    state[url] = (file, size, value)
                    return value
                }
            }
            end = start
        }
        state[url] = (file, size, known?.value)
        return known?.value
    }

    /// The whole line holding byte `at`; nil when it is still being written (no newline after it) or longer than 4 MB.
    private static func line(around at: UInt64, in handle: FileHandle, size: UInt64) -> Data? {
        let step: UInt64 = 64 << 10
        let longest: UInt64 = 4 << 20
        var lineStart: UInt64 = 0
        var cursor = at
        while cursor > 0 {
            if at - cursor > longest { return nil }
            let lower = cursor > step ? cursor - step : 0
            try? handle.seek(toOffset: lower)
            guard let data = try? handle.read(upToCount: Int(cursor - lower)), !data.isEmpty else { return nil }
            if let newline = data.lastIndex(of: 0x0A) {
                lineStart = lower + UInt64(newline - data.startIndex) + 1
                break
            }
            cursor = lower
        }
        var lineEnd: UInt64?
        cursor = at
        while lineEnd == nil {
            if cursor >= size || cursor - at > longest { return nil }
            let upper = min(cursor + step, size)
            try? handle.seek(toOffset: cursor)
            guard let data = try? handle.read(upToCount: Int(upper - cursor)), !data.isEmpty else { return nil }
            if let newline = data.firstIndex(of: 0x0A) { lineEnd = cursor + UInt64(newline - data.startIndex) }
            cursor = upper
        }
        guard let lineEnd else { return nil }
        try? handle.seek(toOffset: lineStart)
        return try? handle.read(upToCount: Int(lineEnd - lineStart))
    }

    // MARK: History of a thread

    /// Your messages and Codex's, oldest first (the end of the rollout), for the conversation page.
    func thread(for url: URL, limit: Int = 14) -> [ChatMessage] {
        guard let (data, _) = readTail(url, bytes: 2_500_000) else { return [] }
        var turns: [(isUser: Bool, text: String)] = []
        for raw in data.split(separator: 0x0A) {
            guard raw.count < Self.hugeLine, let entry = try? decoder.decode(Line.self, from: Data(raw)),
                  entry.type == "response_item", let p = entry.payload, p.type == "message" else { continue }
            if p.role == "user" {
                guard p.isYours, let text = p.yourText.flatMap(Self.realUserText) else { continue }
                turns.append((true, text))
            } else if p.role == "assistant" {
                guard let text = p.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
                if let last = turns.last, !last.isUser {
                    turns[turns.count - 1].text += "\n\n" + text
                } else {
                    turns.append((false, text))
                }
            }
        }
        return turns.suffix(limit).enumerated().map { index, turn in
            ChatMessage(id: index, isUser: turn.isUser, text: String(turn.text.prefix(900)))
        }
    }

    // MARK: Helpers

    /// Longer lines aren't decoded (their kind and call id are read from their first bytes).
    private static let hugeLine = 256 << 10
    private static let outputMarker = Data("\"function_call_output\"".utf8)
    private static let customOutputMarker = Data("\"custom_tool_call_output\"".utf8)
    private static let callIDMarker = Data("\"call_id\":\"".utf8)
    /// A command asking to run outside the sandbox: Codex asks you first (unless approvals are off or auto-reviewed).
    private static let escalationMarker = Data("require_escalated".utf8)

    private static func callID(in data: Data) -> String? {
        guard let marker = data.range(of: callIDMarker),
              let end = data[marker.upperBound...].firstIndex(of: UInt8(ascii: "\"")) else { return nil }
        return String(data: data[marker.upperBound..<end], encoding: .utf8)
    }

    /// The last `bytes` of the file, without its first (probably cut) line; and whether that is the whole file.
    private func readTail(_ url: URL, bytes: Int) -> (data: Data, wholeFile: Bool)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let offset = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? handle.seek(toOffset: offset)
        guard var data = try? handle.readToEnd() else { return nil }
        if offset > 0, let newline = data.firstIndex(of: 0x0A) {
            data = Data(data[data.index(after: newline)...])
        }
        // A line still being written at the end: left for the next read.
        if let last = data.lastIndex(of: 0x0A), last != data.index(before: data.endIndex) {
            data = Data(data[...last])
        }
        return (data, offset == 0)
    }

    nonisolated(unsafe) private static let stampFormat: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()

    /// Rollout timestamps: "2026-10-05T19:09:41.123Z" (fractions optional).
    static func date(_ stamp: String) -> Date? {
        stampFormat.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
    }

    /// What you typed, without the context Codex wraps around it (<environment_context>…, instructions).
    static func realUserText(_ text: String) -> String? {
        let stripped = text.replacingOccurrences(of: "<([A-Za-z][A-Za-z0-9_-]*)[^>]*>[\\s\\S]*?</\\1>", with: "", options: .regularExpression)
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("<"), !trimmed.hasPrefix("# AGENTS.md") else { return nil }
        return trimmed
    }

    static func oneLine(_ text: String, limit: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
    }

    // MARK: Lines

    /// One rollout line; only the fields read. Every field is optional and read leniently: Codex's format moves, and a
    /// field of another shape must never cost the line.
    private struct Line: Decodable {
        let timestamp: String?
        let type: String?
        let payload: Payload?

        private enum CodingKeys: String, CodingKey { case timestamp, type, payload }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            timestamp = try? c.decodeIfPresent(String.self, forKey: .timestamp)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            payload = try? c.decodeIfPresent(Payload.self, forKey: .payload)
        }
    }

    private struct Payload: Decodable {
        let type: String?
        // session_meta
        let id: String?
        let cwd: String?
        let source: Source?
        let threadSource: String?
        // turn_context, thread_settings_applied
        let approvalPolicy: String?
        let approvalsReviewer: String?
        let threadSettings: Settings?
        // calls and their outputs
        let name: String?
        let callId: String?
        // messages
        let role: String?
        let content: [Content]?
        let internalChatMessageMetadataPassthrough: Meta?
        // events
        let item: Item?
        let lastAgentMessage: String?
        let startedAt: Double?
        let message: String?
        let rateLimits: RateLimits?

        private enum CodingKeys: String, CodingKey {
            case type, id, cwd, source, threadSource, approvalPolicy, approvalsReviewer, threadSettings, name, callId
            case role, content, internalChatMessageMetadataPassthrough, item, lastAgentMessage, startedAt, message, rateLimits
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            id = try? c.decodeIfPresent(String.self, forKey: .id)
            cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
            source = try? c.decodeIfPresent(Source.self, forKey: .source)
            threadSource = try? c.decodeIfPresent(String.self, forKey: .threadSource)
            approvalPolicy = try? c.decodeIfPresent(String.self, forKey: .approvalPolicy)
            approvalsReviewer = try? c.decodeIfPresent(String.self, forKey: .approvalsReviewer)
            threadSettings = try? c.decodeIfPresent(Settings.self, forKey: .threadSettings)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            callId = try? c.decodeIfPresent(String.self, forKey: .callId)
            role = try? c.decodeIfPresent(String.self, forKey: .role)
            content = try? c.decodeIfPresent([Content].self, forKey: .content)
            internalChatMessageMetadataPassthrough = try? c.decodeIfPresent(Meta.self, forKey: .internalChatMessageMetadataPassthrough)
            item = try? c.decodeIfPresent(Item.self, forKey: .item)
            lastAgentMessage = try? c.decodeIfPresent(String.self, forKey: .lastAgentMessage)
            startedAt = try? c.decodeIfPresent(Double.self, forKey: .startedAt)
            message = try? c.decodeIfPresent(String.self, forKey: .message)
            rateLimits = try? c.decodeIfPresent(RateLimits.self, forKey: .rateLimits)
        }

        /// A message's text parts, joined.
        var text: String? {
            let parts = (content ?? []).compactMap { $0.text }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }

        /// A `user` message you wrote (not context Codex adds as one: environment, AGENTS.md, an app's page). Newer
        /// Codex tags each part (`content_item_kinds`: "user.text", "environments.environment_context"…).
        var isYours: Bool {
            if let kinds = internalChatMessageMetadataPassthrough?.contentItemKinds {
                return kinds.contains { $0.hasPrefix("user.") }
            }
            return text.flatMap(CodexScanner.realUserText) != nil
        }

        /// The parts of a `user` message you wrote.
        var yourText: String? {
            guard let content else { return nil }
            if let kinds = internalChatMessageMetadataPassthrough?.contentItemKinds, kinds.count == content.count {
                let parts = zip(kinds, content).compactMap { $0.0 == "user.text" ? $0.1.text : nil }
                return parts.isEmpty ? nil : parts.joined(separator: "\n")
            }
            return text
        }
    }

    private struct Content: Decodable {
        let type: String?
        let text: String?

        private enum CodingKeys: String, CodingKey { case type, text }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            text = try? c.decodeIfPresent(String.self, forKey: .text)
        }
    }

    private struct Meta: Decodable {
        let contentItemKinds: [String]?

        private enum CodingKeys: String, CodingKey { case contentItemKinds }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            contentItemKinds = try? c.decodeIfPresent([String].self, forKey: .contentItemKinds)
        }
    }

    private struct Item: Decodable {
        let type: String?
        let content: [Content]?

        private enum CodingKeys: String, CodingKey { case type, content }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            content = try? c.decodeIfPresent([Content].self, forKey: .content)
        }

        var text: String? {
            let parts = (content ?? []).compactMap { $0.text }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        }
    }

    private struct Settings: Decodable {
        let approvalPolicy: String?
        let approvalsReviewer: String?
        let cwd: String?

        private enum CodingKeys: String, CodingKey { case approvalPolicy, approvalsReviewer, cwd }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            approvalPolicy = try? c.decodeIfPresent(String.self, forKey: .approvalPolicy)
            approvalsReviewer = try? c.decodeIfPresent(String.self, forKey: .approvalsReviewer)
            cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        }
    }

    /// `session_meta.source`: a word ("cli", "vscode", "exec"…) or, for a thread another one started,
    /// `{"subagent": {"thread_spawn": {"parent_thread_id": …}}}` (`{"subagent": {"other": "guardian"}}` for auto-review).
    private struct Source: Decodable {
        let parent: String?
        let isGuardian: Bool

        private struct Subagent: Decodable {
            struct Spawn: Decodable { let parentThreadId: String? }
            let threadSpawn: Spawn?
            let other: String?
        }

        private enum CodingKeys: String, CodingKey { case subagent }

        init(from decoder: Decoder) throws {
            if (try? decoder.singleValueContainer().decode(String.self)) != nil {
                parent = nil
                isGuardian = false
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let sub = try? c.decodeIfPresent(Subagent.self, forKey: .subagent)
            parent = sub?.threadSpawn?.parentThreadId
            isGuardian = sub?.other == "guardian"
        }
    }

    private struct IndexLine: Decodable {
        let id: String?
        let threadName: String?
    }

    /// `token_count.rate_limits`: `{limit_id, limit_name, plan_type, primary, secondary}`, each window
    /// `{used_percent, window_minutes, resets_at}` (seconds since 1970; older Codex: `resets_in_seconds`).
    private struct RateLimits: Decodable {
        struct Window: Decodable {
            let usedPercent: Double?
            let windowMinutes: Double?
            let resetsAt: Double?
            let resetsInSeconds: Double?
        }

        let limitId: String?
        let limitName: String?
        let planType: String?
        let primary: Window?
        let secondary: Window?

        private enum CodingKeys: String, CodingKey { case limitId, limitName, planType, primary, secondary }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            limitId = try? c.decodeIfPresent(String.self, forKey: .limitId)
            limitName = try? c.decodeIfPresent(String.self, forKey: .limitName)
            planType = try? c.decodeIfPresent(String.self, forKey: .planType)
            primary = try? c.decodeIfPresent(Window.self, forKey: .primary)
            secondary = try? c.decodeIfPresent(Window.self, forKey: .secondary)
        }

        func reading(at stamp: Date?) -> CodexLimitReading? {
            guard let stamp else { return nil }
            let windows = [primary, secondary].compactMap { window -> CodexLimitReading.Window? in
                guard let window, let used = window.usedPercent, let minutes = window.windowMinutes, minutes > 0 else { return nil }
                let resets = window.resetsAt.map { Date(timeIntervalSince1970: $0) }
                    ?? window.resetsInSeconds.map { stamp.addingTimeInterval($0) }
                return CodexLimitReading.Window(usedPercent: min(max(used, 0), 100), minutes: Int(minutes), resetsAt: resets)
            }
            guard !windows.isEmpty else { return nil }
            return CodexLimitReading(limitId: limitId ?? "codex", name: limitName, plan: planType, windows: windows, readAt: stamp)
        }
    }
}

/// Whether anything that can run a Codex turn is up: the `codex` CLI or its app server (processes named "codex…"),
/// or the Codex app (its executable is "ChatGPT"; the ChatGPT app shares the name and counts too: better a stale
/// "working" than a live turn shown as idle).
enum CodexProcesses {
    static func anyRunning() -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return true }
        size += size / 4 // processes started in between
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 3, &procs, &size, nil, 0) == 0 else { return true }
        for index in 0..<(size / MemoryLayout<kinfo_proc>.stride) {
            let name = withUnsafeBytes(of: procs[index].kp_proc.p_comm) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
            if name.lowercased().hasPrefix("codex") || name == "ChatGPT" { return true }
        }
        return false
    }
}

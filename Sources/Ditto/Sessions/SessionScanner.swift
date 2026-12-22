import Foundation

/// Lit les transcripts de Claude Code pour en déduire l'état de chaque session et son historique.
///
/// Aucune configuration côté Claude Code : tout est inféré de la fin du fichier JSONL.
/// - dernier message assistant avec `stop_reason: end_turn` → l'agent a fini, il attend ta réponse
/// - dernier message = `tool_use` sans résultat → outil en cours… ou autorisation demandée
///   (heuristique : outil soumis à permission + fichier immobile depuis > 15 s + mode ≠ auto/bypass)
/// - dernier message utilisateur / tool_result / assistant en cours de stream → l'agent travaille
/// - Claude Code's own status file (`LiveStatusFiles`), while its process runs, settles it: busy → working, waiting →
///   needs you (with the reason), idle → the transcript only tells a reply from nothing.
actor SessionScanner {
    // MARK: Types internes

    private enum LastKind {
        case none, interrupted, userPrompt, toolResult
        case assistantStreaming, assistantDone
        case toolPending(String)
    }

    private struct Summary {
        var kind: LastKind = .none
        var title: String?
        /// The title shown in the Claude desktop app's sidebar (`custom-title`): wins over `ai-title`.
        var customTitle: String?
        var project: String?
        var mode: String?
        var snippet = ""
        /// Start of the current turn, whoever started it (you, an agent reporting back…).
        var turnStart: Date?
        /// Your newest prompt's timestamp: the start of the whole task (the turn timer).
        var taskStart: Date?
        /// That prompt, on one line.
        var prompt: String?
        /// How the turn went, judged only once it has ended (`TurnJudge`).
        var verdict: TurnVerdict?
        /// The Claude Code that wrote its newest message keeps a status file while it runs (`Entry.keepsStatusFile`).
        var keepsStatusFile: Bool?
    }

    private struct Cached {
        let modified: Date
        let size: Int
        let summary: Summary
    }

    private struct Entry: Decodable {
        struct Block: Decodable {
            let type: String?
            let name: String?
            let text: String?
        }

        struct Message: Decodable {
            let role: String?
            let stopReason: String?
            let plainText: String?
            let blocks: [Block]

            enum CodingKeys: String, CodingKey {
                case role, content
                case stopReason = "stop_reason"
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                role = try? c.decodeIfPresent(String.self, forKey: .role)
                stopReason = try? c.decodeIfPresent(String.self, forKey: .stopReason)
                if let text = try? c.decode(String.self, forKey: .content) {
                    plainText = text
                    blocks = []
                } else {
                    plainText = nil
                    blocks = (try? c.decode([Block].self, forKey: .content)) ?? []
                }
            }

            var text: String {
                plainText ?? blocks.compactMap { $0.type == "text" ? $0.text : nil }.joined(separator: "\n\n")
            }
            var hasToolResult: Bool { blocks.contains { $0.type == "tool_result" } }
        }

        let type: String?
        let isSidechain: Bool?
        let isMeta: Bool?
        let cwd: String?
        let aiTitle: String?
        let customTitle: String?
        let permissionMode: String?
        let message: Message?
        let timestamp: String?
        /// Set on the prompt that starts a turn: "human" (you), "task_notification" (background work reporting back),
        /// "peer" (another session's message). Messages you send in the middle of a turn don't have it. A compaction
        /// summary is marked "human" too, with `isCompactSummary`.
        let turnOrigin: String?
        let isCompactSummary: Bool?
        /// On the result of a sub-agent's final `StructuredOutput` call (workflow agents): its last entry.
        let toolEndsTurn: Bool?
        let version: String?
        let entrypoint: String?

        enum CodingKeys: String, CodingKey {
            case type, isSidechain, isMeta, cwd, aiTitle, customTitle, permissionMode, message, timestamp, toolEndsTurn, turnOrigin
            case isCompactSummary, version, entrypoint
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            isSidechain = try? c.decodeIfPresent(Bool.self, forKey: .isSidechain)
            isMeta = try? c.decodeIfPresent(Bool.self, forKey: .isMeta)
            cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
            aiTitle = try? c.decodeIfPresent(String.self, forKey: .aiTitle)
            customTitle = try? c.decodeIfPresent(String.self, forKey: .customTitle)
            permissionMode = try? c.decodeIfPresent(String.self, forKey: .permissionMode)
            message = try? c.decodeIfPresent(Message.self, forKey: .message)
            timestamp = try? c.decodeIfPresent(String.self, forKey: .timestamp)
            turnOrigin = try? c.decodeIfPresent(String.self, forKey: .turnOrigin)
            isCompactSummary = try? c.decodeIfPresent(Bool.self, forKey: .isCompactSummary)
            toolEndsTurn = try? c.decodeIfPresent(Bool.self, forKey: .toolEndsTurn)
            version = try? c.decodeIfPresent(String.self, forKey: .version)
            entrypoint = try? c.decodeIfPresent(String.self, forKey: .entrypoint)
        }

        /// Written by the terminal's Claude Code or the Claude app's, of a version seen keeping a status file for as long
        /// as it runs. Others (scripts, editors, older versions): unknown.
        var keepsStatusFile: Bool {
            guard let version, entrypoint == "cli" || entrypoint == "claude-desktop" else { return false }
            return version.compare("2.1.350", options: .numeric) != .orderedAscending
        }

        var isConversation: Bool {
            (type == "user" || type == "assistant") && isSidechain != true && isMeta != true
        }

        /// A prompt you sent (not a compaction summary, not background work or another session reporting back).
        var isYourPrompt: Bool {
            type == "user" && turnOrigin == "human" && isCompactSummary != true
        }
    }

    // MARK: État

    private var cache: [URL: Cached] = [:]
    private var headTitles: [URL: String] = [:]
    /// Last permission mode found in each transcript, how far the file has been searched for it, and which file it was
    /// (`fileNumber`).
    private var modes: [URL: (mode: String?, searchedUpTo: UInt64, file: UInt64)] = [:]
    /// Your newest prompt's time in each transcript (`taskStart(of:)`), how far the file has been searched for it, what
    /// is left to search below that (a search stops after 64 MB, the next scans go on), and which file it was.
    private var prompts: [URL: (start: Date?, searchedUpTo: UInt64, unsearched: Range<UInt64>?, file: UInt64)] = [:]
    /// Sub-agent transcripts written in the last `agentSilence`, and whether each was still at work (by mtime/size).
    private var agentFiles: [URL: (modified: Date, size: Int, running: Bool)] = [:]
    /// Workflow folders whose agents were all quiet when last listed: the folder's mtime then (it only changes when
    /// an agent is added) and their newest write.
    private var quietWorkflows: [URL: (modified: Date, newest: Date)] = [:]
    private let decoder = JSONDecoder()
    private let roots: [URL]
    /// What each running Claude Code says of its conversation (~/.claude/sessions/<pid>.json).
    private var statusFiles: LiveStatusFiles

    init() {
        roots = ClaudePaths.projectRoots
        statusFiles = LiveStatusFiles()
    }

    #if DEBUG
    /// Self-tests: transcripts laid out like <root>/<project>/<session>.jsonl, read from `roots` instead of Claude Code's.
    /// `statusFolders`: where Claude Code's status files are looked for (self-tests: their own).
    init(roots: [URL], statusFolders: [URL] = ClaudePaths.statusFolders) {
        self.roots = roots
        statusFiles = LiveStatusFiles(folders: statusFolders)
    }

    /// Self-tests: the permission mode the last scan settled on for conversation `id` (its transcript's name).
    func mode(ofSession id: String) -> String? {
        cache.first { $0.key.deletingPathExtension().lastPathComponent == id }?.value.summary.mode
    }
    #endif

    private static let toolResultMarker = Data("\"tool_result\"".utf8)
    private static let permissionGated: Set<String> = ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit", "WebFetch"]
    private static let editTools: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
    private static let alwaysAsk: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Claude Desktop internal control/turn tools that run automatically without user permission prompts.
    private static func isInternalTool(_ name: String) -> Bool {
        name.hasPrefix("mcp__ccd_") || name == "mcp__terminal__read_terminal"
    }

    // MARK: Scan

    /// The `limit` most recently active conversations written in the last `days`, and any Claude Code says is busy
    /// or waiting on you.
    func scan(now: Date = .now, limit: Int = 12, days: Double = 7) -> [AgentSession] {
        let cutoff = now.addingTimeInterval(-days * 86400)
        // Claude Code's own status of the conversations it is running, by session id (= transcript name).
        let statuses = statusFiles.read()
        // `modified` is the conversation's own file; `activity` also counts its sub-agents' writes (while they work,
        // the conversation's file doesn't move at all).
        var files: [(url: URL, modified: Date, size: Int, agents: AgentActivity, activity: Date)] = []
        var seenAgents: Set<URL> = []
        var seenWorkflows: Set<URL> = []

        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        for root in roots {
            guard let projects = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { continue }
            for project in projects {
                // Clawdio's own Claude Code pings (login renewal) are not sessions of yours.
                if project.lastPathComponent.hasSuffix("-Clawdio-login-renewal") { continue }
                // projects/<projet>/<session>.jsonl; its sub-agents live in <session>/subagents/ (see `agentActivity`).
                guard let items = try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else { continue }
                for url in items where url.pathExtension == "jsonl" {
                    guard let v = try? url.resourceValues(forKeys: Set(keys)), let modified = v.contentModificationDate, modified >= cutoff else { continue }
                    // Launching agents writes the conversation: one quiet for a day has none left at work.
                    let agents = now.timeIntervalSince(modified) < Self.agentHorizon
                        ? agentActivity(of: url, now: now, seenAgents: &seenAgents, seenWorkflows: &seenWorkflows)
                        : AgentActivity()
                    files.append((url, modified, v.fileSize ?? 0, agents, max(modified, agents.newest ?? modified)))
                }
            }
        }
        files.sort { $0.activity > $1.activity }
        // One Claude Code says is busy or waiting on you stays in, however long its transcript has been quiet.
        let chosen = Array(files.prefix(limit)) + files.dropFirst(limit).filter {
            (statuses[$0.url.deletingPathExtension().lastPathComponent]?.status ?? .idle) != .idle
        }

        var sessions: [AgentSession] = []
        for file in chosen {
            var summary: Summary
            if let hit = cache[file.url], hit.modified == file.modified, hit.size == file.size {
                summary = hit.summary
            } else {
                // A turn's verdict only shows while the session counts (`state(for:)`: 30 minutes): older ones aren't judged.
                summary = summarize(file.url, judge: now.timeIntervalSince(file.activity) < 30 * 60)
                // Prompts carry the mode; in long turns (big tool results, images) the last one can sit megabytes
                // back, out of the tail read above. Search the file backwards for it, remembering how far we went.
                if let mode = permissionMode(of: file.url) { summary.mode = mode }
                // Same for your prompt in a long task (many steps, agents reporting back): the timer counts from it.
                if summary.taskStart == nil { summary.taskStart = taskStart(of: file.url) }
                cache[file.url] = Cached(modified: file.modified, size: file.size, summary: summary)
            }

            let title = summary.customTitle ?? summary.title ?? firstPrompt(of: file.url) ?? "" // vide → la vue affiche "Conversation" localisé
            let project = summary.project ?? ClaudePaths.projectName(fromDirectory: file.url.deletingLastPathComponent().lastPathComponent)
            var pending: String?
            if case .toolPending(let name) = summary.kind { pending = name }

            let id = file.url.deletingPathExtension().lastPathComponent
            let exact = statuses[id]
            // The transcript's reading; then Claude Code's own word on it, while its process runs.
            var guess = Self.state(for: summary, modified: file.modified, activity: file.activity, now: now)
            var agents = file.agents
            // Its Claude Code is gone (closed, stopped, killed) and the transcript ends in the middle of the turn: nothing
            // is at work there any more, nor waiting for your OK, agents included. (One that has just started gets a
            // moment to write its status file.)
            if exact == nil, summary.keepsStatusFile == true, !statusFiles.held.contains(id), now.timeIntervalSince(file.activity) > Self.startGrace {
                if guess != .waitingReply { guess = .idle }
                agents = AgentActivity()
            }
            let own = exact.map { Self.state(guess: guess, exact: $0, turnStart: summary.turnStart) } ?? guess
            // The last agent has just finished and the conversation hasn't written since: it is told within seconds
            // (a <task-notification> prompt), and a workflow starts its next phase as fast. Hold on meanwhile, so
            // Clawd doesn't flicker to "done" (and ring) in between.
            let handover = agents.running == 0
                && agents.lastFinish.map { $0 > file.modified && now.timeIntervalSince($0) < Self.agentHandover } == true
            // Whether the conversation itself is at work goes by its transcript: Claude Code's "busy" also covers its
            // agents.
            let itself = exact?.status == .busy ? guess : own
            // Agents at work keep the conversation working; a request for your approval still wins.
            let waitingOnAgents = (agents.running > 0 || handover) && itself != .working && itself != .needsApproval
                && own != .needsApproval

            sessions.append(AgentSession(
                id: id,
                url: file.url,
                title: title,
                project: project,
                lastActivity: file.activity,
                state: waitingOnAgents ? .working : own,
                pendingTool: pending,
                snippet: summary.snippet,
                turnStart: summary.turnStart,
                taskStart: summary.taskStart,
                prompt: summary.prompt,
                runningAgents: agents.running,
                waitingOnAgents: waitingOnAgents,
                ownActivity: file.modified,
                verdict: summary.verdict,
                liveStatus: exact?.status,
                waitingFor: exact?.waitingFor,
                statusSince: exact?.since,
                host: exact?.host
            ))
        }

        // Ne garde en cache que ce qui est encore dans le top.
        let live = Set(chosen.map(\.url))
        cache = cache.filter { live.contains($0.key) }
        headTitles = headTitles.filter { live.contains($0.key) }
        modes = modes.filter { live.contains($0.key) }
        prompts = prompts.filter { live.contains($0.key) }
        agentFiles = agentFiles.filter { seenAgents.contains($0.key) }
        quietWorkflows = quietWorkflows.filter { seenWorkflows.contains($0.key) }
        return sessions
    }

    /// `modified`: the conversation's own last write (silences, approval heuristic); `activity`: the newest write by
    /// it or its sub-agents (whether it's old).
    private static func state(for summary: Summary, modified: Date, activity: Date, now: Date) -> AgentState {
        if now.timeIntervalSince(activity) > 30 * 60 { return .idle } // vieux → on ne réclame plus rien
        let idleFor = now.timeIntervalSince(modified)

        switch summary.kind {
        case .none, .interrupted:
            return .idle
        case .assistantDone:
            return .waitingReply
        case .assistantStreaming, .userPrompt, .toolResult:
            // Nothing is written while Claude thinks or streams one long block (a big file, a long answer), often
            // for minutes: 2 minutes of silence made busy sessions look idle. 15 minutes, as for a running tool.
            return idleFor > 900 ? .idle : .working
        case .toolPending(let name):
            if alwaysAsk.contains(name) { return .needsApproval }
            let gated = permissionGated.contains(name) || (name.hasPrefix("mcp__") && !Self.isInternalTool(name))
            let autoMode = summary.mode == "bypassPermissions" || summary.mode == "auto"
            let editsAutoApproved = summary.mode == "acceptEdits" && editTools.contains(name)
            if gated, !autoMode, !editsAutoApproved, idleFor > 15 { return .needsApproval }
            return idleFor > 900 ? .idle : .working
        }
    }

    /// The conversation's own state once its Claude Code has said. Busy is working, however quiet the transcript (a
    /// long think, a long command). Waiting is a request for you, except a dialog opened in the terminal (/config,
    /// /model…: yours, not a request; Claude Code's own session list doesn't count it either). Idle leaves the
    /// transcript to tell a reply from nothing: its guesses at work or at a request don't stand, unless a prompt was
    /// sent after the status was written (a turn that has just begun, the file not rewritten yet: the transcript is
    /// newer, its reading stands). Not the file's mtime: Claude Code appends bookkeeping lines after a turn ends.
    private static func state(guess: AgentState, exact: LiveStatusFiles.Record, turnStart: Date?) -> AgentState {
        switch exact.status {
        case .busy:
            return .working
        case .waiting:
            return exact.waitingFor == "dialog open" ? guess : .needsApproval
        case .idle:
            if let start = turnStart, let since = exact.since, start > since { return guess }
            return guess == .waitingReply ? .waitingReply : .idle
        }
    }

    /// How long a Claude Code may take from a transcript's first line to its status file.
    private static let startGrace: TimeInterval = 10

    // MARK: Sous-agents

    /// What a conversation's sub-agents are up to.
    private struct AgentActivity {
        /// Agents still at work.
        var running = 0
        /// Newest write to any of their transcripts, finished or not.
        var newest: Date?
        /// When the latest of those that finished in the last `agentSilence` did so (its last write).
        var lastFinish: Date?

        mutating func merge(_ other: AgentActivity) {
            running += other.running
            newest = [newest, other.newest].compactMap { $0 }.max()
            lastFinish = [lastFinish, other.lastFinish].compactMap { $0 }.max()
        }
    }

    /// An agent transcript untouched this long is not at work (finished, or its Claude Code quit mid-run): the same
    /// silence a conversation gets.
    private static let agentSilence: TimeInterval = 900
    /// Only conversations written in the last day are searched for agents.
    private static let agentHorizon: TimeInterval = 24 * 3600
    /// How long "working" is held after the last agent finished while the conversation hasn't reacted yet.
    private static let agentHandover: TimeInterval = 45

    /// The sub-agents of conversation `transcript` (<project>/<session>.jsonl): background agents and Agent calls
    /// in <project>/<session>/subagents/agent-<id>.jsonl, workflow agents in …/subagents/workflows/wf_<id>/.
    /// Directory listings and mtimes only; a transcript is read (its end) only when it changed in the last 15 min.
    private func agentActivity(of transcript: URL, now: Date, seenAgents: inout Set<URL>, seenWorkflows: inout Set<URL>) -> AgentActivity {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let folder = transcript.deletingPathExtension().appending(path: "subagents", directoryHint: .isDirectory)
        // Most conversations never had one: a single failed listing.
        guard let top = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else { return AgentActivity() }
        var activity = AgentActivity()
        tally(top.filter(Self.isAgentTranscript), into: &activity, now: now, seen: &seenAgents)

        let runs = (try? fm.contentsOfDirectory(at: folder.appending(path: "workflows", directoryHint: .isDirectory),
                                                includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        for run in runs where run.lastPathComponent.hasPrefix("wf_") {
            guard let runModified = (try? run.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
            seenWorkflows.insert(run)
            // A folder's mtime only changes when an agent is added, not when one writes again: so only a run that has
            // finished for good (its completion record exists) may be skipped while its folder is unchanged.
            if let quiet = quietWorkflows[run], quiet.modified == runModified {
                activity.newest = max(activity.newest ?? quiet.newest, quiet.newest)
                continue
            }
            guard let items = try? fm.contentsOfDirectory(at: run, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else { continue }
            var own = AgentActivity()
            let allQuiet = tally(items.filter(Self.isAgentTranscript), into: &own, now: now, seen: &seenAgents)
            let record = transcript.deletingPathExtension().appending(path: "workflows/\(run.lastPathComponent).json")
            let finished = fm.fileExists(atPath: record.path)
            quietWorkflows[run] = allQuiet && finished ? own.newest.map { (runModified, $0) } : nil
            activity.merge(own)
        }
        return activity
    }

    private static func isAgentTranscript(_ url: URL) -> Bool {
        url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("agent-")
    }

    /// Adds `transcripts` (listed with their mtime and size) to `activity`. Returns whether all were quiet (none
    /// written in the last `agentSilence`).
    @discardableResult
    private func tally(_ transcripts: [URL], into activity: inout AgentActivity, now: Date, seen: inout Set<URL>) -> Bool {
        var allQuiet = true
        for url in transcripts {
            guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let modified = v.contentModificationDate else { continue }
            activity.newest = max(activity.newest ?? modified, modified)
            guard now.timeIntervalSince(modified) < Self.agentSilence else { continue }
            allQuiet = false
            seen.insert(url)
            let size = v.fileSize ?? 0
            let running: Bool
            if let hit = agentFiles[url], hit.modified == modified, hit.size == size {
                running = hit.running
            } else {
                running = agentIsRunning(url)
                agentFiles[url] = (modified, size, running)
            }
            if running {
                activity.running += 1
            } else {
                activity.lastFinish = max(activity.lastFinish ?? modified, modified)
            }
        }
        return allQuiet
    }

    /// Whether the agent is still at work, from its transcript's last user/assistant entry (every one is a
    /// sidechain entry; attachments and other bookkeeping lines are skipped). Finished: an `end_turn` answer
    /// (background agents), the result of the final `StructuredOutput` call, marked `"toolEndsTurn": true` (workflow
    /// agents), or "[Request interrupted…" (stopped, timed out). Anything else (a tool call or its result,
    /// thinking, a prompt) means it is going on.
    private func agentIsRunning(_ url: URL) -> Bool {
        var window = 64 << 10
        for _ in 0..<3 {
            guard let (data, wholeFile) = readTail(url, bytes: window) else { return false }
            for line in data.split(separator: 0x0A).reversed() {
                // A big tool result (file read, build log): no need to decode it to know the agent goes on.
                if line.count > 60_000, line.range(of: Self.toolResultMarker) != nil { return true }
                guard let entry = decode(line), entry.type == "user" || entry.type == "assistant" else { continue }
                if entry.toolEndsTurn == true { return false }
                switch Self.classify(entry) {
                case .assistantDone, .interrupted: return false
                default: return true
                }
            }
            if wholeFile { break }
            window *= 4 // only a slice of a huge last line: look further back
        }
        return true // nothing but bookkeeping lines yet: it has just started
    }

    // MARK: Lecture de fichier

    /// Les `bytes` derniers octets, sans la première ligne (probablement coupée).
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
        return (data, offset == 0)
    }

    nonisolated(unsafe) private static let stampFormat: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()
    nonisolated(unsafe) private static let stampFormatPlain = ISO8601DateFormatter()

    /// Transcript timestamps: "2026-10-13T12:25:34.123Z" (fractions optional).
    private static func date(_ stamp: String) -> Date? {
        stampFormat.date(from: stamp) ?? stampFormatPlain.date(from: stamp)
    }

    private func decode(_ line: Data) -> Entry? {
        try? decoder.decode(Entry.self, from: line)
    }

    private func summarize(_ url: URL, judge: Bool = true) -> Summary {
        var window = 400_000
        var summary = Summary()
        for _ in 0..<3 {
            guard let (data, wholeFile) = readTail(url, bytes: window) else { break }
            summary = Summary()
            var haveKind = false
            var decodedAfterKind = 0

            for line in data.split(separator: 0x0A).reversed() {
                // Gros résultat d'outil (lecture de fichier, sortie de build…) : inutile de le décoder
                // pour savoir que c'est un tool_result, et c'est ce qui coûtait le plus cher.
                if line.count > 60_000, line.range(of: Self.toolResultMarker) != nil {
                    if !haveKind { summary.kind = .toolResult; haveKind = true }
                    continue
                }
                if haveKind {
                    decodedAfterKind += 1
                    if decodedAfterKind > 120 { break } // titre / snippet absents des 120 lignes suivantes : on abandonne
                }
                guard let entry = decode(line) else { continue }
                if haveKind && !(entry.isConversation || entry.type == "ai-title" || entry.type == "custom-title") {
                    decodedAfterKind -= 1
                }
                // The desktop app records the mode on each user prompt rather than as a `permission-mode` entry.
                if summary.mode == nil, let mode = entry.permissionMode { summary.mode = mode }
                switch entry.type {
                case "ai-title":
                    if summary.title == nil { summary.title = entry.aiTitle }
                case "custom-title":
                    if summary.customTitle == nil, let title = entry.customTitle, !title.isEmpty { summary.customTitle = title }
                case "permission-mode":
                    if summary.mode == nil { summary.mode = entry.permissionMode }
                case "user", "assistant":
                    // The turn starts at the newest prompt marked as starting one (whatever its text: a paste, a workflow
                    // reporting back, another session's message, which is a meta entry); the task at your newest
                    // prompt, whatever came after it (agents and workflows reporting back, a compaction). Older Claude
                    // Code doesn't mark them: SessionStore then counts from when it first saw the session working.
                    if summary.turnStart == nil, entry.type == "user", entry.isSidechain != true, entry.turnOrigin != nil,
                       let stamp = entry.timestamp {
                        summary.turnStart = Self.date(stamp)
                    }
                    guard entry.isConversation else { continue }
                    if summary.keepsStatusFile == nil { summary.keepsStatusFile = entry.keepsStatusFile }
                    if summary.project == nil, let cwd = entry.cwd, !cwd.isEmpty {
                        summary.project = URL(fileURLWithPath: cwd).lastPathComponent
                    }
                    if !haveKind {
                        summary.kind = Self.classify(entry)
                        haveKind = true
                    }
                    if summary.snippet.isEmpty, entry.type == "assistant", let text = entry.message?.text, !text.isEmpty {
                        summary.snippet = Self.oneLine(text, limit: 140)
                    }
                    if summary.taskStart == nil, entry.isYourPrompt, let stamp = entry.timestamp {
                        summary.taskStart = Self.date(stamp)
                    }
                    if summary.prompt == nil, entry.type == "user", entry.turnOrigin == nil || entry.turnOrigin == "human",
                       entry.isCompactSummary != true,
                       let message = entry.message, !message.hasToolResult, let text = Self.realUserText(message.text) {
                        summary.prompt = Self.oneLine(text, limit: 120)
                    }
                default: break
                }
                if haveKind, summary.title != nil || summary.customTitle != nil, summary.mode != nil, !summary.snippet.isEmpty,
                   summary.turnStart != nil, summary.taskStart != nil, summary.prompt != nil { break }
            }
            // The turn has just ended: how did it go? Judged from the same tail, only now (never while it works).
            switch summary.kind {
            case .assistantDone, .interrupted: if judge { summary.verdict = TurnJudge.verdict(ofTail: data) }
            default: break
            }
            if haveKind || wholeFile { break }
            window *= 4 // fenêtre pleine de tool results géants : on élargit
        }
        return summary
    }

    /// Newest `"permissionMode":"…"` in the transcript. Only bytes added since the previous call are read (newest
    /// first, 1 MB at a time), and the last 128 before them again (a mode cut in two by the end of a line still being
    /// written then); older ones were already searched, so the remembered mode stands if nothing newer.
    private func permissionMode(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return modes[url]?.mode }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let file = Self.fileNumber(of: handle)
        // Shorter than what was searched, or another file in its place: searched again from scratch.
        let known = modes[url].flatMap { $0.searchedUpTo <= size && $0.file == file ? $0 : nil }
        let chunk: UInt64 = 1 << 20
        let overlap: UInt64 = 128 // a marker cut in two by a chunk boundary or by the end of the file is still found
        let budget: UInt64 = 64 << 20 // first look at a huge transcript: stop after 64 MB
        let searched = known?.searchedUpTo ?? 0
        let floor = searched > overlap ? searched - overlap : 0
        var end = size
        while end > floor, size - end < budget {
            let start = end > floor + chunk ? end - chunk : floor
            let readFrom = start > floor + overlap ? start - overlap : floor
            try? handle.seek(toOffset: readFrom)
            guard let data = try? handle.read(upToCount: Int(end - readFrom)) else { break }
            if let mode = Self.lastPermissionMode(in: data) {
                modes[url] = (mode, size, file)
                return mode
            }
            end = start
        }
        modes[url] = (known?.mode, size, file)
        return known?.mode
    }

    private static let permissionModeMarker = Data("\"permissionMode\":\"".utf8)

    /// Which file `handle` reads (its inode): a transcript replaced by another file (restored, synced over) is searched
    /// again from scratch, whatever its size.
    private static func fileNumber(of handle: FileHandle) -> UInt64 {
        var info = stat()
        return fstat(handle.fileDescriptor, &info) == 0 ? UInt64(info.st_ino) : 0
    }

    /// When the task began: your newest prompt (`"turnOrigin":"human"`, not a compaction summary). In a long task
    /// (many steps, agents and workflows reporting back) it can sit megabytes back, out of the tail `summarize` reads:
    /// searched backwards like `permissionMode(of:)`, newest first, 1 MB at a time, only through bytes added since
    /// the previous call. Only a line holding the marker is decoded (`promptLine`), once: whether it is a prompt, a
    /// compaction summary, or a tool's structured result quoting the key (an MCP result is kept as a raw object).
    /// At most 64 MB are read a call: a search that runs out goes on at the next calls from where it stopped.
    private func taskStart(of url: URL) -> Date? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return prompts[url]?.start }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let file = Self.fileNumber(of: handle)
        // Shorter than what was searched, or another file in its place (restored, synced over): searched again from
        // scratch.
        let known = prompts[url].flatMap { $0.searchedUpTo <= size && $0.file == file ? $0 : nil }
        let searched = known?.searchedUpTo ?? 0
        guard size > searched || known?.unsearched != nil else { return known?.start }
        let marker = Self.humanTurnMarker
        let span = UInt64(marker.count - 1)
        let chunk: UInt64 = 1 << 20
        let budget: UInt64 = 64 << 20
        // A marker that ends past what was searched is new: one cut in two by a line still being written then.
        let lowest = searched > span ? searched - span : 0
        // Newest first: the bytes added since the last search, then what an earlier search left for later (above the
        // prompt it knows, if any: none of the bytes in between holds one).
        let ranges = [lowest..<size] + (known?.unsearched.map { [$0] } ?? [])
        // What may be recorded as searched: everything, or up to a prompt still being written (read again next time).
        var settled = size
        // Markers from here on sit on a line already looked at (a tool result can quote the key thousands of times).
        var lineLookedAt = UInt64.max
        var read: UInt64 = 0
        for range in ranges {
            // Each pass looks at the markers starting in start..<end, read with the bytes that complete them (a marker
            // cut by a chunk boundary is found whole, once).
            var end = range.upperBound
            while end > range.lowerBound {
                guard read < budget else {
                    // The rest, down to the bottom of the last range, is searched at the next calls (bytes in between
                    // already searched may be read again). Meanwhile the prompt known, if any, stands.
                    prompts[url] = (known?.start, settled, (ranges.last?.lowerBound ?? 0)..<end, file)
                    return known?.start
                }
                let start = end > range.lowerBound + chunk ? end - chunk : range.lowerBound
                try? handle.seek(toOffset: start)
                guard let data = try? handle.read(upToCount: Int(min(end + span, size) - start)) else { return known?.start }
                read += end - start
                var upper = data.endIndex
                while let found = data.range(of: marker, options: .backwards, in: data.startIndex..<upper) {
                    upper = found.lowerBound
                    let at = start + UInt64(found.lowerBound - data.startIndex)
                    guard at < lineLookedAt else { continue }
                    let (line, lineStart) = promptLine(around: at, in: handle, size: size)
                    lineLookedAt = lineStart
                    switch line {
                    case .prompt(let date):
                        prompts[url] = (date, settled, nil, file)
                        return date
                    case .unfinished:
                        settled = at
                    case .other:
                        continue
                    }
                }
                end = start
            }
        }
        prompts[url] = (known?.start, settled, nil, file)
        return known?.start
    }

    private static let humanTurnMarker = Data("\"turnOrigin\":\"human\"".utf8)

    private enum PromptLine {
        case prompt(Date)
        /// A compaction summary, the key quoted in a nested object, a line that isn't JSON.
        case other
        /// No newline after it yet: Claude Code is still writing it.
        case unfinished
    }

    /// The line holding byte `at` of the file, decoded: your prompt and its time, something else, or a line still
    /// being written; and where that line starts (`at` itself when unknown). A prompt's marker comes after its
    /// message, so its start can be megabytes back (images).
    private func promptLine(around at: UInt64, in handle: FileHandle, size: UInt64) -> (PromptLine, start: UInt64) {
        let step: UInt64 = 256 << 10
        let longest: UInt64 = 64 << 20 // longer lines aren't read
        // Its start: just past the newline before it.
        var lineStart: UInt64?
        var cursor = at
        while lineStart == nil {
            if cursor == 0 { lineStart = 0; break }
            if at - cursor > longest { return (.other, at) }
            let lower = cursor > step ? cursor - step : 0
            try? handle.seek(toOffset: lower)
            guard let data = try? handle.read(upToCount: Int(cursor - lower)), !data.isEmpty else { return (.other, at) }
            if let newline = data.lastIndex(of: 0x0A) { lineStart = lower + UInt64(newline - data.startIndex) + 1 }
            cursor = lower
        }
        guard let lineStart else { return (.other, at) }
        // Its end: the newline after it.
        var lineEnd: UInt64?
        cursor = at
        while lineEnd == nil {
            if cursor >= size { return (.unfinished, lineStart) }
            if cursor - at > longest { return (.other, lineStart) }
            let upper = min(cursor + step, size)
            try? handle.seek(toOffset: cursor)
            guard let data = try? handle.read(upToCount: Int(upper - cursor)), !data.isEmpty else { return (.other, lineStart) }
            if let newline = data.firstIndex(of: 0x0A) { lineEnd = cursor + UInt64(newline - data.startIndex) }
            cursor = upper
        }
        guard let lineEnd else { return (.other, lineStart) }
        try? handle.seek(toOffset: lineStart)
        guard let line = try? handle.read(upToCount: Int(lineEnd - lineStart)), let entry = decode(line),
              entry.isYourPrompt, let stamp = entry.timestamp, let date = Self.date(stamp) else { return (.other, lineStart) }
        return (.prompt(date), lineStart)
    }

    /// Value of the last whole `"permissionMode":"…"` in `data`, without decoding any line. One whose value is cut by
    /// the end of `data` (a line still being written) is passed over.
    private static func lastPermissionMode(in data: Data) -> String? {
        var upper = data.endIndex
        while let marker = data.range(of: permissionModeMarker, options: .backwards, in: data.startIndex..<upper) {
            if let end = data[marker.upperBound...].firstIndex(of: UInt8(ascii: "\"")) {
                return String(data: data[marker.upperBound..<end], encoding: .utf8)
            }
            upper = marker.lowerBound
        }
        return nil
    }

    private static func classify(_ entry: Entry) -> LastKind {
        guard let message = entry.message else { return .none }
        if entry.type == "assistant" {
            let last = message.blocks.last
            if last?.type == "tool_use" { return .toolPending(last?.name ?? "") }
            switch message.stopReason {
            case "end_turn", "stop_sequence", "max_tokens":
                // Bloc "thinking" en dernier : le texte de la réponse arrive juste après.
                return last?.type == "thinking" ? .assistantStreaming : .assistantDone
            default:
                return .assistantStreaming
            }
        }
        if message.hasToolResult { return .toolResult }
        return message.text.hasPrefix("[Request interrupted") ? .interrupted : .userPrompt
    }

    // MARK: Titres / projets

    /// Repli quand aucun `ai-title` : premier vrai prompt de l'utilisateur.
    private func firstPrompt(of url: URL) -> String? {
        if let known = headTitles[url] { return known }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 200_000) else { return nil }
        for line in head.split(separator: 0x0A) {
            guard let entry = decode(line), entry.type == "user", entry.isConversation,
                  let message = entry.message, !message.hasToolResult,
                  let text = Self.realUserText(message.text) else { continue }
            let title = Self.oneLine(text, limit: 60)
            headTitles[url] = title
            return title
        }
        // The start of a file this long won't change any more: not read again at every scan.
        if head.count >= 200_000 { headTitles[url] = "" }
        return nil
    }

    /// Filtre les "faux" messages utilisateur injectés par Claude Code (commandes, rappels système).
    private static func realUserText(_ text: String) -> String? {
        // Something you pasted is what you asked: keep its content, only its wrapper goes.
        let unwrapped = text.replacingOccurrences(of: "<pasted_content[^>]*>([\\s\\S]*?)</pasted_content>", with: "$1", options: .regularExpression)
        // The desktop app puts notes such as <system-reminder>…</system-reminder> before what you typed: drop them.
        let stripped = unwrapped.replacingOccurrences(of: "<([A-Za-z][A-Za-z0-9_-]*)[^>]*>[\\s\\S]*?</\\1>", with: "", options: .regularExpression)
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("<"), !trimmed.hasPrefix("Caveat:"), !trimmed.hasPrefix("[Request interrupted") else { return nil }
        return trimmed
    }

    private static func oneLine(_ text: String, limit: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
    }

    // MARK: Historique d'une conversation

    func thread(for url: URL, limit: Int = 14) -> [ChatMessage] {
        guard let (data, _) = readTail(url, bytes: 2_500_000) else { return [] }
        var turns: [(isUser: Bool, text: String)] = []

        for line in data.split(separator: 0x0A) {
            guard let entry = decode(line), entry.isConversation, let message = entry.message else { continue }
            if entry.type == "user" {
                guard !message.hasToolResult, let text = Self.realUserText(message.text) else { continue }
                turns.append((true, text))
            } else {
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                // Un tour de l'agent est loggé bloc par bloc : on recolle les blocs consécutifs.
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
}

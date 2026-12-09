import Darwin
import Foundation
import SQLite3

/// Where Google's Antigravity keeps what Ditto reads: ~/.gemini/antigravity/conversations/<conversation id>.db, one
/// SQLite database per conversation (its `steps`: the agent's trajectory, each step's kind, status and times), and
/// conversation_summaries.db (titles, workspaces, which conversation spawned which). Both are opened read-only. Of a
/// step only its kind, its status and when it was made are read — never what it says. Nothing else in that folder
/// (its sign-in token, the brain, the knowledge base) is opened.
enum AntigravityPaths {
    static var home: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".gemini/antigravity", directoryHint: .isDirectory)
    }

    static var conversations: URL { home.appending(path: "conversations", directoryHint: .isDirectory) }
    static var summaries: URL { home.appending(path: "conversation_summaries.db") }

    /// Antigravity's agent has run on this Mac: its conversations folder exists.
    static var isInstalled: Bool { FileManager.default.fileExists(atPath: conversations.path) }
}

/// Reads Antigravity's conversations for the state of each, as `SessionScanner` does with Claude Code's transcripts.
/// A conversation's newest steps say it all (step statuses and kinds from Antigravity's own protocol, checked against
/// the app's 2.23 build, 2026-10-15):
/// - a step WAITING (9) → needs you (a command or an edit to approve, a question, a plan to review);
/// - a step pending, running, generating or queued (1, 2, 8, 11) → working, on the newest step's tool;
/// - otherwise, last step done (3) or failed (7) → its reply waits for you; cancelled or interrupted (6, 12) → idle;
/// - quiet for 15 minutes, or for a minute with Antigravity closed, while a step was still under way → idle.
/// Conversations spawned by another (`parent_conversation_id`) count as its agents, not as conversations of their own.
/// Each database is read again only when it changed (mtime/size).
actor AntigravityScanner {
    struct Summary: Equatable {
        var state: AgentState = .idle
        /// Its newest step's tool, as the Claude Code tool closest to it ("Bash", "Edit"…); nil while it thinks.
        var tool: String?
        /// When your newest message was sent (`USER_INPUT` step).
        var taskStart: Date?
        /// When its newest step was made.
        var lastStep: Date?
    }

    private struct Cached {
        let modified: Date
        let size: Int
        let summary: Summary
    }

    /// Titles, workspaces and parents, from conversation_summaries.db (read again when it changes).
    private struct Info {
        var title = ""
        var project = ""
        var parent = ""
    }

    private var cache: [URL: Cached] = [:]
    private var infos: [String: Info] = [:]
    private var infosStamp: (modified: Date, size: Int)?
    /// When Antigravity was last seen closed while a step was under way (`AntigravityProcesses`, at most every 10 s).
    private var lastProcessCheck = Date.distantPast
    private var appRunning = true
    private let root: URL
    private let summariesFile: URL

    init(root: URL = AntigravityPaths.conversations, summaries: URL = AntigravityPaths.summaries) {
        self.root = root
        summariesFile = summaries
    }

    // MARK: Step kinds and statuses (Antigravity's `CortexStepType` / `CortexStepStatus`)

    private enum Status {
        static let pending: Int32 = 1, running: Int32 = 2, done: Int32 = 3, canceled: Int32 = 6, error: Int32 = 7,
                   generating: Int32 = 8, waiting: Int32 = 9, queued: Int32 = 11, interrupted: Int32 = 12
        static let underWay: Set<Int32> = [pending, running, generating, queued]
    }

    private enum Kind {
        static let userInput: Int32 = 14
        /// Bookkeeping steps that say nothing about where the conversation is.
        static let bookkeeping: Set<Int32> = [23, 90, 98, 99] // checkpoint, ephemeral message, history, knowledge
    }

    /// A step's kind, as the Claude Code tool the mascot holds a prop for (nil: thinking or talking).
    static func tool(forStep kind: Int32) -> String? {
        switch kind {
        case 21, 28, 100: "Bash"                 // run command, command status, send command input
        case 5, 24: "Edit"                       // code action, proposed code
        case 8, 9, 7, 25: "Read"                 // view file, list directory, grep, find
        case 33: "WebSearch"
        case 31: "WebFetch"
        case 85, 127: "Agent"                    // browser sub-agent, sub-agent
        case 82: "AskUserQuestion"               // notify user (a question, a plan to review)
        default: nil
        }
    }

    // MARK: Scan

    /// The `limit` most recently written conversations of the last `days`, and any still under way.
    func scan(now: Date = .now, limit: Int = 12, days: Double = 7) -> [AgentSession] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else { return [] }
        let cutoff = now.addingTimeInterval(-days * 86400)
        var files: [(url: URL, modified: Date, size: Int)] = []
        for url in items where url.pathExtension == "db" {
            guard let values = try? url.resourceValues(forKeys: keys), let modified = values.contentModificationDate, modified >= cutoff else { continue }
            files.append((url, modified, values.fileSize ?? 0))
        }
        files.sort { $0.modified > $1.modified }
        loadInfos()

        var summaries: [String: (file: (url: URL, modified: Date, size: Int), summary: Summary)] = [:]
        for file in files.prefix(limit * 2) {
            let summary: Summary
            if let hit = cache[file.url], hit.modified == file.modified, hit.size == file.size {
                summary = hit.summary
            } else if let read = Self.summarize(file.url) {
                summary = read
                cache[file.url] = Cached(modified: file.modified, size: file.size, summary: read)
            } else {
                summary = cache[file.url]?.summary ?? Summary() // busy (being written): the last reading stands
            }
            summaries[file.url.deletingPathExtension().lastPathComponent] = (file, summary)
        }
        cache = cache.filter { entry in summaries.values.contains { $0.file.url == entry.key } }

        // A step left under way in a database nobody writes any more (Antigravity quit or crashed) is not work.
        if summaries.values.contains(where: { $0.summary.state != .idle && now.timeIntervalSince($0.file.modified) > 60 }),
           now.timeIntervalSince(lastProcessCheck) > 10 {
            lastProcessCheck = now
            appRunning = AntigravityProcesses.anyRunning()
        }

        // Sub-agents (spawned by another conversation) count towards their parent.
        var agents: [String: (running: Int, newest: Date)] = [:]
        for (id, entry) in summaries {
            guard let parent = infos[id]?.parent, !parent.isEmpty else { continue }
            let state = Self.state(entry.summary, modified: entry.file.modified, now: now, appRunning: appRunning)
            var tally = agents[parent] ?? (0, .distantPast)
            if state == .working { tally.running += 1 }
            tally.newest = max(tally.newest, entry.file.modified)
            agents[parent] = tally
        }

        var sessions: [AgentSession] = []
        for (id, entry) in summaries where (infos[id]?.parent ?? "").isEmpty {
            let own = Self.state(entry.summary, modified: entry.file.modified, now: now, appRunning: appRunning)
            let helpers = agents[id]
            let waitingOnAgents = (helpers?.running ?? 0) > 0 && own != .working && own != .needsApproval
            let info = infos[id] ?? Info()
            sessions.append(AgentSession(
                id: id,
                url: entry.file.url,
                title: info.title,
                project: info.project,
                lastActivity: max(entry.file.modified, helpers?.newest ?? .distantPast),
                state: waitingOnAgents ? .working : own,
                pendingTool: own == .working || own == .needsApproval ? entry.summary.tool : nil,
                snippet: "",
                turnStart: entry.summary.taskStart,
                taskStart: entry.summary.taskStart,
                runningAgents: helpers?.running ?? 0,
                waitingOnAgents: waitingOnAgents,
                ownActivity: entry.file.modified,
                source: .antigravity
            ))
        }
        sessions.sort { $0.lastActivity > $1.lastActivity }
        return Array(sessions.prefix(limit)) + sessions.dropFirst(limit).filter { $0.state != .idle }
    }

    /// What the notch shows for a conversation, from its newest steps and how long its database has been quiet.
    static func state(_ summary: Summary, modified: Date, now: Date, appRunning: Bool) -> AgentState {
        let quiet = now.timeIntervalSince(modified)
        switch summary.state {
        case .working, .needsApproval:
            // A request for your OK can wait any time while the app is open; work goes quiet only so long.
            if !appRunning, quiet > 60 { return .idle }
            if summary.state == .working, quiet > 15 * 60 { return .idle }
            return summary.state
        case .waitingReply:
            return quiet > 30 * 60 ? .idle : .waitingReply
        case .idle:
            return .idle
        }
    }

    // MARK: Reading a conversation

    /// The newest steps of one conversation: kinds and statuses, and the times of the newest step and of your newest
    /// message. nil when the database can't be read right now (busy).
    static func summarize(_ url: URL) -> Summary? {
        guard let db = SQLiteReader.open(url) else { return nil }
        defer { sqlite3_close(db) }
        var steps: [(kind: Int32, status: Int32)] = []
        guard SQLiteReader.query(db, "SELECT step_type, status FROM steps ORDER BY idx DESC LIMIT 40", { stmt in
            steps.append((sqlite3_column_int(stmt, 0), sqlite3_column_int(stmt, 1)))
        }) else { return nil }

        var summary = Summary()
        let telling = steps.filter { !Kind.bookkeeping.contains($0.kind) }
        if let waiting = telling.first(where: { $0.status == Status.waiting }) {
            summary.state = .needsApproval
            summary.tool = tool(forStep: waiting.kind)
        } else if let busy = telling.first(where: { Status.underWay.contains($0.status) }) {
            summary.state = .working
            summary.tool = tool(forStep: busy.kind)
        } else if let last = telling.first {
            switch last.status {
            case Status.canceled, Status.interrupted: summary.state = .idle
            case Status.done, Status.error: summary.state = last.kind == Kind.userInput ? .working : .waitingReply
            default: summary.state = .idle
            }
        }
        _ = SQLiteReader.query(db, "SELECT metadata FROM steps ORDER BY idx DESC LIMIT 1") { stmt in
            summary.lastStep = SQLiteReader.withBlob(stmt, 0) { createdAt($0) }
        }
        _ = SQLiteReader.query(db, "SELECT metadata FROM steps WHERE step_type = \(Kind.userInput) ORDER BY idx DESC LIMIT 1") { stmt in
            summary.taskStart = SQLiteReader.withBlob(stmt, 0) { createdAt($0) }
        }
        return summary
    }

    /// A step's creation time: its metadata's field 1 (a protobuf `Timestamp`: seconds, nanos).
    static func createdAt<C: RandomAccessCollection>(_ metadata: C) -> Date? where C.Element == UInt8, C.Index == Int {
        guard let stamp = ProtoReader.message(field: 1, in: metadata),
              let seconds = ProtoReader.varint(field: 1, in: stamp), seconds > 1_000_000_000 else { return nil }
        let nanos = ProtoReader.varint(field: 2, in: stamp) ?? 0
        return Date(timeIntervalSince1970: Double(seconds) + Double(nanos) / 1e9)
    }

    // MARK: Titles, workspaces, parents

    private func loadInfos() {
        guard let values = try? summariesFile.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let modified = values.contentModificationDate else { return }
        let size = values.fileSize ?? 0
        if let stamp = infosStamp, stamp.modified == modified, stamp.size == size { return }
        guard let db = SQLiteReader.open(summariesFile) else { return }
        defer { sqlite3_close(db) }
        var fresh: [String: Info] = [:]
        let read = SQLiteReader.query(db, "SELECT conversation_id, title, workspace_uris, parent_conversation_id FROM conversation_summaries") { stmt in
            let id = SQLiteReader.text(stmt, 0)
            fresh[id] = Info(title: SQLiteReader.text(stmt, 1), project: Self.projectName(SQLiteReader.text(stmt, 2)), parent: SQLiteReader.text(stmt, 3))
        }
        guard read else { return }
        infos = fresh
        infosStamp = (modified, size)
    }

    /// The first workspace's folder name ("file:///Users/me/app" → "app"; the list may be JSON or comma-separated).
    static func projectName(_ uris: String) -> String {
        let first = uris.split(whereSeparator: { ",[]\" \n".contains($0) }).first.map(String.init) ?? ""
        guard !first.isEmpty else { return "" }
        let path = URL(string: first)?.path(percentEncoded: false) ?? first
        return URL(fileURLWithPath: path).lastPathComponent
    }
}

/// Just enough protobuf to find a step's creation time: the first field with a given number, top level only.
enum ProtoReader {
    static func varint<C: RandomAccessCollection>(field: Int, in bytes: C) -> UInt64? where C.Element == UInt8, C.Index == Int {
        var found: UInt64?
        walk(bytes) { number, wire, value, _ in
            if number == field, wire == 0, found == nil { found = value }
        }
        return found
    }

    static func message<C: RandomAccessCollection>(field: Int, in bytes: C) -> C.SubSequence? where C.Element == UInt8, C.Index == Int {
        var found: C.SubSequence?
        walk(bytes) { number, wire, _, payload in
            if number == field, wire == 2, found == nil { found = payload }
        }
        return found
    }

    /// Each top-level field: its number, wire type, varint value (wire 0) or payload (wire 2). Stops at anything
    /// malformed.
    private static func walk<C: RandomAccessCollection>(_ bytes: C, _ visit: (Int, UInt64, UInt64, C.SubSequence) -> Void) where C.Element == UInt8, C.Index == Int {
        var i = bytes.startIndex
        func readVarint() -> UInt64? {
            var value: UInt64 = 0, shift: UInt64 = 0
            while i < bytes.endIndex, shift < 64 {
                let byte = bytes[i]
                i += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        while i < bytes.endIndex {
            guard let key = readVarint() else { return }
            let number = Int(key >> 3), wire = key & 7
            switch wire {
            case 0:
                guard let value = readVarint() else { return }
                visit(number, wire, value, bytes[i..<i])
            case 1:
                guard bytes.endIndex - i >= 8 else { return }
                i += 8
            case 2:
                guard let length = readVarint(), length <= UInt64(bytes.endIndex - i) else { return }
                let payload = bytes[i..<(i + Int(length))]
                i += Int(length)
                visit(number, wire, 0, payload)
            case 5:
                guard bytes.endIndex - i >= 4 else { return }
                i += 4
            default:
                return
            }
        }
    }
}

/// Whether Antigravity is open (its app process; its agents run in its language server, which quits with it).
enum AntigravityProcesses {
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
            if name == "Antigravity" || name == "language_server" { return true }
        }
        return false
    }
}

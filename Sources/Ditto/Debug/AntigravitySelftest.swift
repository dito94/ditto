#if DEBUG
import Foundation
import SQLite3

/// `Clawdio --antigravity-selftest`: Antigravity's conversations and token use read from made-up databases in a temp
/// folder, laid out like Antigravity 2.23's (none of yours read): every state, sub-agents, quiet and closed app, the
/// task start, titles and folders, usage per model.
enum AntigravitySelftest {
    struct Out {
        var lines: [String] = []
        var failed = 0
        mutating func check(_ name: String, _ ok: Bool) {
            lines.append((ok ? "ok   " : "FAIL ") + name)
            if !ok { failed += 1 }
        }
    }

    /// A step: its kind, status, when it was made, and (a model call) its token use.
    struct Step {
        var kind: Int32
        var status: Int32
        var at: Date
        var usage: (model: UInt64, input: UInt64, output: UInt64, cacheRead: UInt64)? = nil
    }

    static func run() async -> ([String], Bool) {
        var out = Out()
        let root = FileManager.default.temporaryDirectory.appending(path: "clawdio-antigravity-\(UUID().uuidString)")
        let conversations = root.appending(path: "conversations")
        try? FileManager.default.createDirectory(at: conversations, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date.now
        let ago = { (seconds: Double) in now.addingTimeInterval(-seconds) }

        // Step kinds: 14 your message, 15 the model's answer, 21 a command, 5 an edit, 127 a sub-agent, 23 checkpoint.
        // Statuses: 1 pending, 2 running, 3 done, 6 cancelled, 8 generating, 9 waiting, 12 interrupted.
        let cases: [(id: String, steps: [Step], title: String, parent: String)] = [
            ("working-cmd", [Step(kind: 14, status: 3, at: ago(60)), Step(kind: 15, status: 3, at: ago(50)), Step(kind: 21, status: 2, at: ago(5))], "Build it", ""),
            ("thinking", [Step(kind: 14, status: 3, at: ago(20)), Step(kind: 15, status: 8, at: ago(10))], "Think", ""),
            ("asks", [Step(kind: 14, status: 3, at: ago(90)), Step(kind: 21, status: 9, at: ago(30)), Step(kind: 23, status: 3, at: ago(29))], "Approve", ""),
            ("replied", [Step(kind: 14, status: 3, at: ago(200)), Step(kind: 15, status: 3, at: ago(100),
                                                                          usage: (1026, 4520, 68, 10116))], "Done", ""),
            ("stopped", [Step(kind: 14, status: 3, at: ago(200)), Step(kind: 15, status: 12, at: ago(100))], "Stopped", ""),
            ("just-sent", [Step(kind: 15, status: 3, at: ago(300)), Step(kind: 14, status: 3, at: ago(3))], "Sent", ""),
            ("parent", [Step(kind: 14, status: 3, at: ago(100)), Step(kind: 127, status: 3, at: ago(90)), Step(kind: 15, status: 3, at: ago(80))], "Lead", ""),
            ("child", [Step(kind: 14, status: 3, at: ago(85)), Step(kind: 5, status: 2, at: ago(4))], "Helper", "parent"),
        ]
        for c in cases {
            make(conversations.appending(path: "\(c.id).db"), steps: c.steps, names: c.id == "replied" ? [(1026, "claude-opus-4-6-thinking")] : [])
        }
        makeSummaries(root.appending(path: "conversation_summaries.db"),
                      rows: cases.map { ($0.id, $0.title, "[\"file:///Users/me/Code/app\"]", $0.parent) })
        // A step left running in a database nobody has written for 20 minutes.
        make(conversations.appending(path: "stale.db"), steps: [Step(kind: 14, status: 3, at: ago(1300)), Step(kind: 21, status: 2, at: ago(1200))], names: [])
        try? FileManager.default.setAttributes([.modificationDate: ago(1200)], ofItemAtPath: conversations.appending(path: "stale.db").path)

        let scanner = AntigravityScanner(root: conversations, summaries: root.appending(path: "conversation_summaries.db"))
        let found = await scanner.scan(now: now)
        func session(_ id: String) -> AgentSession? { found.first { $0.id == id } }
        out.check("working on a command", session("working-cmd")?.state == .working && session("working-cmd")?.pendingTool == "Bash")
        out.check("thinking: working, no tool", session("thinking")?.state == .working && session("thinking")?.pendingTool == nil)
        out.check("a step waiting → needs you (Bash)", session("asks")?.state == .needsApproval && session("asks")?.pendingTool == "Bash")
        out.check("answered → replied", session("replied")?.state == .waitingReply)
        out.check("interrupted → idle", session("stopped")?.state == .idle)
        out.check("your message just sent → working", session("just-sent")?.state == .working)
        out.check("sub-agent at work keeps its parent working", session("parent")?.state == .working && session("parent")?.runningAgents == 1
                  && session("parent")?.waitingOnAgents == true)
        out.check("sub-agent not listed on its own", session("child") == nil)
        out.check("quiet 20 min with a step running → idle", session("stale")?.state == .idle)
        out.check("titles and folder from the summaries", session("working-cmd")?.title == "Build it" && session("working-cmd")?.project == "app")
        out.check("task start = your newest message", session("working-cmd")?.taskStart.map { abs($0.timeIntervalSince(ago(60))) < 1 } == true)
        out.check("source is Antigravity", session("asks")?.source == .antigravity)

        var usage = AntigravityUsageReader(root: conversations, summaries: root.appending(path: "conversation_summaries.db"))
        let read = usage.records(since: ago(86400))
        let call = read.records.first
        out.check("one model call counted", read.records.count == 1)
        out.check("its model named from the generation metadata", call?.modelID == "claude-opus-4-6-thinking")
        out.check("input, output, cache read", call?.input == 4520 && call?.output == 68 && call?.cacheRead == 10116)
        out.check("its project: the workspace folder, keyed like Claude Code's", call?.project == "-Users-me-Code-app" && read.projects["-Users-me-Code-app"] == "app")
        out.check("priced as Opus 4.6", Pricing.info(for: call?.modelID ?? "").displayName == "Opus 4.6")
        out.check("GPT-5.6 Luna and Gemini 3.1 Pro priced", Pricing.info(for: "gpt-5.6-luna").isPriced && Pricing.info(for: "gemini-3.1-pro-high").displayName == "Gemini 3.1 Pro")

        let refNow = Date(timeIntervalSince1970: 1_796_640_000)
        let future5h = ISO8601DateFormatter().string(from: refNow.addingTimeInterval(4 * 3600 + 9 * 60))
        let futureWeekly = ISO8601DateFormatter().string(from: refNow.addingTimeInterval(6 * 86400 + 23 * 3600))
        let payload = """
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
          {"name":"Gemini Models","description":"Gemini 4 Neon","buckets":[
            {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.9248,"reset_time":"\(futureWeekly)"},
            {"id":"gemini-5h","window":"5h","remaining_fraction":0.735,"reset_time":"\(future5h)"}
          ]},
          {"name":"Claude and GPT models","description":"Claude Opus 5.5","buckets":[
            {"id":"3p-weekly","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"},
            {"id":"3p-5h","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}
          ]}
        ]}}}
        """
        if case .reading(let parsed) = AntigravityLimits.parse(data: Data(payload.utf8), at: refNow) {
            out.check("agy usage parses 2 groups", parsed.groups.count == 2)
            out.check("5h sorted before weekly", parsed.groups[0].buckets.map(\.window) == ["5h", "weekly"])
            out.check("usedPercent computed from remaining_fraction", abs(parsed.groups[0].buckets[0].usedPercent - 26.5) < 0.01)
            out.check("epoch-0 reset_time becomes nil", parsed.groups[1].buckets.allSatisfy { $0.resetsAt == nil })
            let filtered = AntigravityLimits.resolvedGroups(parsed, now: refNow)
            out.check("resolvedGroups keeps only Gemini (drops 3p)", filtered.map(\.shortName) == ["Gemini"])
            let expiredResolved = AntigravityLimits.resolvedGroups(parsed, now: refNow.addingTimeInterval(5 * 3600))
            out.check("expired 5h bucket resolves to 0% used nil reset",
                      expiredResolved[0].buckets[0].usedPercent == 0 && expiredResolved[0].buckets[0].resetsAt == nil)
        } else {
            out.check("agy usage parses valid JSON", false)
        }
        if case .failed = AntigravityLimits.parse(data: Data(#"{"status":"ERROR"}"#.utf8), at: refNow) {
            out.check("non-SUCCESS agy usage fails cleanly", true)
        } else {
            out.check("non-SUCCESS agy usage fails cleanly", false)
        }

        return (out.lines + ["\(out.lines.count - out.failed)/\(out.lines.count) passed"], out.failed == 0)
    }

    // MARK: Made-up databases

    private static func make(_ url: URL, steps: [Step], names: [(UInt64, String)]) {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, "CREATE TABLE steps (idx integer PRIMARY KEY, step_type integer NOT NULL DEFAULT 0, status integer NOT NULL DEFAULT 0, metadata blob); CREATE TABLE gen_metadata (idx integer PRIMARY KEY, data blob, size integer NOT NULL DEFAULT 0);", nil, nil, nil)
        for (index, step) in steps.enumerated() {
            var meta = field(1, message: field(1, varint: UInt64(step.at.timeIntervalSince1970)) + field(2, varint: 0))
            if let u = step.usage {
                meta += field(9, message: field(1, varint: u.model) + field(2, varint: u.input) + field(3, varint: u.output) + field(5, varint: u.cacheRead))
            }
            insert(db, "INSERT INTO steps (idx, step_type, status, metadata) VALUES (\(index), \(step.kind), \(step.status), ?)", meta)
        }
        for (index, name) in names.enumerated() {
            let data = field(1, message: field(4, message: field(1, varint: name.0)) + field(19, bytes: Array(name.1.utf8)))
            insert(db, "INSERT INTO gen_metadata (idx, data, size) VALUES (\(index), ?, 0)", data)
        }
    }

    private static func makeSummaries(_ url: URL, rows: [(String, String, String, String)]) {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, "CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, title text, workspace_uris text, parent_conversation_id text);", nil, nil, nil)
        for row in rows {
            sqlite3_exec(db, "INSERT INTO conversation_summaries VALUES ('\(row.0)', '\(row.1)', '\(row.2)', '\(row.3)');", nil, nil, nil)
        }
    }

    private static func insert(_ db: OpaquePointer, _ sql: String, _ blob: [UInt8]) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_blob(stmt, 1, blob, Int32(blob.count), transient)
        sqlite3_step(stmt)
    }

    private static func varint(_ value: UInt64) -> [UInt8] {
        var v = value, out: [UInt8] = []
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            out.append(byte)
        } while v != 0
        return out
    }

    private static func field(_ number: UInt64, varint value: UInt64) -> [UInt8] { varint(number << 3) + varint(value) }
    private static func field(_ number: UInt64, bytes: [UInt8]) -> [UInt8] { varint(number << 3 | 2) + varint(UInt64(bytes.count)) + bytes }
    private static func field(_ number: UInt64, message: [UInt8]) -> [UInt8] { field(number, bytes: message) }
}
#endif

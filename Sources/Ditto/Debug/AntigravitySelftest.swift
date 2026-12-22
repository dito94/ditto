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
        // Antigravity 2.x step_type=132 tool extraction, mid-turn planner/system steps, and summary status overrides.
        let isoNow = ISO8601DateFormatter().string(from: now)
        let toolPayload = { (name: String) -> [UInt8] in
            field(5, message: field(4, message: field(2, bytes: Array(name.utf8))))
        }
        let plannerWithToolCalls = field(20, message: field(7, bytes: [1, 2, 3]))
        let plannerReplyOnly = field(20, message: field(1, bytes: Array("All set!".utf8)))

        let v2Cases: [(id: String, steps: [(kind: Int32, status: Int32, at: Date, payload: [UInt8]?)], title: String, runStatus: String, notFullyIdle: Int)] = [
            ("v2-tool132-running", [
                (14, 3, ago(30), nil),
                (132, 2, ago(5), toolPayload("run_command")),
            ], "Tool 132", "CASCADE_RUN_STATUS_RUNNING", 1),
            ("v2-tool132-done", [
                (14, 3, ago(30), nil),
                (132, 3, ago(2), toolPayload("edit_file")),
            ], "Tool 132 Done", "CASCADE_RUN_STATUS_RUNNING", 1),
            ("v2-planner-tools", [
                (14, 3, ago(30), nil),
                (15, 3, ago(2), plannerWithToolCalls),
            ], "Planner Tools", "CASCADE_RUN_STATUS_RUNNING", 1),
            ("v2-system101", [
                (14, 3, ago(30), nil),
                (101, 3, ago(2), nil),
            ], "System 101", "CASCADE_RUN_STATUS_RUNNING", 1),
            ("v2-running-override", [
                (14, 3, ago(30), nil),
                (15, 3, ago(2), plannerReplyOnly),
            ], "Running Override", "CASCADE_RUN_STATUS_RUNNING", 1),
            ("v2-replied", [
                (14, 3, ago(30), nil),
                (15, 3, ago(10), plannerReplyOnly),
            ], "V2 Replied", "CASCADE_RUN_STATUS_IDLE", 0),
            ("v2-waiting-summary", [
                (14, 3, ago(30), nil),
                (15, 3, ago(10), plannerWithToolCalls),
            ], "Waiting Summary", "CASCADE_RUN_STATUS_WAITING_FOR_USER", 1),
        ]
        for c in v2Cases {
            makeV2(conversations.appending(path: "\(c.id).db"), steps: c.steps)
        }
        // Keep all existing cases + v2 cases in conversation_summaries (with status columns).
        let summaryRows: [(id: String, title: String, uri: String, parent: String, status: String, nfi: Int, mod: String)] =
            cases.map { ($0.id, $0.title, "[\"file:///Users/me/Code/app\"]", $0.parent,
                         $0.id == "replied" ? "CASCADE_RUN_STATUS_IDLE" : "", 0, isoNow) }
            + v2Cases.map { ($0.id, $0.title, "[\"file:///Users/me/Code/app\"]", "", $0.runStatus, $0.notFullyIdle, isoNow) }
        makeSummaries(root.appending(path: "conversation_summaries.db"), rows: summaryRows)
        // A step left running in a database nobody has written for 20 minutes.
        make(conversations.appending(path: "stale.db"), steps: [Step(kind: 14, status: 3, at: ago(1300)), Step(kind: 21, status: 2, at: ago(1200))], names: [])
        try? FileManager.default.setAttributes([.modificationDate: ago(1200)], ofItemAtPath: conversations.appending(path: "stale.db").path)

        let scanner = AntigravityScanner(root: conversations, summaries: root.appending(path: "conversation_summaries.db"))
        let found = await scanner.scan(now: now, limit: 30)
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

        // Antigravity 2.x checks
        out.check("v2 step 132 running extracts Bash", session("v2-tool132-running")?.state == .working && session("v2-tool132-running")?.pendingTool == "Bash")
        out.check("v2 step 132 done stays working with Edit", session("v2-tool132-done")?.state == .working && session("v2-tool132-done")?.pendingTool == "Edit")
        out.check("v2 planner with tool_calls stays working", session("v2-planner-tools")?.state == .working)
        out.check("v2 step 101 stays working", session("v2-system101")?.state == .working)
        out.check("v2 summary RUNNING overrides planner reply", session("v2-running-override")?.state == .working)
        out.check("v2 planner without tool_calls + IDLE → waitingReply", session("v2-replied")?.state == .waitingReply)
        out.check("v2 summary WAITING → needsApproval", session("v2-waiting-summary")?.state == .needsApproval)
        out.check("v2 tool map covers Read/WebSearch/Agent/AskUserQuestion",
                  AntigravityScanner.tool(forName: "read_file") == "Read"
                  && AntigravityScanner.tool(forName: "search_web") == "WebSearch"
                  && AntigravityScanner.tool(forName: "invoke_subagent") == "Agent"
                  && AntigravityScanner.tool(forName: "ask_question") == "AskUserQuestion")

        // WAL-mode live update check: cache on initial scan, then append to WAL without checkpointing.
        let walURL = conversations.appending(path: "wal-live.db")
        var walWriter: OpaquePointer?
        if sqlite3_open(walURL.path, &walWriter) == SQLITE_OK, let walWriter {
            sqlite3_exec(walWriter, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE steps (idx integer PRIMARY KEY, step_type integer NOT NULL DEFAULT 0, status integer NOT NULL DEFAULT 0, metadata blob, step_payload blob);", nil, nil, nil)
            let meta1 = field(1, message: field(1, varint: UInt64(ago(20).timeIntervalSince1970)) + field(2, varint: 0))
            insert(walWriter, "INSERT INTO steps (idx, step_type, status, metadata, step_payload) VALUES (0, 14, 3, ?, NULL)", meta1)
            let beforeWal = await scanner.scan(now: now, limit: 30).first { $0.id == "wal-live" }
            let meta2 = field(1, message: field(1, varint: UInt64(ago(1).timeIntervalSince1970)) + field(2, varint: 0))
            insert(walWriter, "INSERT INTO steps (idx, step_type, status, metadata, step_payload) VALUES (1, 132, 2, ?, ?)", meta2, toolPayload("search_web"))
            let afterWal = await scanner.scan(now: now, limit: 30).first { $0.id == "wal-live" }
            out.check("WAL uncheckpointed write invalidates cache & updates tool",
                      beforeWal?.pendingTool == nil && afterWal?.state == .working && afterWal?.pendingTool == "WebSearch")
            sqlite3_close(walWriter)
        } else {
            out.check("WAL uncheckpointed write invalidates cache & updates tool", false)
        }

        // Token use, too, is read from the write-ahead log: a call counts while the conversation goes on.
        let liveRoot = root.appending(path: "live-usage")
        try? FileManager.default.createDirectory(at: liveRoot, withIntermediateDirectories: true)
        var usageWriter: OpaquePointer?
        if sqlite3_open(liveRoot.appending(path: "going-on.db").path, &usageWriter) == SQLITE_OK, let usageWriter {
            func call(_ index: Int, input: UInt64) {
                let meta = field(1, message: field(1, varint: UInt64(ago(5).timeIntervalSince1970)) + field(2, varint: 0))
                    + field(9, message: field(1, varint: 342) + field(2, varint: input) + field(3, varint: 1))
                insert(usageWriter, "INSERT INTO steps (idx, step_type, status, metadata) VALUES (\(index), 15, 3, ?)", meta)
            }
            sqlite3_exec(usageWriter, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE steps (idx integer PRIMARY KEY, step_type integer NOT NULL DEFAULT 0, status integer NOT NULL DEFAULT 0, metadata blob); CREATE TABLE gen_metadata (idx integer PRIMARY KEY, data blob, size integer NOT NULL DEFAULT 0);", nil, nil, nil)
            var reader = AntigravityUsageReader(root: liveRoot, summaries: root.appending(path: "none.db"))
            call(0, input: 100)
            let first = reader.buckets(since: ago(86400)).buckets.reduce(0) { $0 + $1.input }
            call(1, input: 20)
            let second = reader.buckets(since: ago(86400)).buckets.reduce(0) { $0 + $1.input }
            out.check("token use follows the write-ahead log", first == 100 && second == 120)
            call(2, input: .max)
            call(3, input: .max)
            out.check("garbled token numbers don't overflow", reader.buckets(since: ago(86400)).buckets.reduce(0) { $0 + $1.input } == 120 + 2 << 40)
            sqlite3_close(usageWriter)
        } else {
            out.check("token use follows the write-ahead log", false)
        }

        var usage = AntigravityUsageReader(root: conversations, summaries: root.appending(path: "conversation_summaries.db"))
        let read = usage.records(since: ago(86400))
        let call = read.records.first
        out.check("one model call counted", read.records.count == 1)
        out.check("its model named from the generation metadata", call?.modelID == "claude-opus-4-6-thinking")
        out.check("input, output, cache read", call?.input == 4520 && call?.output == 68 && call?.cacheRead == 10116)
        out.check("its project: the workspace folder, keyed like Claude Code's", call?.project == "-Users-me-Code-app" && read.projects["-Users-me-Code-app"] == "app")
        out.check("priced as Opus 4.6", Pricing.info(for: call?.modelID ?? "").displayName == "Opus 4.6")
        out.check("GPT-5.6 Luna and Gemini 3.1 Pro priced", Pricing.info(for: "gpt-5.6-luna").isPriced && Pricing.info(for: "gemini-3.1-pro-high").displayName == "Gemini 3.1 Pro")
        // Gemini 4's named models, under every id Antigravity gives them.
        let gemini4: [(ids: [String], name: String, rates: [Double])] = [
            (["gemini-4-hydrogen", "gemini-4-hydrogen-high", "gemini-4-hydrogen-xhigh", "gemini-4-hydrogen-tiered-high"], "Gemini 4 Hydrogen", [1.5, 7.5, 0.075]),
            (["gemini-helium", "gemini-4-helium", "gemini-helium-high"], "Gemini 4 Helium", [1.5, 7.5, 0.075]),
            (["gemini-4-neon", "gemini-4-neon-medium", "gemini-4-neon-high", "gemini-4-neon-xhigh"], "Gemini 4 Neon", [3, 15, 0.15]),
            (["gemini-4-carbon"], "Gemini 4 Carbon", [4, 20, 0.2]),
        ]
        for model in gemini4 {
            let infos = model.ids.map { Pricing.info(for: $0) }
            out.check("\(model.name) priced", infos.allSatisfy { info in
                info.isPriced && info.displayName == model.name
                    && zip([info.rates.input, info.rates.output, info.rates.cacheRead], model.rates).allSatisfy { abs($0 - $1) < 1e-9 }
            })
        }
        out.check("an unknown Gemini 4 model stays marked as not priced", !Pricing.info(for: "gemini-4-xenon-high").isPriced)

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

    private static func makeV2(_ url: URL, steps: [(kind: Int32, status: Int32, at: Date, payload: [UInt8]?)]) {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, "CREATE TABLE steps (idx integer PRIMARY KEY, step_type integer NOT NULL DEFAULT 0, status integer NOT NULL DEFAULT 0, metadata blob, step_payload blob);", nil, nil, nil)
        for (index, step) in steps.enumerated() {
            let meta = field(1, message: field(1, varint: UInt64(step.at.timeIntervalSince1970)) + field(2, varint: 0))
            insert(db, "INSERT INTO steps (idx, step_type, status, metadata, step_payload) VALUES (\(index), \(step.kind), \(step.status), ?, ?)", meta, step.payload)
        }
    }

    private static func makeSummaries(_ url: URL, rows: [(id: String, title: String, uri: String, parent: String, status: String, nfi: Int, mod: String)]) {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, "CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, title text, workspace_uris text, parent_conversation_id text, status text NOT NULL DEFAULT '', not_fully_idle integer NOT NULL DEFAULT 0, killed integer NOT NULL DEFAULT 0, last_modified_time text NOT NULL DEFAULT '');", nil, nil, nil)
        for row in rows {
            sqlite3_exec(db, "INSERT INTO conversation_summaries VALUES ('\(row.id)', '\(row.title)', '\(row.uri)', '\(row.parent)', '\(row.status)', \(row.nfi), 0, '\(row.mod)');", nil, nil, nil)
        }
    }

    private static func insert(_ db: OpaquePointer, _ sql: String, _ blob: [UInt8], _ secondBlob: [UInt8]? = nil) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_blob(stmt, 1, blob, Int32(blob.count), transient)
        if sql.filter({ $0 == "?" }).count >= 2 {
            if let secondBlob {
                sqlite3_bind_blob(stmt, 2, secondBlob, Int32(secondBlob.count), transient)
            } else {
                sqlite3_bind_null(stmt, 2)
            }
        }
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

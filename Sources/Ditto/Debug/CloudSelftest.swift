#if DEBUG
import Foundation
import os

/// `Clawdio --cloud-selftest`: Claude Code's cloud sessions counted in the token figures (`CloudUsage`), on made-up
/// answers from the cloud-session API (no request is sent, none of your sessions read): which events count, paging and
/// resuming from the cursor, bridge sessions and old ones left alone, back-off, the saved file, and one count per call
/// when a local transcript has it too; the runs of scheduled tasks.
///
/// `Clawdio --scan-cloud`: your cloud sessions as Ditto reads them (live, into a temp file): per session its kind, how
/// many calls and tokens, the days they span. Numbers only.
enum CloudSelftest {
    struct Out {
        var lines: [String] = []
        var failed = 0
        mutating func check(_ name: String, _ ok: Bool, _ info: String = "") {
            lines.append((ok ? "ok   " : "FAIL ") + name + (ok || info.isEmpty ? "" : " — " + info))
            if !ok { failed += 1 }
        }
    }

    /// The made-up API: answers by path (and cursor), and remembers what was asked.
    final class FakeAPI: @unchecked Sendable {
        private let lock = NSLock()
        var list: [[String: Any]] = []
        /// Pages per session id, by the cursor asked with ("" = none).
        var pages: [String: [String: [String: Any]]] = [:]
        /// The scheduled tasks; the runs of each, by the cursor asked with; and each run's newest events (newest first).
        var tasks: [[String: Any]] = []
        var runs: [String: [String: [String: Any]]] = [:]
        var ends: [String: [[String: Any]]] = [:]
        var status = 200
        private(set) var asked: [String] = []

        func answer(_ path: String, _ query: [URLQueryItem]) -> (Int, Data?) {
            lock.lock(); defer { lock.unlock() }
            let cursor = query.first { $0.name == "cursor" }?.value ?? ""
            let task = query.first { $0.name == "trigger_id" }?.value
            let newest = query.contains { $0.name == "sort_order" && $0.value == "desc" } && ends[String(path.split(separator: "/").dropFirst(3).first ?? "")] != nil
            asked.append(path + (task.map { "?" + $0 } ?? "") + (newest ? "!" : "") + (cursor.isEmpty ? "" : "@" + cursor))
            guard status == 200 else { return (status, nil) }
            if path == CloudUsage.tasksPath { return (200, try? JSONSerialization.data(withJSONObject: ["data": tasks, "has_more": false] as [String: Any])) }
            if let task { return (200, try? JSONSerialization.data(withJSONObject: runs[task]?[cursor] ?? ["data": []])) }
            if newest { return (200, try? JSONSerialization.data(withJSONObject: ["data": ends[String(path.split(separator: "/")[3])]!])) }
            if path == "/v1/code/sessions" { return (200, try? JSONSerialization.data(withJSONObject: ["data": list, "resume_token": "x"])) }
            let id = path.split(separator: "/")[3]
            let page = pages[String(id)]?[cursor] ?? ["data": [], "next_cursor": NSNull()]
            return (200, try? JSONSerialization.data(withJSONObject: page))
        }

        func clear() { lock.lock(); asked = []; lock.unlock() }
    }

    static func assistant(_ seq: Int, id: String, request: String = "req_1", output: Int, at: String = "2026-10-22T08:00:00.000Z",
                          flags: [String: Bool] = [:], model: String = "claude-opus-5-5") -> [String: Any] {
        var payload: [String: Any] = [
            "type": "assistant", "request_id": request, "timestamp": at, "session_id": "s",
            "message": ["id": id, "model": model, "role": "assistant", "content": [["type": "text", "text": "…"]],
                        "usage": ["input_tokens": 10, "output_tokens": output, "cache_read_input_tokens": 1000,
                                  "cache_creation_input_tokens": 300,
                                  "cache_creation": ["ephemeral_5m_input_tokens": 100, "ephemeral_1h_input_tokens": 200]]],
        ]
        for (key, value) in flags { payload[key] = value }
        return ["sequence_num": seq, "event_id": "e\(seq)", "created_at": "2026-10-22T09:00:00Z", "payload": payload]
    }

    /// A turn's end: the session's running totals per model (input, output, cache read, cache write).
    static func result(_ seq: Int, at: String, _ totals: [String: (Int, Int, Int, Int)], flags: [String: Bool] = [:]) -> [String: Any] {
        var payload: [String: Any] = ["type": "result", "subtype": "success", "session_id": "s", "total_cost_usd": 1.0,
                                      "modelUsage": totals.mapValues { t in ["inputTokens": t.0, "outputTokens": t.1, "cacheReadInputTokens": t.2,
                                                                             "cacheCreationInputTokens": t.3, "costUSD": 0.5] }]
        for (key, value) in flags { payload[key] = value }
        return ["sequence_num": seq, "created_at": at, "payload": payload]
    }

    static func other(_ seq: Int, type: String) -> [String: Any] {
        ["sequence_num": seq, "created_at": "2026-10-22T09:00:00Z", "payload": ["type": type, "session_id": "s"]]
    }

    static func run() async -> ([String], Bool) {
        var out = Out()
        let iso = { (s: String) in CloudUsage.date(s)! }

        // What counts.
        let plain = CloudUsage.record(assistant(1, id: "msg_a", output: 50))
        out.check("an assistant message: key, model, time, tokens", plain?.key == "msg_a|req_1" && plain?.model == "claude-opus-5-5"
                    && plain?.date == iso("2026-10-22T08:00:00.000Z") && plain?.input == 10 && plain?.output == 50
                    && plain?.cacheRead == 1000 && plain?.write5m == 100 && plain?.write1h == 200)
        out.check("replayed history doesn't count", CloudUsage.record(assistant(2, id: "msg_b", output: 5, flags: ["historical": true])) == nil
                    && CloudUsage.record(assistant(3, id: "msg_c", output: 5, flags: ["isReplay": true])) == nil)
        out.check("synthetic messages don't count", CloudUsage.record(assistant(4, id: "msg_d", output: 5, model: "<synthetic>")) == nil
                    && CloudUsage.record(assistant(5, id: "msg_e", output: 5, flags: ["isSynthetic": true])) == nil)
        out.check("other events don't count", CloudUsage.record(other(6, type: "user")) == nil && CloudUsage.record(other(7, type: "system")) == nil)
        var noStamp = assistant(8, id: "msg_f", request: "", output: 1)
        var payload = noStamp["payload"] as! [String: Any]
        payload["timestamp"] = nil
        payload["request_id"] = nil
        noStamp["payload"] = payload
        let fallback = CloudUsage.record(noStamp)
        out.check("no timestamp or request id: the event's time, key with an empty request", fallback?.date == iso("2026-10-22T09:00:00Z")
                    && fallback?.key == "msg_f|")
        out.check("project: the repository's name, else Cloud",
                  CloudUsage.projectName(["config": ["sources": [["type": "git_repository", "url": "https://github.com/me/racebox-web.git"]]]]) == "racebox-web"
                    && CloudUsage.projectName(["config": ["sources": []]]) == "Cloud")

        // A pass: one cloud session over two pages (a turn that ended, one under way), a bridge session and an old one left
        // alone.
        let api = FakeAPI()
        let now = iso("2026-10-22T10:00:00Z")
        let cutoff = now.addingTimeInterval(-29 * 86400)
        api.list = [
            ["id": "cse_cloud", "environment_kind": "anthropic_cloud", "last_event_at": "2026-10-22T09:00:00Z", "config": ["sources": []]],
            ["id": "cse_bridge", "environment_kind": "bridge", "last_event_at": "2026-10-22T09:00:00Z"],
            ["id": "cse_old", "environment_kind": "anthropic_cloud", "last_event_at": "2026-08-01T09:00:00Z"],
        ]
        api.pages["cse_cloud"] = [
            "": ["data": [other(1, type: "system"), assistant(2, id: "msg_1", output: 40), assistant(3, id: "msg_1", output: 90),
                          assistant(4, id: "msg_0", output: 7, flags: ["historical": true]),
                          result(5, at: "2026-10-22T08:30:00Z", ["claude-opus-5-5": (100, 1000, 5000, 300), "claude-haiku-5-5": (50, 5, 0, 0)])],
                 "next_cursor": "5"],
            "5": ["data": [other(6, type: "user"), assistant(7, id: "msg_2", output: 30),
                           result(8, at: "2026-10-22T08:40:00Z", ["claude-opus-5-5": (999, 999, 999, 999)], flags: ["historical": true])],
                  "next_cursor": NSNull()],
        ]
        let file = FileManager.default.temporaryDirectory.appending(path: "clawdio-cloud-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let fetch: CloudUsage.Fetch = { path, query in api.answer(path, query) }
        let cloud = CloudUsage(file: file, fetch: fetch)
        let added = await cloud.pass(cutoff: cutoff)
        let read = await cloud.records(since: cutoff)
        let outputs = Dictionary(uniqueKeysWithValues: read.records.map { ($0.key, $0.output) })
        out.check("pass: both pages read, from the cursor", api.asked == ["/v1/code/sessions", "/v1/code/sessions/cse_cloud/events",
                                                                          "/v1/code/sessions/cse_cloud/events@5", "/v1/code/triggers"], api.asked.joined(separator: " "))
        out.check("pass: bridge and old sessions not fetched", !api.asked.contains { $0.contains("cse_bridge") || $0.contains("cse_old") })
        out.check("pass: a finished turn counts its totals per model (sub-agents included), its messages don't twice",
                  added && outputs == ["cloud|cse_cloud|5|claude-opus-5-5": 1000, "cloud|cse_cloud|5|claude-haiku-5-5": 5, "msg_2|req_1": 30],
                  "\(outputs)")
        let opus = read.records.first { $0.key == "cloud|cse_cloud|5|claude-opus-5-5" }
        out.check("pass: the turn's tokens and end time", opus?.input == 100 && opus?.cacheRead == 5000 && opus?.write5m == 300
                    && opus?.date == iso("2026-10-22T08:30:00Z"))
        out.check("pass: the turn under way counts its messages for now; replays never",
                  read.records.contains { $0.key == "msg_2|req_1" } && !read.records.contains { $0.key.contains("msg_0") || $0.output == 999 })
        out.check("pass: project \"Cloud\", named for the figures", read.records.allSatisfy { $0.project == "cloud:Cloud" }
                    && read.projects["cloud:Cloud"] == "Cloud · cloud")

        // Nothing new: the list only. Then more events: only those, from where it stopped.
        api.clear()
        let again = await cloud.pass(cutoff: cutoff)
        out.check("unchanged session: not fetched again", !again && api.asked == ["/v1/code/sessions"], api.asked.joined(separator: " "))
        api.clear()
        api.list[0]["last_event_at"] = "2026-10-22T09:30:00Z"
        api.pages["cse_cloud"]?["8"] = ["data": [
            result(9, at: "2026-10-22T09:00:00Z", ["claude-opus-5-5": (150, 1600, 9000, 400), "claude-haiku-5-5": (50, 5, 0, 0)]),
            result(10, at: "2026-10-22T09:20:00Z", ["claude-opus-5-5": (10, 20, 30, 0)]), // restarted: counts from zero
        ], "next_cursor": NSNull()]
        let more = await cloud.pass(cutoff: cutoff)
        let after = await cloud.records(since: cutoff)
        let grown = Dictionary(uniqueKeysWithValues: after.records.map { ($0.key, $0.output) })
        out.check("new events: only those fetched", more && api.asked == ["/v1/code/sessions", "/v1/code/sessions/cse_cloud/events@8"],
                  api.asked.joined(separator: " "))
        out.check("next turns: the growth since the last; a model that didn't move adds nothing; a restart counts from zero",
                  grown == ["cloud|cse_cloud|5|claude-opus-5-5": 1000, "cloud|cse_cloud|5|claude-haiku-5-5": 5,
                            "cloud|cse_cloud|9|claude-opus-5-5": 600, "cloud|cse_cloud|10|claude-opus-5-5": 20], "\(grown)")

        // Saved and read back by a new reader.
        let reopened = CloudUsage(file: file, fetch: fetch)
        let reread = await reopened.records(since: cutoff).records.count
        out.check("saved: read back after a relaunch", reread == 4)

        // Refused: backs off (no request for a while), keeps what it had.
        api.clear()
        api.status = 429
        let refused = CloudUsage(file: file, fetch: fetch)
        _ = await refused.refreshIfDue(cutoff: cutoff, maxAge: 0)
        _ = await refused.refreshIfDue(cutoff: cutoff, maxAge: 0)
        let kept = await refused.records(since: cutoff).records.count
        out.check("rate-limited: backs off, keeps its records", api.asked == ["/v1/code/sessions"] && kept == 4, api.asked.joined(separator: " "))

        // In the figures: a call in a local transcript too counts once, under the local project.
        let root = FileManager.default.temporaryDirectory.appending(path: "clawdio-cloud-projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "-Users-me-app")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date.now)
        let local = ["type": "assistant", "requestId": "req_1", "timestamp": stamp, "cwd": "/Users/me/app",
                     "message": ["id": "msg_1", "model": "claude-opus-5-5",
                                 "usage": ["input_tokens": 10, "output_tokens": 90, "cache_read_input_tokens": 1000,
                                           "cache_creation": ["ephemeral_5m_input_tokens": 100, "ephemeral_1h_input_tokens": 200]]]] as [String: Any]
        try? (String(data: try! JSONSerialization.data(withJSONObject: local), encoding: .utf8)! + "\n").write(to: folder.appending(path: "s.jsonl"), atomically: true, encoding: .utf8)
        var shared = TokenRecord(key: "msg_1|req_1", date: .now, day: Calendar.current.startOfDay(for: .now), modelID: "claude-opus-5-5")
        shared.project = "cloud:Cloud"; shared.input = 10; shared.output = 90; shared.cacheRead = 1000; shared.write5m = 100; shared.write1h = 200
        var only = shared
        only = TokenRecord(key: "msg_9|req_9", date: .now, day: shared.day, modelID: "claude-opus-5-5")
        only.project = "cloud:Cloud"; only.output = 5
        let stats = await LogScanner(roots: [root]).scan(agents: AgentChoice(claude: true, codex: false),
                                                         extra: ([shared, only], ["cloud:Cloud": "Cloud · cloud"]))
        let total = stats.todayTokens
        out.check("figures: a call in both counts once", total == (10 + 90 + 1000 + 100 + 200) + 5, "\(total)")
        out.check("figures: under the local project; the cloud's own under \"Cloud · cloud\"",
                  stats.projects.contains { $0.key == "-Users-me-app" && $0.tokens == 1400 }
                    && stats.projects.contains { $0.name == "Cloud · cloud" && $0.tokens == 5 },
                  stats.projects.map { "\($0.name)=\($0.tokens)" }.joined(separator: " "))

        prices(&out)
        await timeZone(&out, root: root)
        await notch(&out)
        await stuckPage(&out)
        await scheduled(&out)
        return (out.lines + [out.failed == 0 ? "all \(out.lines.count) checks passed" : "\(out.failed) failed"], out.failed == 0)
    }

    /// Claude's API prices, per million tokens, as published on 2026-12-21: input, output, cache read, 5 min and 1 h writes.
    static func prices(_ out: inout Out) {
        let published: [(id: String, rates: [Double])] = [
            ("claude-fable-5-2", [8, 40, 0.2, 10, 16]), ("claude-mythos-5-2", [8, 40, 0.2, 10, 16]),
            ("claude-fable-5-1", [10, 50, 0.25, 12.5, 20]), ("claude-fable-5", [10, 50, 1, 12.5, 20]),
            ("claude-opus-5-6", [4, 20, 0.2, 5, 8]), ("claude-opus-5-5", [4, 20, 0.2, 5, 8]), ("claude-opus-5-5[1m]", [4, 20, 0.2, 5, 8]),
            ("claude-opus-5", [5, 25, 0.5, 6.25, 10]), ("claude-opus-4-8", [5, 25, 0.5, 6.25, 10]),
            ("claude-opus-4-5-20251101", [5, 25, 0.5, 6.25, 10]), ("claude-opus-4-1-20250805", [15, 75, 1.5, 18.75, 30]),
            ("claude-sonnet-5-6", [2, 10, 0.1, 2.5, 4]), ("claude-sonnet-5-5", [2, 10, 0.1, 2.5, 4]), ("claude-sonnet-5", [2, 10, 0.2, 2.5, 4]),
            ("claude-sonnet-4-6", [3, 15, 0.3, 3.75, 6]), ("claude-haiku-5-5", [0.1, 0.5, 0.01, 0.125, 0.2]),
            ("claude-haiku-4-5-20251001", [1, 5, 0.1, 1.25, 2]),
        ]
        for (id, expected) in published {
            let r = Pricing.info(for: id).rates
            let got = [r.input, r.output, r.cacheRead, r.cacheWrite5m, r.cacheWrite1h]
            out.check("price: \(id)", zip(got, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "\(got)")
        }
        let haiku = Pricing.info(for: "claude-haiku-5-5")
        out.check("price: Haiku 5.5 costs more over 100K of prompt", haiku.rates(forPrompt: 100_000).input == 0.1 && haiku.rates(forPrompt: 100_001).input == 0.5
                    && haiku.rates(forPrompt: 100_001).output == 2.5 && Pricing.info(for: "claude-opus-5-5").rates(forPrompt: 900_000).input == 4)
        out.check("numbers: the next unit as soon as rounding gets there", Fmt.tokens(999_950).hasSuffix("M") && Fmt.tokens(999_499).hasSuffix("k")
                    && Fmt.tokens(999_600_000).hasSuffix("B") && Fmt.tokens(999) == "999" && Fmt.tokens(12_345) == "12k", Fmt.tokens(999_950))
    }

    /// The Mac changes time zone while Ditto runs: the calls already read keep counting, on their new days.
    static func timeZone(_ out: inout Out, root: URL) async {
        let home = NSTimeZone.default
        defer { NSTimeZone.default = home }
        let claude = AgentChoice(claude: true, codex: false)
        let scanner = LogScanner(roots: [root])
        NSTimeZone.default = TimeZone(identifier: "Europe/Sofia")!
        let before = await scanner.scan(agents: claude).periodTokens
        NSTimeZone.default = TimeZone(identifier: "Asia/Kathmandu")! // (+5:45: no day starts at the same moment)
        out.check("figures: the test's time zone is followed", Calendar.current.timeZone.identifier == "Asia/Kathmandu", Calendar.current.timeZone.identifier)
        let after = await scanner.scan(agents: claude).periodTokens
        out.check("figures: kept when the time zone changes", before == 1400 && after == 1400, "\(before) → \(after)")
    }

    /// A page that says there is more but gives nothing to go on from: asked once, not hundreds of times.
    static func stuckPage(_ out: inout Out) async {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let usage = CloudUsage(file: nil, fetch: { path, _ in
            if path.hasSuffix("/events") {
                count.withLock { $0 += 1 }
                return (200, try? JSONSerialization.data(withJSONObject: ["data": [], "next_cursor": "same"] as [String: Any]))
            }
            let stamp = ISO8601DateFormatter().string(from: .now)
            return (200, try? JSONSerialization.data(withJSONObject: ["data": [["id": "cse_x", "environment_kind": "anthropic_cloud", "last_event_at": stamp]]]))
        })
        await usage.pass(cutoff: Date.now.addingTimeInterval(-86400))
        let asked = count.withLock { $0 }
        out.check("a page that leads nowhere is asked once", asked == 1, "\(asked)")
    }

    /// Scheduled tasks: their runs, which the plain session list leaves out.
    static func scheduled(_ out: inout Out) async {
        let cutoff = CloudUsage.date("2026-11-23T00:00:00Z")!
        let api = FakeAPI()
        func run(_ id: String, _ last: String, worker: String = "idle") -> [String: Any] {
            ["id": id, "environment_kind": "anthropic_cloud", "worker_status": worker, "last_event_at": last, "config": ["sources": []]]
        }
        func end(_ seq: Int, _ at: String, input: Int, write: Int, hour: Int) -> [String: Any] {
            ["sequence_num": seq, "created_at": at, "payload": ["type": "result", "modelUsage": ["claude-opus-5-6": [
                "inputTokens": input, "outputTokens": 5, "cacheReadInputTokens": 1000, "cacheCreationInputTokens": write,
                "cacheCreationEphemeral1hInputTokens": hour, "cacheCreationEphemeral5mInputTokens": write - hour]]] as [String: Any]]
        }
        api.tasks = [["id": "trig_hourly", "last_fired_at": "2026-12-22T08:09:00Z"], ["id": "trig_old", "last_fired_at": "2026-10-01T08:00:00Z"], ["id": "trig_never"]]
        api.runs["trig_hourly"] = [
            "": ["data": [run("cse_r4", "2026-12-22T08:12:00Z", worker: "running"), run("cse_r3", "2026-12-22T07:10:00Z")], "next_cursor": "p2"],
            "p2": ["data": [run("cse_r2", "2026-12-21T07:10:00Z"), run("cse_r1", "2026-11-01T07:10:00Z")], "next_cursor": "p3"],
        ]
        api.ends["cse_r3"] = [end(900, "2026-12-22T07:10:00Z", input: 30, write: 300, hour: 200), assistant(899, id: "msg_r3", output: 9)]
        api.ends["cse_r2"] = [other(40, type: "system")] // stopped halfway: no totals at its end
        api.pages["cse_r2"] = ["": ["data": [assistant(1, id: "msg_r2", output: 7, at: "2026-12-21T07:10:00.000Z")], "next_cursor": NSNull()]]
        api.pages["cse_r4"] = ["": ["data": [assistant(1, id: "msg_r4", output: 3, at: "2026-12-22T08:10:00.000Z")], "next_cursor": NSNull()]]
        let file = FileManager.default.temporaryDirectory.appending(path: "clawdio-cloud-runs-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let cloud = CloudUsage(file: file, fetch: { path, query in api.answer(path, query) })
        let added = await cloud.pass(cutoff: cutoff)
        let read = await cloud.records(since: cutoff)
        out.check("scheduled: only tasks that ran in the window, back to its start",
                  api.asked == ["/v1/code/sessions", "/v1/code/triggers", "/v1/code/sessions?trig_hourly", "/v1/code/sessions/cse_r4/events",
                                "/v1/code/sessions/cse_r3/events!", "/v1/code/sessions?trig_hourly@p2", "/v1/code/sessions/cse_r2/events!",
                                "/v1/code/sessions/cse_r2/events"], api.asked.joined(separator: " "))
        let finished = read.records.first { $0.key == "cloud|cse_r3|900|claude-opus-5-6" }
        out.check("scheduled: a finished run counts its totals, read from its end", added && finished?.input == 30 && finished?.cacheRead == 1000
                    && !read.records.contains { $0.key.hasPrefix("msg_r3") })
        out.check("scheduled: cache writes split into 5 minutes and 1 hour", finished?.write5m == 100 && finished?.write1h == 200)
        out.check("scheduled: one stopped halfway or still running counts its messages", Set(read.records.map(\.key)) ==
                    ["cloud|cse_r3|900|claude-opus-5-6", "msg_r2|req_1", "msg_r4|req_1"], read.records.map(\.key).joined(separator: " "))
        out.check("scheduled: named so in the figures", read.projects["cloud:Scheduled tasks"] == "Scheduled tasks · cloud")

        api.clear()
        let again = await cloud.pass(cutoff: cutoff)
        out.check("scheduled: nothing new → one request per task, on top of the session list",
                  !again && api.asked == ["/v1/code/sessions", "/v1/code/sessions?trig_hourly"], api.asked.joined(separator: " "))

        // The running one ends: only what follows is read, its totals replace its messages.
        api.clear()
        api.runs["trig_hourly"]?[""] = ["data": [run("cse_r4", "2026-12-22T08:15:00Z"), run("cse_r3", "2026-12-22T07:10:00Z")], "next_cursor": "p2"]
        api.pages["cse_r4"]?["1"] = ["data": [end(2, "2026-12-22T08:15:00Z", input: 44, write: 10, hour: 10)], "next_cursor": NSNull()]
        _ = await cloud.pass(cutoff: cutoff)
        let ended = await cloud.records(since: cutoff).records
        out.check("scheduled: a run that ends counts its totals instead", ended.contains { $0.key == "cloud|cse_r4|2|claude-opus-5-6" && $0.input == 44 }
                    && !ended.contains { $0.key.hasPrefix("msg_r4") } && api.asked.contains("/v1/code/sessions/cse_r4/events@1"), api.asked.joined(separator: " "))

        // More runs than one pass takes: the newest first, the rest next time.
        let many = FakeAPI()
        many.tasks = [["id": "trig_many", "last_fired_at": "2026-12-22T08:09:00Z"]]
        let count = CloudUsage.runsPerPass + 20
        many.runs["trig_many"] = ["": ["data": (0..<count).map { run("cse_m\($0)", "2026-12-22T07:10:00Z") }]]
        for index in 0..<count { many.ends["cse_m\(index)"] = [end(9, "2026-12-22T07:10:00Z", input: 1, write: 0, hour: 0)] }
        let busy = CloudUsage(file: nil, fetch: { path, query in many.answer(path, query) })
        _ = await busy.pass(cutoff: cutoff)
        let first = await busy.records(since: cutoff).records.count
        _ = await busy.pass(cutoff: cutoff)
        let second = await busy.records(since: cutoff).records.count
        out.check("scheduled: many runs → over several passes", first == CloudUsage.runsPerPass && second == count, "\(first) \(second)")

        // No scheduled tasks for this account: the sessions still count, and it isn't asked for at every pass.
        let refusals = OSAllocatedUnfairLock(initialState: 0)
        let without = CloudUsage(file: nil, fetch: { path, _ in
            if path == CloudUsage.tasksPath { refusals.withLock { $0 += 1 }; return (404, nil) }
            return (200, try? JSONSerialization.data(withJSONObject: ["data": []]))
        })
        _ = await without.pass(cutoff: cutoff)
        _ = await without.pass(cutoff: cutoff)
        let refused = refusals.withLock { $0 }
        out.check("scheduled: refused → not asked again at once", refused == 1, "\(refused)")
    }

    /// Cloud sessions in the notch (`CloudSessions`): each state, the tool in hand, what is left out, how often it reads.
    static func notch(_ out: inout Out) async {
        let now = CloudUsage.date("2026-10-27T15:00:00Z")!
        func item(_ id: String, worker: String, kind: String = "anthropic_cloud", status: String = "active", unread: Bool = false,
                  last: String = "2026-10-27T14:59:50Z", meta: [String: Any] = [:]) -> [String: Any] {
            ["id": id, "status": status, "worker_status": worker, "environment_kind": kind, "unread": unread ? 1 : 0,
             "last_event_at": last, "title": "A title", "external_metadata": meta, "config": ["sources": []]]
        }
        func ask(_ session: AgentSession?) async -> String? {
            guard let session else { return nil }
            return await MainActor.run { SessionStore.ask(for: session) }
        }
        let working = CloudSessions.session(item("cse_w", worker: "running", meta: ["task_summary": "Fixing the build"]), tool: "Bash", now: now)
        out.check("notch: running → working, its tool, busy, what it works on", working?.state == .working && working?.pendingTool == "Bash"
                    && working?.liveStatus == .busy && working?.prompt == "Fixing the build" && working?.id == "cloud-cse_w" && working?.source == .claude)
        let asking = CloudSessions.session(item("cse_a", worker: "requires_action", meta: ["pending_action": ["tool_name": "Bash", "request_id": "r1"]]), tool: nil, now: now)
        let askingLine = await ask(asking)
        out.check("notch: requires_action → needs you, for that tool", asking?.state == .needsApproval && asking?.pendingTool == "Bash"
                    && askingLine == "May I use Bash?" && asking?.askedAt == CloudUsage.date("2026-10-27T14:59:50Z"))
        let question = CloudSessions.session(item("cse_q", worker: "requires_action", meta: ["pending_action": ["tool_name": "AskUserQuestion"]]), tool: nil, now: now)
        let questionLine = await ask(question)
        out.check("notch: a question", questionLine == "I have a question for you!")
        let replied = CloudSessions.session(item("cse_r", worker: "idle", unread: true,
                                                 meta: ["post_turn_summary": ["status_detail": "Fixed the failing test.", "recent_action": "Ran the suite"]]), tool: nil, now: now)
        out.check("notch: idle and unread → replied, the cloud's summary as its gist", replied?.state == .waitingReply && replied?.snippet == "Fixed the failing test.")
        let read = CloudSessions.session(item("cse_i", worker: "idle"), tool: nil, now: now)
        let old = CloudSessions.session(item("cse_o", worker: "idle", last: "2026-10-27T14:00:00Z"), tool: nil, now: now)
        out.check("notch: idle and read → idle; quiet for 30 min → left out", read?.state == .idle && old == nil)
        out.check("notch: archived, failed and bridge sessions left out",
                  CloudSessions.session(item("x", worker: "running", status: "archived"), tool: nil, now: now) == nil
                    && CloudSessions.session(item("y", worker: "running", status: "failed"), tool: nil, now: now) == nil
                    && CloudSessions.session(item("z", worker: "running", kind: "bridge"), tool: nil, now: now) == nil)
        let tail: [String: Any] = ["data": [
            ["sequence_num": 12, "payload": ["type": "user"]],
            ["sequence_num": 11, "payload": ["type": "assistant", "message": ["content": [["type": "text", "text": "…"], ["type": "tool_use", "name": "Edit"]]]]],
            ["sequence_num": 9, "payload": ["type": "assistant", "message": ["content": [["type": "tool_use", "name": "Read"]]]]],
        ]]
        out.check("notch: the tool is the newest tool_use", CloudSessions.newestTool(try! JSONSerialization.data(withJSONObject: tail)) == "Edit")

        // Reading: the list, then the newest events of the one at work; again after 8 s while one works, 30 s otherwise.
        let api = FakeAPI()
        api.list = [item("cse_w", worker: "running"), item("cse_b", worker: "running", kind: "bridge")]
        api.pages["cse_w"] = ["": tail]
        let cloud = CloudSessions(fetch: { path, query in api.answer(path, query) })
        await cloud.read(now: now)
        let found = await cloud.current(now: now)
        out.check("reading: the list, then the working session's newest events (not the bridge's)",
                  api.asked == ["/v1/code/sessions", "/v1/code/sessions/cse_w/events"] && found.map(\.id) == ["cloud-cse_w"]
                    && found.first?.pendingTool == "Edit", api.asked.joined(separator: " "))
        let later = Date.now
        let soon = await cloud.isDue(now: later.addingTimeInterval(5)), due = await cloud.isDue(now: later.addingTimeInterval(9))
        out.check("reading: every 8 s while one works", !soon && due)
        api.list = [item("cse_i", worker: "idle")]
        await cloud.read(now: now)
        let quiet = await cloud.isDue(now: Date.now.addingTimeInterval(9)), slow = await cloud.isDue(now: Date.now.addingTimeInterval(31))
        out.check("reading: every 30 s when none works", !quiet && slow)
        api.status = 429
        await cloud.read(now: now)
        let backedOff = await cloud.isDue(now: Date.now.addingTimeInterval(120))
        let kept = await cloud.current(now: now).count
        out.check("reading: refused → waits 5 minutes, keeps what it had", !backedOff && kept == 1)
        let stale = await cloud.current(now: Date.now.addingTimeInterval(700)).count
        out.check("reading: nothing read for over 10 minutes → dropped", stale == 0, "\(stale)")

        // One transcript in two project folders: one session, its latest copy.
        @Sendable func copy(_ id: String, _ ago: TimeInterval, _ project: String) -> AgentSession {
            AgentSession(id: id, url: URL(fileURLWithPath: "/tmp/\(project)/\(id).jsonl"), title: "", project: project,
                         lastActivity: now.addingTimeInterval(-ago), state: .idle, pendingTool: nil, snippet: "")
        }
        let distinct = await MainActor.run { SessionStore.distinct([copy("a", 50, "old"), copy("b", 20, "x"), copy("a", 10, "new")]) }
        out.check("sessions: the same id twice → its latest copy", distinct.map(\.id) == ["a", "b"] && distinct.first?.project == "new")
        out.check("folders: each once", ClaudePaths.distinct([URL(fileURLWithPath: "/usr/lib"), URL(fileURLWithPath: "/usr/lib/"),
                                                              URL(fileURLWithPath: "/usr/./lib"), URL(fileURLWithPath: "/usr/bin")]).count == 2)
    }

    /// `--scan-cloud`: your cloud sessions, read live into a temp file. Numbers only.
    static func scanLive() async {
        let file = FileManager.default.temporaryDirectory.appending(path: "clawdio-cloud-scan-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let cloud = CloudUsage(file: file)
        let cutoff = LogScanner.cutoff(days: 30, now: .now)
        let started = Date.now
        await cloud.pass(cutoff: cutoff)
        let read = await cloud.records(since: cutoff)
        print(String(format: "read in %.1f s", Date.now.timeIntervalSince(started)))
        var byModel: [String: (records: Int, input: Int, output: Int, cacheRead: Int, cacheWrite: Int, cost: Double)] = [:]
        for r in read.records {
            var m = byModel[r.modelID] ?? (0, 0, 0, 0, 0, 0)
            m.records += 1; m.input += r.input; m.output += r.output; m.cacheRead += r.cacheRead; m.cacheWrite += r.write5m + r.write1h
            m.cost += Pricing.info(for: r.modelID).rates.cost(r)
            byModel[r.modelID] = m
        }
        for (model, m) in byModel.sorted(by: { $0.key < $1.key }) {
            print(model, "records", m.records, "input", m.input, "output", m.output, "cache read", m.cacheRead, "cache write", m.cacheWrite,
                  String(format: "cost $%.2f", m.cost), Pricing.info(for: model).isPriced ? "" : "(not priced)")
        }
        let days = Set(read.records.map { $0.day }).sorted()
        print("days:", days.map { $0.formatted(.dateTime.month().day()) }.joined(separator: ", "))
    }
}
#endif



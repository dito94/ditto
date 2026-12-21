import Foundation

/// Claude Code sessions running in Anthropic's cloud (2026-10-22, the owner: "the tokens used are not moving" after
/// moving sessions to the cloud). Their transcripts never reach this Mac, so the token and cost figures (read from local
/// transcripts) missed them. Their events are on Anthropic's side, where Claude Code itself reads them (`/v1/code/sessions`,
/// then `/v1/code/sessions/<id>/events`, paged by `sequence_num`), read with Claude Code's sign-in (as for the usage API).
/// What counts: each finished turn's `result` carries `modelUsage`, the session's running total per model (its own
/// sub-agents and background tasks included — most of a cloud session's use: they never show as messages); the growth
/// since the turn before is that turn's use, dated when it ended (a total that went down — the session restarted —
/// counts from zero). Until a turn ends, its main thread's assistant messages count provisionally (their usage is the one
/// a message starts with: input and cache right, output short), replaced by the turn's total when it comes.
/// Only numbers are kept (model, tokens, time; never a message's text) in ~/Library/Application Support/Clawdio/
/// cloud-usage.json, with how far each session has been read, so a pass only fetches what was added since.
/// Left out: `bridge` sessions (a local session shown on claude.ai through Remote Control: its transcript is here
/// already) and events replayed from before a move to the cloud (`historical`, `isReplay`).
actor CloudUsage {
    static let shared = CloudUsage()

    /// GET `path` with `query` → status and body (tests inject made-up answers).
    typealias Fetch = @Sendable (_ path: String, _ query: [URLQueryItem]) async -> (status: Int, body: Data?)

    struct Record: Codable, Equatable {
        var key: String
        var date: Date
        var model: String
        var input = 0
        var output = 0
        var cacheRead = 0
        var write5m = 0
        var write1h = 0
    }

    /// A model's running totals in a session (`result.modelUsage`).
    struct Totals: Codable, Equatable {
        var input = 0
        var output = 0
        var cacheRead = 0
        var cacheWrite = 0
    }

    struct Session: Codable, Equatable {
        /// The last event read (`sequence_num`): the next pass asks for what comes after it.
        var cursor: String?
        /// The list's `last_event_at` when it was last read to the end: unchanged since → nothing to fetch.
        var readUpTo: String?
        var project: String
        /// Each finished turn's use, per model (key `cloud|<session>|<sequence>|<model>`).
        var records: [String: Record] = [:]
        /// The running totals at the last turn's end.
        var totals: [String: Totals] = [:]
        /// The turn under way: its main thread's messages so far (by `message.id|request_id`), until its `result`.
        var pending: [String: Record] = [:]
    }

    struct Saved: Codable {
        var sessions: [String: Session] = [:]
    }

    private var saved: Saved
    private let file: URL?
    private let fetch: Fetch
    /// Whether refusals go to Ditto's log (not for made-up answers: `--cloud-selftest`).
    private let logs: Bool
    private var lastPass = Date.distantPast
    private var backoffUntil = Date.distantPast
    private var running = false

    /// At most this many pages of events per session per pass (50 events a page); the rest next pass.
    static let pagesPerPass = 400

    init(file: URL? = CloudUsage.defaultFile, fetch: Fetch? = nil) {
        self.file = file
        self.fetch = fetch ?? CloudUsage.liveFetch
        logs = fetch == nil
        saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    static var defaultFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Clawdio/cloud-usage.json")
    }

    /// Reads Anthropic's side again when the last pass is older than `maxAge` (5 min in the background, 1 min while the
    /// panel is open); true when it brought something new. Never in measuring runs (CLAWDIO_NO_USAGE).
    func refreshIfDue(cutoff: Date, maxAge: TimeInterval = 300) async -> Bool {
        guard Date.now.timeIntervalSince(lastPass) > maxAge, Date.now >= backoffUntil, !running, !CloudUsage.offline else { return false }
        running = true
        defer { running = false; lastPass = .now }
        return await pass(cutoff: cutoff)
    }

    /// The cloud sessions' model calls since `cutoff`, as read so far (no request).
    func records(since cutoff: Date, calendar: Calendar = .current) -> (records: [TokenRecord], projects: [String: String]) {
        var out: [TokenRecord] = []
        var projects: [String: String] = [:]
        for session in saved.sessions.values {
            let key = "cloud:" + session.project
            projects[key] = session.project + " · cloud"
            for record in Array(session.records.values) + Array(session.pending.values) where record.date >= cutoff {
                var token = TokenRecord(key: record.key, date: record.date, day: calendar.startOfDay(for: record.date), modelID: record.model)
                token.project = key
                token.input = record.input
                token.output = record.output
                token.cacheRead = record.cacheRead
                token.write5m = record.write5m
                token.write1h = record.write1h
                out.append(token)
            }
        }
        return (out, projects)
    }

    /// One pass: the session list, then each cloud session that moved since it was last read, from where it stopped.
    /// True when a session's records changed.
    @discardableResult
    func pass(cutoff: Date) async -> Bool {
        let (status, body) = await fetch("/v1/code/sessions", [])
        guard status == 200, let body,
              let list = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let sessions = list["data"] as? [[String: Any]] else {
            note(status)
            return false
        }
        var listed = Set<String>()
        var changed = false, added = false
        for item in sessions {
            guard let id = item["id"] as? String else { continue }
            listed.insert(id)
            // A local session shown on claude.ai (Remote Control): its transcript is on this Mac.
            if item["environment_kind"] as? String == "bridge" { continue }
            let last = item["last_event_at"] as? String
            if let last, let date = Self.date(last), date < cutoff { continue } // nothing in the window
            var session = saved.sessions[id] ?? Session(project: Self.projectName(item))
            if session.readUpTo != nil, session.readUpTo == last { continue }
            let before = session
            let finished = await read(id, into: &session)
            if finished { session.readUpTo = last }
            if session != before {
                if session.records != before.records || session.pending != before.pending { added = true }
                saved.sessions[id] = session
                changed = true
            }
        }
        // Gone from the list and nothing left in the window: forgotten.
        for (id, session) in saved.sessions where !listed.contains(id)
            && !(Array(session.records.values) + Array(session.pending.values)).contains(where: { $0.date >= cutoff }) {
            saved.sessions[id] = nil
            changed = true
            added = true
        }
        if changed { save() }
        return added
    }

    /// Reads `id`'s events after `session.cursor`, page by page; true when it got to the end.
    private func read(_ id: String, into session: inout Session) async -> Bool {
        for _ in 0..<Self.pagesPerPass {
            var query = [URLQueryItem(name: "sort_order", value: "asc")]
            if let cursor = session.cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let (status, body) = await fetch("/v1/code/sessions/\(id)/events", query)
            guard status == 200, let body,
                  let page = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
                  let events = page["data"] as? [[String: Any]] else {
                note(status)
                return false
            }
            let before = session.cursor
            for event in events {
                if let sequence = event["sequence_num"] { session.cursor = "\(sequence)" }
                Self.apply(event, to: &session, id: id)
            }
            if let next = page["next_cursor"], !(next is NSNull), !"\(next)".isEmpty {
                // More to read, but nothing to move on by: the same page would come back again and again.
                if session.cursor == before { return false }
                continue
            }
            return true
        }
        return false
    }

    /// One event: a turn's end (`result`) turns the growth of the running totals into records and clears the turn's
    /// provisional messages; an assistant message of the turn under way is kept provisionally.
    static func apply(_ event: [String: Any], to session: inout Session, id: String) {
        guard let payload = event["payload"] as? [String: Any],
              (payload["historical"] as? Bool) != true, (payload["isReplay"] as? Bool) != true else { return }
        if payload["type"] as? String == "result", let usage = payload["modelUsage"] as? [String: Any] {
            guard let ended = (event["created_at"] as? String).flatMap(Self.date) ?? (payload["timestamp"] as? String).flatMap(Self.date) else { return }
            let sequence = event["sequence_num"].map { "\($0)" } ?? event["event_id"] as? String ?? "\(ended.timeIntervalSince1970)"
            for (model, value) in usage {
                guard let fields = value as? [String: Any] else { continue }
                func n(_ key: String) -> Int { (fields[key] as? NSNumber)?.intValue ?? 0 }
                let now = Totals(input: n("inputTokens"), output: n("outputTokens"), cacheRead: n("cacheReadInputTokens"),
                                 cacheWrite: n("cacheCreationInputTokens"))
                var before = session.totals[model] ?? Totals()
                // Went down: the session started counting again (restarted).
                if now.input < before.input || now.output < before.output || now.cacheRead < before.cacheRead || now.cacheWrite < before.cacheWrite {
                    before = Totals()
                }
                session.totals[model] = now
                guard now != before else { continue }
                var record = Record(key: "cloud|\(id)|\(sequence)|\(model)", date: ended, model: model)
                record.input = now.input - before.input
                record.output = now.output - before.output
                record.cacheRead = now.cacheRead - before.cacheRead
                record.write5m = now.cacheWrite - before.cacheWrite // (the totals don't split cache writes by lifetime)
                session.records[record.key] = record
            }
            session.pending = [:]
            return
        }
        guard let record = record(event) else { return }
        if var existing = session.pending[record.key] {
            // Repeated once per content block, with the same or a fuller usage: the largest of each.
            existing.input = max(existing.input, record.input)
            existing.output = max(existing.output, record.output)
            existing.cacheRead = max(existing.cacheRead, record.cacheRead)
            existing.write5m = max(existing.write5m, record.write5m)
            existing.write1h = max(existing.write1h, record.write1h)
            session.pending[record.key] = existing
        } else {
            session.pending[record.key] = record
        }
    }

    /// An assistant message with its usage (not replayed history, not a synthetic one), as a record.
    static func record(_ event: [String: Any]) -> Record? {
        guard let payload = event["payload"] as? [String: Any], payload["type"] as? String == "assistant",
              (payload["historical"] as? Bool) != true, (payload["isReplay"] as? Bool) != true,
              (payload["isSynthetic"] as? Bool) != true,
              let message = payload["message"] as? [String: Any], let id = message["id"] as? String,
              let model = message["model"] as? String, model != "<synthetic>",
              let usage = message["usage"] as? [String: Any],
              let date = (payload["timestamp"] as? String).flatMap(Self.date) ?? (event["created_at"] as? String).flatMap(Self.date) else { return nil }
        func n(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }
        let request = payload["request_id"] as? String ?? payload["requestId"] as? String ?? ""
        var record = Record(key: "\(id)|\(request)", date: date, model: model)
        record.input = n(usage["input_tokens"])
        record.output = n(usage["output_tokens"])
        record.cacheRead = n(usage["cache_read_input_tokens"])
        if let split = usage["cache_creation"] as? [String: Any] {
            record.write5m = n(split["ephemeral_5m_input_tokens"])
            record.write1h = n(split["ephemeral_1h_input_tokens"])
        } else {
            record.write5m = n(usage["cache_creation_input_tokens"])
        }
        return record
    }

    /// The session's repository name (`config.sources`), else "Cloud".
    static func projectName(_ item: [String: Any]) -> String {
        let sources = (item["config"] as? [String: Any])?["sources"] as? [[String: Any]] ?? []
        for source in sources {
            if let url = source["url"] as? String, let name = url.split(separator: "/").last {
                let clean = name.hasSuffix(".git") ? String(name.dropLast(4)) : String(name)
                if !clean.isEmpty { return clean }
            }
        }
        return "Cloud"
    }

    private func note(_ status: Int) {
        switch status {
        case 429: backoffUntil = Date.now.addingTimeInterval(900)
        case 401, 403: backoffUntil = Date.now.addingTimeInterval(600) // the usage API's sign-in handling renews it
        default: break
        }
        if status != 200, logs { UsageModel.diag("cloud sessions: HTTP \(status)") }
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    nonisolated static func date(_ stamp: String) -> Date? {
        let fraction = ISO8601DateFormatter()
        fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fraction.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
    }

    /// Measuring runs (`--bench-notch`): no requests.
    nonisolated static var offline: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["CLAWDIO_NO_USAGE"] != nil
        #else
        return false
        #endif
    }

    /// Anthropic's API with Claude Code's sign-in (its access token, as the usage API is asked).
    static let liveFetch: Fetch = { path, query in
        guard let token = try? ClaudeCredentials.load(), !token.isExpired else { return (401, nil) }
        var parts = URLComponents(string: "https://api.anthropic.com" + path)!
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { return (-1, nil) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("Ditto/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return (-1, nil) }
        return ((response as? HTTPURLResponse)?.statusCode ?? -1, data)
    }
}

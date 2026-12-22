import Foundation

/// Claude Code sessions running in Anthropic's cloud, for the notch (2026-10-27, the owner: "the mascot does not interact
/// with cloud sessions"). Everything else the mascot follows is read from this Mac (transcripts, Claude Code's status
/// files); a cloud session writes neither here. Its state is in the cloud-session list Claude Code itself reads
/// (`GET /v1/code/sessions`, Claude Code's sign-in, as `CloudUsage` uses it): `worker_status` running → working;
/// `requires_action` → needs you, `external_metadata.pending_action.tool_name` saying for what; idle with `unread` → it
/// replied (the bubble's gist: the cloud's own `post_turn_summary`); `task_summary` is what it works on. The tool in hand
/// while it works comes from its newest few events (`sort_order=desc&limit=10`: the newest `tool_use`). Left out:
/// archived and failed sessions, `bridge` ones (a local session on claude.ai through Remote Control: this Mac already
/// follows it), and idle ones quiet for 30 minutes.
/// Read in the background — every 8 s while one works or waits on you, every 30 s otherwise — so the notch's poll
/// (`SessionStore.poll`, every 2–6 s) takes what was last read and never waits on the network.
actor CloudSessions {
    static let shared = CloudSessions()

    private let fetch: CloudUsage.Fetch
    private var cached: [AgentSession] = []
    private var lastRead = Date.distantPast
    private var backoffUntil = Date.distantPast
    private var reading = false
    /// When the list was last really read. Without one for `keepFor` (offline, signed out), what it said is dropped: a
    /// session last seen at work would otherwise keep the mascot working for as long as that lasts.
    private var lastGood = Date.distantPast
    private static let keepFor: TimeInterval = 600

    init(fetch: CloudUsage.Fetch? = nil) {
        self.fetch = fetch ?? CloudUsage.liveFetch
    }

    /// The cloud sessions as last read (no request), and a new read started in the background when one is due.
    func current(now: Date = .now) -> [AgentSession] {
        if isDue(now: now) {
            reading = true
            Task { await self.read() }
        }
        if !cached.isEmpty, now.timeIntervalSince(lastGood) > Self.keepFor { cached = [] }
        return cached
    }

    /// Due: 8 s after the last read while one works or waits on you, else 30 s; never during a back-off or in measuring
    /// runs (CLAWDIO_NO_USAGE).
    func isDue(now: Date) -> Bool {
        guard !reading, now >= backoffUntil, !CloudUsage.offline else { return false }
        let active = cached.contains { $0.state == .working || $0.state == .needsApproval }
        return now.timeIntervalSince(lastRead) >= (active ? 8 : 30)
    }

    /// One read: the list, then the newest events of each one at work (for its tool).
    func read(now: Date = .now) async {
        defer { reading = false; lastRead = .now }
        let (status, body) = await fetch("/v1/code/sessions", [])
        guard status == 200, let body,
              let items = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["data"] as? [[String: Any]] else {
            switch status {
            case 429: backoffUntil = Date.now.addingTimeInterval(300)
            case 401, 403: backoffUntil = Date.now.addingTimeInterval(60) // signed out, or the token being renewed
            default: break
            }
            return
        }
        var found: [AgentSession] = []
        for item in items {
            var tool: String?
            if item["worker_status"] as? String == "running", let id = item["id"] as? String, Self.followed(item) {
                let (code, page) = await fetch("/v1/code/sessions/\(id)/events",
                                               [URLQueryItem(name: "sort_order", value: "desc"), URLQueryItem(name: "limit", value: "10")])
                if code == 200, let page { tool = Self.newestTool(page) }
            }
            if let session = Self.session(item, tool: tool, now: now) { found.append(session) }
        }
        cached = found
        lastGood = .now
    }

    /// A cloud session this Mac doesn't already follow, and not over.
    static func followed(_ item: [String: Any]) -> Bool {
        let status = item["status"] as? String
        return status != "archived" && status != "failed" && item["environment_kind"] as? String != "bridge"
    }

    /// The list's entry as a session for the notch; nil when it isn't followed or has been quiet for 30 minutes.
    static func session(_ item: [String: Any], tool: String?, now: Date) -> AgentSession? {
        guard followed(item), let id = item["id"] as? String else { return nil }
        let meta = item["external_metadata"] as? [String: Any] ?? [:]
        let last = ["last_event_at", "updated_at", "created_at"].lazy.compactMap { (item[$0] as? String).flatMap(CloudUsage.date) }.first ?? now
        let worker = item["worker_status"] as? String ?? "idle"
        let unread = (item["unread"] as? NSNumber)?.boolValue ?? false
        let summary = meta["post_turn_summary"] as? [String: Any] ?? [:]
        let gist = [summary["status_detail"], summary["recent_action"]].lazy.compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        let project = CloudUsage.projectName(item)

        var session = AgentSession(id: "cloud-\(id)", url: URL(string: "https://claude.ai/code/\(id)")!,
                                   title: item["title"] as? String ?? "", project: project == "Cloud" ? "Cloud" : "\(project) · cloud",
                                   lastActivity: last, state: .idle, pendingTool: nil, snippet: "")
        session.ownActivity = last
        switch worker {
        case "requires_action":
            let pending = (meta["pending_action"] as? [String: Any])?["tool_name"] as? String
            session.state = .needsApproval
            session.pendingTool = pending
            session.liveStatus = .waiting
            session.waitingFor = pending == "AskUserQuestion" ? "input needed" : "permission prompt"
            session.statusSince = last
        // (Its worker can die without a word, "running" for ever: two hours without an event is not work.)
        case "running" where now.timeIntervalSince(last) < 2 * 3600:
            session.state = .working
            session.pendingTool = tool
            session.liveStatus = .busy
            session.prompt = (meta["task_summary"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        default:
            guard unread || now.timeIntervalSince(last) < 30 * 60 else { return nil }
            session.state = unread ? .waitingReply : .idle
            session.liveStatus = .idle
            session.snippet = gist
        }
        return session
    }

    /// The tool of the newest `tool_use` among a page of events (newest first); nil when none is in it.
    static func newestTool(_ page: Data) -> String? {
        guard let events = ((try? JSONSerialization.jsonObject(with: page)) as? [String: Any])?["data"] as? [[String: Any]] else { return nil }
        let sorted = events.sorted { ($0["sequence_num"] as? NSNumber)?.intValue ?? 0 > ($1["sequence_num"] as? NSNumber)?.intValue ?? 0 }
        for event in sorted {
            guard let payload = event["payload"] as? [String: Any], payload["type"] as? String == "assistant",
                  let content = (payload["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            if let name = content.last(where: { $0["type"] as? String == "tool_use" })?["name"] as? String { return name }
        }
        return nil
    }
}

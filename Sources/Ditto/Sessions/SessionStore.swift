import AppKit
import Foundation
import Observation

/// Sons système utilisés pour les notifications d'agent.
enum AgentSound {
    case reply      // l'agent a répondu, il attend ton message
    case approval   // il a besoin d'une autorisation / d'une réponse
    case trouble    // done, but its last command failed, an action was refused or it was cut short
    case limit(LimitLevel) // the 5-hour window crossed 80 % / 95 %

    func play() {
        let name = switch self {
        case .reply: "Glass"
        case .approval: "Funk"
        case .trouble: "Basso"
        case .limit(let level): level == .critical ? "Basso" : "Submarine"
        }
        (NSSound(named: NSSound.Name(name)) ?? NSSound(named: NSSound.Name("Ping")))?.play()
    }
}

/// What Clawd says in his speech bubble under the notch: a job finished, or he needs something from you.
struct Announcement: Equatable, Identifiable {
    /// done / needs you come from state changes; start and working are the mascot chatting (`MascotVoice`).
    /// `doneBut`: a turn that ended badly (`TurnVerdict.trouble`): its last command failed, an action was refused…
    /// `reminder`: a request still unanswered after a few minutes (`ApprovalReminders`).
    /// `limit`: a limit crossing 80 % / 95 % (`UsageModel.onLimitAlert`).
    /// `meltdown` / `sulk`: ten clicks on the mascot, then clicks while it sulks (`Poke.Reaction`).
    /// `pomodoro`: Pomodoro's phase transition announcements (`PomodoroStore.announce`).
    enum Kind: Equatable {
        case start, working(AvatarActivity), done, doneBut(TurnVerdict), needsYou, poked, annoyed, reminder, limit(LimitLevel),
             meltdown, sulk, pomodoro

        var isLimit: Bool { if case .limit = self { true } else { false } }
    }
    let id = UUID()
    let kind: Kind
    /// What Clawd says.
    let line: String
    /// Which conversation it is about (its title), when known.
    let detail: String
    /// `limit`: about Claude's 5-hour window, which some of the mascots' lines name.
    var fiveHour = true

    /// Asks for your approval (the orange bubble): a new request, or a reminder about one.
    var isRequest: Bool { kind == .needsYou || kind == .reminder }
}

/// État des agents Claude Code (sessions récentes) + notifications sonores sur les transitions.
@MainActor @Observable
final class SessionStore {
    private(set) var sessions: [AgentSession] = []
    /// The speech bubble currently shown (nil = none). Cleared by a timer, when you open the panel, or when the
    /// request it announced is answered.
    private(set) var announcement: Announcement?
    @ObservationIgnored private(set) var bubbleEnabled = UserDefaults.standard.object(forKey: "clawdio.bubble") as? Bool ?? true
    private(set) var thread: [ChatMessage] = []
    /// Which session `thread` is of, once read.
    private(set) var threadID: String?
    private(set) var soundEnabled: Bool

    /// Debug : force l'état affiché dans le notch (captures `--snapshot`).
    var forcedHeadline: AgentState?
    /// Debug : force l'outil affiché par l'avatar (captures `--snapshot`).
    var forcedTool: String?
    /// Debug: forces how the replied turn went (`--snapshot` with CLAWDIO_BUBBLE=failed|blocked).
    var forcedVerdict: TurnVerdict?

    /// Dernier outil vu par session pendant le tour en cours. Le scan passe toutes les 2 s : un Read ou un Edit
    /// (quelques ms) serait presque toujours manqué, et l'avatar clignoterait entre « réfléchit » et l'activité.
    /// On garde donc le dernier outil jusqu'à la fin du tour (session qui quitte l'état « travaille »).
    private var lastTool: [String: String] = [:]

    @ObservationIgnored private let scanner = SessionScanner()
    @ObservationIgnored private let codexScanner = CodexScanner()
    @ObservationIgnored private let antigravityScanner = AntigravityScanner()
    /// Which agents' sessions are read (Settings → Agents, set by `NotchController`).
    @ObservationIgnored private var agents = AgentChoice(claude: true, codex: false)
    /// New plan-limit readings found in Codex's rollouts (passed on to `UsageModel.noteCodex`).
    @ObservationIgnored var onCodexLimits: (([CodexLimitReading]) -> Void)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var hasScanned = false
    @ObservationIgnored private var lastSound = Date.distantPast

    init() {
        soundEnabled = UserDefaults.standard.object(forKey: "clawdio.soundEnabled") as? Bool ?? true
    }

    /// Sessions actives récemment : seules elles influencent le notch (`AgentSession.isRecent`).
    private var recent: [AgentSession] {
        sessions.filter(\.isRecent)
    }

    /// Ce que le notch doit signaler. A session at work outranks a reply you haven't looked at yet: Clawd shows
    /// the work, and the "…" bubble comes back once nothing is running. Approvals still win.
    var headline: AgentState {
        forcedHeadline ?? recent.map(\.state).max { Self.displayRank($0) < Self.displayRank($1) } ?? .idle
    }

    private static func displayRank(_ state: AgentState) -> Int {
        switch state {
        case .idle: 0
        case .waitingReply: 1
        case .working: 2
        case .needsApproval: 3
        }
    }

    var headlineSession: AgentSession? {
        let top = headline
        return recent.filter { $0.state == top }.max(by: Self.byOwnWork)
    }

    /// Orders sessions: one working itself beats one only waiting on its background agents, then the most recent
    /// write to the conversation wins (agents' writes would otherwise make the headline flip every few seconds).
    private static func byOwnWork(_ a: AgentSession, _ b: AgentSession) -> Bool {
        let ka = (a.waitingOnAgents ? 0 : 1, a.ownActivity ?? a.lastActivity)
        let kb = (b.waitingOnAgents ? 0 : 1, b.ownActivity ?? b.lastActivity)
        return ka < kb
    }

    /// Outil à mettre en scène : celui de la session prioritaire, seulement quand elle travaille.
    var headlineTool: String? {
        if let forcedTool { return forcedTool }
        guard headline == .working, let session = headlineSession else { return nil }
        return tool(for: session)
    }

    /// How the headline session's turn went, while it waits for your reply: the mascot looks worried when it went badly.
    var headlineVerdict: TurnVerdict? {
        guard headline == .waitingReply else { return nil }
        return forcedVerdict ?? headlineSession?.verdict
    }

    /// Sessions in the headline's state (the badge shows the number when there are several).
    var headlineCount: Int {
        let top = headline
        guard top != .idle else { return 0 }
        return recent.filter { $0.state == top }.count
    }

    /// Everything not idle, most urgent first: approvals, then replies, then work; newest first within each.
    var active: [AgentSession] {
        recent.filter { $0.state != .idle }.sorted {
            Self.urgency($0.state) != Self.urgency($1.state) ? Self.urgency($0.state) > Self.urgency($1.state) : $0.lastActivity > $1.lastActivity
        }
    }

    private static func urgency(_ state: AgentState) -> Int {
        switch state {
        case .idle: 0
        case .working: 1
        case .waitingReply: 2
        case .needsApproval: 3
        }
    }

    /// When a session's task began, while it works: your prompt's timestamp, however many turns came after it (agents
    /// and workflows reporting back, a compaction, a prompt sent while its agents were at work: `trackTasks`); or, back
    /// at work on its own after a pause, that turn's start; else when Clawdio first saw it at work.
    func workingSince(_ session: AgentSession) -> Date? {
        guard session.state == .working else { return nil }
        return taskSeen[session.id]?.start ?? session.taskStart ?? workSeen[session.id]
    }

    /// The prompt that started a working session's turn (remembered: in a long turn it scrolls out of the part of
    /// the transcript that is read).
    func prompt(for session: AgentSession) -> String? {
        guard session.state == .working else { return session.prompt }
        return session.prompt ?? taskSeen[session.id]?.prompt
    }

    /// Each busy session (working, or asking you) as of the last poll: when its task began (`start`, what the timer
    /// shows), your newest prompt's time in its transcript (`found`), that prompt, and whether its agents were at work.
    @ObservationIgnored private var taskSeen: [String: (start: Date?, found: Date?, prompt: String?, agents: Bool)] = [:]

    /// The task timer in the notch (Settings): the working session the mascot shows (the most recently active one).
    var workTimerStart: Date? {
        if let forcedHeadline { return forcedHeadline == .working ? Date.now.addingTimeInterval(-252) : nil }
        let working = recent.filter { $0.state == .working }.max(by: Self.byOwnWork)
        return working.flatMap(workingSince)
    }

    /// Which agent the headline session belongs to (the working badge takes its colour).
    var headlineSource: AgentSource { headlineSession?.source ?? .claude }

    /// First time each session was seen busy since it last stopped (the timer's fallback).
    @ObservationIgnored private var workSeen: [String: Date] = [:]
    /// Since when each session not busy has stopped: when it was first seen so after being seen busy, else its last write.
    @ObservationIgnored private var restSeen: [String: Date] = [:]

    /// A session that stopped this long and gets back to work with no new prompt of yours (another session's message,
    /// a background command reporting back, /compact) is on something new. A shorter pause is a hand-off within the
    /// task (another session answering, a command finishing just after the turn).
    private static let taskPause: TimeInterval = 5 * 60

    /// Keeps each busy session's task start, on each poll. Busy is working or asking you: the timer goes on across your
    /// approvals and stops only with the session. Within that, a newer prompt of yours starts a new task, except one sent
    /// while the task's agents or workflow were still at work (the conversation's own turn over, waiting on them): a turn
    /// of its own, but the same task.
    func trackTasks(_ fresh: [AgentSession], now: Date = .now) {
        var seen: [String: (start: Date?, found: Date?, prompt: String?, agents: Bool)] = [:]
        var first: [String: Date] = [:]
        var rest: [String: Date] = [:]
        for session in fresh {
            let id = session.id
            guard session.state == .working || session.state == .needsApproval else {
                rest[id] = restSeen[id] ?? (taskSeen[id] != nil ? now : session.ownActivity ?? session.lastActivity)
                continue
            }
            first[id] = workSeen[id] ?? now
            let before = taskSeen[id]
            // Not found this time (a search under way): the last one found.
            let found = session.taskStart ?? before?.found
            var start = found
            if let before {
                if found == before.found {
                    start = before.start ?? found
                } else if let held = before.start, let found {
                    // An older prompt (found late, or this stretch began after it) leaves the start as it is.
                    start = found > held && !before.agents ? found : held
                }
            } else if let since = restSeen[id], now.timeIntervalSince(since) > Self.taskPause, found.map({ $0 <= since }) ?? true {
                // Back at work after a pause, and not for a prompt of yours: from the turn that brought it back (another
                // session's message, a background command's report), else from now.
                start = session.turnStart.flatMap { $0 > since ? min($0, now) : nil } ?? now
            }
            seen[id] = (start, found, session.prompt ?? before?.prompt, session.runningAgents > 0 || session.waitingOnAgents)
        }
        taskSeen = seen
        workSeen = first
        restSeen = rest
    }

    /// The tool a working session is on (or was last on this turn). A conversation that only waits for its agents
    /// shows them at work (Clawd's mini helpers).
    func tool(for session: AgentSession) -> String? {
        if session.waitingOnAgents { return "Agent" }
        return session.pendingTool ?? lastTool[session.id]
    }

    var attentionCount: Int {
        sessions.filter { $0.state >= .waitingReply }.count
    }

    // MARK: Replies already seen

    /// Sessions whose current reply has been seen: shown as idle until they start a new turn.
    @ObservationIgnored private var seenReplies: Set<String> = []
    /// When each session's current reply was first observed.
    @ObservationIgnored private var replySince: [String: Date] = [:]

    /// The "…" bubble stays at least this long, so finishing is visible even while you watch the chat.
    private static let replyMinimumShow: TimeInterval = 6
    /// After this long a finished job just counts as idle, whether or not you went back to the chat: the "All done"
    /// bubble has said it by then, no need to keep waving.
    private static let replyMaximumShow: TimeInterval = 20

    /// Apps where you read Claude's replies: the desktop app, terminals and editors running Claude Code.
    private static let chatHosts: Set<String> = [
        "com.anthropic.claudefordesktop",
        "com.openai.codex", // the Codex app (its executable is called ChatGPT)
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "com.github.wez.wezterm", "net.kovidgoyal.kitty", "org.alacritty", "co.zeit.hyper",
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
        "com.exafunction.windsurf", "com.google.antigravity", "com.jetbrains.intellij", "com.jetbrains.pycharm",
        "com.jetbrains.WebStorm",
    ]

    /// Raw scanner states → displayed states: a reply you've looked at (chat app in front after it arrived)
    /// or that has waited more than `replyMaximumShow` counts as idle.
    private func applySeenReplies(_ fresh: [AgentSession], previouslyBusy: Set<String>) -> [AgentSession] {
        let now = Date.now
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let looking = Self.chatHosts.contains(frontmost)
        var waiting: Set<String> = []

        let shown = fresh.map { session -> AgentSession in
            guard session.state == .waitingReply else { return session }
            waiting.insert(session.id)
            // The answer to a prompt sent after the last one was seen: a new reply, though it was never seen at work.
            if let known = replySince[session.id], let start = session.turnStart, start > known {
                replySince[session.id] = nil
                seenReplies.remove(session.id)
            }
            // A session that just transitioned out of working/needsApproval starts its reply clock now,
            // so transcript/WAL lag doesn't immediately hide the "All done!" transition.
            let defaultSince = (hasScanned && previouslyBusy.contains(session.id))
                ? now
                : min(now, session.ownActivity ?? session.lastActivity)
            let since = replySince[session.id] ?? defaultSince
            replySince[session.id] = since
            let age = now.timeIntervalSince(since)
            if looking, age >= Self.replyMinimumShow { seenReplies.insert(session.id) }
            guard seenReplies.contains(session.id) || age > Self.replyMaximumShow else { return session }
            var seen = session
            seen.state = .idle
            return seen
        }
        // A session that left the "replied" state (new turn, or gone) gets a fresh slate for its next reply.
        seenReplies.formIntersection(waiting)
        replySince = replySince.filter { waiting.contains($0.key) }
        return shown
    }

    func setBubbleEnabled(_ enabled: Bool) {
        bubbleEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "clawdio.bubble")
        if !enabled { announcement = nil }
    }

    func dismissAnnouncement() { announcement = nil }

    /// Shows `new` for `seconds`, replacing any bubble already up. `evenIfOff`: also when bubbles are switched off.
    private func announce(_ new: Announcement, for seconds: TimeInterval, evenIfOff: Bool = false) {
        guard bubbleEnabled || evenIfOff else { return }
        UsageModel.diag("bubble: \(new.kind) — \(new.line.isEmpty ? new.detail : new.line)")
        announcement = new
        let id = new.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.announcement?.id == id { self?.announcement = nil }
        }
    }

    /// The first sentence of Claude's final message, without markdown: what was done, in its own words.
    static func gist(of snippet: String) -> String {
        var text = snippet
        for pattern in ["\\*\\*|__|`", "^#+\\s*", "^[-*•]\\s+", "\\[([^\\]]*)\\]\\([^)]*\\)"] {
            text = text.replacingOccurrences(of: pattern, with: pattern.contains("\\[") ? "$1" : "", options: .regularExpression)
        }
        text = text.trimmingCharacters(in: .whitespaces)
        if let end = text.range(of: "[.!?](\\s|$)", options: .regularExpression), text.distance(from: text.startIndex, to: end.lowerBound) >= 20 {
            text = String(text[...end.lowerBound])
        }
        return text.count > 110 ? String(text.prefix(108)).trimmingCharacters(in: .whitespaces) + "…" : text
    }

    /// What the mascot says when a turn ended badly and its voice has no line for it.
    static func doneBut(_ verdict: TurnVerdict) -> String {
        switch verdict {
        case .blocked: "Done, but I was blocked."
        case .interrupted: "Stopped before the end."
        case .failed, .clean: "Done, but something failed."
        }
    }

    /// What Clawd says when `session` needs you: a question or plan from the transcript, else what Claude Code says it
    /// waits for, else the tool asking.
    static func ask(for session: AgentSession) -> String {
        if session.source != .claude {
            // Codex and Antigravity: their scanners name what they wait for as the Claude Code tool it is closest to.
            switch session.pendingTool {
            case "Agent"?: return "One of my agents needs your OK!"
            case "WebSearch"?, "WebFetch"?: return "May I go online?"
            case "AskUserQuestion"?: return "I have a question for you!"
            case "Edit"?: return "May I edit these files?"
            case "Bash"?: return "May I run this command?"
            case let tool? where tool.hasPrefix("mcp__"): return "A tool needs your input!"
            default: return "I need your OK!"
            }
        }
        return switch (session.pendingTool, session.waitingFor) {
        case ("AskUserQuestion"?, _): "I have a question for you!"
        case ("ExitPlanMode"?, _): "My plan is ready — take a look!"
        case (_, "sandbox request"?): "May I go online?"
        case (_, "input needed"?): "I need your input!"
        case (_, "goal proposal"?): "I have a goal to propose!"
        case (_, "worker request"?): "A helper needs your OK!"
        // A sub-agent's tool: the conversation's own pending call is the Agent one.
        case ("Agent"?, "permission prompt"?), ("Task"?, "permission prompt"?): "One of my agents needs your OK!"
        case (let tool?, _): "May I use \(tool.hasPrefix("mcp__") ? "a tool" : tool)?"
        case (nil, _): "I need you!"
        }
    }

    /// A bubble about a request stops being useful once nothing is waiting on you any more.
    // MARK: Pokes

    /// Recent clicks on the mascot (the last 10 s): past a few in a short while he gets annoyed, past ten he melts down.
    @ObservationIgnored private var pokes: [Date] = []

    /// After a meltdown the mascot sulks for a while (`Poke.sulkFor`): turned away, a cold shoulder for clicks. The
    /// avatars read it from the environment (`\.mascotSulking`, set in `NotchRootView`).
    private(set) var sulking = false
    @ObservationIgnored private var sulkOver: Task<Void, Never>?

    /// You clicked the mascot: how he takes it (`Poke.Reaction`), said in the bubble when `speak` (never over a request
    /// for your approval or a reminder of one, nor a sulky line over the meltdown's). No meltdown while a session needs
    /// you: he stays annoyed, and the request keeps showing.
    @discardableResult
    func poke(speak: Bool = true) -> Poke.Reaction {
        Probe.count("you.poke")
        let now = Date.now
        let reaction: Poke.Reaction
        if sulking {
            reaction = .sulk // clicks during the sulk don't count towards the next meltdown
        } else {
            pokes = pokes.filter { now.timeIntervalSince($0) < Poke.meltdownWindow } + [now]
            if pokes.count >= Poke.meltdownClicks, headline != .needsApproval {
                reaction = .meltdown
                pokes = []
                startSulking()
            } else {
                reaction = pokes.filter { now.timeIntervalSince($0) < 6 }.count >= 4 ? .annoyed : .pleased
            }
        }
        let bubble: (kind: Announcement.Kind, seconds: TimeInterval) = switch reaction {
        case .pleased: (.poked, 3)
        case .annoyed: (.annoyed, 3)
        case .meltdown: (.meltdown, 4.5)
        case .sulk: (.sulk, 2.5)
        }
        if speak, announcement?.isRequest != true, !(reaction == .sulk && announcement?.kind == .meltdown) {
            announce(Announcement(kind: bubble.kind, line: "", detail: ""), for: bubble.seconds)
        }
        return reaction
    }

    private func startSulking() {
        sulking = true
        sulkOver?.cancel()
        sulkOver = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Poke.sulkFor))
            guard !Task.isCancelled else { return }
            self?.sulking = false
        }
    }

    /// Next time the mascot may comment on the work (a line every minute or so, never over another bubble).
    @ObservationIgnored private var nextChatter = Date.distantFuture

    private func chatter() {
        guard headline == .working, forcedHeadline == nil, let session = headlineSession else { return }
        guard announcement == nil, Date.now >= nextChatter, !sulking else { return }
        nextChatter = Date.now.addingTimeInterval(.random(in: 55...95))
        let activity = AvatarActivity(tool: headlineTool)
        announce(Announcement(kind: .working(activity), line: "", detail: about(session, Self.describe(activity))), for: 4.5)
    }

    /// Several conversations active in the last 10 minutes: bubbles then say which one they're about.
    private static func severalActive(_ sessions: [AgentSession]) -> Bool {
        sessions.filter { Date.now.timeIntervalSince($0.lastActivity) < 600 }.count > 1
    }

    private func agentPrefix(_ session: AgentSession) -> String? {
        agents.count > 1 ? session.source.name : nil
    }

    /// `what`, prefixed with the agent name (when following multiple) and conversation's name when several are going.
    private func about(_ session: AgentSession, _ what: String?) -> String {
        let agent = agentPrefix(session)
        let name = Self.severalActive(sessions) && !session.title.isEmpty ? session.title : nil
        return [agent, name, what].compactMap { $0 }.joined(separator: " · ")
    }

    static func describe(_ activity: AvatarActivity) -> String {
        switch activity {
        case .think: "Thinking it through"
        case .read: "Reading files"
        case .write: "Editing files"
        case .run: "Running a command"
        case .web: "Searching the web"
        case .delegate: "Working with sub-agents"
        }
    }

    private func clearStaleBubble(_ fresh: [AgentSession]) {
        // Chatter about work that has just stopped: gone (the done / needs-you bubble takes over).
        if case .working = announcement?.kind, !fresh.contains(where: { $0.state == .working }) { announcement = nil }
        if announcement?.kind == .start, !fresh.contains(where: { $0.state == .working }) { announcement = nil }
        if announcement?.kind == .needsYou, !fresh.contains(where: { $0.state == .needsApproval }) { announcement = nil }
    }

    // MARK: Limit alerts

    /// A turn ended: what it used is in its agent's limits now (`UsageModel.refreshAfterTurn`).
    @ObservationIgnored var onTurnEnded: ((AgentSource) -> Void)?
    /// A limit alert held back while a request for your approval (or a reminder of one) is on show, or before the
    /// first scan.
    @ObservationIgnored private var pendingLimit: LimitAlert?

    /// A limit crossed 80 % or 95 % (`UsageModel.onLimitAlert`): the mascot says so in its bubble, with a
    /// sound. Never over a request for your approval: it waits for that bubble to go (`poll`).
    func announceLimit(_ alert: LimitAlert) {
        guard hasScanned, announcement?.isRequest != true else { pendingLimit = alert; return }
        pendingLimit = nil
        announce(Announcement(kind: .limit(alert.level), line: alert.line, detail: alert.detail, fiveHour: alert.isFiveHour), for: alert.level == .critical ? 16 : 12)
        guard soundEnabled, Date.now.timeIntervalSince(lastSound) > 1 else { return }
        lastSound = .now
        AgentSound.limit(alert.level).play()
    }

    // MARK: Pomodoro

    /// Pomodoro's phase notifications ("Focus done — 10 min break"), said in the bubble even when bubbles are off.
    /// Never over a request for your approval.
    func announcePomodoro(_ line: String, detail: String) {
        guard announcement?.isRequest != true else { return }
        announce(Announcement(kind: .pomodoro, line: line, detail: detail), for: 6, evenIfOff: true)
    }

    func setSoundEnabled(_ enabled: Bool) {
        soundEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "clawdio.soundEnabled")
        if enabled { AgentSound.reply.play() } // aperçu
    }

    /// The footer's speaker: mutes everything the mascots send, the sound and their speech bubbles, and gives both
    /// back. Bubbles come back as they were before the mute ("Mascot talks" off stays off); Settings still sets each
    /// one on its own. Pomodoro's lines show regardless (`evenIfOff`).
    func setMuted(_ muted: Bool) {
        if muted {
            UserDefaults.standard.set(bubbleEnabled, forKey: "clawdio.bubbleBeforeMute")
            setBubbleEnabled(false)
            soundEnabled = false
            UserDefaults.standard.set(false, forKey: "clawdio.soundEnabled")
        } else {
            // Only when they're still off: switched back on in Settings meanwhile, they stay on.
            if !bubbleEnabled {
                setBubbleEnabled(UserDefaults.standard.object(forKey: "clawdio.bubbleBeforeMute") as? Bool ?? true)
            }
            UserDefaults.standard.removeObject(forKey: "clawdio.bubbleBeforeMute")
            setSoundEnabled(true)
        }
        UsageModel.diag("mute: \(muted ? "on" : "off") (sound \(soundEnabled ? "on" : "off"), bubbles \(bubbleEnabled ? "on" : "off"))")
    }

#if DEBUG
    /// Forces a speech bubble for the `--snapshot` captures. Debug uniquement.
    /// Self-tests make no sound.
    @ObservationIgnored var muted = false
    func setDemoAnnouncement(_ announcement: Announcement?) { self.announcement = announcement }

    /// Données d'exemple pour les captures du README (voir `DemoData`). Debug uniquement.
    func setDemo(_ sessions: [AgentSession], thread: [ChatMessage]) {
        self.sessions = sessions
        self.thread = thread
        hasScanned = true
    }

    /// The transition from the sessions on show to `fresh`, silently, for the self-tests. Debug uniquement.
    func testTransition(to fresh: [AgentSession]) {
        soundEnabled = false
        notifyOnTransitions(to: fresh)
        sessions = fresh
    }
#endif

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                // Réactif (2 s) tant qu'une session bouge, sinon on lève le pied : le son doit partir
                // vite quand un agent finit, mais inutile de scruter le disque toutes les 1,5 s à vide.
                // A long think writes nothing for minutes: while Claude Code says a session is busy, stay at 2 s so
                // the "done" bubble and sound come at once.
                let busy = self?.sessions.contains {
                    $0.state == .working || $0.state == .needsApproval
                        || Date.now.timeIntervalSince($0.lastActivity) < 180 || $0.liveStatus == .busy
                } ?? false
                try? await Task.sleep(for: busy ? .seconds(2) : .seconds(6))
            }
        }
    }

    func poll() async {
        var found: [AgentSession] = []
        if agents.claude {
            found += await Probe.time("scan.claude") { await scanner.scan() }
            // Its sessions in Anthropic's cloud (`CloudSessions`): as last read; a new read goes on in the background.
            found += await CloudSessions.shared.current()
        }
        if agents.codex {
            let codex = await Probe.time("scan.codex") { await codexScanner.scan() }
            found += codex.sessions
            if !codex.limits.isEmpty { onCodexLimits?(codex.limits) }
        }
        if agents.antigravity { found += await Probe.time("scan.antigravity") { await antigravityScanner.scan() } }
        found = appSessions.apply(to: Self.distinct(found))
        // Several agents, or cloud sessions beside the local ones: one list, most recently active first (each scanner's
        // own order).
        if agents.count > 1 || found.contains(where: { $0.id.hasPrefix("cloud-") }) { found.sort { $0.lastActivity > $1.lastActivity } }
        take(found)
    }

    /// What a poll found, put on show: seen replies, sounds and bubbles, timers. (On its own for the self-tests.)
    func take(_ found: [AgentSession]) {
        let previouslyBusy = Set(sessions.filter { $0.state == .working || $0.state == .needsApproval }.map(\.id))
        let fresh = applySeenReplies(found, previouslyBusy: previouslyBusy)
        notifyOnTransitions(to: fresh)
        rememberTools(fresh)
        if let pendingLimit, announcement == nil { announceLimit(pendingLimit) }
        chatter()
        remindUnanswered(fresh)
        trackTasks(fresh)
        if Self.differsMeaningfully(fresh, sessions) { sessions = fresh }
        let shown = "\(headline)" + (headlineTool.map { " (\($0))" } ?? "")
        if shown != lastLoggedHeadline {
            lastLoggedHeadline = shown
            UsageModel.diag("clawd: \(shown)")
        }
    }

    @ObservationIgnored private var lastLoggedHeadline = ""
    /// Which conversations have run in the Claude app, to open them there later.
    @ObservationIgnored private var appSessions = AppSessionLog()

    /// Each session once, its most recently active copy: a transcript copied or moved to another project folder is there
    /// twice under one id, and everything after this goes by id.
    static func distinct(_ sessions: [AgentSession]) -> [AgentSession] {
        var place: [String: Int] = [:]
        var out: [AgentSession] = []
        for session in sessions {
            if let index = place[session.id] {
                if session.lastActivity > out[index].lastActivity { out[index] = session }
            } else {
                place[session.id] = out.count
                out.append(session)
            }
        }
        return out
    }

    /// `lastActivity` bouge à chaque écriture du transcript (toutes les 1,5 s pendant une réponse) : republier
    /// à chaque fois redessinerait le popup en boucle. On ne republie que sur un vrai changement.
    private static func differsMeaningfully(_ a: [AgentSession], _ b: [AgentSession]) -> Bool {
        guard a.count == b.count else { return true }
        for (x, y) in zip(a, b) {
            if x.id != y.id || x.state != y.state || x.title != y.title || x.snippet != y.snippet
                || x.pendingTool != y.pendingTool || x.turnStart != y.turnStart || x.taskStart != y.taskStart
                || x.runningAgents != y.runningAgents || x.waitingOnAgents != y.waitingOnAgents
                || x.liveStatus != y.liveStatus || x.waitingFor != y.waitingFor || x.statusSince != y.statusSince
                || x.verdict != y.verdict || x.source != y.source || x.host != y.host
                || abs(x.lastActivity.timeIntervalSince(y.lastActivity)) > 30 { return true }
        }
        return false
    }

    private func rememberTools(_ fresh: [AgentSession]) {
        var next: [String: String] = [:]
        // Not while it only waits for its agents: when it takes over again, its own tools are what counts.
        for session in fresh where session.state == .working && !session.waitingOnAgents {
            if let tool = session.pendingTool ?? lastTool[session.id] { next[session.id] = tool }
        }
        if next != lastTool { lastTool = next }
    }

    // MARK: Approval reminders

    /// When to nudge you again about a request left unanswered (`ApprovalReminders`).
    @ObservationIgnored private var approvalReminders = ApprovalReminders()
    /// The panel is open: you're looking at Clawdio, so no reminder, and each request's count starts over.
    @ObservationIgnored private var panelOpen = false
    /// The reminder bubble on screen and the session it's about: it goes once that request is answered.
    @ObservationIgnored private var reminderBubble: (bubble: UUID, session: String)?
    /// Goes up by one on each reminder: the notch mascot insists again (`AvatarView.remind`).
    private(set) var reminders = 0

    /// The panel opened or closed (`NotchController`): opening it counts as having seen every request.
    /// Which agents to follow (Settings → Agents): read from the next poll on.
    func setAgents(_ choice: AgentChoice) { agents = choice }

    func setPanelOpen(_ open: Bool) {
        panelOpen = open
        if open { approvalReminders.restart(now: .now) }
    }

    /// A request still unanswered after 3, 8 and 15 minutes: the needs-you bubble again (a `reminder` line), the
    /// approval sound and the mascot's insist move. Runs on each poll.
    private func remindUnanswered(_ fresh: [AgentSession]) {
        let now = Date.now
        // Only what the notch shows. Made at: Claude Code's waiting stamp when it has one (a new request from the same
        // conversation changes it), else the conversation's own last write (`askedAt`, as the hover card counts).
        let waiting = fresh.filter { $0.state == .needsApproval && $0.isRecent }
        // Not over a new request's own bubble (it has just rung): right after it.
        let due = approvalReminders.update(waiting: waiting.map { ($0.id, $0.askedAt) }, now: now,
                                           seen: panelOpen, hold: announcement?.kind == .needsYou)
        // Its request answered: the reminder goes (another request still waiting keeps its own schedule).
        if let shown = reminderBubble, !approvalReminders.isWaiting(shown.session) {
            if announcement?.id == shown.bubble { announcement = nil }
            reminderBubble = nil
        }
        guard forcedHeadline == nil, let id = due, let session = waiting.first(where: { $0.id == id }) else { return }
        let waited = Elapsed.ago(now.timeIntervalSince(session.askedAt))
        UsageModel.diag("reminder: \(id.prefix(8)), waiting \(waited)")
        let bubble = Announcement(kind: .reminder, line: Self.ask(for: session), detail: about(session, "Waiting \(waited)"))
        announce(bubble, for: 15)
        reminderBubble = (bubble.id, id)
        reminders += 1
        if soundEnabled, now.timeIntervalSince(lastSound) > 1 {
            lastSound = now
            AgentSound.approval.play()
        }
    }

    func loadThread(sessionID: String) async {
        if threadID != sessionID { (thread, threadID) = ([], nil) } // not the last one's messages under this one's title
        guard let session = sessions.first(where: { $0.id == sessionID }) else { return }
        // Antigravity's steps are not read for their text: no thread.
        let messages = switch session.source {
        case .claude: await scanner.thread(for: session.url)
        case .codex: await codexScanner.thread(for: session.url)
        case .antigravity: [ChatMessage]()
        }
        guard !Task.isCancelled else { return }
        if messages != thread { thread = messages }
        if threadID != sessionID { threadID = sessionID }
    }

    // MARK: Sons

    /// Son uniquement quand une session *passe* de "travaille" à "attend quelque chose".
    /// Le premier scan (lancement de l'app) et les sessions nouvellement vues sont silencieux.
    private func notifyOnTransitions(to fresh: [AgentSession]) {
        defer { hasScanned = true }
        guard hasScanned else { return }
        clearStaleBubble(fresh)
        let previous = Dictionary(sessions.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })

        var sound: AgentSound?
        var speech: (Announcement, TimeInterval)?
        let several = Self.severalActive(fresh)
        for session in fresh {
            let before: AgentState
            if let existing = previous[session.id] {
                guard existing != session.state else { continue }
                before = existing
            } else if Date.now.timeIntervalSince(session.lastActivity) < 60,
                      session.state == .working || session.state == .needsApproval {
                before = .idle
            } else {
                continue
            }
            let title = session.title
            let agent = agentPrefix(session)
            switch (before, session.state) {
            // With Claude Code's status a request can show up between two polls of a session last seen idle.
            case (.working, .needsApproval), (.waitingReply, .needsApproval), (.idle, .needsApproval):
                sound = .approval
                // A request outranks a finished job.
                let detail = [agent, !title.isEmpty ? title : nil].compactMap { $0 }.joined(separator: " · ")
                speech = (Announcement(kind: .needsYou, line: Self.ask(for: session), detail: detail), 20)
            case (.idle, .working), (.waitingReply, .working):
                // A new turn: the mascot says something to get going; underneath, what you asked.
                if speech == nil {
                    let asked = prompt(for: session).map { "“\($0)”" }
                    speech = (Announcement(kind: .start, line: "", detail: about(session, asked)), 5)
                }
                nextChatter = Date.now.addingTimeInterval(.random(in: 35...55))
            // (From a request or from idle: the turn ended before it was seen going on again, or began and ended between two
            // polls. Replies older than 20 seconds are never news: `applySeenReplies`.)
            case (.working, .waitingReply), (.needsApproval, .waitingReply), (.idle, .waitingReply):
                onTurnEnded?(session.source)
                // "Done, but…": its last test run or build failed, an action was refused, or the API cut it short.
                let trouble = session.verdict.flatMap { $0.trouble == nil ? nil : $0 }
                sound = sound ?? (trouble == nil ? .reply : .trouble)
                if speech == nil, let trouble {
                    // Underneath: what went wrong (the bubble leads with it), then the conversation's name when several
                    // are going, else what Claude said.
                    let about = [agent, (several && !title.isEmpty) ? title : Self.gist(of: session.snippet)]
                        .compactMap { $0.flatMap { $0.isEmpty ? nil : $0 } }
                        .joined(separator: " · ")
                    speech = (Announcement(kind: .doneBut(trouble), line: Self.doneBut(trouble), detail: about), 12)
                } else if speech == nil {
                    // Underneath: agent (when multiple), conversation title (when several or no snippet), and summary gist.
                    let gist = Self.gist(of: session.snippet)
                    let detail = [
                        agent,
                        (!title.isEmpty && (several || session.snippet.isEmpty)) ? title : nil,
                        gist.isEmpty ? nil : gist,
                    ].compactMap { $0 }.joined(separator: " · ")
                    speech = (Announcement(kind: .done, line: "", detail: detail), 10)
                }
            default: break
            }
        }
        // A limit warning stays up over a new turn's hello (that turn is what will use the rest).
        if let speech, !(speech.0.kind == .start && announcement?.kind.isLimit == true) { announce(speech.0, for: speech.1) }
        guard soundEnabled else { return }
        #if DEBUG
        if muted { return }
        #endif
        if let sound, Date.now.timeIntervalSince(lastSound) > 1 {
            lastSound = .now
            sound.play()
        }
    }
}

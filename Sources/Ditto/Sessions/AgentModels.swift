import Foundation

/// Ce dont un agent a "besoin" de toi. L'ordre sert de priorité : le plus haut gagne dans le notch.
enum AgentState: Int, Comparable {
    case idle            // rien à signaler
    case working         // l'agent réfléchit / exécute des outils
    case waitingReply    // l'agent a répondu, il attend ton message
    case needsApproval   // autorisation d'outil, question ou plan à valider

    static func < (a: AgentState, b: AgentState) -> Bool { a.rawValue < b.rawValue }
}

/// What a running Claude Code says of its conversation, in its status file (~/.claude/sessions/<pid>.json).
enum LiveStatus: String {
    case busy       // a turn under way, or its agents at work
    case idle       // nothing going on (also "shell": a background shell task still running)
    case waiting    // a request on screen (permission, question, sandbox…): see `AgentSession.waitingFor`
}

/// The coding agent a session belongs to.
enum AgentSource: String {
    case claude, codex, antigravity

    /// Its name, as the mascot's lines and the panel say it.
    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }
}

/// Which agents Ditto follows (Settings → Agents, any of them, at least one): their sessions in the notch, their
/// limits in the panel.
struct AgentChoice: Equatable {
    var claude: Bool
    var codex: Bool
    var antigravity = false

    static let both = AgentChoice(claude: true, codex: true)
    static let claudeOnly = AgentChoice(claude: true, codex: false)
    static let codexOnly = AgentChoice(claude: false, codex: true)

    /// Following Claude Code alone.
    var onlyClaude: Bool { claude && !codex && !antigravity }
    /// How many are followed: with more than one, their sessions go in one list, most recent first.
    var count: Int { [claude, codex, antigravity].filter { $0 }.count }

    /// Stored as "claude,codex,antigravity"; the single choices of before ("claude", "codex", "both") still read.
    init?(rawValue: String) {
        let words = Set(rawValue.split(separator: ",").map(String.init))
        claude = words.contains("claude") || words.contains("both")
        codex = words.contains("codex") || words.contains("both")
        antigravity = words.contains("antigravity")
        guard count > 0 else { return nil }
    }

    init(claude: Bool, codex: Bool, antigravity: Bool = false) {
        self.claude = claude
        self.codex = codex
        self.antigravity = antigravity
    }

    var rawValue: String {
        [claude ? "claude" : nil, codex ? "codex" : nil, antigravity ? "antigravity" : nil].compactMap { $0 }.joined(separator: ",")
    }

    /// Not chosen yet: whichever is installed (Claude when none is).
    static var installed: AgentChoice {
        let fm = FileManager.default
        let claude = ClaudePaths.projectRoots.contains { fm.fileExists(atPath: $0.path) }
        let choice = AgentChoice(claude: claude, codex: CodexPaths.isInstalled, antigravity: AntigravityPaths.isInstalled)
        return choice.count > 0 ? choice : AgentChoice(claude: true, codex: false)
    }
}

struct AgentSession: Identifiable, Equatable {
    let id: String              // = nom du fichier transcript (sessionId)
    let url: URL
    var title: String
    var project: String
    var lastActivity: Date
    var state: AgentState
    var pendingTool: String?
    var snippet: String         // dernier message de l'agent, une ligne
    /// When the current turn began, whoever started it (you, or background work reporting back), from the
    /// transcript; nil when not found nearby.
    var turnStart: Date? = nil
    /// When the whole task began: your newest prompt. Agents reporting back and messages from other sessions start
    /// turns of their own but belong to it, as does a compaction summary. nil when the transcript has none.
    var taskStart: Date? = nil
    /// The prompt that started it, on one line.
    var prompt: String? = nil
    /// Its sub-agents still at work (background agents, workflow agents, Agent calls), from
    /// `<session>/subagents/`. 0 when none.
    var runningAgents: Int = 0
    /// Working only because of those agents: the conversation itself has ended its turn (or gone quiet) and waits
    /// for them. Clawd then shows his mini helpers.
    var waitingOnAgents: Bool = false
    /// Last write to the conversation itself (`lastActivity` also counts its agents' writes): ages of a reply or a
    /// request, and which conversation is "the" working one, go by this.
    var ownActivity: Date? = nil
    /// How its last turn ended (`TurnJudge`), once it has: nil while it works or when nothing was found.
    var verdict: TurnVerdict? = nil

    // MARK: Claude Code's status file

    /// Claude Code's own word on it while its process runs (`LiveStatusFiles`); nil without one (no process, an older
    /// Claude Code): the state then comes from the transcript alone.
    var liveStatus: LiveStatus? = nil
    /// Why it waits on you, in Claude Code's words, when `liveStatus` is waiting: "permission prompt",
    /// "input needed", "sandbox request", "worker request", "goal proposal" or "dialog open".
    var waitingFor: String? = nil
    /// When Claude Code's status last changed (`statusUpdatedAt`).
    var statusSince: Date? = nil
    /// Which agent runs it: Claude Code (`SessionScanner`) or Codex (`CodexScanner`).
    var source: AgentSource = .claude
    /// Where it runs, for a click to bring it up (`SessionOpener`); nil when not known.
    var host: SessionHost? = nil

    /// Since when it has been waiting on you: Claude Code's own stamp when it says so, else the conversation's last write.
    var askedAt: Date { (liveStatus == .waiting ? statusSince : nil) ?? ownActivity ?? lastActivity }

    /// Counts in the notch: written in the last 30 minutes, or Claude Code says it is busy or waiting on you (a long
    /// command, or a request left alone, writes nothing).
    var isRecent: Bool {
        Date.now.timeIntervalSince(lastActivity) < 30 * 60 || liveStatus == .busy || liveStatus == .waiting
    }
}

struct ChatMessage: Identifiable, Equatable {
    let id: Int
    let isUser: Bool
    let text: String
}

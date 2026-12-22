import AppKit
import Darwin

/// Where a Claude Code conversation runs, from its status file (`LiveStatusFiles`).
struct SessionHost: Equatable {
    /// Its process, while it runs.
    var pid: Int32?
    /// The Claude app's own id for it ("local_<uuid>"), when it runs in the app's Code tab.
    var appSession: String?
}

/// A click on a task brings up where it runs:
/// - in the Claude app's Code tab: that very session (`claude://code/continue?session=…`, the link of the app's own Dock
///   menu: it shows the session, and starts nothing);
/// - in a terminal or an editor: the app its process runs in, whichever it is (its window, not the exact tab: that
///   would take the permission to control the terminal);
/// - in Anthropic's cloud: its page on claude.ai;
/// - Antigravity's: Antigravity; Codex's: the terminal its command line runs in, else its app.
/// Nothing is sent to any of them, and no permission is needed.
enum SessionOpener {
    enum Place: Equatable {
        /// A link, opened in `app` (nil: the default browser).
        case link(URL, app: URL?)
        /// An app, brought to the front.
        case app(URL)
    }

    private static let claudeApp = "com.anthropic.claudefordesktop"
    private static let antigravityApp = "com.google.antigravity"
    private static let codexApp = "com.openai.codex"

    /// Whether a click has somewhere to go, for the arrow beside a task. Cheap: asked at every redraw.
    static func canOpen(_ session: AgentSession) -> Bool {
        if isCloud(session) { return true }
        switch session.source {
        case .claude: return session.host?.appSession != nil || session.host?.pid.flatMap { owner(of: $0) } != nil
        case .codex: return session.isRecent
        case .antigravity: return session.isRecent && hasAntigravity
        }
    }

    /// Looked up once: `canOpen` is asked at every redraw.
    private static let hasAntigravity = installed(antigravityApp) != nil

    static func place(of session: AgentSession) -> Place? {
        if isCloud(session) { return .link(session.url, app: nil) }
        switch session.source {
        case .claude:
            if let link = session.host?.appSession.flatMap(claudeLink), let app = installed(claudeApp) { return .link(link, app: app) }
            return session.host?.pid.flatMap { owner(of: $0) }.map(Place.app)
        case .antigravity:
            return installed(antigravityApp).map(Place.app)
        case .codex:
            // Its rollout doesn't name its process: the `codex` working in the same folder.
            let terminal = processes().lazy.filter { $0.name == "codex" && folder(of: $0.pid)?.lastPathComponent == session.project }
                .compactMap { owner(of: $0.pid) }.first
            return (terminal ?? installed(codexApp)).map(Place.app)
        }
    }

    #if DEBUG
    /// The self-tests' stand-in for the real thing: told of the session, says whether it opened.
    @MainActor static var testOpen: ((AgentSession) -> Bool)?
    #endif

    /// Brings it up. false: it runs nowhere any more (or somewhere without a window of its own, a remote shell).
    @MainActor static func open(_ session: AgentSession) -> Bool {
        #if DEBUG
        if let testOpen { return testOpen(session) }
        #endif
        guard let place = place(of: session) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let done: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { app, error in
            let line = error.map { "failed, \($0.localizedDescription)" } ?? app?.bundleIdentifier ?? "ok"
            Task { @MainActor in UsageModel.diag("task opened: \(line)") }
        }
        switch place {
        case .link(let url, let app?): NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration, completionHandler: done)
        case .link(let url, nil): NSWorkspace.shared.open(url, configuration: configuration, completionHandler: done)
        case .app(let app): NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: done)
        }
        return true
    }

    private static func isCloud(_ session: AgentSession) -> Bool { session.id.hasPrefix("cloud-") }

    private static func installed(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    /// The Claude app's link to one of its sessions; nil for anything that isn't one of its ids (the status file is
    /// text that another program wrote: it doesn't get to make up a link).
    static func claudeLink(_ id: String) -> URL? {
        guard id.hasPrefix("local_"), UUID(uuidString: String(id.dropFirst("local_".count))) != nil else { return nil }
        return URL(string: "claude://code/continue?session=\(id)")
    }

    // MARK: Processes

    struct Process {
        let pid, parent: Int32
        let name: String
    }

    /// The app on screen a process runs in: the nearest of its ancestors that has a Dock icon (claude ‹ zsh ‹ login ‹
    /// Terminal; claude ‹ zsh ‹ Code Helper ‹ Code).
    static func owner(of pid: Int32, process: (Int32) -> Process? = process, app: (Int32) -> URL? = dockApp) -> URL? {
        var current = pid
        // (A chain is a handful long; the count only guards against a loop.)
        for _ in 0..<24 {
            guard current > 1, let info = process(current) else { return nil }
            if let app = app(current) { return app }
            // iTerm2 keeps its shells in a server that outlives it, and so has no parent any more.
            if info.name.hasPrefix("iTermServer") { return installed("com.googlecode.iterm2") }
            current = info.parent
        }
        return nil
    }

    private static func dockApp(_ pid: Int32) -> URL? {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { return nil }
        return app.bundleURL
    }

    private static func process(_ pid: Int32) -> Process? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return Process(info)
    }

    private static func processes() -> [Process] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size += size / 4 // processes started in between
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 3, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).map(Process.init)
    }

    /// The folder a process works in; nil for someone else's process.
    private static func folder(of pid: Int32) -> URL? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }
}

private extension SessionOpener.Process {
    init(_ info: kinfo_proc) {
        pid = info.kp_proc.p_pid
        parent = info.kp_eproc.e_ppid
        name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// The Claude app's id of each conversation seen running in it (`clawdio.appSessions`): it still opens there once its
/// process has ended, when no status file says so any more.
struct AppSessionLog {
    private(set) var known: [String: String]
    private let defaults: UserDefaults?
    private static let key = "clawdio.appSessions"

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        known = defaults?.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    /// Notes the ones running in the app, and fills in the ones that did.
    mutating func apply(to sessions: [AgentSession]) -> [AgentSession] {
        var next = known
        let filled = sessions.map { session in
            guard session.source == .claude else { return session }
            var session = session
            if let app = session.host?.appSession {
                next[session.id] = app
            } else if session.host == nil, let app = known[session.id] {
                session.host = SessionHost(appSession: app)
            }
            return session
        }
        if next != known {
            // The list only goes back so far: what has left it can go once there are many.
            if next.count > 200 {
                let listed = Set(sessions.map(\.id))
                next = next.filter { listed.contains($0.key) }
            }
            known = next
            defaults?.set(next, forKey: Self.key)
        }
        return filled
    }
}

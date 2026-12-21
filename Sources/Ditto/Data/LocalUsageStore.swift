import Foundation
import Observation

/// Stats tokens / coût / modèles calculées depuis les logs locaux de Claude Code — and, when followed (Settings → Agents),
/// Codex's rollouts and Antigravity's conversations (`AgentUsage.swift`).
@MainActor @Observable
final class LocalUsageStore {
    private(set) var stats: UsageStats?
    private(set) var isLoading = false

    @ObservationIgnored private let scanner = LogScanner(cacheFile: LogScanner.defaultCacheFile)
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Asked for during a read (other agents chosen, cloud figures in): read again right after it.
    @ObservationIgnored private var again = false
    /// 60 s en fond (les chiffres ne sont visibles que popup ouvert, et l'ouverture force un refresh),
    /// 20 s tant que le popup est ouvert.
    @ObservationIgnored var interval: Duration = .seconds(60)
    /// Whose token use counts (Settings → Agents, set by `NotchController`): a change reads again at once.
    @ObservationIgnored var agents = AgentChoice(claude: true, codex: false) {
        didSet { if agents != oldValue { Task { await refresh() } } }
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: self?.interval ?? .seconds(60))
            }
        }
    }

#if DEBUG
    /// Données d'exemple pour les captures du README (voir `DemoData`). Debug uniquement.
    func setDemo(_ stats: UsageStats) { self.stats = stats }
#endif

    func refresh() async {
        guard !isLoading else { again = true; return }
        isLoading = true
        defer { isLoading = false }
        repeat {
            again = false
            await read()
        } while again
    }

    private func read() async {
        if Probe.isOff("logscan") { return }
        let agents = agents
        // Claude Code sessions in Anthropic's cloud (`CloudUsage`): what has been read so far now, the rest fetched
        // alongside (never holding up the local figures), then counted again if it brought anything.
        let cutoff = LogScanner.cutoff(days: 30, now: .now)
        let cloud = agents.claude ? await CloudUsage.shared.records(since: cutoff) : ([], [:])
        let fresh = await Probe.time("logscan") { await scanner.scan(agents: agents, extra: cloud) }
        if fresh != stats { stats = fresh } // évite de relancer les animations pour rien
        if agents.claude {
            let maxAge: TimeInterval = interval < .seconds(60) ? 60 : 300 // panel open: fresher
            Task { [weak self] in
                if await CloudUsage.shared.refreshIfDue(cutoff: cutoff, maxAge: maxAge) { await self?.refresh() }
            }
        }
    }
}

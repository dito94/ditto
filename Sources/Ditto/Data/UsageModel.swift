import Foundation
import Network
import Observation

struct UsageRow: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    let percent: Double
    let resetsAt: Date?
    /// The usage API's own verdict on this limit, when it gives one (see `LimitLevel(severity:)`).
    var severity: String? = nil

    /// As it stands at `now`: a window that has reset since the reading has nothing used in it, and no known end.
    func current(at now: Date) -> UsageRow {
        guard let end = resetsAt, end <= now else { return self }
        return UsageRow(id: id, title: title, percent: 0, resetsAt: nil)
    }
}

struct UsageSnapshot: Equatable, Codable {
    let rows: [UsageRow]
    let plan: String?
    let fetchedAt: Date

    var session: UsageRow? { rows.first { $0.id == "session" } }
    var weekly: UsageRow? { rows.first { $0.id == "weekly" } }
    var fable: UsageRow? { rows.first { $0.id == "fable" } }

    /// The Opus and Sonnet 7-day windows: the Team plan has none, so they are never shown, whichever source reports
    /// them. (The overall 7-day limit was hidden too from 2026-10-13; it came back on the plan on 2026-11-04 and shows
    /// again.) Every snapshot (live, fallbacks, disk cache) is built through `init(rows:)`.
    static let hiddenRows: Set<String> = ["opus", "sonnet"]

    init(rows: [UsageRow], plan: String?, fetchedAt: Date) {
        self.rows = rows.filter { !Self.hiddenRows.contains($0.id) }
        self.plan = plan
        self.fetchedAt = fetchedAt
    }

    init(response: UsageResponse, plan: String?, fetchedAt: Date = .now) {
        var rows: [UsageRow] = []
        if let window = response.fiveHour, let percent = window.utilization {
            rows.append(UsageRow(id: "session", title: "Session", percent: percent, resetsAt: window.resetsAt,
                                 severity: window.severity ?? response.sessionLimit?.severity))
        }
        // The overall 7-day limit (`seven_day`; its severity also in `limits` as `weekly_all`).
        if let window = response.sevenDay, let percent = window.utilization {
            rows.append(UsageRow(id: "weekly", title: "Weekly", percent: percent, resetsAt: window.resetsAt,
                                 severity: window.severity ?? response.weeklyLimit?.severity))
        }
        // Team plans: Fable has its own weekly limit (only the usage API reports it, not the fallbacks).
        if let fable = response.modelLimit("Fable"), let percent = fable.percent {
            rows.append(UsageRow(id: "fable", title: "Fable", percent: percent, resetsAt: fable.resetsAt, severity: fable.severity))
        }
        self.init(rows: rows, plan: plan, fetchedAt: fetchedAt)
    }

    /// Rows only some sources report (Fable: the usage API alone) carried over from `older` while their window is
    /// still running, so a fallback reading doesn't blank them.
    func keepingRows(from older: UsageSnapshot?) -> UsageSnapshot {
        guard let older else { return self }
        let missing = older.rows.filter { row in
            !rows.contains { $0.id == row.id } && (row.resetsAt.map { $0 > .now } ?? false)
        }
        return missing.isEmpty ? self : UsageSnapshot(rows: rows + missing, plan: plan ?? older.plan, fetchedAt: fetchedAt)
    }

    /// A local copy, completed with what it doesn't say but the reading before it did: the desktop app's samples name
    /// neither the windows' ends nor the plan. A window still running (and not used less than before: the same one)
    /// keeps its end, so its countdown, the pace and the limit alerts carry on until the next live reading.
    func completed(from older: UsageSnapshot?, now: Date = .now) -> UsageSnapshot {
        guard let older else { return self }
        let filled = rows.map { row in
            guard row.resetsAt == nil, let known = older.rows.first(where: { $0.id == row.id }),
                  let end = known.resetsAt, end > now, row.percent >= known.percent - 1 else { return row }
            return UsageRow(id: row.id, title: row.title, percent: row.percent, resetsAt: end, severity: row.severity ?? known.severity)
        }
        return UsageSnapshot(rows: filled, plan: plan ?? older.plan, fetchedAt: fetchedAt).keepingRows(from: older)
    }

    /// Source for the Claude desktop app: it samples plan usage into
    /// ~/Library/Application Support/Claude/plan-usage-history.json (`fh` = 5h %, `sd` = 7d %).
    static func fromDesktopApp() -> UsageSnapshot? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        guard
            let data = try? Data(contentsOf: url),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let samples = root["samples"] as? [[String: Any]],
            let last = samples.max(by: { (($0["t"] as? NSNumber)?.doubleValue ?? 0) < (($1["t"] as? NSNumber)?.doubleValue ?? 0) }),
            let millis = (last["t"] as? NSNumber)?.doubleValue,
            let usage = last["u"] as? [String: Any]
        else { return nil }
        let sampledAt = Date(timeIntervalSince1970: millis / 1000)
        let age = Date.now.timeIntervalSince(sampledAt)
        var rows: [UsageRow] = []
        // A 5h sample older than 5h describes a window that has already reset.
        if age < 5 * 3600, let fh = (usage["fh"] as? NSNumber)?.doubleValue {
            rows.append(UsageRow(id: "session", title: "Session", percent: fh, resetsAt: nil))
        }
        if age < 7 * 86400, let sd = (usage["sd"] as? NSNumber)?.doubleValue {
            rows.append(UsageRow(id: "weekly", title: "Weekly", percent: sd, resetsAt: nil))
        }
        return rows.isEmpty ? nil : UsageSnapshot(rows: rows, plan: nil, fetchedAt: sampledAt)
    }

    /// Fallback source: `rate_limits` saved by the Claude Code status line script
    /// (~/.claude/clawdio-rate-limits.json). Ignored when older than 6 hours.
    static func fromStatusLine() -> UsageSnapshot? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/clawdio-rate-limits.json")
        guard
            let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
            Date.now.timeIntervalSince(modified) < 6 * 3600,
            let data = try? Data(contentsOf: url),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let rows: [UsageRow] = [("session", "Session", "five_hour"), ("weekly", "Weekly", "seven_day")].compactMap { id, title, key in
            guard let window = root[key] as? [String: Any],
                  let percent = (window["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            let resets = (window["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            if let resets, resets < .now { return nil } // window already reset
            return UsageRow(id: id, title: title, percent: percent, resetsAt: resets)
        }
        return rows.isEmpty ? nil : UsageSnapshot(rows: rows, plan: nil, fetchedAt: modified)
    }
}

@MainActor @Observable
final class UsageModel {
    private(set) var snapshot: UsageSnapshot?
    private(set) var error: UsageError?
    private(set) var isRefreshing = false

    /// Appelé quand le nombre de lignes peut avoir changé (→ le panel doit se redimensionner).
    @ObservationIgnored var onLayoutChange: (() -> Void)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastAttempt = Date.distantPast
    @ObservationIgnored private var rateLimitStreak = 0

    /// Prochaine tentative autorisée après une erreur (nil = pas de recul en cours).
    private(set) var retryAt: Date?

    /// Claude Code is signed out, or its sign-in has ended: "Sign in" in the panel (one click, then your browser).
    private(set) var needsSignIn = false
    /// A sign-in started from Clawdio is waiting for you in the browser.
    private(set) var isSigningIn = false
    /// End of Claude Code's current sign-in (about 30 days after signing in), when Claude Code states it.
    private(set) var signInExpiresAt: Date?

    /// Whole days left before the sign-in ends — only once that is 3 days away or less, and only when no year
    /// pass stands behind it (with a pass, the sign-in ending changes nothing you need to act on).
    var signInDaysLeft: Int? {
        guard yearPassExpiresAt == nil, let end = signInExpiresAt, end > .now, end.timeIntervalSinceNow < 3 * 86400 else { return nil }
        return Int(end.timeIntervalSinceNow / 86400)
    }

    /// End of Clawdio's year-long pass (see `YearPass`); nil = none set up.
    private(set) var yearPassExpiresAt: Date?
    /// A pass is being created: Claude Code is waiting for you in the browser.
    private(set) var isCreatingPass = false
    /// The numbers currently come through the year pass (Claude Code's own sign-in has ended).
    private(set) var usingPass = false

    /// The year pass doesn't (or may not) belong to the account Claude Code uses: what to tell you, else nil.
    /// While set, the pass is not used — another account's numbers would be wrong numbers.
    private(set) var passAccountIssue: String?
    @ObservationIgnored private var nextAccountCheck = Date.distantPast

    /// Compares the pass's account with Claude Code's (every 10 minutes: you may sign in to another account).
    private func checkPassAccount(force: Bool = false) async {
        guard force || Date.now >= nextAccountCheck else { return }
        nextAccountCheck = Date.now.addingTimeInterval(600)
        guard yearPassExpiresAt != nil else { passAccountIssue = nil; return }
        let (current, made) = await Task.detached { (ClaudeAccount.current(), YearPass.account) }.value
        let issue: String?
        if let current, let made {
            issue = made.sameAccount(as: current) ? nil : "Made for \(made.label), but Claude Code uses \(current.label) — renew it"
        } else if let current {
            issue = "Not linked to an account yet — renew it for \(current.label)"
        } else {
            issue = nil // Claude Code's account unknown: nothing to compare with
        }
        if issue != passAccountIssue, let issue { Self.diag("year pass: \(issue)") }
        passAccountIssue = issue
    }

    /// Whole days left on the year pass — only in its last two weeks.
    var passDaysLeft: Int? {
        guard let end = yearPassExpiresAt, end > .now, end.timeIntervalSinceNow < 14 * 86400 else { return nil }
        return Int(end.timeIntervalSinceNow / 86400)
    }

    init() {
        snapshot = Self.loadCached()
        // Valeurs récentes déjà en cache : pas de requête immédiate au lancement (évite de marteler l'API).
        nextLive = (snapshot?.fetchedAt ?? .distantPast).addingTimeInterval(45)
    }

#if DEBUG
    /// Données d'exemple pour les captures du README (voir `DemoData`). Debug uniquement.
    func setDemo(_ snapshot: UsageSnapshot) {
        self.snapshot = snapshot
        error = nil
        retryAt = nil
    }

    /// Pace forecast for the `--snapshot` captures (CLAWDIO_PACE=out|lasts). Debug uniquement.
    func setDemoPace(_ pace: PaceForecast?) { self.pace = pace }

    /// Sign-in states for the `--snapshot` captures (CLAWDIO_SIGNIN=out|soon). Debug uniquement.
    func setDemoSignIn(needed: Bool, ends: Date?) {
        needsSignIn = needed
        signInExpiresAt = ends
    }
#endif

    // MARK: Cache disque : les dernières valeurs survivent aux 429 et aux relancements

    private static let cacheKey = "clawdio.lastUsageSnapshot"

    private static func loadCached() -> UsageSnapshot? {
        guard
            let data = UserDefaults.standard.data(forKey: cacheKey),
            var cached = try? JSONDecoder().decode(UsageSnapshot.self, from: data),
            Date.now.timeIntervalSince(cached.fetchedAt) < 12 * 3600
        else { return nil }
        // Une fenêtre déjà réinitialisée n'a plus de sens : on ne garde que celles encore en cours.
        let live = cached.rows.filter { $0.resetsAt.map { $0 > .now } ?? true }
        guard !live.isEmpty else { return nil }
        cached = UsageSnapshot(rows: live, plan: cached.plan, fetchedAt: cached.fetchedAt)
        return cached
    }

    private func saveCache() {
        guard let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
    }

    var isRateLimited: Bool {
        if case .rateLimited = error { return true }
        return false
    }

    /// Message complet pour l'utilisateur. Un 429 ne veut PAS dire que sa limite Claude est atteinte :
    /// c'est l'API de consultation du quota qui refuse trop de requêtes.
    func statusMessage(_ t: Strings) -> String? {
        guard let error else { return nil }
        switch error {
        case .rateLimited:
            return t(.rateLimitedFull, retryAt.map(t.time) ?? t(.retrySoon))
        default:
            return error.message(t)
        }
    }

    /// Nombre de lignes visibles dans la vue étendue (1 = message d'état).
    var rowCount: Int { max(quotaPairs.count + antigravityGroups.count, 1) }

    // MARK: Codex, Antigravity and which agents' limits show

    /// Which agents' limits the panel shows (Settings → Agents). With Claude not followed, its usage isn't asked for.
    private(set) var showClaude = true
    private(set) var showCodex = false
    private(set) var showAntigravity = false
    /// Codex's plan limits, the newest reading of each (`noteCodex`, from its rollouts); kept across launches.
    private(set) var codexReadings: [CodexLimitReading] = CodexLimits.load()
    /// Antigravity's remaining quota (`agy usage --json`), kept across launches.
    private(set) var antigravityReading: AntigravityQuotaReading? = AntigravityLimits.load()

    /// Claude's rows when Claude is followed; a window that has reset since the reading shows 0 % and no reset time, like
    /// Codex's and Gemini's (offline, signed out or rate-limited, the last reading can be of a window long over).
    var claudeRows: [UsageRow] {
        _ = windowsOver
        return showClaude ? (snapshot?.rows ?? []).map { $0.current(at: .now) } : []
    }

    /// How many windows have reset since their reading, as of the last refresh: what shows them is drawn again.
    private var windowsOver = 0

    /// The panel's limit rows: Claude's, then Codex's.
    var rows: [UsageRow] { claudeRows + codexRows }

    /// The ones on show, in the panel and on the hover card: all but Fable's own weekly limit, which has no partner and
    /// left the grid uneven. It is still read, and still announced at 80 % and 95 %.
    var shownRows: [UsageRow] { rows.filter { $0.id != "fable" } }

    /// Claude's and Codex's rows grouped in pairs of 2 (without mixing Claude and Codex on the same row).
    var quotaPairs: [[UsageRow]] {
        Self.chunked(shownRows.filter { !CodexLimits.isCodex(rowID: $0.id) }, size: 2) + Self.chunked(codexRows, size: 2)
    }

    private static func chunked<T>(_ items: [T], size: Int) -> [[T]] {
        stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }

    /// Codex's rows (`CodexLimits.rows`), when Codex is followed.
    var codexRows: [UsageRow] { showCodex ? CodexLimits.rows(codexReadings) : [] }

    /// Antigravity's quota groups (`AntigravityLimits.resolvedGroups`), when Antigravity is followed.
    var antigravityGroups: [AntigravityQuotaReading.Group] {
        showAntigravity ? AntigravityLimits.resolvedGroups(antigravityReading) : []
    }

    /// Antigravity's primary Gemini rows for optional Settings → Notch bar selection.
    var antigravityNotchRows: [UsageRow] {
        showAntigravity ? AntigravityLimits.notchRows(antigravityReading) : []
    }

    /// When the reading behind a Codex row was taken.
    func codexReadAt(_ rowID: String) -> Date? {
        codexReadings.first { rowID.hasPrefix(CodexLimits.rowPrefix + $0.limitId + "/") }?.readAt
    }

    func setAgents(_ choice: AgentChoice) {
        let before = rowCount
        showClaude = choice.claude
        showCodex = choice.codex
        showAntigravity = choice.antigravity
        if rowCount != before { onLayoutChange?() }
        if showAntigravity && (antigravityReading == nil || Date.now.timeIntervalSince(antigravityReading!.readAt) > 300) {
            Task { await refreshAntigravity() }
        }
    }

    /// Antigravity's own quota (`agy usage --json`): when the next reading is due, and one is under way.
    @ObservationIgnored private var nextAntigravityRead = Date.distantPast
    @ObservationIgnored private var antigravityReadingInFlight = false
    @ObservationIgnored private var lastAntigravityRead = Date.distantPast

    func refreshAntigravity(ifOlderThan age: TimeInterval? = nil, force: Bool = false) async {
        guard showAntigravity, !antigravityReadingInFlight else { return }
        if !force {
            if let age {
                guard Date.now.timeIntervalSince(lastAntigravityRead) > age else { return }
            } else {
                guard Date.now >= nextAntigravityRead else { return }
            }
        }
        antigravityReadingInFlight = true
        defer { antigravityReadingInFlight = false }
        switch await AntigravityLimits.readLimits() {
        case .reading(let reading):
            let before = rowCount
            lastAntigravityRead = .now
            nextAntigravityRead = Date.now.addingTimeInterval(300)
            antigravityReading = reading
            AntigravityLimits.save(reading)
            let resolved = AntigravityLimits.resolvedGroups(reading)
            let summary = resolved.map { group in
                let parts = group.buckets.map { "\(AntigravityLimits.shortWindowLabel($0.window)) \(Int($0.usedPercent.rounded()))%" }
                return "\(group.shortName) " + parts.joined(separator: ", ")
            }.joined(separator: "; ")
            noteAntigravity(summary)
            if rowCount != before { onLayoutChange?() }
        case .noCLI:
            nextAntigravityRead = Date.now.addingTimeInterval(1800)
        case .failed(let why):
            noteAntigravity(why)
            nextAntigravityRead = Date.now.addingTimeInterval(300)
        }
    }

    @ObservationIgnored private var lastAntigravityNote = ""

    /// Logged when it changes only: a reading every 5 minutes would push everything else out of a 256 KB log.
    private func noteAntigravity(_ note: String) {
        guard note != lastAntigravityNote else { return }
        lastAntigravityNote = note
        Self.diag("antigravity limits: \(note)")
    }

    /// Codex's own figures (`CodexAppServer`): when the next reading is due, and one is under way.
    @ObservationIgnored private var nextCodexRead = Date.distantPast
    @ObservationIgnored private var codexReading = false
    @ObservationIgnored private var lastCodexRead = Date.distantPast

    /// Asks Codex for its plan limits right now (`CodexAppServer`): every 5 minutes while Codex is followed (from
    /// `refresh`), at launch and after a wake-up; when the panel opens, if the last reading is over a minute old. The
    /// rollouts' readings still come in after each Codex turn here; the newest wins (`noteCodex`).
    func refreshCodex(ifOlderThan age: TimeInterval? = nil) async {
        guard showCodex, !codexReading else { return }
        if let age { guard Date.now.timeIntervalSince(lastCodexRead) > age else { return } } else { guard Date.now >= nextCodexRead else { return } }
        codexReading = true
        defer { codexReading = false }
        switch await CodexAppServer.readLimits() {
        case .readings(let readings) where !readings.isEmpty:
            lastCodexRead = .now
            nextCodexRead = Date.now.addingTimeInterval(300)
            noteCodex(readings)
        case .noCLI:
            nextCodexRead = Date.now.addingTimeInterval(1800)
        case .readings:
            Self.diag("codex limits: Codex reported none")
            nextCodexRead = Date.now.addingTimeInterval(600)
        case .failed(let why):
            Self.diag("codex limits: \(why)")
            nextCodexRead = Date.now.addingTimeInterval(600)
        }
    }

    /// New readings from Codex's rollouts (`SessionStore` passes them on after each scan) or from Codex itself
    /// (`refreshCodex`).
    func noteCodex(_ readings: [CodexLimitReading]) {
        let merged = CodexLimits.merge(codexReadings, readings)
        guard merged != codexReadings else { return }
        let before = rowCount
        codexReadings = merged
        CodexLimits.save(merged)
        let summary = merged.map { reading in
            "\(reading.limitId) " + reading.windows.map { "\($0.minutes) min \(Int($0.usedPercent.rounded()))%" }.joined(separator: ", ")
        }.joined(separator: "; ")
        Self.diag("codex limits: \(summary)")
        if rowCount != before { onLayoutChange?() }
    }

    /// A limit bar in the notch: its row (nil = no number yet), its 25 pt label, and whether it is Codex's / Antigravity's.
    struct NotchBar: Equatable {
        /// Which bar: "session" (Claude 5h), "weekly" (Claude 7d), a Codex row id, or an Antigravity row id.
        var id = ""
        let row: UsageRow?
        let label: String
        let codex: Bool
        var antigravity = false
        var remaining = false
    }

    /// The bars chosen in Settings → Notch bar: one or two ids, comma-separated ("session,weekly"; one id as before).
    static func notchBarIDs(_ choice: String) -> [String] {
        choice.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The bars the notch shows (Settings → Notch bar): the one or two chosen that this Mac can show — Claude's 5 hours,
    /// its 7 days, Codex's windows, in that order; with one chosen and both agents followed, the other agent's under it
    /// (Claude's 5 hours, or Codex's shortest window); nothing usable chosen: Claude's 5 hours, else Codex's first.
    func notchBars(choice: String) -> [NotchBar] {
        let chosen = chosenNotchBars(choice)
        return chosen.count == 2 ? chosen : defaultNotchBars(chosen.first)
    }

    /// Two bars chosen and both can show: the notch keeps both rows to them (the task timer then only in the hover card).
    func notchBarsArePair(choice: String) -> Bool { chosenNotchBars(choice).count == 2 }

    /// The notch's rings (Settings → Limits → Rings): one per agent followed, Claude first, each with its shortest
    /// window and its longest: `lead` says which of the two is the outer ring, the other goes inside. An agent with no
    /// reading yet keeps its ring, empty. A Codex model's own limit stays in the panel, like Claude's Fable one.
    func notchRings(lead: RingLead) -> [NotchRing] {
        func ring(_ agent: AgentSource, _ windows: [NotchRing.Window]) -> NotchRing {
            guard let short = windows.first else { return NotchRing(agent: agent, main: .init(label: "–", percent: nil)) }
            guard windows.count > 1, let long = windows.last else { return NotchRing(agent: agent, main: short) }
            return lead == .short ? NotchRing(agent: agent, main: short, other: long) : NotchRing(agent: agent, main: long, other: short)
        }
        var rings: [NotchRing] = []
        if showClaude {
            // Without a reading: the 5-hour ring, empty (not every plan has a weekly limit).
            let rows = claudeRows
            let week = rows.first { $0.id == "weekly" }.map { NotchRing.Window(label: "7d", percent: $0.percent) }
            rings.append(ring(.claude, [.init(label: "5h", percent: rows.first { $0.id == "session" }?.percent)] + [week].compactMap { $0 }))
        }
        if showCodex {
            let plan = codexRows.filter { $0.id.hasPrefix(CodexLimits.rowPrefix + "codex/") }
            rings.append(ring(.codex, (plan.isEmpty ? Array(codexRows.prefix(1)) : plan).map { .init(label: CodexLimits.shortLabel(ofRow: $0.id), percent: $0.percent) }))
        }
        if showAntigravity {
            rings.append(ring(.antigravity, antigravityNotchRows.map { .init(label: AntigravityLimits.shortWindowLabel($0.title), percent: $0.percent) }))
        }
        return rings
    }

    private func claudeBar(_ id: String) -> NotchBar {
        NotchBar(id: id, row: claudeRows.first { $0.id == id }, label: id == "weekly" ? "7d" : "5h", codex: false)
    }

    private func codexBar(_ row: UsageRow) -> NotchBar {
        NotchBar(id: row.id, row: row, label: CodexLimits.shortLabel(ofRow: row.id), codex: true)
    }

    private func antigravityBar(_ row: UsageRow) -> NotchBar {
        let short = AntigravityLimits.shortWindowLabel(row.title)
        return NotchBar(id: row.id, row: row, label: "G\(short)", codex: false, antigravity: true, remaining: false)
    }

    private func chosenNotchBars(_ choice: String) -> [NotchBar] {
        let ids = Self.notchBarIDs(choice)
        var chosen: [NotchBar] = []
        if showClaude { chosen += ["session", "weekly"].filter(ids.contains).map(claudeBar) }
        if showCodex { chosen += codexRows.filter { ids.contains($0.id) }.map(codexBar) }
        if showAntigravity { chosen += antigravityNotchRows.filter { ids.contains($0.id) }.map(antigravityBar) }
        return Array(chosen.prefix(2))
    }

    private func defaultNotchBars(_ chosen: NotchBar?) -> [NotchBar] {
        let claude = claudeBar("session")
        let codex = codexRows.first.map(codexBar) ?? NotchBar(id: "cx", row: nil, label: "cx", codex: true)
        let ag = antigravityNotchRows.first.map(antigravityBar)
            ?? NotchBar(id: "ag", row: nil, label: "G5h", codex: false, antigravity: true, remaining: false)
        switch (showClaude, showCodex) {
        case (true, true):
            guard let chosen else { return [claude, codex] }
            return chosen.codex ? [chosen, claude] : [chosen, codex]
        case (false, true):
            return [chosen ?? codex]
        case (false, false) where showAntigravity:
            return [chosen ?? ag]
        default:
            return [chosen ?? claude]
        }
    }

#if DEBUG
    /// Made-up Codex readings for the `--snapshot` captures (not saved). Debug uniquement.
    func setDemoCodex(_ readings: [CodexLimitReading]) { codexReadings = readings }
    /// Made-up Antigravity readings for the `--snapshot` captures (not saved). Debug uniquement.
    func setDemoAntigravity(_ reading: AntigravityQuotaReading?) { antigravityReading = reading }
#endif

    func start() {
        guard loop == nil else { return }
        #if DEBUG
        // Measuring runs (`--bench-notch`): no usage requests, the last numbers saved stand.
        if ProcessInfo.processInfo.environment["CLAWDIO_NO_USAGE"] != nil { return }
        #endif
        watchNetwork()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = await self.refresh()
                try? await Task.sleep(for: delay)
            }
        }
    }

    /// When the network comes back (after sleep, a new Wi-Fi, a VPN…): failures while offline say nothing about the
    /// login, so their back-off is dropped and a live reading goes right away.
    private func watchNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(up: up) }
        }
        monitor.start(queue: DispatchQueue(label: "Clawdio.network"))
        network = monitor
    }

    private func networkChanged(up: Bool) {
        defer { online = up }
        guard up, !online else { return }
        Self.diag("network back — refreshing now")
        pingFailures = 0
        nextPing = .distantPast
        lastPing = .distantPast
        nextLive = .distantPast
        if case .rateLimited = error {} else { apiBlockedUntil = .distantPast }
        Task { await refresh() }
    }

    /// After waking from sleep: same as the network coming back (the network may follow a few seconds later).
    func didWake() async {
        Self.diag("woke from sleep — refreshing now")
        nextLive = .distantPast
        nextCodexRead = .distantPast
        nextAntigravityRead = .distantPast
        if pingFailures > 0 { pingFailures = 0; nextPing = .distantPast; lastPing = .distantPast }
        await refresh()
    }

    // MARK: Live numbers

    /// When the last live reading arrived; nil = none since launch.
    @ObservationIgnored private var liveAt: Date?
    /// Earliest moment for the next live attempt.
    @ObservationIgnored private var nextLive = Date.distantPast
    /// The usage API asked us to back off until then.
    @ObservationIgnored private var apiBlockedUntil = Date.distantPast
    @ObservationIgnored private var lastPing = Date.distantPast
    /// Earliest next Claude Code ping after a failed one (30 s → 30 min).
    @ObservationIgnored private var nextPing = Date.distantPast
    @ObservationIgnored private var pingFailures = 0
    /// Renewal pings in a row that Claude Code answered without the stored token changing.
    @ObservationIgnored private var unsavedRenewals = 0
    /// Unexpired access token the usage API refused, for which Claude Code was already pinged (once per token).
    @ObservationIgnored private var pingedFor: String?
    /// Access token of the sign-in Claude Code declared over: nothing to try until it changes (you signed in again).
    @ObservationIgnored private var endedToken: String?
    @ObservationIgnored private var endedAt = Date.distantPast
    /// "Sign in again" answers from Claude Code in a row, and when the first came. Right after waking, a renewal can
    /// fail with exactly those words (network not back yet, another Claude Code renewing at the same moment), so
    /// while the sign-in is still stated valid it takes several, at least 15 minutes apart, to believe it.
    @ObservationIgnored private var refusals = 0
    @ObservationIgnored private var firstRefusal = Date.distantPast
    /// Same for the year pass.
    @ObservationIgnored private var passRefusals = 0
    @ObservationIgnored private var firstPassRefusal = Date.distantPast
    @ObservationIgnored private var passRefusedAt = Date.distantPast
    @ObservationIgnored private var network: NWPathMonitor?
    @ObservationIgnored private var online = true
    @ObservationIgnored private var lastRoute = ""
    @ObservationIgnored private var lastFailure = ""
    @ObservationIgnored private var signInChecked = false
    /// Anthropic refused the year pass (older than a year, or revoked): not tried again until set up anew.
    @ObservationIgnored private var passRefused = false
    /// `Clawdio --test-pass`: reads through the year pass once, as if Claude Code were signed out.
    @ObservationIgnored private var testPass = CommandLine.arguments.contains("--test-pass")
    /// `Clawdio --test-renewal`: treats the access token as run out once, to exercise the renewal path.
    @ObservationIgnored private var testRenewal = CommandLine.arguments.contains("--test-renewal")

    private enum Live {
        case reading(UsageSnapshot, route: String)
        case wait(TimeInterval)
    }

    /// One refresh, every 30 s. Returns the delay before the next one.
    ///
    /// Live numbers, by the cheapest route that works:
    /// 1. Anthropic's usage API with Claude Code's sign-in: free, every 2 minutes.
    /// 2. A Claude Code ping (one tiny request), whose reply carries the numbers too — sent when the 8-hour access
    ///    token has run out, because any request makes Claude Code renew it; and every 10 minutes while the usage
    ///    API is rate-limited. So after a night, or a week, with the lid closed, the first refresh renews by itself.
    /// 3. Signed out for good (the sign-in itself lasts about 30 days): the newest local copy — status line file or
    ///    the desktop app's samples — shown with its real age, and "Sign in" in the panel.
    @discardableResult
    func refresh(force: Bool = false) async -> Duration {
        let before = rowCount
        defer { if rowCount != before { onLayoutChange?() } }
        // Codex's figures, when due (alongside: it doesn't hold Claude's up).
        if showCodex, !codexReading, Date.now >= nextCodexRead { Task { await refreshCodex() } }
        // Antigravity's figures, when due (alongside: it doesn't hold Claude's up).
        if showAntigravity, !antigravityReadingInFlight, (force || Date.now >= nextAntigravityRead) {
            Task { await refreshAntigravity(force: force) }
        }
        // Claude not followed (Settings → Agents → Codex/Antigravity): nothing to ask Anthropic.
        guard showClaude else {
            noteOtherLimits()
            return .seconds(30)
        }

        if !signInChecked {
            // Once at launch, so the panel can show how long the sign-in is valid before the first live attempt.
            signInChecked = true
            signInExpiresAt = (try? await Task.detached { try ClaudeCredentials.load() }.value)?.signInExpiresAt
            yearPassExpiresAt = await Task.detached { YearPass.expiresAt }.value
        }
        await checkPassAccount()

        let due = !isRefreshing && (Date.now >= nextLive || (force && Date.now.timeIntervalSince(lastAttempt) >= 10))
        if due {
            lastAttempt = .now
            isRefreshing = true
            let delay = await attemptLive(force: force)
            nextLive = Date.now.addingTimeInterval(delay)
            isRefreshing = false
        }

        // Show the newest numbers available, whatever their source (each carries the time it was taken).
        let local = [UsageSnapshot.fromStatusLine(), UsageSnapshot.fromDesktopApp()].compactMap { $0 }
        // `>=`: the same sample can lose its 5-hour row once that window is over.
        if let newest = local.max(by: { $0.fetchedAt < $1.fetchedAt }), newest.fetchedAt >= snapshot?.fetchedAt ?? .distantPast {
            let completed = newest.completed(from: snapshot)
            if completed != snapshot {
                Self.diag("usage from local copy (taken \(newest.fetchedAt)): \(Self.describe(newest))")
                snapshot = completed
            }
        }
        // Numbers on screen, just not live: their age is shown instead of an error.
        if snapshot != nil, liveAt.map({ Date.now.timeIntervalSince($0) > 300 }) ?? true { error = nil }
        notePace()
        return .seconds(30)
    }

    // MARK: Limit alerts and pace (Data/LimitPace.swift)

    /// Where the 5-hour window is heading at the last hour's pace (nil = not enough recent readings).
    private(set) var pace: PaceForecast?
    /// A limit crossed 80 % or 95 % (once each per window): the mascot says so (`SessionStore.announceLimit`).
    @ObservationIgnored var onLimitAlert: ((LimitAlert) -> Void)?
    @ObservationIgnored private var limitPace = LimitPace.load()
    @ObservationIgnored private var lastLimitKinds = ""

    /// After each refresh (every 30 s, no timer of its own): the 5-hour reading goes into the window's history, the
    /// forecast follows, and crossing 80 % / 95 % — or the usage API's severity saying so — is announced, once per
    /// window and only from a reading less than 15 minutes old.
    private func notePace() {
        let now = Date.now
        let ends = (snapshot?.rows ?? []).map(\.resetsAt) + codexReadings.flatMap { $0.windows.map(\.resetsAt) }
            + (antigravityReading?.groups ?? []).flatMap { $0.buckets.map(\.resetsAt) }
        let over = ends.compactMap { $0 }.filter { $0 <= now }.count
        if over != windowsOver { windowsOver = over }
        let row = snapshot?.session
        var changed = limitPace.roll(to: row, now: now)
        var alert: LimitLevel?
        if let snapshot, let row, let end = row.resetsAt, end > now {
            changed = limitPace.record(row.percent, at: snapshot.fetchedAt) || changed
            if now.timeIntervalSince(snapshot.fetchedAt) < 15 * 60, let level = limitPace.alertDue(row) {
                alert = level
                changed = true
            }
        }
        let forecast = limitPace.forecast(now: now)
        if forecast != pace { pace = forecast }
        if changed { limitPace.save() }
        if let alert, let row {
            Self.diag("limit: 5h at \(Int(row.percent.rounded()))% (\(row.severity ?? "no severity")) — \(alert) alert"
                + (forecast?.fullAt.map { ", 100% around \($0)" } ?? ""))
            onLimitAlert?(LimitAlert(level: alert, percent: row.percent, resetsAt: row.resetsAt, pace: forecast))
        } else {
            noteOtherLimits() // (one bubble at a time: with one just out, they wait for the next round)
        }
    }

    @ObservationIgnored private var alertLog = LimitAlertLog.load()

    /// The same alerts for every other limit on show: Claude's weekly ones, Codex's, Gemini's. From readings less than
    /// 15 minutes old for Claude, an hour for the others (theirs only move when used).
    private func noteOtherLimits() {
        let now = Date.now
        var rows: [UsageRow] = []
        if showClaude, let snapshot, now.timeIntervalSince(snapshot.fetchedAt) < 15 * 60 {
            rows += claudeRows.filter { $0.id != "session" }
        }
        rows += codexRows.filter { codexReadAt($0.id).map { now.timeIntervalSince($0) < 3600 } ?? false }
        if let readAt = antigravityReading?.readAt, now.timeIntervalSince(readAt) < 3600 { rows += antigravityNotchRows }
        let before = alertLog
        let due = alertLog.due(rows, now: now)
        if alertLog != before { alertLog.save() }
        // Several at once (the first time they are looked at): the most serious one speaks.
        guard let first = due.first else { return }
        let name = Self.limitName(first.row)
        Self.diag("limit: \(name) at \(Int(first.row.percent.rounded()))% — \(first.level) alert")
        onLimitAlert?(LimitAlert(level: first.level, percent: first.row.percent, resetsAt: first.row.resetsAt, pace: forecast(first.row), name: name))
    }

    /// "Claude 7d", "Fable", "Codex 5h", "Gemini 7d": a limit's name in a sentence.
    static func limitName(_ row: UsageRow) -> String {
        switch AgentSource(ofRow: row.id) {
        case .codex: return "\(row.title.isEmpty ? "Codex" : row.title) \(CodexLimits.shortLabel(ofRow: row.id))"
        case .antigravity: return "Gemini \(AntigravityLimits.shortWindowLabel(row.title))"
        case .claude:
            switch row.id {
            case "session": return "Claude 5h"
            case "weekly": return "Claude 7d"
            default: return row.title
            }
        }
    }

    /// Where a limit is heading: Claude's 5 hours at the last hour's pace (`pace`), the others at their average since the
    /// window began.
    func forecast(_ row: UsageRow, now: Date = .now) -> PaceForecast? {
        let minutes: Int?
        switch AgentSource(ofRow: row.id) {
        case .codex: minutes = CodexLimits.minutes(ofRow: row.id)
        case .antigravity: minutes = AntigravityLimits.minutes(ofWindow: row.title)
        case .claude:
            if row.id == "session" { return pace.flatMap { $0.resetsAt > now ? $0 : nil } }
            minutes = 7 * 1440 // the week, and the models' own weekly limits
        }
        return minutes.flatMap { PaceForecast.steady(percent: row.percent, resetsAt: row.resetsAt, minutes: $0, now: now) }
    }

    /// A turn just ended: its agent's limits are read again a few seconds later (they take a moment to move). Claude's
    /// only when the usage API answers normally: never while it limits requests or the sign-in needs seeing to, nor
    /// through the year pass, whose readings cost a little.
    func refreshAfterTurn(_ agent: AgentSource) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self else { return }
            switch agent {
            case .codex: await refreshCodex(ifOlderThan: 30)
            case .antigravity: await refreshAntigravity(ifOlderThan: 30)
            case .claude: await refreshLive(ifOlderThan: 30)
            }
        }
    }

    /// Claude's live figures ahead of their round (every 2 minutes), when the last ones are older than `age`.
    func refreshLive(ifOlderThan age: TimeInterval) async {
        guard showClaude, !isRefreshing, !needsSignIn, !usingPass, lastFailure.isEmpty, retryAt == nil,
              let liveAt, Date.now.timeIntervalSince(liveAt) > age, Date.now.timeIntervalSince(liveAt) < 600 else { return }
        nextLive = .now
        await refresh()
    }

    /// The usage API's `limits` (kind, scope, severity), logged when they change: their words aren't documented.
    private func noteLimitKinds(_ response: UsageResponse) {
        let listed = response.limits.map { limit in
            (limit.kind ?? "?") + (limit.scope?.model?.displayName.map { "(\($0))" } ?? "") + " " + (limit.severity ?? "-")
        }
        let summary = (["five_hour " + (response.fiveHour?.severity ?? "-")] + listed).joined(separator: ", ")
        guard summary != lastLimitKinds else { return }
        lastLimitKinds = summary
        Self.diag("usage API limits: \(summary)")
    }

    /// One live attempt. Returns the seconds to wait before the next.
    private func attemptLive(force: Bool) async -> TimeInterval {
        do {
            switch try await readLive(force: force) {
            case .wait(let seconds):
                return max(seconds, 20)
            case .reading(let reading, let route):
                snapshot = reading.keepingRows(from: snapshot)
                saveCache()
                if route != lastRoute {
                    Self.diag("usage live (\(route)): \(Self.describe(reading))")
                    lastRoute = route
                }
                lastFailure = ""
                liveAt = .now
                error = nil
                needsSignIn = false
                usingPass = route == Self.passRoute
                if route == Self.apiRoute {
                    retryAt = nil
                    rateLimitStreak = 0
                }
                return 120
            }
        } catch let failure as UsageError {
            return noteFailure(failure)
        } catch {
            return noteFailure(.network(error.localizedDescription))
        }
    }

    private static let apiRoute = "usage API"
    private static let pingRoute = "Claude Code"
    private static let passRoute = "Claude Code, year pass"

    private func readLive(force: Bool) async throws -> Live {
        let credentials: ClaudeCredentials
        do {
            // Lecture bloquante (sous-processus) : hors du thread principal.
            credentials = try await Task.detached { try ClaudeCredentials.load() }.value
        } catch {
            // Signed out (or the Keychain can't be read): the year pass, when there is one.
            signInExpiresAt = nil
            if let live = try await readThroughPass(force: force) { return live }
            throw error
        }
        signInExpiresAt = credentials.signInExpiresAt
        if testPass {
            testPass = false
            if let live = try await readThroughPass(force: true) { return live }
        }
        // Still the very sign-in Claude Code declared over: the year pass, or nothing until you sign in again.
        // (Looked at again every 6 hours, in case it was declared over by mistake.)
        // Sooner while Claude Code's sign-in is still stated valid: then "ended" was most likely a hiccup.
        let stillValid = credentials.signInExpiresAt.map { $0 > .now } ?? false
        if credentials.accessToken == endedToken, Date.now.timeIntervalSince(endedAt) > (stillValid ? 30 * 60 : 6 * 3600) { endedToken = nil }
        if credentials.accessToken == endedToken {
            if let live = try await readThroughPass(force: force) { return live }
            throw UsageError.noCredentials
        }
        needsSignIn = false

        var renew = credentials.isExpired || testRenewal
        testRenewal = false
        if !renew, Date.now >= apiBlockedUntil {
            do {
                let response = try await UsageAPI.fetch(token: credentials.accessToken)
                noteLimitKinds(response)
                return .reading(UsageSnapshot(response: response, plan: credentials.subscriptionType), route: Self.apiRoute)
            } catch UsageError.unauthorized {
                if pingedFor != credentials.accessToken {
                    // Refused before its expiry date (revoked, or replaced a moment ago): let Claude Code sort its
                    // login out — once per token.
                    pingedFor = credentials.accessToken
                    renew = true
                } else {
                    // Still refused although Claude Code itself is fine with it: leave the usage API alone for a
                    // while and let Claude Code stand in (below).
                    apiBlockedUntil = Date.now.addingTimeInterval(15 * 60)
                    Self.diag("usage API: still refusing the login — asking Claude Code for the numbers meanwhile")
                }
            } catch UsageError.rateLimited(let after) {
                blockAPI(after) // and see below whether Claude Code can stand in
            } catch UsageError.http(let code) {
                // The usage API itself is failing (server error, endpoint changed…): leave it alone for a while.
                apiBlockedUntil = Date.now.addingTimeInterval(15 * 60)
                Self.diag("usage API: HTTP \(code) — asking Claude Code for the numbers meanwhile")
            } catch UsageError.badResponse {
                apiBlockedUntil = Date.now.addingTimeInterval(15 * 60)
                Self.diag("usage API: unreadable answer — asking Claude Code for the numbers meanwhile")
            }
        }

        // A Claude Code ping. Renewals go as soon as allowed; stand-ins for the usage API every 10 minutes at most.
        let earliest = max(nextPing, lastPing.addingTimeInterval(renew ? 20 : 600))
        let insist = force && renew && pingFailures < 3 && Date.now.timeIntervalSince(lastPing) >= 20
        if Date.now < earliest, !insist {
            let untilPing = earliest.timeIntervalSinceNow
            return .wait(renew ? untilPing : min(untilPing, apiBlockedUntil.timeIntervalSinceNow))
        }
        Self.diag(renew ? "login: access token ran out — asking Claude Code to renew it" : "usage API rate-limited — asking Claude Code instead")
        lastPing = .now
        let ping = await ClaudePing.run()
        switch ping.outcome {
        case .replied:
            pingFailures = 0
            refusals = 0
            nextPing = .distantPast
            let fresh = (try? await Task.detached { try ClaudeCredentials.load() }.value) ?? credentials
            signInExpiresAt = fresh.signInExpiresAt
            if renew {
                let until = fresh.expiresAt.map { "\($0)" } ?? "?"
                let signIn = fresh.signInExpiresAt.map { "\($0)" } ?? "not stated"
                Self.diag(fresh.accessToken != credentials.accessToken
                    ? "login: renewed in \(String(format: "%.1f", ping.seconds)) s — access token until \(until), sign-in valid until \(signIn)"
                    : "login: Claude Code answered but kept the same access token")
            }
            if fresh.isExpired {
                // Claude Code answered, yet the stored token is still the expired one (it could not save the new
                // one?). The numbers keep coming from pings — spaced out: 10, 20, … 60 minutes, never back to back.
                unsavedRenewals += 1
                nextPing = Date.now.addingTimeInterval(min(600 * Double(unsavedRenewals), 3600))
            } else {
                unsavedRenewals = 0
            }
            if let usage = ping.usage {
                let reading = UsageSnapshot(rows: usage.rows, plan: fresh.subscriptionType, fetchedAt: usage.fetchedAt)
                return .reading(reading, route: Self.pingRoute)
            }
            // No numbers in the reply (another Claude Code version): the usage API, with the renewed token.
            guard !fresh.isExpired, Date.now >= apiBlockedUntil else { throw UsageError.badResponse }
            let response = try await UsageAPI.fetch(token: fresh.accessToken)
            return .reading(UsageSnapshot(response: response, plan: fresh.subscriptionType), route: Self.apiRoute)
        case .needsSignIn:
            if refusals == 0 { firstRefusal = .now }
            refusals += 1
            if stillValid, refusals < 3 || Date.now.timeIntervalSince(firstRefusal) < 15 * 60 {
                // Sign-in valid for days still: most likely a renewal that failed for a moment. Try again soon
                // (1, 3, 10 minutes…) rather than giving up for hours.
                let steps: [TimeInterval] = [60, 180, 600]
                nextPing = Date.now.addingTimeInterval(steps[min(refusals - 1, steps.count - 1)])
                Self.diag("login: Claude Code asked to sign in again although the sign-in is valid until \(credentials.signInExpiresAt.map { "\($0)" } ?? "?") — retrying in \(Int(nextPing.timeIntervalSinceNow)) s")
                throw UsageError.network("renewal refused, retrying")
            }
            refusals = 0
            endedToken = credentials.accessToken
            endedAt = .now
            Self.diag("login: Claude Code says its sign-in has ended")
            lastPing = .distantPast // the pass may go right away
            if let live = try await readThroughPass(force: force) { return live }
            throw UsageError.noCredentials
        case .noCLI:
            nextPing = Date.now.addingTimeInterval(1800)
            Self.diag("login: Claude Code not found on this Mac — cannot renew")
            throw UsageError.unauthorized
        case .failed(let why):
            pingFailures += 1
            let steps: [TimeInterval] = [30, 60, 120, 300, 900, 1800]
            nextPing = Date.now.addingTimeInterval(steps[min(pingFailures - 1, steps.count - 1)])
            Self.diag("login: Claude Code ping failed (\(why)) — next try in \(Int(nextPing.timeIntervalSinceNow)) s")
            if renew, pingFailures >= 2 {
                // Twice in a row. If the year pass gets through right now, the network is fine and the sign-in is
                // the problem — whatever words Claude Code used for it.
                let failures = pingFailures
                lastPing = .distantPast
                nextPing = .distantPast
                if let live = try? await readThroughPass(force: true), case .reading = live {
                    endedToken = credentials.accessToken
                    endedAt = .now
                    Self.diag("login: renewal keeps failing while the year pass works — the pass takes over")
                    return live
                }
                pingFailures = failures
                let steps: [TimeInterval] = [30, 60, 120, 300, 900, 1800]
                nextPing = Date.now.addingTimeInterval(steps[min(failures - 1, steps.count - 1)])
            }
            throw UsageError.network(why)
        }
    }

    /// Claude Code's sign-in is gone: Clawdio's year-long pass, when there is one. Each reading is a tiny request,
    /// so one every 10 minutes — or right away when you press ↻. nil = no usable pass.
    private func readThroughPass(force: Bool) async throws -> Live? {
        // Not for the account Claude Code uses (or not known to be): its numbers would be someone else's.
        if passAccountIssue != nil { return nil }
        // A refusal is looked at again every 6 hours, in case it was a hiccup.
        if passRefused, Date.now.timeIntervalSince(passRefusedAt) > 6 * 3600 { passRefused = false }
        guard !passRefused, let pass = await Task.detached(operation: { YearPass.load() }).value else { return nil }
        let earliest = max(nextPing, lastPing.addingTimeInterval(force ? 20 : 600))
        if Date.now < earliest { return .wait(earliest.timeIntervalSinceNow) }
        lastPing = .now
        let ping = await ClaudePing.run(pass: pass)
        switch ping.outcome {
        case .replied:
            pingFailures = 0
            passRefusals = 0
            nextPing = .distantPast
            guard let usage = ping.usage else { throw UsageError.badResponse }
            return .reading(usage, route: Self.passRoute)
        case .needsSignIn:
            // Refused by Anthropic: older than a year, or revoked — once it says so three times, 15 minutes apart
            // at least. It stays in the Keychain; tried again after 6 hours, or at once when a new pass is set up.
            if passRefusals == 0 { firstPassRefusal = .now }
            passRefusals += 1
            if passRefusals < 3 || Date.now.timeIntervalSince(firstPassRefusal) < 15 * 60 {
                nextPing = Date.now.addingTimeInterval(passRefusals == 1 ? 60 : 300)
                Self.diag("year pass: refused — trying again in \(Int(nextPing.timeIntervalSinceNow)) s")
                return nil
            }
            passRefusals = 0
            passRefused = true
            passRefusedAt = .now
            Self.diag("year pass: no longer accepted by Anthropic")
            return nil
        case .noCLI:
            nextPing = Date.now.addingTimeInterval(1800)
            Self.diag("year pass: Claude Code not found on this Mac")
            throw UsageError.unauthorized
        case .failed(let why):
            pingFailures += 1
            let steps: [TimeInterval] = [30, 60, 120, 300, 900, 1800]
            nextPing = Date.now.addingTimeInterval(steps[min(pingFailures - 1, steps.count - 1)])
            Self.diag("year pass: ping failed (\(why)) — next try in \(Int(nextPing.timeIntervalSinceNow)) s")
            throw UsageError.network(why)
        }
    }

    /// "Set up" / "Renew" in Settings: Claude Code opens the browser; once you approve, the pass goes straight into
    /// the Keychain (it is never shown).
    func setUpYearPass() async {
        guard !isCreatingPass else { return }
        isCreatingPass = true
        Self.diag("year pass: setup started from Clawdio")
        let created = await YearPass.create()
        isCreatingPass = false
        guard created else { return }
        passRefused = false
        yearPassExpiresAt = await Task.detached { YearPass.expiresAt }.value
        await checkPassAccount(force: true)
        await refresh()
    }

    /// The usage API said "too many requests" (not your Claude limit: the API that reports it).
    private func blockAPI(_ after: TimeInterval?) {
        rateLimitStreak += 1
        let backoff = min(300 * pow(2, Double(rateLimitStreak - 1)), 1800)
        let delay = max(after ?? 0, backoff) + Double.random(in: 0...30)
        apiBlockedUntil = Date.now.addingTimeInterval(delay)
        retryAt = apiBlockedUntil
        error = .rateLimited(retryAfter: after)
        Self.diag("usage API: rate-limited, back in \(Int(delay)) s")
    }

    /// "Sign in" in the panel: Claude Code opens its sign-in page in your browser and waits for you to approve.
    func signIn() async {
        guard !isSigningIn else { return }
        isSigningIn = true
        Self.diag("login: sign-in started from Clawdio")
        let done = await ClaudePing.signIn()
        isSigningIn = false
        Self.diag("login: sign-in \(done ? "completed" : "not completed")")
        guard done else { return }
        endedToken = nil
        pingedFor = nil
        pingFailures = 0
        nextPing = .distantPast
        nextLive = .distantPast
        await refresh(force: true)
    }

    private static func describe(_ snapshot: UsageSnapshot) -> String {
        snapshot.rows.map { "\($0.id) \(Int($0.percent.rounded()))%" }.joined(separator: ", ")
    }

    /// One line at a time: written from the main thread, the scanners and the background readers alike.
    nonisolated private static let logLock = NSLock()

    /// Status line (never the token) appended to ~/Library/Logs/Clawdio.log.
    #if DEBUG
    /// A self-test's made-up sessions and limits have no place in the app's log.
    private nonisolated static let isSelftest = CommandLine.arguments.contains { $0.hasSuffix("-selftest") }
    #endif

    nonisolated static func diag(_ msg: String) {
        #if DEBUG
        if isSelftest { return }
        #endif
        logLock.lock()
        defer { logLock.unlock() }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Clawdio.log")
        let line = "\(Date()) \(msg)\n"
        // Keep the log small: start over past 256 KB.
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 256_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            // The throwing calls: the older ones raise an exception on a full disk, which would end Ditto over a log line.
            defer { try? h.close() }
            guard (try? h.seekToEnd()) != nil else { return }
            try? h.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Mémorise l'erreur (en gardant les dernières valeurs affichées). Returns the seconds before the next attempt.
    private func noteFailure(_ failure: UsageError) -> TimeInterval {
        error = failure
        let description = "\(failure)"
        if description != lastFailure {
            Self.diag("usage live: \(description)")
            lastFailure = description
        }
        lastRoute = ""
        switch failure {
        case .noCredentials:
            needsSignIn = true
            return 60 // just a Keychain read: notices within a minute that you signed in
        case .unauthorized:
            return 15 * 60
        case .rateLimited:
            return max(60, apiBlockedUntil.timeIntervalSinceNow)
        case .network:
            // Offline, or a ping that failed: soon again, then at the ping's own pace.
            return max(30, min(nextPing.timeIntervalSinceNow, 1800))
        default:
            return 120
        }
    }
}

import AppKit
import Foundation
import Observation

/// Cooldown, as on the phone: opening an app or website of a group starts its session; when the session runs out the
/// group's apps are hidden and its sites blanked until the cooldown ends. The mascot says the warnings in its bubble
/// (`announce`, wired by `NotchController`). Groups and stats are shared with the phone through `CooldownSync`.
@MainActor @Observable
final class CooldownStore {
    static let shared = CooldownStore()

    /// Every group, tombstones included (`groups` hides them).
    private(set) var allGroups: [CooldownGroup] = []
    /// This Mac's bundle ids per group id. Not synced: the phone's apps are different programs.
    private(set) var apps: [String: [String]] = [:]
    /// Updated every second, for the countdowns.
    private(set) var now = Date.now
    /// Browsers that refused Cooldown access to their tabs (System Settings → Privacy → Automation).
    private(set) var deniedBrowsers: Set<String> = []
    /// Day ("2026-10-30") → group id → counters in `CooldownStat` order. This Mac's own.
    private(set) var localStats: [String: [String: [Int]]] = [:]
    /// The same per synced device, as it last sent them.
    private(set) var remoteStats: [String: [String: [String: [Int]]]] = [:]
    /// What the Cooldown window shows.
    var selection: CooldownDestination?

    @ObservationIgnored private(set) var sync: CooldownSync!
    /// Says a line in the mascot's bubble, with a second line of detail.
    @ObservationIgnored var announce: ((_ line: String, _ detail: String) -> Void)?

    @ObservationIgnored private let browsers = CooldownBrowsers()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var frontBundleId: String?
    /// Group of the limited site open in the browser in front, if any.
    @ObservationIgnored private var frontSiteGroup: String?
    /// Sessions ("groupId@endsAt") already closed or warned about, so each happens once.
    @ObservationIgnored private var closedSessions = Set<String>()
    @ObservationIgnored private var warnedSessions = Set<String>()
    @ObservationIgnored private var lastBlockedLine = Date.distantPast
    /// Group whose breather is on screen, and the app or browser it was opened in.
    @ObservationIgnored private var breathing: (group: String, bundleId: String?)?
    /// Group just let go on its breather: until something else is in front, it doesn't start a session by itself.
    @ObservationIgnored private var letGo: String?
    /// Seconds each group's app or site has been in front since they were last booked into the stats.
    @ObservationIgnored private var unbooked: [String: Int] = [:]
    @ObservationIgnored private var ticksSinceBooking = 0
    /// The screens are asleep or locked: nothing is being looked at, so nothing is timed.
    @ObservationIgnored private var screensAway = false

    var groups: [CooldownGroup] { allGroups.filter { !$0.deleted } }

    /// Whether any group limits an app or a site here. Without, pairing takes over the other devices' groups.
    var limitsSomething: Bool { groups.contains { !$0.sites.isEmpty || !(apps[$0.id] ?? []).isEmpty } }

    private init() {
        sync = CooldownSync(store: self)
    }

    func start() {
        guard !started else { return }
        started = true
        load()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAway = true }
        }
        workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAway = false }
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAway = true }
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAway = false }
        }
        frontBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        sync.start()
    }

    // MARK: Watching

    private func tick() {
        now = .now
        guard !groups.isEmpty else { return }
        let millis = now.cooldownMillis
        checkBrowser()
        for group in groups {
            switch group.phase(at: millis) {
            case .cooldown:
                close(group)
            case .session(let endsAt, let cooldownEndsAt):
                let left = endsAt - millis
                if left <= 15_000, frontGroup()?.id == group.id, warnedSessions.insert("\(group.id)@\(endsAt)").inserted {
                    // After an emergency unlock the cooldown may already be over by the session's end.
                    announce?("\((left + 999) / 1000) seconds left on \(group.displayName)!",
                              cooldownEndsAt > endsAt ? "Then a \(CooldownFormat.duration(Int((cooldownEndsAt - endsAt) / 1000))) cooldown"
                                                      : "Then it's unlocked")
                }
            default:
                break
            }
        }
        // Time in front, booked into the stats once a minute.
        if !screensAway, breathing == nil, let group = frontGroup() { unbooked[group.id, default: 0] += 1 }
        ticksSinceBooking += 1
        if ticksSinceBooking >= 60 { bookTime() }
        // A schedule began while one of the group's apps or sites is already open.
        if breathing == nil, let group = frontGroup(), group.id != letGo, group.phase(at: millis) == .ready { startSession(group) }
    }

    private func activated(_ app: NSRunningApplication?) {
        let bundleId = app?.bundleIdentifier
        guard bundleId != frontBundleId else { return }
        frontBundleId = bundleId
        frontSiteGroup = nil
        letGo = nil
        // Going to another app answers the breather: not now.
        if let breathing, breathing.bundleId != bundleId { CooldownBreather.cancel() }
        guard let bundleId, let group = group(forApp: bundleId) else { return }
        if wantsBreather(group) {
            record(group.id, .opened)
            showBreather(group, title: app?.localizedName ?? group.displayName, icon: app?.icon, app: app, browser: nil)
            return
        }
        let blocked = opened(group)
        record(group.id, blocked ? .blocked : .opened)
        if blocked {
            app?.hide()
            sayBlocked(group)
        }
    }

    private func checkBrowser() {
        guard let browser = frontBundleId, CooldownBrowsers.supports(browser), groups.contains(where: { !$0.sites.isEmpty }) else { return }
        let url = browsers.currentURL(browser)
        if browsers.denied != deniedBrowsers { deniedBrowsers = browsers.denied }
        let host = url.flatMap(Self.host(of:))
        let group = host.flatMap(group(forHost:))
        let switched = group?.id != frontSiteGroup
        frontSiteGroup = group?.id
        if group?.id != letGo { letGo = nil }
        guard let group, breathing?.group != group.id, group.id != letGo else { return }
        if wantsBreather(group) {
            if switched { record(group.id, .opened) }
            showBreather(group, title: host ?? group.displayName, icon: nil, app: nil, browser: browser)
            return
        }
        let blocked = opened(group)
        // Pages within the same site are not new opens.
        if switched { record(group.id, blocked ? .blocked : .opened) }
        if blocked {
            browsers.blank(browser)
            sayBlocked(group)
        }
    }

    private func wantsBreather(_ group: CooldownGroup) -> Bool {
        group.breatherSeconds > 0 && group.phase(at: Date.now.cooldownMillis) == .ready
    }

    /// Covers the screens with the breather instead of starting `group`'s session; "Open" starts it, "Not now" hides
    /// the app or blanks the site (`CooldownBreather`).
    private func showBreather(_ group: CooldownGroup, title: String, icon: NSImage?, app: NSRunningApplication?, browser: String?) {
        guard breathing == nil else { return }
        breathing = (group.id, app?.bundleIdentifier ?? browser)
        let tries = count(day: Self.dayKey(.now), group: group.id, stat: .opened)
        CooldownBreather.show(group: group, title: title, icon: icon, tries: tries,
                              seconds: group.breatherSeconds) { [weak self] open in
            guard let self else { return }
            self.breathing = nil
            if open {
                if let current = self.groups.first(where: { $0.id == group.id }), self.wantsBreather(current) { self.startSession(current) }
            } else {
                self.letGo = group.id
                self.record(group.id, .letGo)
                app?.hide()
                if let browser { self.browsers.blank(browser) }
            }
        }
    }

    /// Something in `group` came to the front. Starts a session if ready; true if it must be blocked.
    private func opened(_ group: CooldownGroup) -> Bool {
        switch group.phase(at: Date.now.cooldownMillis) {
        case .ready:
            startSession(group)
            return false
        case .cooldown:
            return true
        default:
            return false
        }
    }

    /// The session just ran out: hide the group's apps, blank its site if it's in front.
    private func close(_ group: CooldownGroup) {
        guard closedSessions.insert("\(group.id)@\(group.sessionEndsAt)").inserted else { return }
        let hidden = hideApps(of: group)
        let onSite = frontSiteGroup == group.id
        if onSite, let browser = frontBundleId { browsers.blank(browser) }
        if hidden || onSite {
            announce?("Time's up! \(group.displayName) is cooling down.", "Back at \(CooldownFormat.clock(group.cooldownEndsAt))")
        }
    }

    /// Hides every running app of `group`; true if one of them was on screen.
    private func hideApps(of group: CooldownGroup) -> Bool {
        let ids = Set(apps[group.id] ?? [])
        guard !ids.isEmpty else { return false }
        var wasShown = false
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier.map(ids.contains) == true && !app.isHidden {
            wasShown = true
            app.hide()
        }
        return wasShown
    }

    private func sayBlocked(_ group: CooldownGroup) {
        guard case .cooldown(let endsAt) = group.phase(at: Date.now.cooldownMillis),
              Date.now.timeIntervalSince(lastBlockedLine) > 3 else { return }
        lastBlockedLine = .now
        announce?("Not yet! \(group.displayName) is cooling down.",
                  "\(CooldownFormat.remaining(endsAt - Date.now.cooldownMillis)) left · back at \(CooldownFormat.clock(endsAt))")
    }

    private func frontGroup() -> CooldownGroup? {
        if let id = frontSiteGroup, let group = groups.first(where: { $0.id == id }) { return group }
        return frontBundleId.flatMap(group(forApp:))
    }

    func group(forApp bundleId: String) -> CooldownGroup? {
        groups.first { apps[$0.id]?.contains(bundleId) == true }
    }

    private func group(forHost host: String) -> CooldownGroup? {
        groups.first { group in group.sites.contains { host == $0 || host.hasSuffix(".\($0)") } }
    }

    static func host(of url: String) -> String? {
        guard let host = URLComponents(string: url)?.host?.lowercased(), host.contains(".") else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "https://www.YouTube.com/watch" becomes "youtube.com"; nil if it doesn't look like a domain.
    static func normalizeDomain(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespaces).lowercased()
        if let scheme = text.range(of: "://") { text = String(text[scheme.upperBound...]) }
        text = String(text.prefix { !"/?#:".contains($0) })
        if text.hasPrefix("www.") { text = String(text.dropFirst(4)) }
        let valid = text.contains(".") && !text.hasPrefix(".") && !text.hasSuffix(".")
            && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        return valid ? text : nil
    }

    // MARK: Changes

    /// Changes a group's synced fields: stamps it, saves, and tells the phone.
    func update(_ id: String, _ change: (inout CooldownGroup) -> Void) {
        guard let index = allGroups.firstIndex(where: { $0.id == id }) else { return }
        change(&allGroups[index])
        allGroups[index].updatedAt = Date.now.cooldownMillis
        save()
        sync.stateChanged()
    }

    @discardableResult
    func addGroup() -> CooldownGroup {
        let used = Set(groups.map(\.colorSlot))
        var group = CooldownGroup(id: String(UUID().uuidString.prefix(8)).lowercased(), name: "Group \(groups.count + 1)",
                                  colorSlot: (0..<CooldownPalette.count).first { !used.contains($0) } ?? groups.count % CooldownPalette.count)
        group.updatedAt = Date.now.cooldownMillis
        allGroups.append(group)
        save()
        sync.stateChanged()
        return group
    }

    func delete(_ id: String) {
        apps[id] = nil
        update(id) { $0.deleted = true }
    }

    /// Adds `bundleId` to the group (taking it out of any other) or removes it. Apps stay on this Mac.
    func setApp(_ bundleId: String, in groupId: String, on: Bool) {
        for key in Array(apps.keys) { apps[key]?.removeAll { $0 == bundleId } }
        if on { apps[groupId, default: []].append(bundleId) }
        save()
    }

    /// Adds `site` to the group (taking it out of any other) or removes it.
    func setSite(_ site: String, in groupId: String, on: Bool) {
        let stamp = Date.now.cooldownMillis
        for index in allGroups.indices {
            let wanted = on && allGroups[index].id == groupId
            guard allGroups[index].sites.contains(site) != wanted else { continue }
            if wanted {
                allGroups[index].sites.append(site)
                allGroups[index].sites.sort()
            } else {
                allGroups[index].sites.removeAll { $0 == site }
            }
            allGroups[index].updatedAt = stamp
        }
        save()
        sync.stateChanged()
    }

    private func startSession(_ group: CooldownGroup) {
        let start = Date.now.cooldownMillis
        update(group.id) {
            $0.sessionEndsAt = start + Int64($0.sessionSeconds) * 1000
            $0.cooldownEndsAt = $0.sessionEndsAt + Int64($0.cooldownSeconds) * 1000
        }
        record(group.id, .sessions)
    }

    // MARK: Stats

    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    static func dayKey(_ date: Date) -> String { dayFormat.string(from: date) }

    func record(_ groupId: String, _ stat: CooldownStat, adding amount: Int = 1) {
        let day = Self.dayKey(.now)
        var counters = localStats[day]?[groupId] ?? []
        if counters.count < CooldownStat.allCases.count { counters += Array(repeating: 0, count: CooldownStat.allCases.count - counters.count) }
        counters[stat.rawValue] += amount
        localStats[day, default: [:]][groupId] = counters
        let oldest = Self.dayKey(Calendar.current.date(byAdding: .day, value: -60, to: .now) ?? .now)
        localStats = localStats.filter { $0.key >= oldest }
        saveStats()
        sync.statsChanged()
    }

    private func bookTime() {
        ticksSinceBooking = 0
        for (id, seconds) in unbooked where seconds > 0 { record(id, .seconds, adding: seconds) }
        unbooked = [:]
    }

    /// Emergency unlocks the group has left today; uses on every synced device count.
    func emergencyUnlocksLeft(_ group: CooldownGroup) -> Int {
        max(0, group.emergencyUnlocks - count(day: Self.dayKey(.now), group: group.id, stat: .emergencyUnlock))
    }

    /// If the group has an emergency unlock left today, opens it for one session now. The cooldown keeps its end: the
    /// countdown from the last normal unlock carries on underneath, so after the session the group is back in that
    /// cooldown until the same time (or ready, if that time came during the session); nothing starts over.
    func emergencyUnlock(_ id: String) {
        let now = Date.now.cooldownMillis
        guard let group = groups.first(where: { $0.id == id }), emergencyUnlocksLeft(group) > 0,
              case .cooldown = group.phase(at: now) else { return }
        update(id) { $0.sessionEndsAt = now + Int64($0.sessionSeconds) * 1000 }
        record(id, .emergencyUnlock)
        record(id, .sessions)
    }

    /// This Mac's and every synced device's count together.
    func count(day: String, group: String, stat: CooldownStat) -> Int {
        func value(_ counters: [Int]?) -> Int {
            guard let counters, stat.rawValue < counters.count else { return 0 }
            return counters[stat.rawValue]
        }
        return value(localStats[day]?[group]) + remoteStats.values.reduce(0) { $0 + value($1[day]?[group]) }
    }

    /// The first day ("2026-10-30") any device counted `stat` for any group; days before it have no data rather than zero.
    func firstDay(_ stat: CooldownStat) -> String? {
        ([localStats] + Array(remoteStats.values))
            .flatMap { days in days.filter { $0.value.values.contains { stat.rawValue < $0.count && $0[stat.rawValue] > 0 } }.keys }
            .min()
    }

    /// This Mac's counters for its last `days` days, as SYNC.md's `stats` sends them.
    func ownStats(lastDays days: Int) -> [String: [String: [Int]]] {
        let oldest = Self.dayKey(Calendar.current.date(byAdding: .day, value: 1 - days, to: .now) ?? .now)
        return localStats.filter { $0.key >= oldest }
    }

    // MARK: Sync

    /// Takes another device's groups (SYNC.md): per group the newer copy wins; `adopt` replaces ours. True when this
    /// Mac has something newer that the other device should get.
    func merge(remote: [CooldownGroup], adopt: Bool) -> Bool {
        let before = allGroups
        if adopt {
            allGroups = remote
        } else {
            for group in remote {
                if let index = allGroups.firstIndex(where: { $0.id == group.id }) {
                    if group.updatedAt > allGroups[index].updatedAt { allGroups[index] = group }
                } else {
                    allGroups.append(group)
                }
            }
        }
        let cutoff = Date.now.cooldownMillis - 30 * 86_400_000
        allGroups.removeAll { $0.deleted && $0.updatedAt < cutoff }
        if allGroups != before { save() }
        let theirs = Dictionary(remote.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: max)
        return !adopt && before.contains { (theirs[$0.id] ?? -1) < $0.updatedAt }
    }

    func setRemoteStats(device: String, days: [String: [String: [Int]]]) {
        remoteStats[device] = days
        saveStats()
    }

    func clearRemoteStats() {
        remoteStats = [:]
        saveStats()
    }

    // MARK: Saving

    private struct Saved: Codable {
        var groups: [CooldownGroup]
        var apps: [String: [String]]
    }

    private struct SavedStats: Codable {
        var local: [String: [String: [Int]]]
        var remote: [String: [String: [String: [Int]]]]
    }

    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Clawdio/Cooldown")

    private func load() {
        if let data = try? Data(contentsOf: Self.folder.appending(path: "groups.json")),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            allGroups = saved.groups
            apps = saved.apps
        }
        if let data = try? Data(contentsOf: Self.folder.appending(path: "stats.json")),
           let saved = try? JSONDecoder().decode(SavedStats.self, from: data) {
            localStats = saved.local
            remoteStats = saved.remote
        }
    }

    private func save() {
        write(Saved(groups: allGroups, apps: apps), to: "groups.json")
    }

    private func saveStats() {
        write(SavedStats(local: localStats, remote: remoteStats), to: "stats.json")
    }

    private func write(_ value: some Encodable, to name: String) {
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: Self.folder.appending(path: name), options: .atomic)
        } catch {
            UsageModel.diag("cooldown: could not save \(name): \(error.localizedDescription)")
        }
    }
}

/// What the Cooldown window shows.
enum CooldownDestination: Hashable {
    case group(String)
    case stats
    case settings
}

#if DEBUG
extension CooldownStore {
    /// For `--cooldown-stats <png>`: two made-up groups and four weeks of numbers that go down, in memory only.
    func useSampleStats() {
        var youtube = CooldownGroup(id: "yt", name: "YouTube", colorSlot: 1)
        youtube.sites = ["youtube.com"]
        var doom = CooldownGroup(id: "doom", name: "Doom", colorSlot: 0)
        doom.sites = ["x.com"]
        allGroups = [doom, youtube]
        var days: [String: [String: [Int]]] = [:]
        for back in 0..<28 {
            let day = Self.dayKey(Calendar.current.date(byAdding: .day, value: -back, to: .now)!)
            let wave = Double((back * 7) % 5) / 4
            let ytMinutes = 25 + Double(back) * 2.2 + wave * 12, doomMinutes = 12 + Double(back) * 1.1 + wave * 6
            days[day] = [
                "yt": [6 + back / 4, 1 + back % 3, 2 + back / 7, 0, 0, 3 - min(back / 8, 3), Int(ytMinutes * 60)],
                "doom": [9 + back / 3, 2 + back % 4, 3 + back / 6, 0, 0, 4 - min(back / 7, 4), Int(doomMinutes * 60)],
            ]
        }
        localStats = days
        remoteStats = [:]
    }
}
#endif

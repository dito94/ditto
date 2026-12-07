import AppKit
import Charts
import SwiftUI

/// The Cooldown window: groups (timers, schedule, apps, websites), stats, and settings (sync with the phone,
/// browser access). Opened from the notch panel's Cooldown page.
@MainActor
enum CooldownWindow {
    private static var window: NSWindow?

    static func show(group: String? = nil) {
        let store = CooldownStore.shared
        if let group {
            store.selection = .group(group)
        } else if store.selection == nil {
            store.selection = store.groups.first.map { .group($0.id) } ?? .settings
        }
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Cooldown"
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 720, height: 480)
            let host = NSHostingView(rootView: CooldownMainView(store: store))
            host.sceneBridgingOptions = [.toolbars, .title] // the "+" button and the titles reach the window
            window.contentView = host
            window.center()
            window.setFrameAutosaveName("Cooldown")
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

private let sessionOptions = [30, 60, 90, 120, 180, 240, 300, 420, 600, 900, 1200, 1800, 2700, 3600]
private let cooldownOptions = [60, 120, 300, 600, 900, 1200, 1500, 1800, 2700, 3600, 5400, 7200, 10800, 14400]
private let breatherOptions = [0, 5, 10, 15, 20, 30]

private struct CooldownMainView: View {
    @Bindable var store: CooldownStore

    var body: some View {
        let now = store.now.cooldownMillis
        NavigationSplitView {
            List(selection: $store.selection) {
                Section("Groups") {
                    ForEach(store.groups) { group in
                        HStack(spacing: 8) {
                            Circle().fill(CooldownPalette.color(group.colorSlot)).frame(width: 8, height: 8)
                            Text(group.displayName).lineLimit(1)
                            Spacer(minLength: 4)
                            if let left = cooldownTimeLeft(group.phase(at: now), now: now) {
                                Text(left).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .tag(CooldownDestination.group(group.id))
                    }
                }
                Section {
                    Label("Stats", systemImage: "chart.bar").tag(CooldownDestination.stats)
                    Label("Settings", systemImage: "gearshape").tag(CooldownDestination.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .toolbar {
                ToolbarItem {
                    Button {
                        store.selection = .group(store.addGroup().id)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("New group")
                }
            }
        } detail: {
            switch store.selection {
            case .group(let id)?:
                if let group = store.groups.first(where: { $0.id == id }) {
                    GroupEditor(store: store, group: group).id(id)
                } else {
                    ContentUnavailableView("No group", systemImage: "hourglass")
                }
            case .stats?:
                StatsView(store: store)
            case .settings?:
                SettingsView(store: store)
            case nil:
                ContentUnavailableView("Cooldown", systemImage: "hourglass",
                                       description: Text("Add a group with + to limit apps and websites."))
            }
        }
    }
}

// MARK: - A group

private struct GroupEditor: View {
    let store: CooldownStore
    let group: CooldownGroup
    @State private var name: String
    @State private var newSite = ""
    @State private var choosingApps = false

    init(store: CooldownStore, group: CooldownGroup) {
        self.store = store
        self.group = group
        _name = State(initialValue: group.name)
    }

    var body: some View {
        let now = store.now.cooldownMillis
        let phase = group.phase(at: now)
        Form {
            Section { hero(phase, now: now) }

            Section("Rules") {
                Picker("Session", selection: binding(\.sessionSeconds)) {
                    ForEach(options(sessionOptions, group.sessionSeconds), id: \.self) { Text(CooldownFormat.duration($0)).tag($0) }
                }
                Picker("Cooldown", selection: binding(\.cooldownSeconds)) {
                    ForEach(options(cooldownOptions, group.cooldownSeconds), id: \.self) { Text(CooldownFormat.duration($0)).tag($0) }
                }
                Picker(selection: binding(\.breatherSeconds)) {
                    ForEach(options(breatherOptions, group.breatherSeconds), id: \.self) { Text($0 == 0 ? "Off" : "\($0) s").tag($0) }
                } label: {
                    Text("Breather")
                    Text("A breath and a choice before each session")
                }
                Picker(selection: binding(\.emergencyUnlocks)) {
                    ForEach(1...5, id: \.self) { Text("\($0) a day").tag($0) }
                } label: {
                    Text("Emergency unlocks")
                    Text("Times a day a cooldown can be ended early")
                }
                Toggle(isOn: Binding(get: { group.schedule != nil },
                                     set: { on in store.update(group.id) { $0.schedule = on ? CooldownSchedule() : nil } })) {
                    Text("Schedule")
                    Text(group.schedule.map(CooldownFormat.schedule) ?? "Limits apply all the time")
                }
                if let schedule = group.schedule {
                    LabeledContent("Days") {
                        DaySelector(days: schedule.days) { day in
                            store.update(group.id) { $0.schedule?.days.formSymmetricDifference([day]) }
                        }
                    }
                    DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: time(\.end), displayedComponents: .hourAndMinute)
                }
            }
            if case .session = phase {
                Text("Timer changes apply from the next session.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Apps") {
                ForEach(store.apps[group.id] ?? [], id: \.self) { bundleId in
                    let app = CooldownApp(bundleId: bundleId)
                    HStack {
                        Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                        Text(app.name)
                        Spacer()
                        removeButton { store.setApp(bundleId, in: group.id, on: false) }
                    }
                }
                Button("Choose Apps…") { choosingApps = true }
            }

            Section {
                ForEach(group.sites, id: \.self) { site in
                    HStack {
                        Text(site)
                        Spacer()
                        removeButton { store.setSite(site, in: group.id, on: false) }
                    }
                }
                HStack {
                    TextField("Add a website", text: $newSite, prompt: Text("youtube.com"))
                        .onSubmit(addSite)
                    Button("Add", action: addSite).disabled(CooldownStore.normalizeDomain(newSite) == nil)
                }
            } header: {
                Text("Websites")
            } footer: {
                Text("Works in Safari, Chrome, Brave, Edge, Arc and Vivaldi.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Group") {
                TextField("Name", text: $name)
                    .onChange(of: name) { _, value in store.update(group.id) { $0.name = value.trimmingCharacters(in: .whitespaces) } }
                HoldButton("Hold to delete this group", role: .destructive) {
                    store.delete(group.id)
                    store.selection = store.groups.first.map { .group($0.id) }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(group.displayName)
        .sheet(isPresented: $choosingApps) { AppPicker(store: store, groupId: group.id) }
    }

    @ViewBuilder
    private func hero(_ phase: CooldownPhase, now: CooldownMillis) -> some View {
        VStack(spacing: 14) {
            CooldownRing(group: group, phase: phase, now: now, size: 150, lineWidth: 8) {
                VStack(spacing: 2) {
                    Text(phaseName(phase)).font(.callout).foregroundStyle(.secondary)
                    Text(cooldownTimeLeft(phase, now: now) ?? heroValue(phase))
                        .font(.system(size: 30, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
            }
            Text(cooldownStatus(group, phase)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if case .cooldown = phase {
                let left = store.emergencyUnlocksLeft(group)
                if left > 0 {
                    HoldButton("Hold for an emergency unlock") { store.emergencyUnlock(group.id) }.frame(maxWidth: 260)
                }
                Text(left > 0 ? "\(left) of \(group.emergencyUnlocks) left today" : "No emergency unlocks left today")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private func phaseName(_ phase: CooldownPhase) -> String {
        switch phase {
        case .ready: "Ready"
        case .session: "Session"
        case .cooldown: "Cooldown"
        case .offSchedule: "Off schedule"
        }
    }

    private func heroValue(_ phase: CooldownPhase) -> String {
        switch phase {
        case .ready: CooldownFormat.compact(group.sessionSeconds)
        default: "Free"
        }
    }

    private func binding(_ field: WritableKeyPath<CooldownGroup, Int>) -> Binding<Int> {
        Binding(get: { group[keyPath: field] }, set: { value in store.update(group.id) { $0[keyPath: field] = value } })
    }

    /// A schedule time as a date today, for the time picker.
    private func time(_ field: WritableKeyPath<CooldownSchedule, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = group.schedule?[keyPath: field] ?? 0
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.update(group.id) { $0.schedule?[keyPath: field] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
            })
    }

    private func options(_ list: [Int], _ current: Int) -> [Int] {
        list.contains(current) ? list : (list + [current]).sorted()
    }

    private func addSite() {
        guard let domain = CooldownStore.normalizeDomain(newSite) else { return }
        store.setSite(domain, in: group.id, on: true)
        newSite = ""
    }

    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("Remove")
    }
}

/// An installed app, as shown in the lists.
struct CooldownApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage

    init(bundleId: String) {
        id = bundleId
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = bundleId
            icon = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
    }

    init(url: URL, bundleId: String) {
        id = bundleId
        name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Every app in the Applications folders (and one folder deep inside them), Ditto itself left out.
    static func installed() async -> [CooldownApp] {
        await Task.detached(priority: .userInitiated) {
            let files = FileManager.default
            let roots = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                         NSHomeDirectory() + "/Applications"]
            var seen = Set<String>()
            var found: [CooldownApp] = []
            func add(_ url: URL) {
                guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                      seen.insert(id).inserted else { return }
                found.append(CooldownApp(url: url, bundleId: id))
            }
            for root in roots {
                for item in (try? files.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)) ?? [] {
                    if item.pathExtension == "app" {
                        add(item)
                    } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        (try? files.contentsOfDirectory(at: item, includingPropertiesForKeys: nil))?.forEach(add)
                    }
                }
            }
            return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }.value
    }
}

private struct AppPicker: View {
    let store: CooldownStore
    let groupId: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var installed: [CooldownApp]?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search apps", text: $query).textFieldStyle(.roundedBorder)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
            if let installed {
                List(installed.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { app in
                    let chosen = store.apps[groupId]?.contains(app.id) == true
                    // Picking an app that is in another group moves it here.
                    let other = chosen ? nil : store.group(forApp: app.id)
                    Toggle(isOn: Binding(get: { chosen }, set: { store.setApp(app.id, in: groupId, on: $0) })) {
                        HStack {
                            Image(nsImage: app.icon).resizable().frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name)
                                if let other { Text("In \(other.displayName)").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 440, height: 540)
        .task { installed = await CooldownApp.installed() }
    }
}

/// Acts only after being held down, filling up meanwhile: for actions that should take a deliberate decision.
private struct HoldButton: View {
    let title: String
    var role: ButtonRole?
    let action: () -> Void
    @State private var progress: CGFloat = 0

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        let tint: Color = role == .destructive ? .red : .primary
        Text(title)
            .font(.callout.weight(.medium))
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(tint.opacity(0.08))
                        Capsule().fill(tint.opacity(0.16)).frame(width: proxy.size.width * progress)
                    }
                }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: 0.9, maximumDistance: 40) {
                action()
            } onPressingChanged: { pressing in
                withAnimation(pressing ? .linear(duration: 0.9) : .easeOut(duration: 0.2)) { progress = pressing ? 1 : 0 }
            }
            .help("Press and hold")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text(title), action)
    }
}

/// Seven round day toggles, Monday first.
private struct DaySelector: View {
    let days: Set<Int>
    let toggle: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let on = days.contains(day)
                Button { toggle(day) } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[day % 7])
                        .font(.callout.weight(.medium))
                        .frame(width: 28, height: 28)
                        .foregroundStyle(on ? Color.white : Color.secondary)
                        .background(Circle().fill(on ? Color.accentColor : Color.primary.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help(Calendar.current.weekdaySymbols[day % 7])
            }
        }
    }
}

// MARK: - Stats

/// The chosen period's full days next to the same number of days before them. Today is still going, so it shows only
/// in the chart and as "today so far", never in averages or comparisons. Days before a stat was first counted have no
/// data rather than zero, so averages only use the days that have it.
@MainActor
private struct StatsSummary {
    let store: CooldownStore
    let groups: [CooldownGroup]
    let period: Int
    let today: Date
    let days: [Date]
    let previous: [Date]
    private let firstTime: String?
    private let firstCount: String?

    init(store: CooldownStore, groups: [CooldownGroup], period: Int, today: Date) {
        self.store = store
        self.groups = groups
        self.period = period
        self.today = today
        let calendar = Calendar.current
        days = (1...period).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        previous = ((period + 1)...(2 * period)).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        firstTime = store.firstDay(.seconds)
        firstCount = store.firstDay(.opened)
    }

    private func count(_ day: Date, _ group: CooldownGroup, _ stat: CooldownStat) -> Int {
        store.count(day: CooldownStore.dayKey(day), group: group.id, stat: stat)
    }

    func seconds(_ group: CooldownGroup, _ day: Date) -> Int { count(day, group, .seconds) }
    func dayTotal(_ day: Date) -> Int { groups.reduce(0) { $0 + seconds($1, day) } }
    func hasTime(_ day: Date) -> Bool { firstTime.map { CooldownStore.dayKey(day) >= $0 } ?? false }
    func counted(_ day: Date) -> Bool { firstCount.map { CooldownStore.dayKey(day) >= $0 } ?? false }

    /// The period's full days that have times.
    var timedDays: [Date] { days.filter(hasTime) }
    var timeToday: Int? { hasTime(today) ? dayTotal(today) : nil }

    /// Average seconds a day over the days of `range` with times, for `group` or all groups; nil without any.
    func averageTime(_ range: [Date], group: CooldownGroup? = nil) -> Double? {
        let covered = range.filter(hasTime)
        guard !covered.isEmpty else { return nil }
        let chosen = group.map { [$0] } ?? groups
        let total = covered.reduce(0) { sum, day in sum + chosen.reduce(0) { $0 + seconds($1, day) } }
        return Double(total) / Double(covered.count)
    }

    func count(_ stat: CooldownStat, on day: Date) -> Int { groups.reduce(0) { $0 + count(day, $1, stat) } }
    func total(_ stat: CooldownStat, _ range: [Date]) -> Int { range.reduce(0) { $0 + count(stat, on: $1) } }

    /// Average a day over the days of `range` since counting began; nil without any.
    func perDay(_ range: [Date], _ stats: CooldownStat...) -> Double? {
        let countedDays = range.filter(counted)
        guard !countedDays.isEmpty else { return nil }
        return Double(stats.reduce(0) { $0 + total($1, countedDays) }) / Double(countedDays.count)
    }

    /// Every time a limited app or site came to the front: opened (with or without a breather), or blocked in a cooldown.
    func reachesPerDay(_ range: [Date]) -> Double? { perDay(range, .opened, .blocked) }
}

/// What the period is measured against: the same number of days before it. (The phone can also use Android's records
/// from before Cooldown; the Mac has none.)
private struct Baseline {
    let seconds: Double
    let period: Int
    var phrase: String { "the \(period) days before" }
    var title: String { "The \(period) days before" }
}

/// The change from `before` to `now` as a fraction (-0.3 is 30% less); nil when there's nothing to compare with.
private func change(_ now: Double?, _ before: Double?) -> Double? {
    guard let now, let before, before > 0 else { return nil }
    return (now - before) / before
}

private func percent(_ change: Double) -> Int { Int((abs(change) * 100).rounded()) }

/// "<1 min", "45 min", "2 h", "1 h 12 min".
private func formatTime(_ seconds: Int) -> String {
    let minutes = (seconds + 30) / 60
    if seconds <= 0 { return "0 min" }
    if minutes == 0 { return "<1 min" }
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
}

private func formatTime(_ seconds: Double) -> String { formatTime(Int(seconds.rounded())) }

/// "Enough for 2 films or 5 podcast episodes.": the time won back in the long-form things it could go to instead.
private func longForm(_ seconds: Int) -> String? {
    let minutes = seconds / 60
    let films = minutes / 120, episodes = minutes / 45, chapters = minutes / 20
    let parts = [
        films > 0 ? (films == 1 ? "a film" : "\(films) films") : nil,
        episodes > 0 ? (episodes == 1 ? "a podcast episode" : "\(episodes) podcast episodes") : nil,
        chapters > 0 && films == 0 ? (chapters == 1 ? "a book chapter" : "\(chapters) book chapters") : nil,
    ].compactMap { $0 }.prefix(2)
    return parts.isEmpty ? nil : "Enough for \(parts.joined(separator: " or "))."
}

/// "Sunday" within the last week, else "Sun 19 Oct".
private func dayName(_ day: Date, today: Date) -> String {
    let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: today) ?? today
    return day > weekAgo
        ? day.formatted(Date.FormatStyle().weekday(.wide).locale(Fmt.locale))
        : day.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).locale(Fmt.locale))
}

// Status colors, fixed in both appearances, always next to an arrow and words, never alone.
private let goodColor = Color(red: 0x0C / 255, green: 0xA3 / 255, blue: 0x0C / 255)
private let badColor = Color(red: 0xD0 / 255, green: 0x3B / 255, blue: 0x3B / 255)

private func statusColor(_ change: Double, upIsGood: Bool = false) -> Color {
    if percent(change) == 0 { return .secondary }
    return (change > 0) == upIsGood ? goodColor : badColor
}

/// A card on the stats page; `tint` washes it in a color for the cards that lead.
private struct StatsCard<Content: View>: View {
    var tint: Color?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tint?.opacity(0.14) ?? Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A card's small spaced-out title.
private struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(1.3).foregroundStyle(.secondary)
    }
}

/// A white arrow on a green disc when the change is good, on red when it isn't, next to the words.
private struct TrendBadge: View {
    let change: Double
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: change < 0 ? "arrow.down" : "arrow.up")
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(statusColor(change), in: Circle())
    }
}

/// "↓ 12% less than the 7 days before": the arrow carries the status color, the words stay in the text colors.
private struct ChangeLine: View {
    let change: Double
    var comparedWith: String?

    var body: some View {
        let amount = percent(change)
        HStack(spacing: 3) {
            if amount > 0 { Text(change < 0 ? "↓" : "↑").fontWeight(.bold).foregroundStyle(statusColor(change)) }
            Group {
                if amount == 0 {
                    Text(comparedWith.map { "Same as \($0)" } ?? "Same")
                } else if let comparedWith {
                    Text("\(amount)% \(change < 0 ? "less" : "more") than \(comparedWith)")
                } else {
                    Text("\(amount)%")
                }
            }
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}

/// Before and now as two bars on one scale: the step down (or up) at a glance.
private struct CompareBars: View {
    let rows: [(label: String, seconds: Double)]

    var body: some View {
        let top = max(rows.map(\.seconds).max() ?? 1, 1)
        VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                let now = index == rows.count - 1
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.label).foregroundStyle(now ? .primary : .secondary)
                        Spacer()
                        Text(formatTime(row.seconds)).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.callout)
                    Capsule().fill(Color.primary.opacity(0.08)).frame(height: 10)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(now ? Color.accentColor : Color.accentColor.opacity(0.35))
                                    .frame(width: max(10, proxy.size.width * row.seconds / top))
                            }
                        }
                }
            }
        }
    }
}

private struct StatsView: View {
    let store: CooldownStore
    /// Off only for the debug picture, which can't draw inside a scroll view.
    var scrolls = true
    @State private var period = 7
    @State private var selectedDate: Date?

    var body: some View {
        let summary = StatsSummary(
            store: store,
            // Groups always run in color order, so a group keeps its place as well as its color.
            groups: store.groups.sorted { $0.colorSlot < $1.colorSlot },
            period: period,
            today: Calendar.current.startOfDay(for: store.now)
        )
        let baseline = summary.averageTime(summary.previous).flatMap { $0 > 0 ? Baseline(seconds: $0, period: period) : nil }
        let won = baseline.flatMap { wonBack(summary, $0) }.flatMap { $0 >= 60 ? $0 : nil }
        let lines = highlights(summary)
        let page = VStack(alignment: .leading, spacing: 14) {
            Picker("Period", selection: $period) {
                Text("7 days").tag(7)
                Text("30 days").tag(30)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            verdict(summary, baseline)
            pair {
                if let won, let baseline { wonBackCard(won, baseline) }
                letGoCard(summary)
            }
            daily(summary, baseline)
            pair {
                if !lines.isEmpty { highlightsCard(lines) }
                activityCard(summary)
            }
            if !summary.groups.isEmpty { groupsCard(summary) }
        }
        .padding(24)
        Group {
            if scrolls { ScrollView { page } } else { page }
        }
        .navigationTitle("Stats")
    }

    /// Two cards side by side, the same height, when the window is wide enough; one above the other when it isn't.
    private func pair<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let cards = content()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { cards }.frame(minWidth: 600).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 14) { cards }
        }
    }

    /// Seconds won back on the period's timed days against `baseline`; negative when more time went in.
    private func wonBack(_ summary: StatsSummary, _ baseline: Baseline) -> Int? {
        let covered = summary.timedDays
        guard !covered.isEmpty else { return nil }
        return Int((Double(covered.count) * baseline.seconds - Double(covered.reduce(0) { $0 + summary.dayTotal($1) })).rounded())
    }

    /// The answer first: is the time in the limited apps and sites going down? A verdict, the step from before to now.
    private func verdict(_ summary: StatsSummary, _ baseline: Baseline?) -> some View {
        let time = summary.averageTime(summary.days)
        let delta = change(time, baseline?.seconds)
        let big = Font.system(size: 54, weight: .semibold, design: .rounded)
        return StatsCard(tint: .accentColor) {
            Eyebrow("Time in limited apps and sites")
            if let time, let baseline, let delta {
                let amount = percent(delta)
                HStack(spacing: 14) {
                    if amount > 0 { TrendBadge(change: delta, size: 46) }
                    Text(amount == 0 ? "No change" : delta < 0 ? "Down \(amount)%" : "Up \(amount)%").font(big).monospacedDigit()
                }
                .padding(.top, 12)
                Text("\(formatTime(time)) a day, \(amount == 0 ? "the same as" : delta < 0 ? "down from" : "up from") \(formatTime(baseline.seconds)) \(baseline.phrase)")
                    .font(.title3)
                    .padding(.top, 6)
                CompareBars(rows: [(baseline.title, baseline.seconds), ("Last \(summary.period) days", time)])
                    .padding(.top, 20)
                // Only the absolute let-gos here: a heavier week is said plainly, not scolded.
                let letGo = summary.total(.letGo, summary.days)
                let total = summary.timedDays.reduce(0) { $0 + summary.dayTotal($1) }
                Text("\(formatTime(total)) over the \(summary.timedDays.count) days" + (letGo > 0 ? " · let go \(letGo) \(letGo == 1 ? "time" : "times")" : ""))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.top, 16)
            } else if let time {
                Text(formatTime(time)).font(big).monospacedDigit().padding(.top, 10)
                Text("a day over the last \(summary.timedDays.count) full days. The trend starts once there's a period to compare with.")
                    .font(.title3)
            } else {
                Text(summary.timeToday.map(formatTime) ?? "—").font(big).monospacedDigit().padding(.top, 10)
                Text("today so far. Averages and trends start after your first full day.").font(.title3)
            }
            if let today = summary.timeToday, time != nil {
                Text("Today so far: \(formatTime(today))").monospacedDigit().foregroundStyle(.secondary).padding(.top, 6)
            }
        }
    }

    /// Time won back, said as the long-form things it could become.
    private func wonBackCard(_ seconds: Int, _ baseline: Baseline) -> some View {
        StatsCard(tint: .teal) {
            Eyebrow("Time won back")
            Text(formatTime(seconds)).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit().padding(.top, 10)
            Text("in the last \(period) days, compared with \(baseline.phrase)").foregroundStyle(.secondary)
            if let line = longForm(seconds) {
                Text(line).font(.headline).padding(.top, 12)
            }
        }
    }

    /// The opens that didn't happen. Counted, not as a share: as the habit fades, the opens that remain are the
    /// deliberate ones, so the share of let-gos falls even while things improve (Haliburton et al., CHI 2024).
    private func letGoCard(_ summary: StatsSummary) -> some View {
        let letGo = summary.total(.letGo, summary.days)
        let opened = summary.total(.sessions, summary.days)
        return StatsCard {
            Eyebrow("Let go")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(letGo)").font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(letGo == 1 ? "time you chose “Not now”" : "times you chose “Not now”").foregroundStyle(.secondary)
            }
            .padding(.top, 10)
            if letGo + opened > 0 {
                if letGo + opened <= 60 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 12, maximum: 12), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(0..<(letGo + opened), id: \.self) { index in
                            if index < letGo {
                                Circle().fill(Color.accentColor).frame(width: 12, height: 12)
                            } else {
                                Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5).frame(width: 12, height: 12)
                            }
                        }
                    }
                    .padding(.top, 14)
                    .accessibilityElement()
                    .accessibilityLabel("\(letGo) let go, \(opened) opened")
                } else {
                    GeometryReader { proxy in
                        HStack(spacing: 2) {
                            Rectangle().fill(Color.accentColor)
                                .frame(width: max(2, (proxy.size.width - 2) * Double(letGo) / Double(letGo + opened)))
                            Rectangle().fill(Color.secondary.opacity(0.3))
                        }
                    }
                    .frame(height: 12)
                    .clipShape(Capsule())
                    .padding(.top, 14)
                }
                HStack(spacing: 16) {
                    Label { Text("Let go \(letGo)") } icon: { Circle().fill(Color.accentColor).frame(width: 9, height: 9) }
                    Label { Text("Opened \(opened)") } icon: { Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5).frame(width: 9, height: 9) }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.top, 10)
            }
            Text("Each one is an open that didn't happen.").font(.callout).foregroundStyle(.secondary).padding(.top, 10)
        }
    }

    /// The full days as columns in the accent color plus today, lighter while it's still going, with the dashed line for
    /// how it was before; the headline says what the chart shows.
    private func daily(_ summary: StatsSummary, _ baseline: Baseline?) -> some View {
        let chartDays = summary.days + [summary.today]
        let top = niceTop(max(chartDays.map { Double(summary.dayTotal($0)) / 60 }.max() ?? 0, (baseline?.seconds ?? 0) / 60))
        let timed = summary.timedDays
        let headline: String
        if timed.isEmpty {
            headline = "Daily time"
        } else if let baseline {
            let under = timed.filter { Double(summary.dayTotal($0)) < baseline.seconds }.count
            headline = "Under the previous \(period) days' average on \(under) of \(timed.count) days"
        } else if let calm = timed.min(by: { summary.dayTotal($0) < summary.dayTotal($1) }) {
            headline = "Calmest day: \(dayName(calm, today: summary.today)), \(formatTime(summary.dayTotal(calm)))"
        } else {
            headline = "Daily time"
        }
        return StatsCard {
            Eyebrow("Daily time")
            Text(headline).font(.title3.weight(.semibold)).padding(.top, 6)
            Chart {
                ForEach(chartDays, id: \.self) { day in
                    BarMark(x: .value("Day", day, unit: .day), y: .value("Minutes", Double(summary.dayTotal(day)) / 60),
                            width: .fixed(period == 7 ? 28 : 10))
                        .foregroundStyle(day == summary.today ? Color.accentColor.opacity(0.4) : Color.accentColor)
                        .cornerRadius(period == 7 ? 6 : 3)
                }
                if let baseline {
                    RuleMark(y: .value("Before", baseline.seconds / 60))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("\(baseline.title) · \(formatTime(baseline.seconds))").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartYScale(domain: 0...top)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, top]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel { if let minutes = value.as(Double.self), minutes > 0 { Text(formatTime(Int(minutes * 60))) } }
                }
            }
            // Day labels only: no vertical grid lines.
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: period == 7 ? 1 : 7)) { _ in
                    AxisValueLabel(format: period == 7 ? .dateTime.weekday(.narrow) : .dateTime.day(), centered: true)
                }
            }
            .chartXSelection(value: $selectedDate)
            .frame(height: 220)
            .padding(.top, 16)
            Text(detail(summary)).font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.top, 8)
        }
    }

    /// A round top for the time scale, in minutes: 15, 30, 45, 60, 90…
    private func niceTop(_ minutes: Double) -> Double {
        Double([15, 30, 45, 60, 90, 120, 180, 240, 360, 480, 720, 1080, 1440].first { Double($0) >= minutes } ?? 1440)
    }

    private func detail(_ summary: StatsSummary) -> String {
        let chartDays = summary.days + [summary.today]
        guard let selectedDate, let day = chartDays.first(where: { Calendar.current.isDate($0, inSameDayAs: selectedDate) }) else {
            return summary.timeToday != nil ? "The lighter column is today so far · click a day for its numbers" : "Click a day for its numbers"
        }
        let title = day == summary.today
            ? "Today so far"
            : day.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).locale(Fmt.locale))
        guard summary.hasTime(day) else { return "\(title) · not counted yet" }
        let parts = summary.groups.count > 1
            ? summary.groups.compactMap { group in summary.seconds(group, day) > 0 ? "\(group.displayName) \(formatTime(summary.seconds(group, day)))" : nil }
            : []
        return ([title, formatTime(summary.dayTotal(day))] + parts).joined(separator: " · ")
    }

    /// A few plain sentences about the period, picked from what stands out.
    private func highlights(_ summary: StatsSummary) -> [String] {
        var out: [String] = []
        let before = "the \(summary.period) days before"
        let changes: [(group: CooldownGroup, change: Double)] = summary.groups.compactMap { group in
            change(summary.averageTime(summary.days, group: group), summary.averageTime(summary.previous, group: group)).map { (group, $0) }
        }
        if summary.groups.count > 1 {
            if let down = changes.min(by: { $0.change < $1.change }), down.change <= -0.1 {
                out.append("\(down.group.displayName) is down \(percent(down.change))% from \(before).")
            }
            if let up = changes.max(by: { $0.change < $1.change }), up.change >= 0.1 {
                out.append("\(up.group.displayName) is up \(percent(up.change))% from \(before).")
            }
        }
        if let reaches = change(summary.reachesPerDay(summary.days), summary.reachesPerDay(summary.previous)), reaches <= -0.1 {
            out.append("You reached for them \(percent(reaches))% less often than \(before).")
        }
        let timed = summary.timedDays
        if timed.count >= 3, let calm = timed.min(by: { summary.dayTotal($0) < summary.dayTotal($1) }) {
            out.append("Calmest day: \(dayName(calm, today: summary.today)), \(formatTime(summary.dayTotal(calm))).")
        }
        if let best = summary.days.filter(summary.counted).max(by: { summary.count(.letGo, on: $0) < summary.count(.letGo, on: $1) }),
           summary.count(.letGo, on: best) >= 2 {
            out.append("Most let-gos in a day: \(summary.count(.letGo, on: best)), on \(dayName(best, today: summary.today)).")
        }
        return Array(out.prefix(3))
    }

    private func highlightsCard(_ lines: [String]) -> some View {
        StatsCard {
            Eyebrow("Highlights")
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(Color.accentColor).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
            }
        }
    }

    /// How often the apps and sites come up: every reach for them, the sessions started, and the tries blocked.
    private func activityCard(_ summary: StatsSummary) -> some View {
        let columns: [(String, Double?, Double?)] = [
            ("Reached for", summary.reachesPerDay(summary.days), summary.reachesPerDay(summary.previous)),
            ("Sessions", summary.perDay(summary.days, .sessions), summary.perDay(summary.previous, .sessions)),
            ("Blocked", summary.perDay(summary.days, .blocked), summary.perDay(summary.previous, .blocked)),
        ]
        return StatsCard {
            Eyebrow("A day, on average")
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                    if index > 0 { Divider().padding(.horizontal, 12) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(column.0).font(.subheadline).foregroundStyle(.secondary)
                        Text(column.1.map { $0 >= 10 ? "\(Int($0.rounded()))" : String(format: "%.1f", $0) } ?? "—")
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        if let delta = change(column.1, column.2) { ChangeLine(change: delta).font(.caption) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 12)
            Text("Changes compare with the \(period) days before.").font(.caption).foregroundStyle(.secondary).padding(.top, 12)
        }
    }

    /// Each group's time a day against its own days before, and its days as small columns in its color.
    private func groupsCard(_ summary: StatsSummary) -> some View {
        StatsCard {
            Eyebrow("By group")
            ForEach(summary.groups) { group in
                let time = summary.averageTime(summary.days, group: group)
                let groupChange = change(time, summary.averageTime(summary.previous, group: group))
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Circle().fill(CooldownPalette.color(group.colorSlot)).frame(width: 10, height: 10)
                        Text(group.displayName).font(.headline)
                        Spacer()
                        Text(time.map { "\(formatTime($0)) a day" } ?? "—").fontWeight(.medium).monospacedDigit()
                    }
                    if let groupChange {
                        ChangeLine(change: groupChange, comparedWith: "the \(period) days before").font(.caption).padding(.leading, 18)
                    }
                    Chart(summary.days, id: \.self) { day in
                        BarMark(x: .value("Day", day, unit: .day), y: .value("Seconds", summary.seconds(group, day)), width: .fixed(period == 7 ? 10 : 5))
                            .foregroundStyle(CooldownPalette.color(group.colorSlot))
                            .cornerRadius(3)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 28)
                    .padding(.leading, 18)
                }
                .padding(.top, 14)
            }
            Text("Columns: the last \(period) full days.").font(.caption).foregroundStyle(.secondary).padding(.top, 12)
        }
    }
}

// MARK: - Settings

private struct SettingsView: View {
    let store: CooldownStore
    @State private var codeInput = ""
    @State private var codeError = false
    @State private var showCode = false

    var body: some View {
        let sync = store.sync!
        Form {
            Section {
                if sync.isPaired {
                    LabeledContent("Status", value: status(sync))
                    if showCode, let code = sync.code {
                        PairingCodeView(code: code)
                    } else {
                        Button("Show pairing code") { showCode = true }
                    }
                    HoldButton("Hold to stop syncing", role: .destructive) {
                        sync.stop()
                        showCode = false
                    }
                } else {
                    LabeledContent("Pair with your phone") {
                        Button("Show QR code") {
                            sync.createCode()
                            showCode = true
                        }
                    }
                    HStack {
                        TextField("Or type its code", text: $codeInput, prompt: Text("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX"))
                            .font(.system(.body, design: .monospaced))
                            .onSubmit(join)
                        Button("Pair", action: join).disabled(codeInput.isEmpty)
                    }
                    if codeError {
                        Text("That code isn't valid. Check it on your phone.").font(.callout).foregroundStyle(.red)
                    }
                }
            } header: {
                Text("Sync with your phone")
            } footer: {
                Text(footer(sync)).font(.caption).foregroundStyle(.secondary)
            }
            // The phone answered: the QR code has done its job.
            .onChange(of: sync.lastReceived) { _, received in
                if received != nil { showCode = false }
            }

            Section {
                Text("Cooldown reads the address of the front tab in Safari, Chrome, Brave, Edge, Arc and Vivaldi, and blanks it during a cooldown. macOS asks once for each browser.")
                    .font(.callout).foregroundStyle(.secondary)
                if !store.deniedBrowsers.isEmpty {
                    LabeledContent("No access", value: store.deniedBrowsers.compactMap { CooldownBrowsers.names[$0] }.sorted().joined(separator: ", "))
                    Button("Open Automation Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
            } header: {
                Text("Browsers")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }

    private func status(_ sync: CooldownSync) -> String {
        guard sync.connected else { return "Connecting…" }
        guard let last = sync.lastReceived else { return "Connected · waiting for your phone" }
        return "Connected · last update \(last.formatted(.relative(presentation: .named)))"
    }

    private func footer(_ sync: CooldownSync) -> String {
        if !sync.isPaired {
            return "Scan the QR code with Cooldown on your phone, or type the code it shows. A device whose groups don't limit anything yet takes the other's groups; otherwise both keep theirs."
        }
        if showCode { return "On your phone: Cooldown → Settings → Sync → Scan QR code." }
        return "Groups, timers, schedules and stats are shared; each device keeps its own apps. Updates go through ntfy.sh, encrypted on this Mac."
    }

    private func join() {
        codeError = !store.sync.join(codeInput)
        if !codeError { codeInput = "" }
    }
}

/// The pairing code as a QR code for the phone's camera, with the code itself under it for typing.
private struct PairingCodeView: View {
    let code: String

    var body: some View {
        VStack(spacing: 10) {
            if let qr = CooldownPairing.qrImage(for: code) {
                Image(decorative: qr, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 168, height: 168)
                    .padding(16)
                    // Dark on light even in dark mode: that's what scanners expect.
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
            Text(code)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

#if DEBUG
extension CooldownWindow {
    /// `Clawdio --cooldown-stats <png>`: the stats page on made-up numbers (nothing saved), to look at.
    static func statsSnapshot(to path: String, dark: Bool) -> Bool {
        let store = CooldownStore.shared
        store.useSampleStats()
        let view = StatsView(store: store, scrolls: false)
            .frame(width: 700, height: 1500)
            .background(dark ? Color(white: 0.12) : .white)
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }
}
#endif

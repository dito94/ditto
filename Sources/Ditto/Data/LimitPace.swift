import Foundation

/// The 5-hour limit's two alerts: 80 % and 95 % of the window used (sooner when the usage API's own severity says so).
enum LimitLevel: Int, Codable, Comparable {
    case warning = 80
    case critical = 95

    static func < (a: LimitLevel, b: LimitLevel) -> Bool { a.rawValue < b.rawValue }

    init?(percent: Double) {
        switch percent {
        case 95...: self = .critical
        case 80...: self = .warning
        default: return nil
        }
    }

    /// The usage API's verdict on a limit (`severity`; Claude Code's `status` for its pings). Its words aren't
    /// documented: warning-like and critical-like ones count, anything else ("normal", "allowed"…) says nothing.
    init?(severity: String?) {
        guard let word = severity?.lowercased() else { return nil }
        if ["crit", "exceed", "reject", "block", "reached", "danger"].contains(where: word.contains) {
            self = .critical
        } else if ["warn", "approach", "elevated", "high", "caution"].contains(where: word.contains) {
            self = .warning
        } else {
            return nil
        }
    }
}

/// Where the 5-hour window is heading at the pace of the last hour.
struct PaceForecast: Equatable {
    /// Percent of the window used per hour, over the last hour (or since the window began).
    let perHour: Double
    /// When it would reach 100 % at this pace — only when that comes before the reset (to 5 minutes).
    let fullAt: Date?
    /// Where it would stand at the reset at this pace (at most 100).
    let atReset: Double
    let resetsAt: Date

    var runsOut: Bool { fullAt != nil }

    /// "Claude 7d full ~Thu 11 AM · resets Sun 2 PM", or "Claude 5h lasts at this pace · ~64% at reset" (hover card).
    func sentence(_ name: String, _ time: (Date) -> String) -> String {
        if let fullAt { return "\(name) full ~\(time(fullAt)) · resets \(time(resetsAt))" }
        return "\(name) lasts at this pace · ~\(Int(atReset))% at reset"
    }

    /// The panel's tooltips: "full ~15:40 at this pace" / "lasts at this pace".
    func short(_ time: (Date) -> String) -> String {
        fullAt.map { "full ~\(time($0)) at this pace" } ?? "lasts at this pace"
    }
}

extension PaceForecast {
    /// The windows whose readings aren't kept (the weekly ones, Codex's and Gemini's): their average pace since they
    /// began, carried on to the reset. nil = can't tell yet: no reset time, less than a fifth of the window gone
    /// (an hour of five, a day and a half of a week), nothing used, or already at 100 %.
    static func steady(percent: Double, resetsAt: Date?, minutes: Int, now: Date = .now) -> PaceForecast? {
        let length = TimeInterval(minutes * 60)
        guard let end = resetsAt, end > now, percent > 0, percent < 100 else { return nil }
        let elapsed = length - end.timeIntervalSince(now)
        guard elapsed >= length / 5, elapsed <= length else { return nil }
        let perHour = percent / elapsed * 3600
        let atReset = percent * length / elapsed
        var fullAt: Date?
        if atReset > 100 {
            // Up to the next hour for a window of days, the next 5 minutes for one of hours; never past the reset.
            let step: TimeInterval = minutes >= 1440 ? 3600 : 300
            let eta = now.addingTimeInterval((100 - percent) / perHour * 3600)
            let rounded = Date(timeIntervalSinceReferenceDate: (eta.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
            if rounded < end { fullAt = rounded }
        }
        return PaceForecast(perHour: (perHour * 10).rounded() / 10, fullAt: fullAt, atReset: min(100, atReset).rounded(), resetsAt: end)
    }
}

/// A limit crossed 80 % or 95 %: what the mascot's bubble says about it.
struct LimitAlert {
    let level: LimitLevel
    let percent: Double
    let resetsAt: Date?
    let pace: PaceForecast?
    /// Which limit: "5h" (Claude's), "Claude 7d", "Gemini 5h"…
    var name = "5h"

    /// Claude's 5-hour window: the mascots have lines that name it.
    var isFiveHour: Bool { name == "5h" }

    /// First line when a mascot has no lines of its own for it.
    var line: String {
        level == .critical ? "Almost out of the \(name) limit!" : "Heads up: the \(name) limit is filling up!"
    }

    /// Second line: where the window stands, when it runs out at this pace, and when it resets.
    var detail: String {
        // Same clock as the rest of the notch.
        let clock = { (date: Date) in Strings.moment(date) }
        if percent >= 100 { return "\(name) limit reached" + (resetsAt.map { " · resets \(clock($0))" } ?? "") }
        let used = "\(name) limit at \(Int(percent.rounded()))%"
        let reset = resetsAt.map { " · resets \(clock($0))" } ?? ""
        return used + (pace?.fullAt.map { " · full ~\(clock($0))" } ?? "") + reset
    }
}

/// The current 5-hour window's readings, for the pace forecast and the limit alerts. Saved in UserDefaults
/// ("clawdio.limitPace") so a relaunch neither forgets the pace nor repeats an alert; starts over when the window resets.
/// Only readings that name their window's end (`resets_at`) are kept: the desktop app's copy doesn't, and takes it from the
/// reading before (`UsageSnapshot.completed`).
struct LimitPace: Codable {
    struct Sample: Codable {
        let t: Date
        let p: Double
    }

    /// End of the window these readings belong to.
    var resetsAt: Date?
    var samples: [Sample] = []
    /// Highest alert already given in this window (80 → 95), so each is said once.
    var alerted: LimitLevel?

    private static let key = "clawdio.limitPace"
    private static let window: TimeInterval = 5 * 3600
    /// How far back the pace is measured.
    private static let lookback: TimeInterval = 3600
    /// A reading every 5 minutes at least (when fresh ones come): a quiet spell then shows as one.
    private static let heartbeat: TimeInterval = 300
    /// 5 h of 2-minute readings, with room to spare.
    private static let maxSamples = 240

    static func load() -> LimitPace {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(LimitPace.self, from: data) else { return LimitPace() }
        return saved
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Starts over for a new window: this one's end has passed, or the reading names another end (more than 10 minutes
    /// apart: the same end can come back a moment off from another source). Returns whether it did.
    mutating func roll(to row: UsageRow?, now: Date) -> Bool {
        let end = row?.resetsAt.flatMap { $0 > now ? $0 : nil }
        if let current = resetsAt, current > now, end.map({ abs($0.timeIntervalSince(current)) <= 600 }) ?? true { return false }
        if resetsAt == nil, end == nil { return false }
        self = LimitPace(resetsAt: end)
        return true
    }

    /// Adds a reading taken at `time`: when it moved, or a heartbeat after 5 minutes. Within a window the percentage
    /// only grows, so a lower reading (another source, rounded differently) counts as the highest so far.
    mutating func record(_ percent: Double, at time: Date) -> Bool {
        let last = samples.last
        if let last, time <= last.t { return false }
        let value = max(percent, last?.p ?? 0)
        if let last, value - last.p < 0.05, time.timeIntervalSince(last.t) < Self.heartbeat { return false }
        samples.append(Sample(t: time, p: value))
        if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
        return true
    }

    /// The alert `row` calls for, if not given yet in this window: 80 % then 95 % — or sooner when the usage API's
    /// severity says so. A jump straight past 95 % gives only the second.
    mutating func alertDue(_ row: UsageRow) -> LimitLevel? {
        guard let level = [LimitLevel(percent: row.percent), LimitLevel(severity: row.severity)].compactMap({ $0 }).max() else { return nil }
        if let alerted, level <= alerted { return nil }
        alerted = level
        return level
    }

    /// The pace over the last hour (since the window began, if later), carried on to the reset. nil = can't tell yet:
    /// no window, a reading older than 15 minutes, less than 10 minutes of window, or already at 100 %.
    func forecast(now: Date) -> PaceForecast? {
        guard let end = resetsAt, end > now, let last = samples.last,
              now.timeIntervalSince(last.t) < 15 * 60, last.p < 100 else { return nil }
        let start = end.addingTimeInterval(-Self.window)
        let from = max(now.addingTimeInterval(-Self.lookback), start)
        let span = now.timeIntervalSince(from)
        guard span >= 10 * 60 else { return nil }
        // Up to now: the last reading still holds, so a pause slows the pace down as it goes on.
        let perHour = max(0, (last.p - percent(at: from, start: start)) / span * 3600)
        let atReset = min(100, last.p + perHour * end.timeIntervalSince(now) / 3600)
        var fullAt: Date?
        if perHour >= 0.5 {
            let eta = now.addingTimeInterval((100 - last.p) / perHour * 3600)
            // Up to the next 5 minutes: the forecast doesn't pretend to more, doesn't twitch between refreshes, and is never
            // a time already past.
            let rounded = Date(timeIntervalSinceReferenceDate: (eta.timeIntervalSinceReferenceDate / 300).rounded(.up) * 300)
            if rounded < end { fullAt = rounded }
        }
        return PaceForecast(perHour: (perHour * 10).rounded() / 10, fullAt: fullAt, atReset: atReset.rounded(), resetsAt: end)
    }

    /// The percentage at `date`, along straight lines between readings — from 0 % at the window's start, so a window
    /// first seen halfway through still has a pace.
    private func percent(at date: Date, start: Date) -> Double {
        var before = Sample(t: start, p: 0)
        for sample in samples {
            if sample.t >= date {
                let gap = sample.t.timeIntervalSince(before.t)
                guard gap > 0 else { return sample.p }
                return before.p + (sample.p - before.p) * max(0, date.timeIntervalSince(before.t)) / gap
            }
            before = sample
        }
        return before.p
    }
}

/// The alerts already given for the other limits (weekly, Codex's, Gemini's): 80 % then 95 %, once each per window.
/// Saved in UserDefaults ("clawdio.limitAlerts") so a relaunch doesn't repeat them.
struct LimitAlertLog: Codable, Equatable {
    struct Given: Codable, Equatable {
        var level: LimitLevel
        var end: Date?
    }

    var given: [String: Given] = [:]

    private static let key = "clawdio.limitAlerts"

    static func load() -> LimitAlertLog {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(LimitAlertLog.self, from: data) else { return LimitAlertLog() }
        return saved
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// The rows that call for an alert not given yet, the most serious (then the fullest) first; they count as given.
    mutating func due(_ rows: [UsageRow], now: Date) -> [(row: UsageRow, level: LimitLevel)] {
        var out: [(row: UsageRow, level: LimitLevel)] = []
        for row in rows {
            if let last = given[row.id], Self.over(last, row, now: now) { given[row.id] = nil }
            // A reading of a window that is over says nothing about the one that has begun.
            if let end = row.resetsAt, end <= now { continue }
            guard let level = [LimitLevel(percent: row.percent), LimitLevel(severity: row.severity)].compactMap({ $0 }).max(),
                  given[row.id].map({ $0.level < level }) ?? true else { continue }
            given[row.id] = Given(level: level, end: row.resetsAt)
            out.append((row, level))
        }
        return out.sorted { ($0.level, $0.row.percent) > ($1.level, $1.row.percent) }
    }

    /// Another window than the one the alert was about: its end has passed, the reading names an end more than an hour
    /// away from it, or the use has dropped well below the first alert (a reset ahead of time).
    private static func over(_ last: Given, _ row: UsageRow, now: Date) -> Bool {
        if let end = last.end {
            if end <= now { return true }
            if let named = row.resetsAt, abs(named.timeIntervalSince(end)) > 3600 { return true }
        }
        return row.percent < 70 && LimitLevel(severity: row.severity) == nil
    }
}

#if DEBUG
extension LimitPace {
    /// `Clawdio --pace-selftest`: the forecast and the alerts on made-up readings (nothing saved, no network).
    @MainActor static func selfTest() -> [String] {
        let now = Date.now
        var out: [String] = []
        func check(_ name: String, _ ok: Bool, _ info: String = "") { out.append("\(ok ? "ok  " : "FAIL") \(name)\(info.isEmpty ? "" : " — \(info)")") }
        func row(_ p: Double, _ end: Date?, severity: String? = nil) -> UsageRow {
            UsageRow(id: "session", title: "Session", percent: p, resetsAt: end, severity: severity)
        }
        func steady(perHour: Double, since: TimeInterval, end: Date, every: TimeInterval = 120) -> LimitPace {
            var pace = LimitPace(resetsAt: end)
            var t = now.addingTimeInterval(-since)
            while t <= now { _ = pace.record(perHour * (t.timeIntervalSince(end) + window) / 3600, at: t); t += every }
            return pace
        }
        let end = now.addingTimeInterval(3 * 3600) // window began 2 h ago

        // 25 %/h for 2 h: 50 % now, 100 % in 2 h — before the reset.
        let fast = steady(perHour: 25, since: 2 * 3600, end: end).forecast(now: now)
        check("steady 25%/h runs out", fast?.fullAt.map { abs($0.timeIntervalSince(now.addingTimeInterval(7200))) < 400 } ?? false,
              "\(fast?.perHour ?? -1)%/h, full \(fast?.fullAt.map { "\($0)" } ?? "never")")
        // 10 %/h: 20 % now, ~50 % at the reset.
        let slow = steady(perHour: 10, since: 2 * 3600, end: end).forecast(now: now)
        check("steady 10%/h lasts", slow?.fullAt == nil && slow.map { abs($0.atReset - 50) <= 1 } ?? false, "~\(slow?.atReset ?? -1)% at reset")
        // Busy until 50 minutes ago, then nothing (heartbeats only): the pace has nearly died out.
        var paused = LimitPace(resetsAt: end)
        var t = now.addingTimeInterval(-2 * 3600)
        while t <= now { _ = paused.record(min(30 * (t.timeIntervalSince(now) + 7200) / 3600, 35), at: t); t += 120 }
        let quiet = paused.forecast(now: now)
        check("pause slows the pace", (quiet?.perHour ?? 99) < 8 && quiet?.fullAt == nil, "\(quiet?.perHour ?? -1)%/h")
        // Seen for the first time halfway through: paced from the window's start.
        var late = LimitPace(resetsAt: end)
        _ = late.record(60, at: now.addingTimeInterval(-60))
        let fromStart = late.forecast(now: now)
        check("first reading mid-window", fromStart.map { $0.perHour > 20 && $0.runsOut } ?? false, "\(fromStart?.perHour ?? -1)%/h")
        // Window began 5 minutes ago: too early to tell.
        check("too early", steady(perHour: 40, since: 300, end: now.addingTimeInterval(5 * 3600 - 300)).forecast(now: now) == nil)
        // Last reading 20 minutes old: no forecast.
        var stale = steady(perHour: 25, since: 2 * 3600, end: end)
        stale.samples.removeLast(10)
        check("stale numbers", stale.forecast(now: now) == nil)
        // Lower reading from another source: kept at the highest so far.
        var jitter = LimitPace(resetsAt: end)
        _ = jitter.record(5, at: now.addingTimeInterval(-200))
        _ = jitter.record(3, at: now.addingTimeInterval(-100))
        check("never goes down", jitter.samples.map(\.p) == [5], "\(jitter.samples.map(\.p))")

        // Alerts: 80 then 95, once each; severity raises them sooner.
        var alerts = LimitPace(resetsAt: end)
        let seen = [79, 81, 84, 96, 99].map { alerts.alertDue(row($0, end)).map { "\($0)" } ?? "-" }
        check("alerts 80/95 once", seen == ["-", "warning", "-", "critical", "-"], seen.joined(separator: " "))
        var jump = LimitPace(resetsAt: end)
        check("jump past 95 gives one", jump.alertDue(row(97, end)) == .critical && jump.alertDue(row(98, end)) == nil)
        var severe = LimitPace(resetsAt: end)
        check("severity warning at 50%", severe.alertDue(row(50, end, severity: "warning")) == .warning)
        check("severity normal says nothing", LimitLevel(severity: "normal") == nil && LimitLevel(severity: "allowed") == nil)

        // Window changes: end passed, or another end named.
        var rolled = steady(perHour: 25, since: 3600, end: end)
        rolled.alerted = .warning
        check("same window kept", !rolled.roll(to: row(30, end.addingTimeInterval(30)), now: now) && rolled.alerted == .warning)
        check("new window resets", rolled.roll(to: row(2, end.addingTimeInterval(3 * 3600)), now: now) && rolled.samples.isEmpty && rolled.alerted == nil)
        var ended = LimitPace(resetsAt: now.addingTimeInterval(-10), samples: [Sample(t: now.addingTimeInterval(-600), p: 90)], alerted: .critical)
        check("ended window resets", ended.roll(to: row(90, now.addingTimeInterval(-10)), now: now) && ended.resetsAt == nil && ended.alerted == nil)

        // The usage API's severity words (made-up JSON): read when they're strings; anything else is ignored and never
        // costs the 5h number or the Fable bar.
        func decoded(_ json: String) -> UsageSnapshot? {
            (try? UsageAPI.decode(Data(json.utf8))).map { UsageSnapshot(response: $0, plan: nil) }
        }
        let worded = decoded(#"{"five_hour":{"utilization":82,"resets_at":"2026-10-14T16:00:00.5+00:00","severity":"warning"},"limits":[{"kind":"weekly_scoped","percent":3,"scope":{"model":{"display_name":"Fable"}},"severity":"normal"}]}"#)
        check("severity read", worded?.session?.severity == "warning" && worded?.rows.first { $0.id == "fable" }?.severity == "normal")
        let listed = decoded(#"{"five_hour":{"utilization":50},"limits":[{"kind":"five_hour","percent":50,"severity":"critical"}]}"#)
        check("severity from limits", listed?.session?.severity == "critical")
        let odd = decoded(#"{"five_hour":{"utilization":50,"severity":{"level":2}},"limits":[{"kind":"weekly_scoped","percent":3,"scope":{"model":{"display_name":"Fable"}},"severity":7}]}"#)
        check("odd severity ignored", odd?.session?.percent == 50 && odd?.session?.severity == nil && odd?.rows.contains { $0.id == "fable" } == true)

        // The 7-day limit (back on the plan on 2026-11-04): read with its reset and severity, between Session and Fable.
        let week = decoded(#"{"five_hour":{"utilization":8,"resets_at":"2026-11-05T00:59:59+00:00"},"seven_day":{"utilization":13,"resets_at":"2026-11-08T11:59:59.5+00:00"},"limits":[{"kind":"weekly_all","percent":13,"severity":"warning"},{"kind":"weekly_scoped","percent":0,"scope":{"model":{"display_name":"Fable"}},"severity":"normal"}]}"#)
        check("7 days read", week?.weekly?.percent == 13 && week?.weekly?.resetsAt != nil && week?.weekly?.severity == "warning")
        check("7 days between Session and Fable", week?.rows.map(\.id) == ["session", "weekly", "fable"])
        let fallback = UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 8, resetsAt: nil),
                                            UsageRow(id: "weekly", title: "Weekly", percent: 13, resetsAt: nil),
                                            UsageRow(id: "opus", title: "Opus", percent: 1, resetsAt: nil)], plan: nil, fetchedAt: now)
        check("7 days kept from fallbacks; Opus/Sonnet still hidden", fallback.weekly?.percent == 13 && !fallback.rows.contains { $0.id == "opus" })

        // The desktop app's copy names no window end and no plan: both stay from the live reading before it, while that
        // window runs and it is the same one.
        let live = UsageSnapshot(rows: [row(40, end, severity: "normal"), UsageRow(id: "weekly", title: "Weekly", percent: 13, resetsAt: now.addingTimeInterval(86400))],
                                 plan: "team", fetchedAt: now.addingTimeInterval(-300))
        func copy(_ percent: Double) -> UsageSnapshot { UsageSnapshot(rows: [row(percent, nil)], plan: nil, fetchedAt: now) }
        // The windows without a history (weekly, Codex, Gemini): the average since they began, and one alert per level.
        let week1 = 7 * 1440
        let half = now.addingTimeInterval(3.5 * 86400) // halfway through a week
        let runs = PaceForecast.steady(percent: 70, resetsAt: half, minutes: week1, now: now)
        // 70 % in 3.5 days: the last 30 % take 1.5 days.
        check("weekly pace runs out", runs?.fullAt.map { abs($0.timeIntervalSince(now.addingTimeInterval(1.5 * 86400))) <= 3600 } ?? false, "\(runs?.fullAt.map { "\($0)" } ?? "never")")
        let holds = PaceForecast.steady(percent: 30, resetsAt: half, minutes: week1, now: now)
        check("weekly pace lasts", holds?.fullAt == nil && holds?.atReset == 60, "~\(holds?.atReset ?? -1)% at reset")
        check("weekly pace too early to tell", PaceForecast.steady(percent: 20, resetsAt: now.addingTimeInterval(5.8 * 86400), minutes: week1, now: now) == nil
              && PaceForecast.steady(percent: 26, resetsAt: now.addingTimeInterval(4.1 * 3600), minutes: 300, now: now) == nil)
        check("no pace without a reset time, at 0 % or at 100 %", PaceForecast.steady(percent: 20, resetsAt: nil, minutes: week1, now: now) == nil
              && PaceForecast.steady(percent: 0, resetsAt: half, minutes: week1, now: now) == nil
              && PaceForecast.steady(percent: 100, resetsAt: half, minutes: week1, now: now) == nil)
        check("no pace when the reset is further than the window is long", PaceForecast.steady(percent: 20, resetsAt: now.addingTimeInterval(9 * 86400), minutes: week1, now: now) == nil)
        var log = LimitAlertLog()
        func other(_ id: String, _ p: Double, _ end: Date?) -> UsageRow { UsageRow(id: id, title: "", percent: p, resetsAt: end) }
        let given = [60, 82, 90, 96, 99].map { p in log.due([other("weekly", p, half)], now: now).first.map { "\($0.level)" } ?? "-" }
        check("weekly alerts 80/95 once", given == ["-", "warning", "-", "critical", "-"], given.joined(separator: " "))
        check("the same end a little off: same window", log.due([other("weekly", 99, half.addingTimeInterval(90))], now: now).isEmpty)
        check("next window alerts again", log.due([other("weekly", 85, half.addingTimeInterval(7 * 86400))], now: now).first?.level == .warning)
        check("used up, then reset early, then used again", {
            var early = LimitAlertLog()
            _ = early.due([other("weekly", 100, half)], now: now)
            _ = early.due([other("weekly", 2, half)], now: now)
            return early.due([other("weekly", 81, half)], now: now).count == 1
        }())
        check("several at once: the most serious first, all given", {
            var many = LimitAlertLog()
            let rows = [other("weekly", 84, half), other("codex/codex/10080", 97, half), other("fable", 88, half)]
            return many.due(rows, now: now).map(\.row.id) == ["codex/codex/10080", "fable", "weekly"] && many.due(rows, now: now).isEmpty
        }())
        check("saved and read back", (try? JSONDecoder().decode(LimitAlertLog.self, from: JSONEncoder().encode(log))) == log)
        let far = LimitAlert(level: .warning, percent: 82, resetsAt: half, pace: nil, name: "Claude 7d")
        check("the bubble names the limit", far.detail.hasPrefix("Claude 7d limit at 82% · resets ") && far.line.contains("Claude 7d") && !far.isFiveHour, far.detail)
        check("no \"5h\" line for another limit", AvatarCharacter.allCases.allSatisfy { character in
            [LimitLevel.warning, .critical].allSatisfy { level in
                (0..<12).allSatisfy { _ in
                    let said = Announcement(kind: .limit(level), line: far.line, detail: "", fiveHour: false)
                    return !LineDeck.namesFiveHours(LineDeck.shared.line(for: said, character: character) ?? "")
                }
            }
        })
        check("every way the mascots name the 5 hours is known", AvatarCharacter.allCases.allSatisfy { character in
            [LimitLevel.warning, .critical].allSatisfy { level in
                character.voice.pool(for: .limit(level)).1.allSatisfy { line in
                    line.range(of: "hour|\\b5 ?h", options: [.regularExpression, .caseInsensitive]) == nil || LineDeck.namesFiveHours(line)
                }
            }
        })
        check("its end past, a window's alert isn't given again and again", {
            var past = LimitAlertLog()
            let gone = now.addingTimeInterval(-5)
            _ = past.due([other("weekly", 85, now.addingTimeInterval(60))], now: now)
            return past.due([other("weekly", 85, gone)], now: now).isEmpty && past.due([other("weekly", 85, gone)], now: now).isEmpty
                && past.due([other("weekly", 85, half)], now: now).count == 1
        }())
        let over = UsageRow(id: "weekly", title: "Weekly", percent: 96, resetsAt: now.addingTimeInterval(-1), severity: "warning").current(at: now)
        check("a window that has reset shows 0 %", over.percent == 0 && over.resetsAt == nil && over.severity == nil && other("weekly", 85, half).current(at: now).percent == 85)
        let carried = copy(42).completed(from: live, now: now)
        check("local copy keeps the window's end, the plan and the other rows", carried.session?.percent == 42 && carried.session?.resetsAt == end
              && carried.plan == "team" && carried.weekly?.percent == 13 && carried.fetchedAt == now)
        check("completing it again changes nothing", copy(42).completed(from: carried, now: now) == carried)
        check("used less than before: another window, no end kept", copy(3).completed(from: live, now: now).session?.resetsAt == nil)
        check("window over: no end kept", copy(42).completed(from: live, now: end.addingTimeInterval(1)).session?.resetsAt == nil)
        return out
    }
}
#endif

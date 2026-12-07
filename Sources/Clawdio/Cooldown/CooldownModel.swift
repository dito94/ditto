import Foundation

// Cooldown's data, the same as on the phone app (shared through `CooldownSync`, see SYNC.md): groups of apps and
// websites with a session length and a cooldown, and an optional schedule. There is no pausing: the limits can't be
// switched off (removed 2026-11-10; an older phone's `pausedUntil` is ignored).

/// Wall-clock milliseconds, the unit the phone app uses too.
typealias CooldownMillis = Int64

extension Date {
    var cooldownMillis: CooldownMillis { CooldownMillis(timeIntervalSince1970 * 1000) }
    init(cooldownMillis millis: CooldownMillis) { self.init(timeIntervalSince1970: TimeInterval(millis) / 1000) }
}

/// Where a group's timer stands, derived from its stored timestamps alone.
enum CooldownPhase: Equatable {
    /// Opening one of its apps or sites starts a session.
    case ready
    case session(endsAt: CooldownMillis, cooldownEndsAt: CooldownMillis)
    /// Its apps are hidden and its sites blanked until `endsAt`.
    case cooldown(endsAt: CooldownMillis)
    /// Outside the schedule: free until `nextStart`.
    case offSchedule(nextStart: CooldownMillis?)
}

/// Days and hours when a group's limits apply; outside them its apps are free. ISO weekdays (Monday = 1) and minutes
/// after midnight. An end before the start runs past midnight; an end equal to the start means all day.
struct CooldownSchedule: Codable, Equatable {
    var days: Set<Int> = [1, 2, 3, 4, 5]
    var start = 9 * 60
    var end = 18 * 60

    func window(at now: CooldownMillis) -> (start: CooldownMillis, end: CooldownMillis)? {
        windows(around: now).first { now >= $0.start && now < $0.end }
    }

    func nextStart(after now: CooldownMillis) -> CooldownMillis? {
        windows(around: now).map(\.start).filter { $0 > now }.min()
    }

    /// Windows from yesterday (an overnight one may still be running) to a week ahead.
    private func windows(around now: CooldownMillis) -> [(start: CooldownMillis, end: CooldownMillis)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(cooldownMillis: now))
        return (-1...7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  days.contains(Self.isoWeekday(day, calendar)),
                  let startDate = calendar.date(bySettingHour: start / 60, minute: start % 60, second: 0, of: day),
                  let endDay = end > start ? day : calendar.date(byAdding: .day, value: 1, to: day),
                  let endDate = calendar.date(bySettingHour: end / 60, minute: end % 60, second: 0, of: endDay)
            else { return nil }
            return (startDate.cooldownMillis, endDate.cooldownMillis)
        }
    }

    static func isoWeekday(_ date: Date, _ calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }
}

/// Apps and websites that share one timer and one set of rules. Everything here is synced with the phone; the Mac's
/// own apps for the group live in `CooldownStore.apps`.
struct CooldownGroup: Codable, Equatable, Identifiable {
    /// The breather's length for groups that don't say otherwise, as in one sec's study (SYNC.md).
    static let defaultBreather = 10

    var id: String
    var name: String
    var sites: [String] = []
    var sessionSeconds = 120
    var cooldownSeconds = 1200
    /// How long the breather before a session lasts (`CooldownBreather`); 0 switches it off.
    var breatherSeconds = CooldownGroup.defaultBreather
    /// How many cooldowns a day can be ended early, on all devices together (`CooldownStore.emergencyUnlock`); 1 to 5.
    var emergencyUnlocks = 1
    var sessionEndsAt: CooldownMillis = 0
    var cooldownEndsAt: CooldownMillis = 0
    /// Nil: the limits apply all the time.
    var schedule: CooldownSchedule?
    /// The group's chart and ring color (`CooldownPalette`).
    var colorSlot = 0
    var updatedAt: CooldownMillis = 0
    /// Deleted groups stay as tombstones for a while, so the deletion reaches the phone.
    var deleted = false

    init(id: String, name: String, colorSlot: Int) {
        self.id = id
        self.name = name
        self.colorSlot = colorSlot
    }

    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled group" : name }

    func phase(at now: CooldownMillis) -> CooldownPhase {
        if let schedule, schedule.window(at: now) == nil { return .offSchedule(nextStart: schedule.nextStart(after: now)) }
        if now < sessionEndsAt { return .session(endsAt: sessionEndsAt, cooldownEndsAt: cooldownEndsAt) }
        if now < cooldownEndsAt { return .cooldown(endsAt: cooldownEndsAt) }
        return .ready
    }

    // Lenient decoding: a field the phone doesn't send yet takes its default.
    private enum CodingKeys: String, CodingKey {
        case id, name, sites, sessionSeconds, cooldownSeconds, breatherSeconds, emergencyUnlocks, sessionEndsAt, cooldownEndsAt, schedule,
             colorSlot, updatedAt, deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        sessionSeconds = try c.decodeIfPresent(Int.self, forKey: .sessionSeconds) ?? 120
        cooldownSeconds = try c.decodeIfPresent(Int.self, forKey: .cooldownSeconds) ?? 1200
        breatherSeconds = try c.decodeIfPresent(Int.self, forKey: .breatherSeconds) ?? Self.defaultBreather
        emergencyUnlocks = min(max(try c.decodeIfPresent(Int.self, forKey: .emergencyUnlocks) ?? 1, 1), 5)
        sessionEndsAt = try c.decodeIfPresent(CooldownMillis.self, forKey: .sessionEndsAt) ?? 0
        cooldownEndsAt = try c.decodeIfPresent(CooldownMillis.self, forKey: .cooldownEndsAt) ?? 0
        schedule = try c.decodeIfPresent(CooldownSchedule.self, forKey: .schedule)
        colorSlot = try c.decodeIfPresent(Int.self, forKey: .colorSlot) ?? 0
        updatedAt = try c.decodeIfPresent(CooldownMillis.self, forKey: .updatedAt) ?? 0
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(sites, forKey: .sites)
        try c.encode(sessionSeconds, forKey: .sessionSeconds)
        try c.encode(cooldownSeconds, forKey: .cooldownSeconds)
        try c.encode(breatherSeconds, forKey: .breatherSeconds)
        try c.encode(emergencyUnlocks, forKey: .emergencyUnlocks)
        try c.encode(sessionEndsAt, forKey: .sessionEndsAt)
        try c.encode(cooldownEndsAt, forKey: .cooldownEndsAt)
        try c.encode(schedule, forKey: .schedule) // `null` when there is none, as SYNC.md writes it
        try c.encode(colorSlot, forKey: .colorSlot)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(deleted, forKey: .deleted)
    }
}

/// What the stats count, in the order SYNC.md sends them. Opened and blocked don't overlap. Let go: breathers answered
/// with "Not now", the opens that didn't happen. Emergency unlock: a cooldown ended early, a few times a day at most
/// (`CooldownGroup.emergencyUnlocks`). Seconds: time with the group's app or site in front, not a count.
enum CooldownStat: Int, CaseIterable, Identifiable {
    case opened, blocked, sessions, paused, emergencyUnlock, letGo, seconds

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .opened: "Opened"
        case .blocked: "Blocked"
        case .sessions: "Sessions"
        case .paused: "Paused"
        case .emergencyUnlock: "Emergency unlocks"
        case .letGo: "Let go"
        case .seconds: "Time"
        }
    }
}

enum CooldownFormat {
    /// "45 s", "2 min", "1 min 30 s", "1 h 30 min".
    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60
        return [h > 0 ? "\(h) h" : nil, m > 0 ? "\(m) min" : nil, s > 0 || seconds == 0 ? "\(s) s" : nil]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// "1:42" or "1:05:00", rounded up so it never reads 0:00 while time is left.
    static func countdown(_ millis: CooldownMillis) -> String {
        let total = (max(millis, 0) + 999) / 1000
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "30s", "2m", "1h 30m", for tight spaces.
    static func compact(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if m > 0 { return s > 0 ? "\(m)m \(s)s" : "\(m)m" }
        return "\(s)s"
    }

    /// Seconds under a minute, otherwise whole minutes rounded up: "40 s", "15 min".
    static func remaining(_ millis: CooldownMillis) -> String {
        let seconds = Int((max(millis, 0) + 999) / 1000)
        return seconds < 60 ? "\(seconds) s" : duration((seconds + 59) / 60 * 60)
    }

    static func clock(_ millis: CooldownMillis) -> String {
        Date(cooldownMillis: millis).formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Fmt.locale))
    }

    /// "today 09:00", "tomorrow 09:00" or "Mon 09:00".
    static func dayAndTime(_ millis: CooldownMillis) -> String {
        let calendar = Calendar.current
        let date = Date(cooldownMillis: millis)
        let day = calendar.isDateInToday(date) ? "today"
            : calendar.isDateInTomorrow(date) ? "tomorrow"
            : date.formatted(Date.FormatStyle().weekday(.abbreviated).locale(Fmt.locale))
        return "\(day) \(clock(millis))"
    }

    static func timeOfDay(_ minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        return clock(date.cooldownMillis)
    }

    /// "Every day", "Weekdays", "Weekends" or e.g. "Mon, Wed, Fri".
    static func days(_ days: Set<Int>) -> String {
        switch days {
        case Set(1...7): return "Every day"
        case Set(1...5): return "Weekdays"
        case [6, 7]: return "Weekends"
        case []: return "No days"
        default:
            let symbols = Calendar.current.shortWeekdaySymbols // Sunday first
            return days.sorted().map { symbols[$0 % 7] }.joined(separator: ", ")
        }
    }

    /// "Weekdays · 09:00–18:00", with "all day" and "overnight" spelled out.
    static func schedule(_ schedule: CooldownSchedule) -> String {
        let hours = schedule.start == schedule.end ? "all day"
            : "\(timeOfDay(schedule.start))–\(timeOfDay(schedule.end))" + (schedule.end < schedule.start ? ", overnight" : "")
        return "\(days(schedule.days)) · \(hours)"
    }

}

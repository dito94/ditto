import Foundation
import SwiftUI

/// One reading of a Codex plan limit, from the `rate_limits` of a `token_count` event in a rollout (`CodexScanner`).
/// Codex reports them with every model response, so they are as fresh as your last Codex turn on this Mac.
struct CodexLimitReading: Equatable, Codable {
    struct Window: Equatable, Codable {
        /// 0…100.
        var usedPercent: Double
        /// 300 = 5 hours, 10080 = a week.
        var minutes: Int
        var resetsAt: Date?
    }

    /// "codex" for the plan's own limit; others (a model's own limit) have their `name`.
    var limitId: String
    var name: String?
    /// "plus", "pro", "prolite", "team"…
    var plan: String?
    /// Primary first.
    var windows: [Window]
    /// When Codex reported it.
    var readAt: Date
}

/// Codex's plan limits as rows of the panel (and, by choice, the notch's bar): "codex/<limit id>/<window minutes>".
enum CodexLimits {
    static let rowPrefix = "codex/"
    /// The Codex rows' accent (their label in the notch, their title in the panel): a soft blue beside Claude's coral.
    static let tint = Color(red: 0.55, green: 0.70, blue: 1.0)

    static func isCodex(rowID id: String) -> Bool { id.hasPrefix(rowPrefix) }

    /// One row per window, the plan's own limit first, then each window shortest first. A window that has reset since
    /// the reading shows 0 % and no reset time (nothing used since, on this Mac at least; the next turn tells).
    static func rows(_ readings: [CodexLimitReading], now: Date = .now) -> [UsageRow] {
        let ordered = readings.sorted { ($0.limitId == "codex" ? 0 : 1, $0.limitId) < ($1.limitId == "codex" ? 0 : 1, $1.limitId) }
        return ordered.flatMap { reading in
            reading.windows.sorted { $0.minutes < $1.minutes }.map { window in
                let over = window.resetsAt.map { $0 <= now } ?? false
                let title = reading.limitId == "codex" ? "" : (reading.name ?? reading.limitId)
                return UsageRow(id: "\(rowPrefix)\(reading.limitId)/\(window.minutes)", title: title,
                                percent: over ? 0 : window.usedPercent, resetsAt: over ? nil : window.resetsAt)
            }
        }
    }

    /// The window's length, from the row id.
    static func minutes(ofRow id: String) -> Int? {
        id.split(separator: "/").last.flatMap { Int($0) }
    }

    /// "5 h", "Weekly", "Monthly", "2 d" (in the chosen language).
    static func windowName(_ minutes: Int, t: Strings) -> String {
        if minutes == 7 * 1440 { return t(.quotaWeekly) }
        if minutes == 30 * 1440 { return t(.windowMonthly) }
        if minutes >= 1440, minutes % 1440 == 0 { return t(.windowDays, minutes / 1440) }
        return t(.windowHours, max(1, Int((Double(minutes) / 60).rounded())))
    }

    /// The panel's title: "Codex · 5 h", "Codex · Weekly", "Codex · <limit name> · 5 h".
    static func title(of row: UsageRow, t: Strings) -> String {
        let window = minutes(ofRow: row.id).map { windowName($0, t: t) } ?? ""
        let what = row.title.isEmpty ? window : "\(row.title) · \(window)"
        return t(.codexLimit, what)
    }

    /// The notch's label (25 pt): "5h", "7d".
    static func shortLabel(ofRow id: String) -> String {
        guard let minutes = minutes(ofRow: id) else { return "cx" }
        if minutes >= 1440, minutes % 1440 == 0 { return "\(minutes / 1440)d" }
        return "\(max(1, Int((Double(minutes) / 60).rounded())))h"
    }

    /// The plan's name as Codex's site writes it ("prolite" → "Pro Lite").
    static func planName(_ plan: String?) -> String? {
        guard let plan, !plan.isEmpty else { return nil }
        switch plan.lowercased() {
        case "prolite", "pro_lite": return "Pro Lite"
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "team": return "Team"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        case "edu": return "Edu"
        case "free": return "Free"
        case "go": return "Go"
        default: return plan.capitalized
        }
    }

    /// Newest reading per limit id.
    static func merge(_ old: [CodexLimitReading], _ new: [CodexLimitReading]) -> [CodexLimitReading] {
        var byID = Dictionary(old.map { ($0.limitId, $0) }, uniquingKeysWith: { $0.readAt >= $1.readAt ? $0 : $1 })
        for reading in new where reading.readAt > byID[reading.limitId]?.readAt ?? .distantPast {
            byID[reading.limitId] = reading
        }
        return byID.values.sorted { $0.limitId < $1.limitId }
    }

    // MARK: Kept across launches (Codex compresses rollouts it is done with: their readings can't be read again)

    private static let key = "clawdio.codexLimits"

    static func load() -> [CodexLimitReading] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let readings = try? JSONDecoder().decode([CodexLimitReading].self, from: data) else { return [] }
        return readings
    }

    static func save(_ readings: [CodexLimitReading]) {
        guard let data = try? JSONEncoder().encode(readings) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

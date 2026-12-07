import Foundation

enum PomodoroPreset: String, CaseIterable, Identifiable {
    case standard25 = "25/5"
    case deep50 = "50/10"
    case custom = "custom"

    var id: String { rawValue }

    var focusMinutes: Int? {
        switch self {
        case .standard25: 25
        case .deep50: 50
        case .custom: nil
        }
    }

    var breakMinutes: Int? {
        switch self {
        case .standard25: 5
        case .deep50: 10
        case .custom: nil
        }
    }

    var title: String {
        switch self {
        case .standard25: "25 min focus, 5 break"
        case .deep50: "50 min focus, 10 break"
        case .custom: "Set your own"
        }
    }
}

enum PomodoroPhase: Equatable {
    case idle
    case focus
    case breakTime
}

enum PomodoroFormat {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func parts(seconds: TimeInterval) -> (minutes: Int, seconds: Int) {
        let total = Int(ceil(max(0, seconds)))
        return (total / 60, total % 60)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let (minutes, secs) = parts(seconds: seconds)
        if minutes >= 100 {
            let hours = minutes / 60
            let remMins = minutes % 60
            return String(format: "%dh%02d", hours, remMins)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func timeOfDay(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func focusedSummary(_ seconds: Int) -> String {
        let mins = max(0, seconds) / 60
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m == 0 ? "\(h)h" : "\(h)h \(m)m"
        }
        return "\(mins)m"
    }
}

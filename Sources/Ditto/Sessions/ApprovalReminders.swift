import Foundation

/// Requests for your approval left unanswered: when to nudge you again. Each one gets a reminder 3, 8 and 15 minutes
/// after it was made (or after you last had the panel open), then no more. Pure bookkeeping, run from
/// `SessionStore.poll` (no timer of its own); the store does the nudging (bubble, sound, the mascot insisting).
struct ApprovalReminders {
    /// When reminders go off, counted from the request (growing gaps: 3, 5, 7 minutes).
    static let marks: [TimeInterval] = [3 * 60, 8 * 60, 15 * 60]
    /// Two reminders (about different requests) never come closer than this: one nudge, not a volley.
    static let spacing: TimeInterval = 60

    private struct Request {
        /// When it was made (the conversation's own last write): a newer one from the same session is a new request.
        let madeAt: Date
        /// Where its count starts: when it was made, or when you last closed the panel.
        var countFrom: Date
        /// Marks already used: reminded, or already past when Clawdio first saw it.
        var reminded: Int
    }

    private var requests: [String: Request] = [:]
    private var lastReminder = Date.distantPast

    /// One poll. `waiting`: each session that needs your approval, with when its request was made; `seen`: the panel
    /// is open; `hold`: not now (a new request's bubble is up), the next poll will do. Returns the session to remind
    /// you about now (the longest waiting of those due), if any.
    mutating func update(waiting: [(id: String, madeAt: Date)], now: Date, seen: Bool, hold: Bool = false) -> String? {
        // Answered (or gone): forgotten. New: counted from when it was made, skipping marks already past — at
        // launch, a request waiting for 5 minutes gets its next reminder at 8, not one right away.
        var next: [String: Request] = [:]
        for (id, madeAt) in waiting {
            if let known = requests[id], known.madeAt == madeAt {
                next[id] = known
                continue
            }
            let start = min(now, madeAt)
            next[id] = Request(madeAt: madeAt, countFrom: start, reminded: Self.marks.filter { $0 <= now.timeIntervalSince(start) }.count)
        }
        requests = next
        // You're looking at Clawdio: every count starts over, from when you close the panel.
        if seen {
            restart(now: now)
            return nil
        }
        guard !hold, now.timeIntervalSince(lastReminder) >= Self.spacing else { return nil }
        let due = requests.filter { $0.value.reminded < Self.marks.count && now.timeIntervalSince($0.value.countFrom) >= Self.marks[$0.value.reminded] }
        guard let first = due.min(by: { ($0.value.madeAt, $0.key) < ($1.value.madeAt, $1.key) }) else { return nil }
        // The others due now count as reminded too.
        for id in due.keys { requests[id]?.reminded += 1 }
        lastReminder = now
        return first.key
    }

    /// Every request's count starts over from `now` (the panel was opened).
    mutating func restart(now: Date) {
        for id in requests.keys {
            requests[id]?.countFrom = now
            requests[id]?.reminded = 0
        }
    }

    /// Whether `id`'s request is still waiting (a reminder bubble about an answered one goes away).
    func isWaiting(_ id: String) -> Bool { requests[id] != nil }
}

#if DEBUG
extension ApprovalReminders {
    /// `Clawdio --remind-selftest`: the schedule on a simulated clock polled every 6 s (no sessions read, nothing
    /// shown or played). One line per scenario: when each reminder goes off, and whether that's what's expected.
    static func selfTest() -> [String] {
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
        func run(_ name: String, until: TimeInterval = 1800, expect: [String],
                 seen: (TimeInterval) -> Bool = { _ in false }, hold: (TimeInterval) -> Bool = { _ in false },
                 _ waiting: (TimeInterval) -> [(id: String, madeAt: Date)]) -> String {
            var reminders = ApprovalReminders()
            var fired: [String] = []
            for t in stride(from: 0.0, through: until, by: 6) {
                if let id = reminders.update(waiting: waiting(t), now: at(t), seen: seen(t), hold: hold(t)) { fired.append("\(id)@\(Int(t))") }
            }
            let ok = fired == expect
            return "\(ok ? "ok  " : "FAIL") \(name): \(fired.joined(separator: " "))" + (ok ? "" : " — expected \(expect.joined(separator: " "))")
        }
        return [
            run("one request", expect: ["a@180", "a@480", "a@900"]) { _ in [("a", at(0))] },
            run("answered, then asked again", expect: ["a@180", "a@480", "a@780", "a@1200"]) { t in
                t < 200 ? [("a", at(0))] : t < 300 ? [] : [("a", at(300))]
            },
            run("another request's bubble up 170–200 s", expect: ["a@204", "a@480", "a@900"], hold: { (170...200).contains($0) }) { _ in [("a", at(0))] },
            run("panel open 100–130 s", expect: ["a@306", "a@606", "a@1026"], seen: { (100...130).contains($0) }) { _ in [("a", at(0))] },
            run("two requests 12 s apart", expect: ["a@180", "b@240", "a@480", "b@540", "a@900", "b@960"]) { t in
                t < 12 ? [("a", at(0))] : [("a", at(0)), ("b", at(12))]
            },
            run("two due together", expect: ["a@180", "a@480", "a@900"]) { _ in [("b", at(0)), ("a", at(0))] },
            run("already 4 min old at launch", expect: ["a@240", "a@660"]) { _ in [("a", at(-240))] },
        ]
    }
}
#endif

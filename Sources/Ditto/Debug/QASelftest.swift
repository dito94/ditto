#if DEBUG
import AppKit
import SwiftUI
import Vision

/// `Ditto --qa-selftest [part/of]`: the notch, the hover card and the panel in a few hundred made-up situations (agents,
/// limits, styles, tasks), looked at the way you would. Each is drawn, its text is read back from the picture, its rings
/// are measured, and all of it is held against what was put in — worked out here, not by the code being checked:
/// - every limit shown is written with its own number, reset and forecast, whole ("…" only in tasks' titles), nothing more;
/// - the ring beside a number shows that number; the notch's ring, the window chosen in Settings;
/// - both halves of a line sit at the same height, inside the card;
/// - nothing behind the hover card shows through.
/// `CLAWDIO_QA_SHOTS=<dir>` keeps the pictures of the ones that fail. `part/of` splits the work between processes.
@MainActor
enum QASelftest {
    // MARK: What goes in

    struct Limit {
        let label: String
        let percent: Double
        let minutes: Int
        /// Time left before the reset; nil: not known.
        let left: TimeInterval?
        /// Claude's 5 hours: the pace is measured, not worked out from the window (time to full).
        var measured: (fullIn: TimeInterval?, atReset: Double)?
        /// Its reset has passed since the reading: whatever it said, 0 % and no reset are to show.
        var over = false

        /// The percentage to show.
        var shows: Int { over ? 0 : Int(percent.rounded()) }
        var usedUp: Bool { !over && percent >= 99.5 }

        /// "~x" and the time it is full, when that comes before the reset.
        func full(from now: Date) -> Date? {
            guard !over else { return nil }
            if minutes == 300, let measured { return measured.fullIn.map { now.addingTimeInterval($0) } }
            guard let left, percent > 0, percent < 100 else { return nil }
            let gone = Double(minutes * 60) - left
            guard gone >= Double(minutes * 60) / 5 else { return nil }
            let step: TimeInterval = minutes >= 1440 ? 3600 : 300
            let eta = now.timeIntervalSinceReferenceDate + (100 - percent) * gone / percent
            let at = Date(timeIntervalSinceReferenceDate: (eta / step).rounded(.up) * step)
            return at < now.addingTimeInterval(left) ? at : nil
        }

        var reset: String {
            guard let left, !over else { return "" }
            let m = Int(left / 60)
            return "resets " + (m >= 1440 ? "\(m / 1440)d \(m % 1440 / 60)h" : m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m")
        }
    }

    enum Tasks: CaseIterable { case none, one, mixed, many }

    struct Situation {
        var claude: [Limit]? // nil: not followed; empty: followed, no reading
        var codex: [Limit]?
        var gemini: [Limit]?
        var style = LimitStyle.rings
        var lead = RingLead.short
        var tasks = Tasks.none
        var signedOut = false
        var pomodoro = false

        var agents: [(name: String, limits: [Limit])] {
            [("Claude", claude), ("Codex", codex), ("Gemini", gemini)].compactMap { name, limits in limits.map { (name, $0) } }
        }
        var name: String {
            agents.map { "\($0.name) " + ($0.limits.isEmpty ? "–" : $0.limits.map { "\($0.label) \(Int($0.percent.rounded()))% \($0.over ? "(reset since)" : $0.reset)" }.joined(separator: ", ")) }.joined(separator: " | ")
                + " · \(style) · \(lead) · \(tasks)" + (signedOut ? " · signed out" : "")
        }
    }

    /// The same ones every time.
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func situations() -> [Situation] {
        var dice = Dice(state: 2026)
        let percents: [Double] = [0, 1, 4, 17.4, 42, 63, 71.6, 80, 86, 95, 99.4, 100]
        func limit(_ minutes: Int, _ label: String, claude: Bool = false) -> Limit {
            let percent = percents.randomElement(using: &dice)!
            // Whole minutes, and half of one more: the text must not change while it is drawn.
            let left = Double(Int.random(in: 1..<minutes, using: &dice)) * 60 + 30
            var one = Limit(label: label, percent: percent, minutes: minutes, left: left)
            if claude, minutes == 300, percent > 0, percent < 100, left > 1200, Bool.random(using: &dice) {
                let out = Bool.random(using: &dice)
                one.measured = (out ? (left / 2 / 300).rounded() * 300 : nil, out ? 100 : min(99, (percent + 5).rounded()))
            } else if minutes == 300, claude {
                one.measured = (nil, -1) // none yet
            }
            if Int.random(in: 0..<9, using: &dice) == 0 { (one.over, one.measured) = (true, minutes == 300 && claude ? (nil, -1) : nil) }
            return one
        }
        func pick(_ claude: Bool = false) -> [Limit] {
            switch Int.random(in: 0..<(claude ? 6 : 7), using: &dice) {
            case 0: []
            case 1: [limit(300, "5h", claude: claude)]
            case 6: [limit(300, "5h"), limit(10080, "7d"), limit(43200, "30d")]
            default: [limit(300, "5h", claude: claude), limit(10080, "7d")]
            }
        }
        var all: [Situation] = []
        // The one reported on 2026-12-23: the week leads in the notch and runs out, the 5 hours last.
        let week = Limit(label: "7d", percent: 63, minutes: 10080, left: 4 * 86400 + 13 * 3600 + 30)
        for style in LimitStyle.allCases { for lead in RingLead.allCases { for tasks in Tasks.allCases {
            all.append(Situation(claude: [Limit(label: "5h", percent: 4, minutes: 300, left: 50 * 60 + 30, measured: (nil, 7)), week],
                                 gemini: [Limit(label: "5h", percent: 0, minutes: 300, left: 4 * 3600 + 58 * 60 + 30), Limit(label: "7d", percent: 2, minutes: 10080, left: 6 * 86400 + 9 * 3600 + 30)],
                                 style: style, lead: lead, tasks: tasks))
        } } }
        for number in 0..<164 {
            var one = Situation()
            let who = number % 7 + 1
            if who & 1 != 0 { one.claude = pick(true) }
            if who & 2 != 0 { one.codex = pick() }
            if who & 4 != 0 { one.gemini = Array(pick().prefix(2)) }
            one.style = LimitStyle.allCases.randomElement(using: &dice)!
            one.lead = RingLead.allCases.randomElement(using: &dice)!
            one.tasks = Tasks.allCases.randomElement(using: &dice)!
            one.signedOut = one.claude != nil && Int.random(in: 0..<8, using: &dice) == 0
            all.append(one)
        }
        return all
    }

    // MARK: The stage

    private static func tasks(_ kind: Tasks) -> [AgentSession] {
        func task(_ n: Int, _ state: AgentState, _ title: String, app: Bool, snippet: String = "All 42 tests pass and the migration is finished; nothing else is left to do here.") -> AgentSession {
            var one = AgentSession(id: "qa-\(n)", url: URL(fileURLWithPath: "/tmp/qa-\(n).jsonl"), title: title, project: "demo", lastActivity: .now.addingTimeInterval(-Double(n * 20)),
                                   state: state, pendingTool: state == .needsApproval ? "Bash" : nil, snippet: snippet,
                                   turnStart: state == .working ? .now.addingTimeInterval(-3912) : nil, taskStart: state == .working ? .now.addingTimeInterval(-3912) : nil)
            if app { one.host = SessionHost(appSession: "local_0f1e2d3c-4b5a-4978-8796-a5b4c3d2e1f0") }
            return one
        }
        switch kind {
        case .none: return []
        case .one: return [task(1, .working, "Short", app: true)]
        case .mixed: return [task(1, .needsApproval, "A title that goes on and on until it cannot fit on the line any more", app: true), task(2, .working, "Second", app: false)]
        case .many: return (1...7).map { task($0, [.working, .waitingReply, .needsApproval][$0 % 3], "Task number \($0)", app: $0 % 2 == 0) }
        }
    }

    private static func usage(_ one: Situation, now: Date) -> UsageModel {
        let usage = UsageModel()
        usage.setAgents(AgentChoice(claude: one.claude != nil, codex: one.codex != nil, antigravity: one.gemini != nil))
        func end(_ limit: Limit) -> Date? { limit.over ? now.addingTimeInterval(-90) : limit.left.map { now.addingTimeInterval($0) } }
        // (Fable's own limit is always in the reading: it must never show.)
        usage.setDemo(UsageSnapshot(rows: (one.claude ?? []).map { UsageRow(id: $0.label == "5h" ? "session" : "weekly", title: "", percent: $0.percent, resetsAt: end($0)) }
            + ((one.claude ?? []).count > 1 ? [UsageRow(id: "fable", title: "Fable", percent: 13, resetsAt: now.addingTimeInterval(86400))] : []), plan: "Max", fetchedAt: now))
        if let five = one.claude?.first, let pace = five.measured, pace.atReset >= 0 {
            usage.setDemoPace(PaceForecast(perHour: 5, fullAt: pace.fullIn.map { now.addingTimeInterval($0) }, atReset: pace.atReset, resetsAt: end(five)!))
        }
        usage.setDemoSignIn(needed: one.signedOut, ends: nil)
        usage.setDemoCodex((one.codex ?? []).isEmpty ? [] : [CodexLimitReading(limitId: "codex", name: nil, plan: "plus",
            windows: one.codex!.map { .init(usedPercent: $0.percent, minutes: $0.minutes, resetsAt: end($0)) }, readAt: now)])
        usage.setDemoAntigravity((one.gemini ?? []).isEmpty ? nil : AntigravityQuotaReading(groups: [.init(id: "gemini", name: "Gemini Models", shortName: "Gemini", description: nil,
            buckets: one.gemini!.map { .init(id: "gemini-\($0.label)", window: $0.label == "5h" ? "5h" : "weekly", remainingPercent: 100 - $0.percent, resetsAt: end($0)) })], readAt: now))
        return usage
    }

    // MARK: Looking

    /// Why the reader couldn't read, if so: the run is worth nothing then.
    nonisolated(unsafe) static var blind: String?

    /// A picture, in points from its top left.
    private struct Picture {
        let image: CGImage
        let scale: CGFloat
        private let bytes: [UInt8]

        @MainActor init?(_ view: some View, size: CGSize, scale: CGFloat = 3) {
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height, alignment: .top))
            renderer.scale = scale
            guard let drawn = renderer.cgImage else { return nil }
            let width = drawn.width, height = drawn.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let image = context.makeImage() else { return nil }
            self.image = image
            self.scale = scale
            self.bytes = bytes
        }

        func at(_ x: CGFloat, _ y: CGFloat) -> (r: Double, g: Double, b: Double) {
            let px = min(max(Int(x * scale), 0), image.width - 1), py = min(max(Int(y * scale), 0), image.height - 1), i = (py * image.width + px) * 4
            return (Double(bytes[i]) / 255, Double(bytes[i + 1]) / 255, Double(bytes[i + 2]) / 255)
        }

        struct Word { let text: String; let box: CGRect }

        /// The lines of text in `rect`, top to bottom.
        func read(_ rect: CGRect) -> [Word] {
            guard let part = image.cropping(to: CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)) else { return [] }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            // On the processor: the neural engine takes half a minute to get ready, and one process at a time.
            if let cpu = try? request.supportedComputeStageDevices[.main]?.first(where: { if case .cpu = $0 { true } else { false } }) {
                request.setComputeDevice(cpu, for: .main)
            }
            do { try VNImageRequestHandler(cgImage: part).perform([request]) } catch { QASelftest.blind = "\(error)" }
            return (request.results ?? []).compactMap { found in
                guard let text = found.topCandidates(1).first?.string else { return nil }
                let b = found.boundingBox
                return Word(text: text, box: CGRect(x: rect.minX + b.minX * rect.width, y: rect.minY + (1 - b.maxY) * rect.height, width: b.width * rect.width, height: b.height * rect.height))
            }.sorted { $0.box.midY < $1.box.midY }
        }

        /// How much of the ring of `diameter` near `center` is lit (0…1), its track and the lighter forecast left out; nil
        /// when there is no ring there. Its exact middle is where most of the circle is neither background nor logo.
        func lit(near center: CGPoint, diameter: CGFloat, within slack: CGFloat = 1.6) -> Double? {
            let stroke = max(2, diameter * 0.105), radius = (diameter - stroke) / 2, steps = 360
            func around(_ c: CGPoint, _ hit: ((r: Double, g: Double, b: Double)) -> Bool) -> Double {
                Double((0..<steps).filter { step in
                    let angle = Double(step) / Double(steps) * 2 * .pi
                    return hit(at(c.x + radius * cos(angle), c.y + radius * sin(angle)))
                }.count) / Double(steps)
            }
            var best: (sum: CGPoint, count: CGFloat, share: Double) = (.zero, 0, 0)
            for dx in stride(from: -slack, through: slack, by: 0.4) { for dy in stride(from: -slack, through: slack, by: 0.4) {
                let c = CGPoint(x: center.x + dx, y: center.y + dy), share = around(c) { max($0.r, $0.g, $0.b) > 0.1 }
                // Several fit: the middle of them.
                if share > best.share + 0.001 { best = (c, 1, share) } else if share > best.share - 0.001 { best = (CGPoint(x: best.sum.x + c.x, y: best.sum.y + c.y), best.count + 1, best.share) }
            } }
            guard best.share > 0.9 else { return nil }
            return around(CGPoint(x: best.sum.x / best.count, y: best.sum.y / best.count)) { let high = max($0.r, $0.g, $0.b); return high > 0.6 && high - min($0.r, $0.g, $0.b) > 0.25 }
        }

        /// Where the text in `rect` starts, from the left.
        func firstColumn(_ rect: CGRect) -> CGFloat? {
            stride(from: rect.minX, to: rect.maxX, by: 1 / scale).first { x in
                stride(from: rect.minY, to: rect.maxY, by: 1 / scale).contains { y in let c = at(x, y); return max(c.r, c.g, c.b) > 0.4 }
            }
        }

        /// Where the first line of text in `rect` starts, going down.
        func firstLine(_ rect: CGRect) -> CGFloat? {
            stride(from: rect.minY, to: rect.maxY, by: 1 / scale).first { y in
                stride(from: rect.minX, to: rect.maxX, by: 1 / scale).contains { x in let c = at(x, y); return max(c.r, c.g, c.b) > 0.3 }
            }
        }
    }

    /// Letters and digits only, look-alikes made one: what the reader confuses doesn't matter here.
    static func plain(_ text: String) -> String {
        String(text.lowercased().compactMap { c -> Character? in
            switch c {
            case "o": "0"
            case "l", "i", "|", "!": "1"
            case "s": "5"
            case "z": "2"
            default: c.isLetter || c.isNumber ? c : nil
            }
        })
    }

    private static func cut(_ text: String) -> Bool { text.contains("…") || text.contains("...") || text.contains("..") }

    /// What a ring of `diameter` for this limit lights: its arc and its two round ends.
    private static func arc(_ limit: Limit, diameter: CGFloat) -> Double {
        guard !limit.over, limit.percent > 0 else { return 0 }
        guard limit.percent < 99.5 else { return 1 }
        let stroke = max(2, diameter * 0.105)
        return min(max(limit.percent / 100, 0.02), 0.95) + Double(stroke / (diameter / 2 - stroke / 2)) / (2 * .pi)
    }

    /// The same text, but for one letter misread in a long one.
    private static func same(_ read: String, _ text: String) -> Bool {
        let a = Array(plain(read)), b = Array(plain(text))
        if a == b { return true }
        guard b.count >= 7, abs(a.count - b.count) <= 1 else { return false }
        // Numbers count: only a letter may differ, or one may be read twice.
        if a.count == b.count { return zip(a, b).filter { $0 != $1 }.allSatisfy { !$0.0.isNumber && !$0.1.isNumber } }
        let (long, short) = a.count > b.count ? (a, b) : (b, a)
        return long.indices.contains { i in !long[i].isNumber && Array(long[..<i] + long[(i + 1)...]) == short }
    }

    // MARK: What is announced, poll after poll

    private static func notices() -> [(String, Bool, String)] {
        func at(_ state: AgentState, turn: TimeInterval, wrote: TimeInterval) -> AgentSession {
            var one = AgentSession(id: "qa", url: URL(fileURLWithPath: "/tmp/qa.jsonl"), title: "Demo", project: "demo", lastActivity: .now.addingTimeInterval(-wrote), state: state,
                                   pendingTool: nil, snippet: "Done.", turnStart: .now.addingTimeInterval(-turn), taskStart: .now.addingTimeInterval(-turn))
            one.ownActivity = one.lastActivity
            return one
        }
        /// The kinds of bubbles after the last poll, and how often a turn's end was told.
        func play(_ polls: [AgentSession]) -> (said: String, ends: Int, shows: AgentState?) {
            let store = SessionStore()
            store.muted = true
            var ends = 0
            store.onTurnEnded = { _ in ends += 1 }
            for one in polls { store.setDemoAnnouncement(nil); store.take([one]) }
            return (store.announcement.map { "\($0.kind)" } ?? "nothing", ends, store.sessions.first?.state)
        }
        func check(_ name: String, _ got: (said: String, ends: Int, shows: AgentState?), _ said: String, ends: Int, _ shows: AgentState) -> (String, Bool, String) {
            (name, got.said.hasPrefix(said) && got.ends == ends && got.shows == shows, "\(got)")
        }
        return [
            check("a turn that ends", play([at(.working, turn: 60, wrote: 1), at(.waitingReply, turn: 60, wrote: 0)]), "done", ends: 1, .waitingReply),
            check("one that ends right after your OK", play([at(.needsApproval, turn: 60, wrote: 9), at(.waitingReply, turn: 60, wrote: 0)]), "done", ends: 1, .waitingReply),
            check("one that passes for idle on its way", play([at(.working, turn: 60, wrote: 1), at(.idle, turn: 60, wrote: 1), at(.waitingReply, turn: 60, wrote: 0)]), "done", ends: 1, .waitingReply),
            check("a short one, begun and ended between two polls", play([at(.waitingReply, turn: 900, wrote: 600), at(.waitingReply, turn: 4, wrote: 1)]), "done", ends: 1, .waitingReply),
            check("an old reply isn't news", play([at(.idle, turn: 900, wrote: 600), at(.waitingReply, turn: 900, wrote: 600)]), "nothing", ends: 0, .idle),
            check("nor what was there at launch", play([at(.waitingReply, turn: 60, wrote: 1)]), "nothing", ends: 0, .waitingReply),
            check("one stopped in the middle", play([at(.working, turn: 60, wrote: 1), at(.idle, turn: 60, wrote: 1)]), "nothing", ends: 0, .idle),
            check("a request for you", play([at(.idle, turn: 60, wrote: 1), at(.needsApproval, turn: 60, wrote: 1)]), "needsYou", ends: 0, .needsApproval),
        ]
    }

    // MARK: The checks

    static func run(part: Int, of parts: Int) async -> (lines: [String], passed: Bool) {
        Reveal.instant = true
        FontRegistry.registerBundledFonts()
        guard let display = NSScreen.main else { return (["FAIL no screen"], false) }
        let settings = AppSettings(), local = LocalUsageStore()
        let saved = (settings.agents, settings.limitStyle, settings.ringLead, settings.clawdSide)
        defer { settings.setAgents(saved.0); settings.setLimitStyle(saved.1); settings.setRingLead(saved.2); settings.setClawdSide(saved.3) }
        settings.setClawdSide(.left)
        local.setDemo(DemoData.stats())
        var geometry = NotchGeometry(screen: display)
        geometry.hoverGrow = HoverStyle.bouncy.grow
        let shots = ProcessInfo.processInfo.environment["CLAWDIO_QA_SHOTS"]

        var lines: [String] = [], failed = 0, count = 0, looked = 0
        var again: [String] = []
        for (number, one) in situations().enumerated() where number % parts == part { for look in 1...2 {
            var wrong: [String] = []
            func check(_ ok: Bool, _ what: @autoclosure () -> String) { count += 1; if !ok { wrong.append(what()) } }
            if look == 1 { looked += 1 }
            settings.setLimitStyle(one.style)
            settings.setRingLead(one.lead)
            settings.setAgents(AgentChoice(claude: one.claude != nil, codex: one.codex != nil, antigravity: one.gemini != nil))
            let now = Date.now
            let usage = usage(one, now: now), sessions = SessionStore(), state = NotchState(geometry: geometry)
            sessions.setDemo(tasks(one.tasks), thread: [])
            func stage(_ mode: NotchMode, height: CGFloat, on color: Color) -> Picture? {
                state.setHovering(mode == .hovered)
                state.setExpanded(mode == .expanded)
                return Picture(NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state).background(color), size: CGSize(width: 540, height: height))
            }

            // The hover card, over white and over black. (A limit whose line says it all is read again on its own when the
            // whole card's reading misses it: small print, one pass isn't always enough.)
            guard let card = stage(.hovered, height: 460, on: .white), let dark = stage(.hovered, height: 460, on: .black) else { return (["FAIL nothing drawn"], false) }
            var pictures = [("card", card)]
            let shown = one.agents.filter { !$0.limits.isEmpty }
            let left: CGFloat = 270 - 145, top = geometry.notchSize.height + geometry.hoverGrow.height + NotchGeometry.hoverCardGap
            var bottom = top + 4
            while bottom < 459, case let c = card.at(left + 8, bottom), max(c.r, c.g, c.b) < 0.25 { bottom += 1 }
            let empty = shown.isEmpty && one.tasks == .none
            if empty {
                check(bottom - top < 20, "a card with nothing on it")
            } else {
                check(bottom - top > 40 && bottom < 455, "the card's height: \(bottom - top)")
                // Behind it: the same pixels over white as over black (the spinners and clocks move: a few may differ).
                var differ = 0, total = 0
                for y in stride(from: top + 3, to: bottom - 14, by: 1) { for x in stride(from: left + 30, to: left + 200, by: 3) {
                    let a = card.at(x, y), b = dark.at(x, y)
                    total += 1
                    if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 0.06 { differ += 1 }
                } }
                check(Double(differ) < Double(total) * 0.01, "what is behind the card shows through (\(differ) of \(total) points)")

                var words = card.read(CGRect(x: left, y: top, width: 290, height: bottom - top))
                // What one pass over the whole misses, another over each half can find.
                if words.filter({ $0.text.contains("%") }).count < shown.map(\.limits.count).reduce(0, +) {
                    for x in [left + 2, left + 145] {
                        for word in card.read(CGRect(x: x, y: top, width: 143, height: bottom - top)) where !words.contains(where: { $0.box.intersects(word.box.insetBy(dx: 2, dy: 3)) }) { words.append(word) }
                    }
                }
                check(words.allSatisfy { $0.box.maxX < left + 290 - 6 && $0.box.minX > left + 6 }, "text at the card's very edge")
                // Its limits: from the first one's line down.
                let several = shown.count > 1
                var expected: [String] = [], y0 = bottom, above: CGFloat = 0
                for (agent, limits) in shown {
                    for start in stride(from: 0, to: limits.count, by: 2) {
                        let pair = Array(limits[start..<min(start + 2, limits.count)])
                        var tops: [CGFloat] = [], level: CGFloat?
                        for (column, limit) in pair.enumerated() {
                            let title = "\(limit.label) \(limit.shows)%"
                            expected += [title, limit.reset]
                            let x = left + 12 + CGFloat(column) * (266 + 10) / 2, text = x + (one.style == .rings ? 36 : 22)
                            // Several agents can have the same text in this column: the next one down, level with the first half.
                            let found = words.filter { word in same(word.text, title) && abs(word.box.minX - text) < 6 && (level.map { abs(word.box.midY - $0) < 8 } ?? (word.box.midY > above + 12)) }
                            check(!found.isEmpty, "card: \(agent) “\(title)” isn't written (\(words.map { "\($0.text)@\(Int($0.box.minX - text)),\(Int($0.box.midY))" }))")
                            func ring(_ word: Picture.Word) -> Double? { card.lit(near: CGPoint(x: x + 14, y: word.box.midY + 6.3), diameter: 28) }
                            let place = one.style == .bars ? found.first : found.first { word in ring(word).map { abs($0 - arc(limit, diameter: 28)) < 0.035 } ?? false }
                            guard let word = place ?? found.first else { continue }
                            check(place != nil, "card: the ring beside \(agent) “\(title)” shows \(ring(word).map { "\(Int(($0 * 100).rounded()))%" } ?? "nothing")")
                            level = level ?? word.box.midY
                            y0 = min(y0, word.box.minY)
                            if let y = card.firstLine(CGRect(x: text, y: word.box.minY - 5, width: 60, height: 20)) { tops.append(y) }
                            if !limit.reset.isEmpty {
                                let under = CGRect(x: text - 3, y: word.box.midY + 6, width: 97, height: 15)
                                let there = words.contains { same($0.text, limit.reset) && under.contains(CGPoint(x: $0.box.minX + 2, y: $0.box.midY)) }
                                    || card.read(under).contains { same($0.text, limit.reset) }
                                check(there, "card: \(agent) \(title) without “\(limit.reset)” under it (\(card.read(under).map(\.text)))")
                            }
                        }
                        above = level ?? above
                        if tops.count == 2 { check(abs(tops[0] - tops[1]) < 0.7, "card: \(agent)'s two halves aren't level (\(tops))") }
                    }
                }
                // Under them: the used up ones, the longest to wait for first; those that run out, soonest first; else that the 5
                // hours last.
                func name(_ agent: String, _ limit: Limit) -> String { several ? "\(agent) \(limit.label)" : limit.label }
                func end(_ limit: Limit) -> String { Strings.moment(now.addingTimeInterval(limit.left!), now: now) }
                let all = shown.flatMap { agent, limits in limits.map { (agent: agent, limit: $0) } }
                let spent = all.filter { $0.limit.usedUp }.sorted { $0.limit.left! > $1.limit.left! }.map { "\(name($0.agent, $0.limit)) used up · resets \(end($0.limit))" }
                let out = all.compactMap { one in one.limit.full(from: now).map { (one, $0) } }.sorted { $0.1 < $1.1 }
                    .map { "\(name($0.0.agent, $0.0.limit)) full ~\(Strings.moment($0.1, now: now)) · resets \(end($0.0.limit))" }
                var last = Array((spent + out).prefix(2))
                if last.isEmpty, let five = one.claude?.first, let pace = five.measured, pace.atReset >= 0, !five.over {
                    last = ["\(name("Claude", five)) lasts at this pace · ~\(Int(pace.atReset))% at reset"]
                }
                expected += last
                for (n, text) in last.enumerated() {
                    let line = CGRect(x: left + 30, y: bottom - 28 - CGFloat(last.count - 1 - n) * 21, width: 254, height: 20)
                    check(words.contains { same($0.text, text) || plain($0.text).hasSuffix(plain(text)) } || card.read(line).contains { same($0.text, text) }, "card: “\(text)” isn't written (\(card.read(line).map(\.text)))")
                }
                // Nothing else down there, and nothing cut.
                for word in words where word.box.midY > y0 - 2 {
                    check(!cut(word.text), "card: “\(word.text)” is cut")
                    check(plain(word.text).count < 2 || expected.contains { same(word.text, $0) || (!$0.isEmpty && plain(word.text).hasSuffix(plain($0))) }, "card: “\(word.text)” shouldn't be there")
                }
            }

            // The notch: a ring per agent, of the window chosen in Settings, over its number (the other window's once that one
            // is used up: it is what blocks you).
            if one.style == .rings, one.tasks == .none, let wing = stage(.collapsed, height: 60, on: .black) {
                pictures.append(("notch", wing))
                let half = geometry.collapsedSize.width / 2, height = geometry.notchSize.height, start = 270 + geometry.notchSize.width / 2 - 4
                let read = wing.read(CGRect(x: start, y: 0, width: 270 + half - start, height: height))
                let several = one.agents.count > 1, diameter: CGFloat = several ? min(max(height - 11, 16), one.agents.count > 2 ? 20 : 24) : min(max(height - 6, 18), 26)
                var rings: [Double] = [], x = start
                // From the left, one ring after the other.
                while x < 270 + half {
                    if let lit = wing.lit(near: CGPoint(x: x, y: several ? 1 + diameter / 2 : height / 2), diameter: diameter, within: 2.4) { rings.append(lit); x += diameter } else { x += 1 }
                }
                let mains = one.agents.map { _, limits in one.lead == .short ? limits.first : limits.last }
                check(rings.count == mains.count, "notch: \(rings.count) rings for \(mains.count) agents")
                for (lit, limit) in zip(rings, mains) {
                    check(abs(lit - (limit.map { arc($0, diameter: diameter) } ?? 0)) < 0.05, "notch: a ring at \(Int((lit * 100).rounded()))% for \(limit.map { "\($0.label) \($0.shows)%" } ?? "no reading")")
                }
                let said = plain(read.map(\.text).joined(separator: " "))
                for (agent, limits) in one.agents where !limits.isEmpty {
                    let main = one.lead == .short ? limits[0] : limits.last!, other = one.lead == .short ? limits.last! : limits[0]
                    let number = several && other.usedUp ? other.shows : main.shows
                    check(said.contains(plain("\(number)")), "notch: \(agent)'s \(number) isn't written (\(read.map(\.text)))")
                }
            }

            // The panel: every limit in its own half, whole, with its own ring.
            let panelHeight = geometry.expandedSize(rows: usage.rowCount).height
            if let panel = stage(.expanded, height: panelHeight + 10, on: .black) {
                pictures.append(("panel", panel))
                let rowsTop = panelHeight - CGFloat(usage.rowCount) * ExpandedLayout.rowHeight - 95
                var words = panel.read(CGRect(x: 20, y: rowsTop, width: 500, height: panelHeight - rowsTop))
                // What one pass over the whole misses, another over each half can find.
                if words.filter({ $0.text.contains("%") }).count < shown.map(\.limits.count).reduce(0, +) || shown.contains(where: { agent, limits in words.filter { plain($0.text).contains(plain(agent)) }.count < limits.count }) {
                    for x in [20.0, 270] {
                        for word in panel.read(CGRect(x: x, y: rowsTop, width: 250, height: panelHeight - rowsTop)) where !words.contains(where: { $0.box.intersects(word.box.insetBy(dx: 2, dy: 3)) }) { words.append(word) }
                    }
                }
                for word in words where !word.text.hasPrefix("Loading") { check(!cut(word.text), "panel: “\(word.text)” is cut") }
                let inner = NotchGeometry.expandedWidth - 2 * ExpandedLayout.horizontalPadding, wide = (inner - 20) / 2
                let x0 = 270 - inner / 2, indent: CGFloat = one.style == .rings ? 39 : 10.5
                for (agent, limits) in shown {
                    // Its name, once per limit, left to right then down.
                    // (The logo beside it can be read as a letter or two before the name.)
                    let names = words.filter { word in plain(word.text).contains(plain(agent)) && !["updated", "signed out"].contains { plain(word.text).contains(plain($0)) } && [x0, x0 + wide + 20].contains { word.box.minX > $0 - 4 && word.box.minX < $0 + indent + 6 } }
                        .sorted { abs($0.box.midY - $1.box.midY) > 12 ? $0.box.midY < $1.box.midY : $0.box.minX < $1.box.minX }
                    check(names.count == limits.count, "panel: \(agent) is there \(names.count) times for \(limits.count) limits (\(words.map { "\($0.text)@\(Int($0.box.minX)),\(Int($0.box.midY))" }))")
                    for (n, (word, limit)) in zip(names, limits).enumerated() {
                        let left = n % 2 == 0 ? x0 : x0 + wide + 20
                        let starts = panel.firstColumn(CGRect(x: left + indent - 3.5, y: word.box.midY - 4, width: 30, height: 8))
                        check(starts.map { abs($0 - left - indent) < 1.8 } ?? false, "panel: \(agent) \(limit.label) starts at \(starts.map { $0 - left } ?? -1), not \(indent), in its half")
                        // The two halves on one line.
                        if n % 2 == 1 { check(abs(word.box.midY - names[n - 1].box.midY) < 2.5, "panel: \(agent)'s \(limit.label) sits lower than the one beside it") }
                        let cell = CGRect(x: left + (one.style == .rings ? 34 : 0), y: word.box.midY - 11, width: wide - (one.style == .rings ? 34 : 0) + 2, height: 38)
                        let wanted = ["\(agent) \(limit.label)", "\(limit.shows)%", limit.reset] + (limit.full(from: now).map { ["full ~\(Strings.moment($0, now: now))"] } ?? [])
                        func missing(_ read: [Picture.Word]) -> [String] {
                            let all = read.map { plain($0.text) }.joined()
                            return wanted.filter { text in !text.isEmpty && !all.contains(plain(text)) && !read.contains { same($0.text, text) } }
                        }
                        let inside = words.filter { cell.insetBy(dx: -3, dy: 0).contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
                        let left1 = missing(inside), left2 = left1.isEmpty ? [] : missing(panel.read(cell))
                        check(left2.isEmpty, "panel: \(agent) \(limit.label) without \(left2) (\(panel.read(cell).map(\.text)))")
                        if one.style == .rings {
                            let lit = panel.lit(near: CGPoint(x: left + 15, y: word.box.midY + 7), diameter: 30, within: 3)
                            check(lit.map { abs($0 - arc(limit, diameter: 30)) < 0.035 } ?? false, "panel: \(agent) \(limit.label) \(limit.shows)% has a ring at \(lit.map { "\(Int(($0 * 100).rounded()))%" } ?? "– (none)")")
                        }
                    }
                }
                check(!words.contains { plain($0.text).hasPrefix(plain("Fable")) && $0.box.minX < x0 + 60 && $0.box.midY > rowsTop + 40 }, "panel: Fable has a row")
            }

            // A clock that ticks over between the drawing and the check: looked at twice, and said so.
            if wrong.isEmpty { break }
            if look == 1 { again.append("     \(number) looked at twice: \(wrong[0])") } else {
                failed += 1
                lines.append("FAIL \(number): \(one.name)")
                lines += wrong.map { "       " + $0 }
                if let shots {
                    for (what, picture) in pictures {
                        try? NSBitmapImageRep(cgImage: picture.image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(shots)/\(number)-\(what).png"))
                    }
                }
            }
            if let blind { return (["FAIL the reader doesn't work: \(blind)"], false) }
            await Task.yield()
        } }
        lines += again
        if part == 0 {
            // Numbers more than 20 minutes old are dimmed on the card too, Claude's only.
            settings.setLimitStyle(.bars)
            settings.setAgents(AgentChoice(claude: true, codex: false, antigravity: false))
            func brightest(age: TimeInterval) -> Double {
                let usage = UsageModel(), state = NotchState(geometry: geometry)
                usage.setAgents(settings.agents)
                usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "", percent: 40, resetsAt: .now.addingTimeInterval(7200))], plan: nil, fetchedAt: .now.addingTimeInterval(-age)))
                state.setHovering(true)
                let top = geometry.notchSize.height + geometry.hoverGrow.height + NotchGeometry.hoverCardGap
                guard let card = Picture(NotchRootView(usage: usage, local: local, sessions: SessionStore(), settings: settings, state: state).background(.black), size: CGSize(width: 540, height: 200)) else { return 0 }
                var best = 0.0
                for y in stride(from: top + 6, to: top + 40, by: 0.5) { for x in stride(from: CGFloat(140), to: 220, by: 0.5) { let c = card.at(x, y); best = max(best, c.g) } }
                return best
            }
            let fresh = brightest(age: 60), old = brightest(age: 1500)
            count += 1
            if !(fresh > 0.7 && old > 0.2 && old < fresh * 0.6) { failed += 1; lines.append("FAIL old numbers aren't dimmed on the card: \(old) against \(fresh)") }
            for (name, ok, info) in notices() { count += 1; if !ok { failed += 1 }; lines.append("\(ok ? "ok  " : "FAIL") notices: \(name)" + (ok ? "" : " — \(info)")) }
        }
        lines.append(failed == 0 ? "all \(looked) situations right, \(count) checks" : "\(failed) of \(looked) situations wrong, \(count) checks")
        return (lines, failed == 0)
    }
}
#endif

#if DEBUG
import AppKit
import SwiftUI

/// `Ditto --stress-selftest`: the notch in a real window, for half a minute, with everything happening at once and in any
/// order: the pointer in and out, clicks, pages, agents and limits that come, go and change (CLAWDIO_SEED: another order). Then: nothing stuck, no long freeze, no memory that keeps growing. A small window shows at the bottom left.
@MainActor
enum StressSelftest {
    static func run() async -> (lines: [String], passed: Bool) {
        var lines: [String] = [], failed = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)" + (detail.isEmpty ? "" : " — \(detail)"))
            if !ok { failed += 1 }
        }
        guard let display = NSScreen.main else { return (["FAIL no screen"], false) }
        FontRegistry.registerBundledFonts()
        let usage = UsageModel(), local = LocalUsageStore(), sessions = SessionStore(), settings = AppSettings()
        let saved = (settings.agents, settings.limitStyle, settings.ringLead, settings.clawdSide)
        defer { settings.setAgents(saved.0); settings.setLimitStyle(saved.1); settings.setRingLead(saved.2); settings.setClawdSide(saved.3) }
        var geometry = NotchGeometry(screen: display)
        geometry.hoverGrow = settings.hoverStyle.grow
        let state = NotchState(geometry: geometry)
        sessions.muted = true
        SessionOpener.testOpen = { $0.host != nil }
        defer { SessionOpener.testOpen = nil }

        // Two conversations to read, in a folder of their own.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ditto-stress-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["one", "two"] {
            let said = (0..<30).map { #"{"type":"user","uuid":"\#(name)\#($0)","message":{"role":"user","content":"\#(name) says \#($0)"}}"# }
            try? said.joined(separator: "\n").write(to: folder.appendingPathComponent("\(name).jsonl"), atomically: true, encoding: .utf8)
        }
        func session(_ id: String, _ what: AgentState, source: AgentSource = .claude) -> AgentSession {
            var one = AgentSession(id: id, url: folder.appendingPathComponent("\(id).jsonl"), title: "Conversation \(id)", project: "demo", lastActivity: .now, state: what,
                                   pendingTool: what == .needsApproval ? "Bash" : nil, snippet: "All done.", turnStart: .now.addingTimeInterval(-40), taskStart: .now.addingTimeInterval(-40))
            one.source = source
            return one
        }

        let size = NSSize(width: 528, height: 480), screen = display.visibleFrame
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: screen.minX + 4, y: screen.minY + 4), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.ignoresMouseEvents = true
        window.contentView = FirstMouseHostingView(rootView: NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
            .frame(width: size.width, height: size.height, alignment: .top))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        local.setDemo(DemoData.stats())

        var dice = Seeded(state: ProcessInfo.processInfo.environment["CLAWDIO_SEED"].flatMap { UInt64($0) } ?? 77)
        func percent() -> Double { [0, 1, 40, 63, 80, 95, 100].randomElement(using: &dice)! }
        func end() -> Date? { [-60, 30, 900, 9000, 90000, 500_000].randomElement(using: &dice).map { Date.now.addingTimeInterval($0) } }
        func limits() {
            usage.setDemo(UsageSnapshot(rows: ["session", "weekly", "fable"].prefix(Int.random(in: 0...3, using: &dice)).map { UsageRow(id: $0, title: $0, percent: percent(), resetsAt: end()) },
                                        plan: "Max", fetchedAt: .now.addingTimeInterval(-[0, 1500].randomElement(using: &dice)!)))
            usage.setDemoCodex(Bool.random(using: &dice) ? [] : [CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
                .init(usedPercent: percent(), minutes: 300, resetsAt: end()), .init(usedPercent: percent(), minutes: 10080, resetsAt: end())], readAt: .now)])
            usage.setDemoSignIn(needed: Int.random(in: 0..<6, using: &dice) == 0, ends: nil)
        }
        func tasks() {
            let all: [AgentState] = [.idle, .working, .needsApproval, .waitingReply]
            sessions.take(["one", "two", "three", "four", "five"].shuffled(using: &dice).prefix(Int.random(in: 0...5, using: &dice))
                .map { session($0, all.randomElement(using: &dice)!, source: [.claude, .codex, .antigravity].randomElement(using: &dice)!) })
        }
        func something() {
            switch Int.random(in: 0..<16, using: &dice) {
            case 0...3: state.setHovering(true)
            case 4...6: state.setHovering(false)
            case 7: state.setWarm(Bool.random(using: &dice))
            case 8: state.setExpanded(true)
            case 9: state.setExpanded(false)
            case 10: state.page = [.stats, .history, .settings, .pomodoro, .thread("one"), .thread("two"), .thread("gone")].randomElement(using: &dice)!
            case 11, 12: limits()
            case 13, 14: tasks()
            default:
                settings.setAgents(AgentChoice(claude: Bool.random(using: &dice), codex: Bool.random(using: &dice), antigravity: Bool.random(using: &dice)))
                settings.setLimitStyle([.rings, .bars].randomElement(using: &dice)!)
                settings.setRingLead([.short, .long].randomElement(using: &dice)!)
                usage.setAgents(settings.agents)
            }
        }
        /// Everything put back: the pill alone, then the memory in use.
        func settle() async -> Double {
            state.setExpanded(false)
            try? await Task.sleep(for: .milliseconds(250))
            state.setHovering(false)
            state.setWarm(false)
            state.page = .stats
            try? await Task.sleep(for: .milliseconds(900))
            return footprint()
        }

        let watch = Freezes()
        watch.start()
        var memory: [Double] = [], stuck: [String] = [], total = 0
        for _ in 0..<6 {
            let until = ContinuousClock.now + .seconds(3.4)
            while ContinuousClock.now < until {
                something()
                total += 1
                try? await Task.sleep(for: .milliseconds([1, 8, 16, 40, 120].randomElement(using: &dice)!))
            }
            memory.append(await settle())
            if state.mode != .collapsed || state.hoverCard != nil { stuck.append("\(state.mode), card \(String(describing: state.hoverCard))") }
        }
        let freezes = watch.stop()
        check("\(total) things at once, and back to the pill each time", stuck.isEmpty, stuck.joined(separator: "; "))
        check("no freeze over 0.4 s", (freezes.max() ?? 0) < 0.4, String(format: "longest %.0f ms, %d over 100 ms", (freezes.max() ?? 0) * 1000, freezes.filter { $0 > 0.1 }.count))
        check("memory settles", memory.last! - memory.prefix(3).max()! < 25, memory.map { String(format: "%.0f", $0) }.joined(separator: " → ") + " MB")

        // Out and straight back in: the card that comes counts, not the one that goes.
        settings.setAgents(AgentChoice(claude: true, codex: false, antigravity: false))
        usage.setAgents(settings.agents)
        usage.setDemoSignIn(needed: false, ends: nil)
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "", percent: 40, resetsAt: .now.addingTimeInterval(7200))], plan: nil, fetchedAt: .now))
        sessions.setDemo([session("one", .working), session("two", .working)], thread: [])
        sessions.setDemoAnnouncement(nil) // (the card gives way to a bubble)
        var lost = 0, why: [String] = []
        for pause in [5, 30, 60, 120, 200, 300] {
            state.setHovering(true)
            try? await Task.sleep(for: .milliseconds(500))
            state.setHovering(false)
            try? await Task.sleep(for: .milliseconds(pause))
            state.setHovering(true)
            try? await Task.sleep(for: .milliseconds(700))
            if (state.hoverCard?.height ?? 0) < 60 { lost += 1; why.append("\(pause) ms: \(state.mode) \(String(describing: state.hoverCard)) bubble \(sessions.announcement.map { "\($0.kind)" } ?? "none") headline \(sessions.headline)") }
        }
        check("out and back in: the card can still be reached", lost == 0, lost == 0 ? "" : "\(lost) of 6 lost: " + why.joined(separator: "; "))

        // From one conversation to the other: never the first one's words under the second one's name.
        state.setExpanded(true)
        var mixed = 0, read = 0
        for id in ["one", "two", "one", "two", "three", "one"] {
            state.page = .thread(id)
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(16))
                if sessions.threadID == id, !sessions.thread.isEmpty { read += 1 }
                if sessions.threadID == id, sessions.thread.contains(where: { !$0.text.hasPrefix(id) }) { mixed += 1 }
            }
        }
        check("each conversation under its own name", mixed == 0 && read > 20, "\(mixed) mixed, read \(read) times")
        return (lines + [failed == 0 ? "all passed" : "\(failed) failed"], failed == 0)
    }

    /// Memory in use, in MB, as Activity Monitor counts it.
    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// How long the main thread takes to answer, asked every 20 ms from another one.
    private final class Freezes: @unchecked Sendable {
        private let lock = NSLock()
        private var waits: [Double] = [], going = true

        func start() {
            Thread.detachNewThread { [self] in
                while lock.withLock({ going }) {
                    let asked = CFAbsoluteTimeGetCurrent(), answered = DispatchSemaphore(value: 0)
                    DispatchQueue.main.async { answered.signal() }
                    answered.wait()
                    lock.withLock { waits.append(CFAbsoluteTimeGetCurrent() - asked) }
                    usleep(20_000)
                }
            }
        }

        func stop() -> [Double] { lock.withLock { going = false; return waits } }
    }
}
#endif

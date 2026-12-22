#if DEBUG
import AppKit
import SwiftUI

/// `Ditto --open-selftest`: a click on a task opens where it runs. Which place for which session (made-up processes and
/// ids; nothing is opened), then real clicks on the hover card, the panel and the history, in a small window at the
/// bottom left of the screen.
@MainActor
enum OpenSelftest {
    static func run() async -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var failed = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)" + (ok || detail.isEmpty ? "" : " — \(detail)"))
            if !ok { failed += 1 }
        }

        // The Claude app's links: its own ids only.
        let id = "local_0F1E2D3C-4B5A-4978-8796-A5B4C3D2E1F0".lowercased()
        check("link to a Claude app session", SessionOpener.claudeLink(id)?.absoluteString == "claude://code/continue?session=\(id)")
        check("no link for anything else", ["", "last", "local_", "local_x&source=dock_menu", "\(id)&a=b", "../new"].allSatisfy { SessionOpener.claudeLink($0) == nil })

        // Up the processes to the app with the window.
        let tree: [Int32: (parent: Int32, name: String)] = [
            90: (80, "claude"), 80: (70, "zsh"), 70: (60, "login"), 60: (1, "Terminal"),
            91: (81, "claude"), 81: (1, "tmux"),
            92: (93, "claude"), 93: (92, "zsh"),
        ]
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        func owner(_ pid: Int32) -> URL? {
            SessionOpener.owner(of: pid, process: { pid in tree[pid].map { .init(pid: pid, parent: $0.parent, name: $0.name) } },
                                app: { $0 == 60 ? terminal : nil })
        }
        check("the terminal it runs in", owner(90) == terminal)
        check("none in a detached one, a loop or a gone process", owner(91) == nil && owner(92) == nil && owner(99) == nil)

        // The status file says where; the id outlives the process.
        var log = AppSessionLog(defaults: nil)
        func session(_ id: String, _ state: AgentState = .working, host: SessionHost? = nil, source: AgentSource = .claude) -> AgentSession {
            var session = AgentSession(id: id, url: URL(fileURLWithPath: "/tmp/\(id).jsonl"), title: "Demo \(id)", project: "demo",
                                       lastActivity: .now, state: state, pendingTool: nil, snippet: "")
            session.source = source
            session.host = host
            return session
        }
        _ = log.apply(to: [session("a", host: SessionHost(pid: 90, appSession: id)), session("b", host: SessionHost(pid: 90))])
        let later = log.apply(to: [session("a"), session("b"), session("a", source: .codex)])
        check("a session of the Claude app is remembered, a terminal's is not", later[0].host == SessionHost(appSession: id) && later[1].host == nil && later[2].host == nil)
        check("openable: in the app, in the cloud; not a closed terminal's",
              SessionOpener.canOpen(later[0]) && SessionOpener.canOpen(session("cloud-1")) && !SessionOpener.canOpen(later[1]))
        let cloud = SessionOpener.place(of: session("cloud-1"))
        check("a cloud session goes to the browser", cloud == .link(session("cloud-1").url, app: nil), "\(String(describing: cloud))")

        // The session this runs from, when it runs from the Claude app: found, and its app too.
        var files = LiveStatusFiles()
        for (_, record) in files.read() {
            guard let host = record.host, let pid = host.pid else { continue }
            let app = SessionOpener.owner(of: pid)
            lines.append("     running here: \(host.appSession == nil ? "a terminal's" : "the Claude app's") session, in \(app?.lastPathComponent ?? "no app")")
            check("a running session has its app", app != nil)
        }

        await clicks(id: id, session: { session($0, $1, host: $2) }, check: check)
        return (lines + [failed == 0 ? "all passed" : "\(failed) failed"], failed == 0)
    }

    private static func clicks(id: String, session: (String, AgentState, SessionHost?) -> AgentSession, check: (String, Bool, String) -> Void) async {
        Reveal.instant = true
        defer { Reveal.instant = false; SessionOpener.testOpen = nil }
        let usage = UsageModel(), local = LocalUsageStore(), sessions = SessionStore(), settings = AppSettings()
        guard let display = NSScreen.main else { return check("a screen", false, "") }
        var geometry = NotchGeometry(screen: display)
        geometry.hoverGrow = settings.hoverStyle.grow
        let state = NotchState(geometry: geometry)
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 40, resetsAt: .now.addingTimeInterval(7200))], plan: nil, fetchedAt: .now))
        local.setDemo(DemoData.stats())
        sessions.setDemo([session("one", .needsApproval, SessionHost(appSession: id)), session("two", .working, nil)], thread: [])
        var asked: [String] = []
        SessionOpener.testOpen = { asked.append($0.id); return $0.host != nil }

        let size = NSSize(width: 528, height: 450)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: screen.minX + 4, y: screen.minY + 4), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.contentView = FirstMouseHostingView(rootView: NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
            .frame(width: size.width, height: size.height, alignment: .top))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        /// A click `y` points down from the top, `x` from the middle.
        func click(x: CGFloat, y: CGFloat) async {
            let point = NSPoint(x: size.width / 2 + x, y: size.height - y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(event) }
                try? await Task.sleep(for: .milliseconds(50))
            }
            try? await Task.sleep(for: .milliseconds(450))
        }
        func shot(_ name: String) {
            guard let directory = ProcessInfo.processInfo.environment["CLAWDIO_OPEN_SHOTS"],
                  let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming]) else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(directory)/\(name).png"))
        }

        try? await Task.sleep(for: .milliseconds(600))
        state.setHovering(true)
        // The card's fall, frame by frame (CLAWDIO_OPEN_SHOTS).
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < 1.1 {
            shot(String(format: "fall-%04.0f", (CFAbsoluteTimeGetCurrent() - start) * 1000))
            try? await Task.sleep(for: .milliseconds(12))
        }
        shot("hover")
        let top = geometry.notchSize.height + geometry.hoverGrow.height + NotchGeometry.hoverCardGap
        check("the hover card says how big it is", (state.hoverCard?.width ?? 0) == 290 && (state.hoverCard?.height ?? 0) > 60, "\(String(describing: state.hoverCard))")
        let hover = geometry.hoverCardFrame(size: state.hoverCard)
        check("the pointer can go down to it, gap included", hover.contains(CGPoint(x: geometry.screen.frame.midX, y: geometry.screen.frame.maxY - top + 3))
              && hover.contains(CGPoint(x: geometry.screen.frame.midX, y: geometry.screen.frame.maxY - top - 40)) && geometry.hoverCardFrame(size: nil).isNull, "\(hover)")
        await click(x: 0, y: top + 24)
        check("a click on its first task opens it, and the notch closes", asked == ["one"] && state.mode == .collapsed, "\(asked) \(state.mode)")

        asked = []
        state.setHovering(true)
        try? await Task.sleep(for: .milliseconds(900))
        await click(x: 0, y: top + 24 + 34)
        try? await Task.sleep(for: .milliseconds(300))
        check("one that runs nowhere opens in the panel instead", asked == ["two"] && state.isExpanded && state.page == .thread("two"), "\(asked) \(state.mode) \(state.page)")

        // How evenly it falls, alone and with the panel being built meanwhile (as it was 60 ms into the hover).
        state.page = .stats
        state.setExpanded(false)
        for warmed in [false, true] {
            state.setWarm(false)
            state.setHovering(false)
            try? await Task.sleep(for: .milliseconds(700))
            DropletModifier.frames = []
            state.setHovering(true)
            try? await Task.sleep(for: .milliseconds(60))
            if warmed { state.setWarm(true) }
            try? await Task.sleep(for: .milliseconds(740))
            let frames = DropletModifier.frames
            let gaps = zip(frames, frames.dropFirst()).map { ($1 - $0) * 1000 }
            print(String(format: "     fall%@: %d frames, longest wait between two %.0f ms", warmed ? ", panel built meanwhile" : "", frames.count, gaps.max() ?? 0))
        }

        asked = []
        state.setExpanded(true)
        try? await Task.sleep(for: .milliseconds(700))
        shot("panel")
        await click(x: 0, y: geometry.notchSize.height + ExpandedLayout.heroHeight - 14)
        check("a click on the panel's line opens its task", asked == ["one"], "\(asked)")
        state.setExpanded(true)
        try? await Task.sleep(for: .milliseconds(700))
        state.page = .thread("one")
        try? await Task.sleep(for: .milliseconds(400))
        shot("thread")
        state.page = .stats
        state.setExpanded(false)
        try? await Task.sleep(for: .milliseconds(500))

        asked = []
        state.setHovering(true)
        try? await Task.sleep(for: .milliseconds(900))
        await click(x: 0, y: top + (state.hoverCard?.height ?? 0) - 16)
        try? await Task.sleep(for: .milliseconds(300))
        check("a click on its limits opens the panel, like the notch", asked.isEmpty && state.isExpanded && state.page == .stats, "\(asked) \(state.mode)")
    }
}
#endif

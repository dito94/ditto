#if DEBUG
import AppKit
import SwiftUI

/// The usage rings on made-up limits, for `--snapshot` with CLAWDIO_DEMO=1: rings.png (every level and size) and, for
/// each side of the mascot, rings-notch-<side>.png (the notch with one, two and three agents, the task timer, session
/// dots, a Pomodoro, signed out, old numbers, a limit used up, no reading). Debug uniquement.
@MainActor
enum RingShots {
    /// The hover card on its way down (and, past 1, at its widest), under a stand-in for the notch.
    private static var droplet: some View {
        let steps: [CGFloat] = [0.12, 0.22, 0.32, 0.42, 0.5, 0.58, 0.68, 0.8, 1.04, 1]
        return VStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(steps[(row * 5)..<(row * 5 + 5)], id: \.self) { step in
                        VStack(spacing: 6) {
                            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12).fill(.black).frame(width: 320, height: 34)
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(0..<4, id: \.self) { _ in Capsule().fill(.white.opacity(0.6)).frame(height: 8) }
                            }
                            .padding(16)
                            .frame(width: 290)
                            .modifier(DropletModifier(progress: step, gap: 6))
                        }
                        .overlay(alignment: .bottomLeading) { Text(String(format: "%.2f", step)).font(.system(size: 9)).foregroundStyle(.white) }
                        .padding(.bottom, 14)
                        .frame(width: 340)
                        .background(Color(white: 0.45))
                        .clipped()
                    }
                }
            }
        }
        .padding(8)
    }

    /// The panel's rows and the hover card's when limits run out before their reset, in both styles.
    private static func runningOut(_ settings: AppSettings) -> some View {
        let now = Date.now
        let rows = [UsageRow(id: "session", title: "Session", percent: 86, resetsAt: now.addingTimeInterval(2 * 3600 + 700)),
                    UsageRow(id: "weekly", title: "Weekly", percent: 78, resetsAt: now.addingTimeInterval(3 * 86400 + 11 * 3600))]
        func pace(_ row: UsageRow) -> PaceForecast? {
            PaceForecast.steady(percent: row.percent, resetsAt: row.resetsAt, minutes: row.id == "session" ? 300 : 10080)
        }
        let calm = [UsageRow(id: "session", title: "Session", percent: 12, resetsAt: now.addingTimeInterval(2 * 3600)),
                    UsageRow(id: "weekly", title: "Weekly", percent: 31, resetsAt: now.addingTimeInterval(3 * 86400))]
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(LimitStyle.allCases) { style in
                VStack(spacing: 10) {
                    QuotaPairRow(pair: rows, revealed: true, pace: pace)
                    QuotaPairRow(pair: calm, revealed: true, pace: pace)
                }
                .frame(width: NotchGeometry.expandedWidth - 2 * ExpandedLayout.horizontalPadding)
                .environment(\.limitStyle, style)
            }
            // The hover card's: both run out, only the week does, none does.
            let cases = [rows, [calm[0], rows[1]], calm]
            ForEach(cases.indices, id: \.self) { index in
                let rows = cases[index]
                let limits = [AgentLimits(agent: .claude, windows: rows.map {
                    .init(id: $0.id, label: $0.id == "session" ? "5h" : "7d", percent: $0.percent, resetsAt: $0.resetsAt, pace: pace($0))
                }), AgentLimits(agent: .antigravity, windows: calm.map {
                    .init(id: "g-" + $0.id, label: $0.id == "session" ? "5h" : "7d", percent: $0.percent / 4, resetsAt: $0.resetsAt, pace: nil)
                })]
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(limits) { AgentLimitsRow(limits: $0, signedOut: false, now: now) }
                    ForEach(AgentLimits.forecasts(limits)) { PaceLine(name: $0.name, pace: $0.pace) }
                }
                .frame(width: 266)
            }
            Text(LimitAlert(level: .warning, percent: 86, resetsAt: rows[1].resetsAt, pace: pace(rows[1]), name: "Claude 7d").detail)
                .font(.system(size: 10.5, weight: .medium, design: .rounded)).frame(width: 268, alignment: .leading).lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.black)
    }

    static func write(settings: AppSettings, geometry: NotchGeometry, to directory: String) {
        let savedAgents = settings.agents, savedSide = settings.clawdSide, savedStyle = settings.limitStyle, savedLead = settings.ringLead
        defer {
            settings.setAgents(savedAgents); settings.setClawdSide(savedSide)
            settings.setLimitStyle(savedStyle); settings.setRingLead(savedLead)
        }
        settings.setLimitStyle(.rings)
        save(levels, "rings", directory)
        save(droplet, "droplet", directory)
        save(runningOut(settings), "rings-running-out", directory)
        for side in ClawdSide.allCases {
            settings.setClawdSide(side)
            save(notches(settings: settings, geometry: geometry, directory: directory), "rings-notch-\(side.rawValue)", directory)
        }
    }

    private static var levels: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach([AgentSource.claude, .codex, .antigravity], id: \.self) { agent in
                HStack(spacing: 14) {
                    ForEach([nil, 0, 1, 12, 42, 71, 88, 96, 99, 100] as [Double?], id: \.self) { percent in
                        VStack(spacing: 5) {
                            UsageRing(agent: agent, percent: percent, inner: .init(percent: percent.map { min(100, $0 / 2 + 20) }), diameter: 21)
                            UsageRing(agent: agent, percent: percent, projected: percent.map { min(100, $0 * 1.5) }, diameter: 30)
                            Text(percent.map { "\(Int($0))" } ?? "–").font(.system(size: 8)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.black)
    }

    private static func usage(_ agents: AgentChoice, claude: (Double, Double?)? = (42, 68), age: TimeInterval = 0, signedOut: Bool = false) -> UsageModel {
        let usage = UsageModel()
        usage.setAgents(agents)
        if let claude {
            usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: claude.0, resetsAt: .now.addingTimeInterval(3 * 3600 + 730))]
                + (claude.1.map { [UsageRow(id: "weekly", title: "Weekly", percent: $0, resetsAt: .now.addingTimeInterval(4 * 86400)),
                                   UsageRow(id: "fable", title: "Fable", percent: 12, resetsAt: .now.addingTimeInterval(4 * 86400))] } ?? []),
                plan: "Max", fetchedAt: .now.addingTimeInterval(-age)))
        }
        usage.setDemoSignIn(needed: signedOut, ends: nil)
        usage.setDemoCodex([CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
            .init(usedPercent: 83, minutes: 300, resetsAt: .now.addingTimeInterval(2 * 3600)),
            .init(usedPercent: 34, minutes: 10080, resetsAt: .now.addingTimeInterval(3 * 86400)),
        ], readAt: .now)])
        usage.setDemoAntigravity(AntigravityQuotaReading(groups: [.init(id: "gemini", name: "Gemini Models", shortName: "Gemini", description: nil, buckets: [
            .init(id: "gemini-5h", window: "5h", remainingPercent: 74, resetsAt: .now.addingTimeInterval(4 * 3600)),
            .init(id: "gemini-weekly", window: "weekly", remainingPercent: 7, resetsAt: .now.addingTimeInterval(3 * 86400)),
        ])], readAt: .now))
        return usage
    }

    private static func notches(settings: AppSettings, geometry: NotchGeometry, directory: String) -> some View {
        let url = URL(fileURLWithPath: "/tmp/ditto-demo.jsonl")
        func session(_ n: Int, _ state: AgentState) -> AgentSession {
            AgentSession(id: "ring-\(n)", url: url, title: "Demo session \(n)", project: "demo", lastActivity: .now.addingTimeInterval(-Double(20 * n)),
                         state: state, pendingTool: nil, snippet: "Migration finished, 42 tables moved.",
                         turnStart: state == .working ? .now.addingTimeInterval(-3912) : nil, taskStart: state == .working ? .now.addingTimeInterval(-3912) : nil)
        }
        let claude = AgentChoice(claude: true, codex: false, antigravity: false)
        let pair = AgentChoice(claude: true, codex: false, antigravity: true)
        let all = AgentChoice(claude: true, codex: true, antigravity: true)
        let focus = PomodoroStore(persist: false)
        focus.configureDemo(preset: .standard25, phase: .focus, currentRound: 3, completedRounds: 2, totalRounds: 4, remaining: 24 * 60 + 51,
                            phaseDuration: 25 * 60, now: .now, todayCompletedRounds: 2, todayFocusedSeconds: 3000)
        let quiet = PomodoroStore(persist: false)
        let scenes: [(String, AgentChoice, UsageModel, [AgentSession], PomodoroStore, RingLead)] = [
            ("two agents", pair, usage(pair), [], quiet, .short),
            ("two, weekly first", pair, usage(pair), [], quiet, .long),
            ("three agents", all, usage(all), [session(1, .working)], quiet, .short),
            ("one, idle", claude, usage(claude), [], quiet, .short),
            ("one, no weekly", claude, usage(claude, claude: (42, nil)), [], quiet, .short),
            ("one, working", claude, usage(claude), [session(1, .working)], quiet, .short),
            ("one, 3 sessions", claude, usage(claude, claude: (100, 88)), [session(1, .working), session(2, .needsApproval), session(3, .waitingReply)], quiet, .short),
            ("pomodoro", pair, usage(pair), [], focus, .short),
            ("signed out", pair, usage(pair, signedOut: true), [], quiet, .short),
            ("old numbers", pair, usage(pair, age: 3000), [], quiet, .short),
            ("used up", pair, usage(pair, claude: (12, 100)), [], quiet, .short),
            ("no reading", pair, usage(pair, claude: nil), [], quiet, .short),
        ]
        let size = geometry.size(for: .hovered, rows: 0)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(scenes.enumerated()), id: \.offset) { _, scene in
                let store = SessionStore()
                let _ = store.setDemo(scene.3, thread: [])
                let _ = settings.setAgents(scene.1)
                let _ = settings.setRingLead(scene.5)
                HStack(spacing: 10) {
                    Text(scene.0).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).frame(width: 84, alignment: .leading)
                    // Rendered here and now: the settings are shared by every row.
                    if let image = render(NotchRootView(usage: scene.2, local: LocalUsageStore(), sessions: store, settings: settings,
                                                        state: NotchState(geometry: geometry), pomodoro: scene.4)
                        .frame(width: size.width + 20, height: size.height + 8, alignment: .top).background(Color(white: 0.4))) {
                        Image(nsImage: image)
                    }
                }
            }
        }
        .padding(10)
        .background(Color(white: 0.15))
    }

    private static func render(_ view: some View) -> NSImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.nsImage
    }

    private static func save(_ view: some View, _ name: String, _ directory: String) {
        guard let image = render(view), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return print("échec rendu \(name)") }
        try? png.write(to: URL(fileURLWithPath: "\(directory)/\(name).png"))
        print("écrit", name)
    }
}
#endif

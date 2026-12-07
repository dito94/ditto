#if DEBUG
import AppKit
import SwiftUI

/// `Clawdio --snapshot <dossier>` : rend chaque état de la pastille en PNG (vraies données)
/// puis quitte. Sert à vérifier l'UI sans permission "Enregistrement d'écran". Debug uniquement.
/// (`ImageRenderer` ne rend pas le Liquid Glass : le fond est un aplat sombre dans ces captures.)
@MainActor
enum Snapshot {
    static func run(outputDirectory: String) async {
        guard let screen = NotchGeometry.preferredScreen() else { return print("aucun écran") }
        Reveal.instant = true
        FontRegistry.registerBundledFonts()
        let settings = AppSettings()
        let demo = ProcessInfo.processInfo.environment["CLAWDIO_DEMO"] != nil
        let savedLanguage = settings.language
        let savedAvatar = settings.avatar
        let savedSide = settings.clawdSide
        let savedAgents = settings.agents
        let savedNotchBar = settings.notchBar
        defer {
            if demo {
                settings.setLanguage(savedLanguage)
                settings.setAvatar(savedAvatar)
                settings.setClawdSide(savedSide)
                settings.setAgents(savedAgents)
                settings.setNotchBar(savedNotchBar)
            }
        }

        let usage = UsageModel()
        usage.setAgents(settings.agents)
        let local = LocalUsageStore()
        // CLAWDIO_NO_USAGE=1: no usage request (repeated captures would get the usage API to rate-limit you).
        if !demo && ProcessInfo.processInfo.environment["CLAWDIO_NO_USAGE"] == nil { await usage.refresh() }
        if !demo { await local.refresh() }
        print("quota:", usage.snapshot?.rows.map { "\($0.title)=\($0.percent)" } ?? [], "error:", usage.error?.errorDescription ?? "none")
        if let stats = local.stats {
            print("30 j: coût \(Fmt.dollars(stats.periodCost)), tokens \(Fmt.tokens(Double(stats.periodTokens)))")
            for m in stats.models { print("  \(m.model): \(Fmt.dollars(m.cost)) · \(Fmt.tokens(Double(m.tokens))) tokens, sortie \(Fmt.tokens(Double(m.output)))") }
            for d in stats.dayTotals { print("  \(d.day.formatted(.dateTime.month().day())): \(Fmt.dollars(d.cost))") }
        } else {
            print("stats: nil")
        }

        // Planche contact de chaque avatar : tailles réelles (notch ×1, popup ×2), puis chaque clip image par image (×6).
        writeClawdGallery(to: outputDirectory)
        writeClippyGallery(to: outputDirectory)
        writeMascotGallery(to: outputDirectory)
        writeMeltdownGallery(to: outputDirectory)
        writeFormGallery(to: outputDirectory)

        let sessions = SessionStore()
        // Captures publiées (README) : données d'exemple, jamais les vraies (voir scripts/make-screenshot.sh).
        if demo {
            DemoData.fill(usage: usage, local: local, sessions: sessions, settings: settings)
        } else {
            await sessions.poll()
        }
        print("sessions:", sessions.sessions.map { "\($0.title) [\($0.state)]" })
        if let side = ProcessInfo.processInfo.environment["CLAWDIO_SIDE"].flatMap(ClawdSide.init(rawValue:)) { settings.setClawdSide(side) }
        switch ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] {
        case "done": sessions.setDemoAnnouncement(Announcement(kind: .done, line: "Done: Permanent Claude mascot", detail: "Clawdio now pops up a speech bubble under the notch, pointing at Clawd."))
        case "ask": sessions.setDemoAnnouncement(Announcement(kind: .needsYou, line: "May I use Bash?", detail: "Permanent Claude mascot"))
        case "remind": sessions.setDemoAnnouncement(Announcement(kind: .reminder, line: "May I use Bash?", detail: "Waiting 8 min"))
        // "Done, but…": the bubble, and the worried mascot in the reply captures.
        case "failed", "blocked":
            let verdict: TurnVerdict = ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] == "failed"
                ? .failed("Tests failed · swift test") : .blocked("Auto mode blocked · git push")
            sessions.forcedVerdict = verdict
            sessions.setDemoAnnouncement(Announcement(kind: .doneBut(verdict), line: SessionStore.doneBut(verdict),
                                                      detail: "Two tests still fail in SessionScannerTests."))
        // The 5h limit's alerts: amber at 80 % (with the pace), red at 95 %.
        case "limit80", "limit95":
            let critical = ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] == "limit95"
            let alert = LimitAlert(level: critical ? .critical : .warning, percent: critical ? 96 : 82, resetsAt: .now.addingTimeInterval(2 * 3600),
                                   pace: critical ? nil : PaceForecast(perHour: 22, fullAt: .now.addingTimeInterval(50 * 60), atReset: 100, resetsAt: .now.addingTimeInterval(2 * 3600)))
            sessions.setDemoAnnouncement(Announcement(kind: .limit(alert.level), line: alert.line, detail: alert.detail))
        // Poke meltdown: the collapse's bubble, and a click while it sulks.
        case "meltdown": sessions.setDemoAnnouncement(Announcement(kind: .meltdown, line: "", detail: ""))
        case "sulk": sessions.setDemoAnnouncement(Announcement(kind: .sulk, line: "", detail: ""))
        default: break
        }
        // CLAWDIO_PACE=out|lasts: a made-up pace forecast (hover card, panel's 5h row), with a 5h reading if none is cached.
        if ProcessInfo.processInfo.environment["CLAWDIO_PACE"] != nil, usage.snapshot?.session == nil {
            usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 62, resetsAt: .now.addingTimeInterval(3 * 3600))],
                                        plan: nil, fetchedAt: .now))
        }
        switch ProcessInfo.processInfo.environment["CLAWDIO_PACE"] {
        case "out": usage.setDemoPace(PaceForecast(perHour: 24, fullAt: .now.addingTimeInterval(95 * 60), atReset: 100, resetsAt: .now.addingTimeInterval(3 * 3600)))
        case "lasts": usage.setDemoPace(PaceForecast(perHour: 8, fullAt: nil, atReset: 64, resetsAt: .now.addingTimeInterval(3 * 3600)))
        default: break
        }
        switch ProcessInfo.processInfo.environment["CLAWDIO_SIGNIN"] {
        case "out": usage.setDemoSignIn(needed: true, ends: nil)
        case "soon": usage.setDemoSignIn(needed: false, ends: Date.now.addingTimeInterval(2.4 * 86400))
        default: break
        }

        var snapshotGeometry = NotchGeometry(screen: screen)
        snapshotGeometry.hoverGrow = HoverStyle.bouncy.grow
        let state = NotchState(geometry: snapshotGeometry)
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

        // (nom, mode, page, besoin forcé)
        let shots: [(String, NotchMode, PopupPage, AgentState?)] = demo ? [
            ("demo-collapsed", .collapsed, .stats, .waitingReply),
            ("demo-expanded", .expanded, .stats, .waitingReply),
            ("demo-history", .expanded, .history, .waitingReply),
            ("demo-projects", .expanded, .projects, .idle),
        ] : [
            ("collapsed-idle", .collapsed, .stats, .idle),
            ("collapsed-reply", .collapsed, .stats, .waitingReply),
            ("collapsed-approval", .collapsed, .stats, .needsApproval),
            ("collapsed-working", .collapsed, .stats, .working),
            ("hovered", .hovered, .stats, .waitingReply),
            ("expanded-stats", .expanded, .stats, .waitingReply),
            ("expanded-history", .expanded, .history, .waitingReply),
            ("expanded-settings", .expanded, .settings, .waitingReply),
            ("expanded-projects", .expanded, .projects, .idle),
            ("expanded-charthover", .expanded, .stats, .waitingReply),
        ]
        for (name, mode, page, need) in shots {
            sessions.forcedHeadline = need
            state.setHovering(mode == .hovered)
            state.setExpanded(mode == .expanded)
            state.page = page
            state.setHoveredDay(name == "expanded-charthover" ? 9 : nil)
            let size = state.geometry.size(for: mode, rows: usage.rowCount)
            let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                // Room under the pill for the hover card / the speech bubble.
                .frame(width: size.width + 40, height: size.height + (mode == .hovered ? 160 : ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] != nil ? 80 : 20), alignment: .top)
                .background(demo ? Color(red: 0.094, green: 0.094, blue: 0.106) : Color(white: 0.4))
            let renderer = ImageRenderer(content: content)
            renderer.scale = 3
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { print("échec rendu \(name)"); continue }
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(name).png"))
            print("écrit", name, "(\(Int(size.width))×\(Int(size.height)) pt)")
        }

        // The whole Settings page (the panel shows its top, the rest scrolls): settings-full.png. CLAWDIO_BRIGHTNESS=on|held
        // shows extra brightness on.
        do {
            let page = SettingsPage(settings: settings, sessions: sessions, usage: usage)
                .environment(\.t, settings.t)
                .foregroundStyle(.white)
                .padding(.horizontal, 30)
                .padding(.vertical, 16)
                .frame(width: NotchGeometry.expandedWidth)
                .background(Color.black)
            let renderer = ImageRenderer(content: page)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/settings-full.png"))
                print("écrit settings-full")
            }
        }

        await writeBirthFrames(usage: usage, local: local, sessions: sessions, settings: settings, state: state, to: outputDirectory)
        writePomodoroShots(usage: usage, local: local, sessions: sessions, settings: settings, geometry: snapshotGeometry, demo: demo, to: outputDirectory)
        if demo { writeExtrasShot(settings: settings, sessions: sessions, usage: usage, to: outputDirectory) }
        writeAntigravityShot(local: local, sessions: sessions, settings: settings, geometry: snapshotGeometry, to: outputDirectory)

        if demo { print("captures de démo écrites"); return }

        writeSessionDots(usage: usage, local: local, settings: settings, geometry: snapshotGeometry, to: outputDirectory)
        // CLAWDIO_CODEX=1: Codex threads and limits (made up), with Claude's and alone (codex-*.png).
        if ProcessInfo.processInfo.environment["CLAWDIO_CODEX"] != nil {
            await writeCodexShots(local: local, settings: settings, geometry: snapshotGeometry, to: outputDirectory)
        }

        // Chaque activité dans le vrai notch (×1) et dans le popup (×2) : l'accessoire tient-il la place ?
        sessions.forcedHeadline = .working
        // Le repli est asynchrone (`isClosing`) : pour les captures repliées, un état neuf, jamais ouvert.
        for (suffix, expanded) in [("collapsed", false), ("expanded", true)] {
            for tool in ["Read", "Edit", "Bash", "WebSearch", "Task", "TodoWrite"] {
                sessions.forcedTool = tool
                let shotState = expanded ? state : NotchState(geometry: snapshotGeometry)
                shotState.setHovering(false)
                shotState.setExpanded(expanded)
                shotState.page = .stats
                let size = shotState.geometry.size(for: expanded ? .expanded : .collapsed, rows: usage.rowCount)
                let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: shotState)
                    .frame(width: size.width + 40, height: size.height + (ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] != nil ? 80 : 20), alignment: .top)
                    .background(Color(white: 0.4))
                let renderer = ImageRenderer(content: content)
                renderer.scale = 3
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/activity-\(tool)-\(suffix).png"))
                    print("écrit activity-\(tool)-\(suffix)")
                }
            }
        }
        sessions.forcedTool = nil

        // Autres langues : le popup et les paramètres
        for language in [AppLanguage.en, .de, .es] {
            settings.setLanguage(language)
            sessions.forcedHeadline = .waitingReply
            for (suffix, page) in [("stats", PopupPage.stats), ("settings", PopupPage.settings)] {
                state.setHovering(false)
                state.setExpanded(true)
                state.page = page
                state.setHoveredDay(nil)
                let size = state.geometry.size(for: .expanded, rows: usage.rowCount)
                let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                    .frame(width: size.width + 40, height: size.height + (ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] != nil ? 80 : 20), alignment: .top)
                    .background(Color(white: 0.4))
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/lang-\(language.rawValue)-\(suffix).png"))
                    print("écrit lang-\(language.rawValue)-\(suffix)")
                }
            }
        }
        // Mise en page dans la fenêtre RÉELLE (528 × 450, taille fixe) : où se place la pastille ?
        do {
            settings.setPopupStyle(.black)
            sessions.forcedHeadline = .waitingReply
            for (name, warm) in [("window-collapsed", false), ("window-collapsed-warm", true)] {
                state.setExpanded(false)
                state.setHovering(false)
                state.setWarm(warm)
                let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                    .frame(width: 528, height: 450, alignment: .topLeading)
                    .background(Color(white: 0.3))
                let renderer = ImageRenderer(content: content)
                renderer.scale = 1
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(name).png"))
                    print("écrit", name)
                }
            }
            state.setWarm(false)
            settings.setPopupStyle(.glass)
        }

        // Style "Noir"
        settings.setLanguage(.system)
        settings.setPopupStyle(.black)
        sessions.forcedHeadline = .working
        state.setHovering(false)
        state.setExpanded(true)
        state.page = .stats
        do {
            let size = state.geometry.size(for: .expanded, rows: usage.rowCount)
            let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                .frame(width: size.width + 40, height: size.height + (ProcessInfo.processInfo.environment["CLAWDIO_BUBBLE"] != nil ? 80 : 20), alignment: .top)
                .background(Color(white: 0.4))
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/style-black.png"))
                print("écrit style-black")
            }
        }
        settings.setPopupStyle(.glass)
    }

    /// The vector Clawd (`ClawdView`): every rest pose and the key moments of its gestures, at notch, popup and ×6.
    private static func writeClawdGallery(to outputDirectory: String) {
        let label = { (text: String) in Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
        var moments: [(String, ClawdPose, AvatarActivity?)] = AvatarMood.gallery.map { mood in
            if case .working(let a) = mood { return (mood.label, ClawdPose.rest(mood), a == .think ? nil : a) }
            return (mood.label, ClawdPose.rest(mood), nil)
        }
        var p = ClawdPose(); p.eyeOpen = 0.08; moments.append(("blink", p, nil))
        p = ClawdPose(); p.rightArm = 70; moments.append(("wave", p, nil))
        p = ClawdPose(); p.leftArm = 60; p.rightArm = 60; p.eyes = .happy; p.sparkle = 1; p.hop = 2.6; moments.append(("cheer", p, nil))
        p = ClawdPose(); p.hop = 2.2; p.squash = -0.08; moments.append(("hop", p, nil))
        p = ClawdPose(); p.squash = 0.14; moments.append(("land", p, nil))
        p = ClawdPose(); p.leftArm = 72; p.rightArm = 72; p.eyeOpen = 0.08; moments.append(("stretch", p, nil))
        p = ClawdPose(); p.look = CGSize(width: -0.7, height: 0); moments.append(("look", p, nil))
        p = ClawdPose(); p.eyes = .closed; moments.append(("asleep", p, nil))
        p = ClawdPose.rest(.working(.write)); p.typing = 1; moments.append(("typing", p, .write))
        p = ClawdPose.rest(.working(.web)); p.spin = 0.3; moments.append(("globe", p, .web))
        p = ClawdPose.rest(.working(.delegate)); p.minis = 1; moments.append(("minis", p, .delegate))
        p = ClawdPose.rest(.worried); p.facepalm = 1; p.rightArm = 35; p.eyeOpen = 0.15; p.tilt = -3; moments.append(("facepalm", p, nil))
        p = ClawdPose(); p.squash = -0.1; p.tilt = -3; p.eyes = .closed; p.leftArm = 30; p.rightArm = 30; moments.append(("yawn", p, nil))
        p = ClawdPose(); p.tilt = -8; p.shake = -0.7; p.eyeOpen = 0.7; moments.append(("lean", p, nil))
        p = ClawdPose(); p.hop = 0.6; p.tilt = 4; p.look = CGSize(width: 0.7, height: 0); moments.append(("walk", p, nil))
        let rows = stride(from: 0, to: moments.count, by: 7).map { Array(moments[$0..<min($0 + 7, moments.count)]) }
        let putAways: [(String, AvatarActivity, CGFloat)] = [.write, .read, .run, .web].flatMap { a in
            [("\(a) away ⅓", a, CGFloat(0.33)), ("\(a) away ⅔", a, CGFloat(0.66))]
        }
        let sheet = VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .bottom, spacing: 30) {
                label("notch / popup / ×6").frame(width: 90, alignment: .leading)
                ClawdFigure(pose: ClawdPose(), unit: 1.75)
                ClawdFigure(pose: ClawdPose(), unit: 2)
                ClawdFigure(pose: ClawdPose(), unit: 6)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(row, id: \.0) { name, pose, prop in
                        VStack(spacing: 6) {
                            ClawdFigure(pose: pose, prop: prop, unit: 6).padding(.top, 20)
                            label(name)
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 18) {
                ForEach(putAways, id: \.0) { name, activity, progress in
                    VStack(spacing: 6) {
                        ClawdFigure(pose: ClawdPose(), prop: activity, unit: 6, putAway: progress).padding(.top, 20)
                        label(name)
                    }
                }
            }
        }
        .padding(30)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/clawd-vector.png"))
        }
    }

    /// The pill's birth at launch, frozen at its keyframes (same numbers as `NotchRootView.birthSequence`), top to bottom.
    private static func writeBirthFrames(usage: UsageModel, local: LocalUsageStore, sessions: SessionStore, settings: AppSettings, state: NotchState, to outputDirectory: String) async {
        sessions.forcedHeadline = .idle
        state.setHovering(false)
        state.setExpanded(false)
        try? await Task.sleep(for: .milliseconds(300)) // closing is animated (pop, then commit)
        let half = state.geometry.notchSize.width / 2
        let wings = NotchGeometry.wings(clawdOnLeft: settings.clawdSide == .left)
        let spriteHalf: CGFloat = 13 * 1.9 / 2
        let peekLeft = -(half + spriteHalf + 10)
        let peekReveal = min(1, Double((spriteHalf * 2 + 10) / wings.left))
        let scale: CGFloat = 1.75 // CollapsedContent.avatarScale
        let margin = 8 * scale + 3
        let leftWall = -(half + wings.left - margin), rightWall = half + wings.right - margin
        let home = NotchGeometry.mascotHome(notchWidth: 2 * half, clawdOnLeft: settings.clawdSide == .left, avatarHalf: 8 * scale)
        let frames: [(String, NotchRootView.BirthFrame)] = [
            ("peek", .init(left: peekReveal, right: 0, pushX: peekLeft, facing: -1)),
            ("slip", .init(left: peekReveal + 0.1, right: 0, pushX: peekLeft - 2, facing: -1)),
            ("back off", .init(left: peekReveal + 0.1, right: 0, pushX: -half * 0.25, facing: -1)),
            ("left wall", .init(left: 0.995, right: 0, pushX: leftWall, facing: -1)),
            ("run right", .init(left: 1, right: 0.5, pushX: rightWall * 0.5, facing: 1)),
            ("right wall", .init(left: 1, right: 0.995, pushX: rightWall, facing: 1)),
            ("walk home", .init(left: 1, right: 1, pushX: home, facing: -1, done: false)),
            ("done", .init(left: 1, right: 1)),
        ]
        let size = state.geometry.size(for: .collapsed, rows: usage.rowCount)
        let sheet = VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(frames.enumerated()), id: \.offset) { _, frame in
                HStack(spacing: 10) {
                    Text(frame.0).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).frame(width: 60, alignment: .leading)
                    NotchRootView.frozen(frame.1) {
                        NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                    }
                    .frame(width: size.width + 40, height: size.height + 10, alignment: .top)
                    .background(Color(white: 0.4))
                }
            }
        }
        .padding(10)
        .background(Color(white: 0.15))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/birth-frames.png"))
        }
        NotchRootView.frozenBirth = nil
        sessions.forcedHeadline = nil
    }

    /// The wing's session dots (`SessionDots`), at rest and hovered, for a few made-up mixes of sessions (no real
    /// titles): dots-left.png / dots-right.png, after the mascot's side (CLAWDIO_SIDE).
    private static func writeSessionDots(usage: UsageModel, local: LocalUsageStore, settings: AppSettings, geometry: NotchGeometry, to outputDirectory: String) {
        let url = URL(fileURLWithPath: "/tmp/clawdio-demo.jsonl")
        func session(_ n: Int, _ state: AgentState, agents: Int = 0, verdict: TurnVerdict? = nil) -> AgentSession {
            AgentSession(id: "dots-\(n)", url: url, title: "Demo session \(n)", project: "demo",
                         lastActivity: .now.addingTimeInterval(-Double(20 * n)), state: state,
                         pendingTool: state == .needsApproval ? "Bash" : nil, snippet: "",
                         turnStart: state == .working ? .now.addingTimeInterval(-252) : nil,
                         taskStart: state == .working ? .now.addingTimeInterval(-252) : nil,
                         runningAgents: agents, waitingOnAgents: agents > 0, verdict: verdict)
        }
        let mixes: [(String, [AgentSession])] = [
            ("1 working", [session(1, .working)]), // one session: no dots, the timer glyph stays
            ("2 working", [session(1, .working), session(2, .working, agents: 3)]),
            ("3 mixed", [session(1, .working), session(2, .needsApproval), session(3, .waitingReply, verdict: .failed("Tests failed · swift test"))]),
            ("4 mixed", [session(1, .working), session(2, .needsApproval), session(3, .waitingReply), session(4, .working, agents: 2)]),
            ("6 overflow", [session(1, .working), session(2, .needsApproval), session(3, .working), session(4, .working, agents: 2),
                            session(5, .working), session(6, .working, agents: 1)]),
            ("2 asking", [session(1, .needsApproval), session(2, .waitingReply, verdict: .blocked("Auto mode blocked · git push"))]),
        ]
        let rows = mixes.map { name, list -> (String, SessionStore) in
            let store = SessionStore()
            store.setDemo(list, thread: [])
            return (name, store)
        }
        func state(hovered: Bool) -> NotchState {
            let state = NotchState(geometry: geometry)
            state.setHovering(hovered)
            return state
        }
        let size = geometry.size(for: .hovered, rows: usage.rowCount)
        let sheet = VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .top, spacing: 10) {
                    Text(row.0).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).frame(width: 64, alignment: .leading)
                    ForEach([false, true], id: \.self) { hovered in
                        // The hover card hangs below: cut, it would cover the next row (the last row shows it whole).
                        let card: CGFloat = hovered && index == rows.count - 1 ? 110 : 0
                        NotchRootView(usage: usage, local: local, sessions: row.1, settings: settings, state: state(hovered: hovered))
                            .frame(width: size.width + 20, height: size.height + 8 + card, alignment: .top)
                            .clipped()
                            .background(Color(white: 0.4))
                    }
                }
            }
        }
        .padding(10)
        .background(Color(white: 0.15))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 3
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/dots-\(settings.clawdSide.rawValue).png"))
            print("écrit dots-\(settings.clawdSide.rawValue)")
        }
    }

    /// Codex beside Claude Code, on made-up threads (`CodexSelftest.demoSessions`, read back from rollouts) and made-up
    /// limits: the notch with Claude's bar then Codex's, Codex's bar chosen, Codex alone; the working badge for each agent;
    /// the hover card; the panel's limits, history and settings. Nothing of yours is shown.
    private static func writeCodexShots(local: LocalUsageStore, settings: AppSettings, geometry: NotchGeometry, to outputDirectory: String) async {
        let codexSessions = await CodexSelftest.demoSessions()
        print("codex demo:", codexSessions.map { "\($0.state)\($0.pendingTool.map { " (\($0))" } ?? "")\($0.waitingOnAgents ? " agents \($0.runningAgents)" : "")" })
        let claudeWorking = AgentSession(id: "demo-claude", url: URL(fileURLWithPath: "/tmp/clawdio-demo.jsonl"), title: "Pixel-perfect notch pill",
                                         project: "clawdio", lastActivity: .now.addingTimeInterval(-8), state: .working, pendingTool: "Edit",
                                         snippet: "", prompt: "Tighten the pill's corners")
        let usage = UsageModel()
        usage.setDemo(UsageSnapshot(rows: [UsageRow(id: "session", title: "Session", percent: 42, resetsAt: .now.addingTimeInterval(3 * 3600 + 12 * 60)),
                                           UsageRow(id: "fable", title: "Fable", percent: 61, resetsAt: .now.addingTimeInterval(4 * 86400))],
                                    plan: "team", fetchedAt: .now))
        usage.setDemoCodex([CodexLimitReading(limitId: "codex", name: nil, plan: "plus", windows: [
            .init(usedPercent: 34, minutes: 300, resetsAt: .now.addingTimeInterval(2 * 3600 + 5 * 60)),
            .init(usedPercent: 58, minutes: 10080, resetsAt: .now.addingTimeInterval(3 * 86400 + 4 * 3600)),
        ], readAt: .now.addingTimeInterval(-40 * 60))])
        let savedAgents = settings.agents, savedBar = settings.notchBar
        defer { settings.setAgents(savedAgents); settings.setNotchBar(savedBar) }

        func store(_ list: [AgentSession], headline: AgentState? = nil) -> SessionStore {
            let store = SessionStore()
            store.setDemo(list, thread: [])
            store.forcedHeadline = headline
            return store
        }
        func render(_ name: String, mode: NotchMode, page: PopupPage = .stats, sessions: SessionStore, extra: CGFloat = 20) {
            let state = NotchState(geometry: geometry)
            state.setHovering(mode == .hovered)
            state.setExpanded(mode == .expanded)
            state.page = page
            let size = state.geometry.size(for: mode, rows: usage.rowCount)
            let content = NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: state)
                .frame(width: size.width + 40, height: size.height + extra, alignment: .top)
                .background(Color(white: 0.4))
            let renderer = ImageRenderer(content: content)
            renderer.scale = mode == .expanded ? 2 : 3
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(name).png"))
                print("écrit", name)
            }
        }
        let codexWorking = codexSessions.filter { $0.state == .working && !$0.waitingOnAgents }

        settings.setAgents(.both)
        usage.setAgents(.both)
        settings.setNotchBar("session")
        render("codex-both-collapsed-claude-working", mode: .collapsed, sessions: store([claudeWorking]))
        render("codex-both-collapsed-codex-working", mode: .collapsed, sessions: store(codexWorking))
        render("codex-both-collapsed-approval", mode: .collapsed, sessions: store(codexSessions))
        render("codex-both-hovered", mode: .hovered, sessions: store(codexSessions + [claudeWorking]), extra: 170)
        render("codex-both-expanded", mode: .expanded, sessions: store(codexWorking))
        render("codex-both-history", mode: .expanded, page: .history, sessions: store(codexSessions + [claudeWorking]))
        render("codex-both-settings", mode: .expanded, page: .settings, sessions: store(codexSessions))
        settings.setNotchBar("codex/codex/10080")
        render("codex-both-collapsed-weekly-first", mode: .collapsed, sessions: store([], headline: .idle))
        settings.setAgents(.codexOnly)
        usage.setAgents(.codexOnly)
        render("codex-only-collapsed", mode: .collapsed, sessions: store(codexWorking + codexSessions.filter { $0.state == .waitingReply }))
        render("codex-only-expanded", mode: .expanded, sessions: store(codexWorking))
        usage.setDemoCodex([])
        render("codex-only-no-reading", mode: .expanded, sessions: store([], headline: .idle))
        settings.setAgents(.claudeOnly)
        usage.setAgents(.claudeOnly)
        render("claude-only-collapsed-working", mode: .collapsed, sessions: store([claudeWorking]))
    }

    /// The `MascotView` cast for the galleries: all of it, or CLAWDIO_GALLERY=bender,c3po,… for just those.
    private static var galleryCast: [AvatarCharacter] {
        let all = AvatarCharacter.allCases.filter { $0 != .clawd && $0 != .clippy }
        guard let wanted = ProcessInfo.processInfo.environment["CLAWDIO_GALLERY"] else { return all }
        let names = Set(wanted.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return all.filter { names.contains($0.rawValue) }
    }

    /// The pop-culture mascots (`MascotView`): one row each — idle, each tool, done, needs you, signature, asleep.
    private static func writeMascotGallery(to outputDirectory: String) {
        let label = { (text: String) in Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
        let cast = galleryCast
        func scene(_ build: (inout MascotScene) -> Void) -> MascotScene {
            var scene = MascotScene.still(unit: 5)
            build(&scene)
            return scene
        }
        let moments: [(String, MascotScene)] = [
            ("idle", scene { _ in }),
            ("think", scene { $0.activity = .think; $0.working = true; $0.pose.look = CGSize(width: 0, height: -0.5) }),
            ("read", scene { $0.activity = .read; $0.working = true; $0.time = 1.1 }),
            ("write", scene { $0.activity = .write; $0.working = true; $0.time = 0.6 }),
            ("run", scene { $0.activity = .run; $0.working = true; $0.time = 2.3 }),
            ("web", scene { $0.activity = .web; $0.working = true; $0.time = 1.5 }),
            ("delegate", scene { $0.activity = .delegate; $0.working = true; $0.time = 0.7 }),
            ("done", scene { $0.pose.happy = 1; $0.pose.sparkle = 1; $0.time = 0.2 }),
            ("done, but", scene { $0.pose = MascotPose.rest(.worried) }),
            ("needs you", scene { $0.pose.alert = 1; $0.attention = true; $0.time = 0.1 }),
            ("signature", scene { $0.pose.special = 1; $0.pose.form = 1 }),
            ("facepalm", scene { $0.pose = MascotPose.rest(.worried); $0.pose.facepalm = 1 }),
            ("walk →", scene { $0.walking = true; $0.pose.look = CGSize(width: 0.7, height: 0); $0.time = 0.15 }),
            ("walk ←", scene { $0.walking = true; $0.pose.look = CGSize(width: -0.7, height: 0); $0.time = 0.4 }),
            ("asleep", scene { $0.pose.sleepy = 1 }),
        ]
        let sheet = VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 18) {
                label("notch size").frame(width: 70, alignment: .leading)
                ForEach(cast) { MascotFigure(character: $0, scene: .still(unit: 1.75)) }
            }
            ForEach(cast) { character in
                HStack(alignment: .bottom, spacing: 14) {
                    label(character.name).frame(width: 70, alignment: .leading)
                    ForEach(Array(moments.enumerated()), id: \.offset) { _, moment in
                        VStack(spacing: 4) {
                            MascotFigure(character: character, scene: moment.1).padding(.top, 10)
                            label(moment.0)
                        }
                    }
                }
            }
        }
        .padding(24)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/mascots-vector.png"))
        }
    }

    /// The poke meltdown (`Poke.Reaction.meltdown`): each character's collapse at its key moments, then the sulk —
    /// at ×5 and, last column pair, at notch size (×1.75). Writes meltdown.png.
    private static func writeMeltdownGallery(to outputDirectory: String) {
        let label = { (text: String) in Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
        let cast = galleryCast
        func pose(_ build: (inout MascotPose) -> Void) -> MascotPose {
            var pose = MascotPose()
            build(&pose)
            return pose
        }
        func moments(_ character: AvatarCharacter) -> [(String, MascotScene)] {
            let back: (String, MascotPose) = switch character {
            case .pacMan: ("READY!", pose { $0.collapse = 1; $0.ready = 1 })
            case .wallE: ("peek", pose { $0.collapse = 0.72 })
            case .soot: ("peek", pose { $0.collapse = 0.4 })
            default: ("coming back", pose { $0.collapse = 0.5 })
            }
            var frames: [(String, MascotPose)] = [("rest", MascotPose())]
            frames += [0.2, 0.45, 0.75, 1].map { c in ("\(c)", pose { $0.collapse = c }) }
            frames += [back, ("sulk", MascotPose.sulk(character, .idle))]
            var scenes = frames.map { ($0.0, MascotScene.still($0.1, unit: 5)) }
            scenes.append(("sulk · working", MascotScene.still(MascotPose.sulk(character, .working(.run)), activity: .run, unit: 5)))
            // Collapsing mid-work: no prop, helper or candy left floating beside him.
            for activity in [AvatarActivity.run, .delegate] {
                scenes.append(("down · \(activity == .run ? "working" : "agents")", MascotScene.still(pose { $0.collapse = 0.75 }, activity: activity, unit: 5)))
            }
            scenes.append(("notch: down", MascotScene.still(character == .pacMan ? back.1 : pose { $0.collapse = character == .wallE ? 1 : 0.75 }, unit: 1.75)))
            scenes.append(("notch: sulk", MascotScene.still(MascotPose.sulk(character, .idle), unit: 1.75)))
            return scenes
        }
        var clawd: [(String, ClawdPose, AvatarActivity?, CGFloat)] = [("rest", ClawdPose(), nil, 5)]
        var c = ClawdPose(); c.tilt = -9; c.eyes = .strain; clawd.append(("wobble", c, nil, 5))
        // Ten clicks while he works: the prop is put away (`ClawdView.prop`), his arms come out.
        c = ClawdPose.rest(.working(.write)); c.tilt = -9; c.eyes = .strain; clawd.append(("wobble · working", c, nil, 5))
        c = ClawdPose(); c.squash = 0.45; c.leftArm = 0; c.rightArm = 0; c.eyes = .dizzy; c.dazed = 1; c.orbit = 0.1
        clawd.append(("flop", c, nil, 5))
        c.orbit = 0.45; clawd.append(("dizzy", c, nil, 5))
        clawd.append(("sulk", ClawdPose.sulk(.idle), nil, 5))
        clawd.append(("sulk · writing", ClawdPose.sulk(.working(.write)), .write, 5))
        c.orbit = 0.1; clawd.append(("notch: flop", c, nil, 1.75))
        clawd.append(("notch: sulk", ClawdPose.sulk(.idle), nil, 1.75))
        var clippy: [(String, ClippyPose, CGFloat)] = [("rest", ClippyPose(), 5)]
        var k = ClippyPose(); k.brows = 0.9; k.browTilt = 14; clippy.append(("shock", k, 5))
        for u in [0.3, 0.6] as [CGFloat] { k = ClippyPose(); k.unbent = u; clippy.append(("\(u)", k, 5)) }
        k = ClippyPose(); k.unbent = 1; k.eyes = .closed; k.brows = -0.1; clippy.append(("flat", k, 5))
        k = ClippyPose(); k.unbent = -0.15; clippy.append(("overshoot", k, 5))
        clippy.append(("sulk", ClippyPose.sulk(.idle), 5))
        k = ClippyPose(); k.unbent = 1; k.eyes = .closed; clippy.append(("notch: flat", k, 1.75))
        clippy.append(("notch: sulk", ClippyPose.sulk(.idle), 1.75))
        let sheet = VStack(alignment: .leading, spacing: 18) {
            ForEach(cast) { character in
                HStack(alignment: .bottom, spacing: 14) {
                    label(character.name).frame(width: 70, alignment: .leading)
                    ForEach(Array(moments(character).enumerated()), id: \.offset) { _, moment in
                        VStack(spacing: 4) {
                            // Clipped like the real thing (`MascotView.frame`: 4 units of margin round the figure).
                            MascotFigure(character: character, scene: moment.1)
                                .padding(4 * moment.1.unit).clipped().padding(-4 * moment.1.unit)
                                .padding(.top, 10)
                            label(moment.0)
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                label("Clawd").frame(width: 70, alignment: .leading)
                ForEach(Array(clawd.enumerated()), id: \.offset) { _, m in
                    VStack(spacing: 4) { ClawdFigure(pose: m.1, prop: m.2, unit: m.3).padding(.top, 10); label(m.0) }
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                label("Clippy").frame(width: 70, alignment: .leading)
                ForEach(Array(clippy.enumerated()), id: \.offset) { _, m in
                    VStack(spacing: 4) { ClippyFigure(pose: m.1, unit: m.2).padding(.top, 10); label(m.0) }
                }
            }
        }
        .padding(24)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/meltdown.png"))
        }
    }

    /// Shape-changing signatures (`MascotStyle.forms`: Ditto's Transform, the Grok Bot's shapes, Jolly's outfits): every
    /// form on the way (0.15, 0.4, 0.7) and taken (1) at ×4, then taken at notch size (×1.75). Writes forms.png.
    private static func writeFormGallery(to outputDirectory: String) {
        let label = { (text: String) in Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
        let cast = galleryCast.filter { MascotStyle($0).forms > 0 }
        guard !cast.isEmpty else { return }
        func scene(_ form: Int, _ special: CGFloat, unit: CGFloat) -> MascotScene {
            var pose = MascotPose()
            pose.form = form
            pose.special = special
            return .still(pose, unit: unit)
        }
        let sheet = VStack(alignment: .leading, spacing: 18) {
            ForEach(cast) { character in
                let forms = Array(1...MascotStyle(character).forms)
                ForEach([0.15, 0.4, 0.7, 1] as [CGFloat], id: \.self) { special in
                    HStack(alignment: .bottom, spacing: 10) {
                        label("\(character.name) · \(special)").frame(width: 90, alignment: .leading)
                        ForEach(forms, id: \.self) { form in
                            VStack(spacing: 4) {
                                MascotFigure(character: character, scene: scene(form, special, unit: 4)).padding(.top, 8)
                                label("\(form)")
                            }
                        }
                    }
                }
                HStack(alignment: .bottom, spacing: 10) {
                    label("notch size").frame(width: 90, alignment: .leading)
                    ForEach(forms, id: \.self) { form in
                        MascotFigure(character: character, scene: scene(form, 1, unit: 1.75)).frame(width: 54)
                    }
                }
            }
        }
        .padding(24)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/forms.png"))
        }
    }

    /// Clippy (`ClippyView`): every rest pose and the key moments of his gestures.
    private static func writeClippyGallery(to outputDirectory: String) {
        let label = { (text: String) in Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
        var moments: [(String, ClippyPose, AvatarActivity?)] = AvatarMood.gallery.map { mood in
            if case .working(let a) = mood { return (mood.label, ClippyPose.rest(mood), a) }
            return (mood.label, ClippyPose.rest(mood), nil)
        }
        var p = ClippyPose(); p.eyeOpen = 0.06; moments.append(("blink", p, nil))
        p = ClippyPose(); p.brows = 0.8; moments.append(("brows", p, nil))
        p = ClippyPose(); p.tilt = 8; moments.append(("wiggle", p, nil))
        p = ClippyPose(); p.eyes = .happy; p.brows = 0.7; p.sparkle = 1; p.hop = 2.2; moments.append(("delighted", p, nil))
        p = ClippyPose(); p.eyes = .closed; p.brows = -0.3; p.tilt = 4; moments.append(("asleep", p, nil))
        p = ClippyPose.rest(.worried); p.facepalm = 1; p.eyes = .closed; p.brows = -0.4; p.tilt = -3; moments.append(("facepalm", p, nil))
        p = ClippyPose(); p.squash = -0.08; p.tilt = -3; p.eyes = .closed; p.brows = 0.6; moments.append(("yawn", p, nil))
        p = ClippyPose(); p.tilt = -9; p.eyeOpen = 0.7; p.brows = -0.1; moments.append(("lean", p, nil))
        p = ClippyPose(); p.hop = 0.7; p.tilt = 6; p.look = CGSize(width: 0.7, height: 0); moments.append(("walk", p, nil))
        let rows = stride(from: 0, to: moments.count, by: 8).map { Array(moments[$0..<min($0 + 8, moments.count)]) }
        let sheet = VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .bottom, spacing: 30) {
                label("notch / popup / ×6").frame(width: 90, alignment: .leading)
                ClippyFigure(pose: ClippyPose(), unit: 1.75)
                ClippyFigure(pose: ClippyPose(), unit: 2)
                ClippyFigure(pose: ClippyPose(), unit: 6)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(row, id: \.0) { name, pose, tool in
                        VStack(spacing: 6) {
                            ClippyFigure(pose: pose, tool: tool, unit: 6).padding(.top, 20)
                            label(name)
                        }
                    }
                }
            }
        }
        .padding(30)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/clippy-vector.png"))
        }
    }

    /// Promethee-style Pomodoro snapshots: expanded (active, dropdown, break, idle), collapsed wing, and hover card.
    private static func writePomodoroShots(
        usage: UsageModel,
        local: LocalUsageStore,
        sessions: SessionStore,
        settings: AppSettings,
        geometry: NotchGeometry,
        demo: Bool = false,
        to outputDirectory: String
    ) {
        let store = PomodoroStore(persist: false)
        let refNow = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 13, minute: 25, second: 9)) ?? .now
        let bg: Color = demo ? Color(red: 0.094, green: 0.094, blue: 0.106) : Color(white: 0.35)

        func save(_ view: some View, name: String, width: CGFloat, height: CGFloat, scale: CGFloat = 2) {
            let content = view
                .frame(width: width, height: height, alignment: .top)
                .background(bg)
            let renderer = ImageRenderer(content: content)
            renderer.scale = scale
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(name).png"))
                print("écrit", name)
            }
        }

        // 1. Expanded active (Round 3 of 4, 24:51 left -> Break at 13:50)
        store.configureDemo(
            preset: .standard25,
            phase: .focus,
            currentRound: 3,
            completedRounds: 2,
            totalRounds: 4,
            remaining: 24 * 60 + 51,
            phaseDuration: 25 * 60,
            now: refNow,
            todayCompletedRounds: 2,
            todayFocusedSeconds: 50 * 60
        )
        let expandedState = NotchState(geometry: geometry)
        expandedState.setExpanded(true)
        expandedState.page = .pomodoro
        let expSize = geometry.expandedSize(rows: usage.rowCount)
        save(
            NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: expandedState, pomodoro: store),
            name: "pomodoro-expanded-active",
            width: expSize.width + 40,
            height: expSize.height + 20,
            scale: demo ? 3 : 2
        )

        // 2. Expanded with preset dropdown open (rendered inside full expanded page frame)
        let dropdownPanel = PomodoroPage(store: store, initialShowPresetMenu: true)
            .padding(.horizontal, ExpandedLayout.horizontalPadding)
            .padding(.top, 16)
            .frame(width: NotchGeometry.expandedWidth, height: ExpandedLayout.pageHeight(rows: usage.rowCount) + 32, alignment: .top)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
        save(
            dropdownPanel,
            name: "pomodoro-expanded-dropdown",
            width: NotchGeometry.expandedWidth,
            height: ExpandedLayout.pageHeight(rows: usage.rowCount) + 32
        )

        // 3. Expanded break state
        store.configureDemo(
            preset: .deep50,
            phase: .breakTime,
            currentRound: 2,
            completedRounds: 2,
            totalRounds: 4,
            remaining: 7 * 60 + 42,
            phaseDuration: 10 * 60,
            now: refNow,
            todayCompletedRounds: 2,
            todayFocusedSeconds: 100 * 60
        )
        save(
            NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: expandedState, pomodoro: store),
            name: "pomodoro-expanded-break",
            width: expSize.width + 40,
            height: expSize.height + 20
        )

        // 4. Expanded idle state
        store.configureDemo(
            preset: .deep50,
            phase: .idle,
            currentRound: 1,
            completedRounds: 0,
            totalRounds: 4,
            remaining: 50 * 60,
            phaseDuration: 50 * 60,
            now: refNow,
            todayCompletedRounds: 0,
            todayFocusedSeconds: 0
        )
        save(
            NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: expandedState, pomodoro: store),
            name: "pomodoro-expanded-idle",
            width: expSize.width + 40,
            height: expSize.height + 20
        )

        // 5. Collapsed notch wing & 6. Hover card (active Round 3 of 4, 24:51)
        store.configureDemo(
            preset: .standard25,
            phase: .focus,
            currentRound: 3,
            completedRounds: 2,
            totalRounds: 4,
            remaining: 24 * 60 + 51,
            phaseDuration: 25 * 60,
            now: refNow,
            todayCompletedRounds: 2,
            todayFocusedSeconds: 50 * 60
        )
        let collapsedState = NotchState(geometry: geometry)
        let colSize = geometry.collapsedSize
        save(
            NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: collapsedState, pomodoro: store),
            name: "pomodoro-collapsed",
            width: colSize.width + 40,
            height: colSize.height + 20,
            scale: 3
        )

        let hoveredState = NotchState(geometry: geometry)
        hoveredState.setHovering(true)
        let hovSize = geometry.hoveredSize
        save(
            NotchRootView(usage: usage, local: local, sessions: sessions, settings: settings, state: hoveredState, pomodoro: store),
            name: "pomodoro-hovered",
            width: hovSize.width + 40,
            height: hovSize.height + 180,
            scale: 3
        )
    }

    /// Extra Brightness + Ping Guard showcase card rendered on the matching dark canvas (`demo-extras.png`).
    private static func writeExtrasShot(
        settings: AppSettings,
        sessions: SessionStore,
        usage: UsageModel,
        to outputDirectory: String
    ) {
        let restoreBrightness = ExtraBrightness.shared.setDemoSnapshot(enabled: true, strength: 0.8, appliedBoost: 1.8, supported: true)
        let restoreAWDL = AWDLGuard.shared.setDemoSnapshot(enabled: true, supported: true, blocked: true)
        defer {
            restoreBrightness()
            restoreAWDL()
        }

        let card = SettingsPage(settings: settings, sessions: sessions, usage: usage)
            .extrasShowcase
            .environment(\.t, settings.t)
            .padding(20)
            .background(Color(red: 0.094, green: 0.094, blue: 0.106))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/demo-extras.png"))
            print("écrit demo-extras")
        }
    }

    /// Expanded stats snapshot showing Claude 5h/7d alongside Antigravity's Gemini remaining quotas.
    private static func writeAntigravityShot(
        local: LocalUsageStore,
        sessions: SessionStore,
        settings: AppSettings,
        geometry: NotchGeometry,
        to outputDirectory: String
    ) {
        let demoUsage = UsageModel()
        demoUsage.setAgents(AgentChoice(claude: true, codex: false, antigravity: true))
        demoUsage.setDemo(UsageSnapshot(
            rows: [
                UsageRow(id: "session", title: "Session", percent: 42, resetsAt: .now.addingTimeInterval(3 * 3600 + 12 * 60)),
                UsageRow(id: "weekly", title: "Semaine", percent: 18, resetsAt: .now.addingTimeInterval(4 * 86400 + 5 * 3600)),
                UsageRow(id: "fable", title: "Fable", percent: 8, resetsAt: .now.addingTimeInterval(4 * 86400 + 5 * 3600)),
            ],
            plan: "team",
            fetchedAt: .now
        ))
        demoUsage.setDemoAntigravity(AntigravityQuotaReading(
            groups: [
                AntigravityQuotaReading.Group(
                    id: "gemini",
                    name: "Gemini Models",
                    shortName: "Gemini",
                    description: "Gemini 4 Neon, Gemini 4 Carbon",
                    buckets: [
                        .init(id: "gemini-5h", window: "5h", remainingPercent: 74, resetsAt: .now.addingTimeInterval(4 * 3600 + 9 * 60)),
                        .init(id: "gemini-weekly", window: "weekly", remainingPercent: 93, resetsAt: .now.addingTimeInterval(6 * 86400 + 23 * 3600)),
                    ]
                ),
            ],
            readAt: .now
        ))
        let state = NotchState(geometry: geometry)
        state.setExpanded(true)
        state.page = .stats
        let size = geometry.expandedSize(rows: demoUsage.rowCount)
        let content = NotchRootView(usage: demoUsage, local: local, sessions: sessions, settings: settings, state: state)
            .frame(width: size.width + 40, height: size.height + 20, alignment: .top)
            .background(Color(white: 0.35))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(outputDirectory)/antigravity-expanded-stats.png"))
            print("écrit antigravity-expanded-stats")
        }
    }
}
#endif

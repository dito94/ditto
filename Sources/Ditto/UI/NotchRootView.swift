import SwiftUI

struct NotchRootView: View {
    let usage: UsageModel
    let local: LocalUsageStore
    let sessions: SessionStore
    let settings: AppSettings
    let state: NotchState
    var pomodoro: PomodoroStore = .shared

    /// Progression du lavis coloré du hero : toujours 0. Le liseré / dégradé d'ouverture du popup a été retiré : le
    /// halo n'existe plus que sur le notch.
    private let glow = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Opacités du fond noir et du verre : animées par `withAnimation` (états séparés) et NON par un `.animation`
    /// posé sur la forme. Un `.animation(..., value: mode)` collé sur la forme s'appliquait aussi à sa GÉOMÉTRIE :
    /// le noir grandissait avec l'easeInOut retardé de son fondu, pas avec le ressort du masque → contenu qui
    /// dépassait de la forme, largeur qui « stagnait », popup qui semblait sortir de nulle part.
    @State private var blackOpacity = 1.0
    @State private var glassOpacity = 0.0
    /// Halo autour de la pastille : au lancement/initialisation, puis en continu tant qu'un agent attend.
    /// 0 → 1 : le halo avance depuis les flancs jusqu'au centre du bord inférieur.
    @State private var haloProgress = Reveal.instant ? 1.0 : 0.0
    @State private var launchHalo = false
    /// Naissance de la pastille au lancement : 0 = largeur de l'encoche nue, 1 = pastille repliée. Voir `birthSequence`.
    @State private var leftBirth = Self.startFrame.left
    @State private var rightBirth = Self.startFrame.right
    /// Position (points) et écrasement du Clawd de naissance : il glisse sans avancer, recule, puis charge un bord.
    @State private var pushX: CGFloat = Self.startFrame.pushX
    @State private var pushSquash: CGFloat = 1
    @State private var pushFacing: CGFloat = Self.startFrame.facing
    /// The birth is over: the pushing mascot has walked to his spot beside the notch and handed over to the resting one.
    @State private var birthDone = Self.startFrame.done ?? (Self.startFrame.left >= 1 && Self.startFrame.right >= 1)
    /// The stand-in mascot (birth, side switch): what it does, and what goes on around it (walking, heading).
    @State private var walkerMood: AvatarMood = .pushing
    @State private var walkerCues = MascotCues()
    /// The mascot's wing was switched in Settings while the panel was open: it walks over once the panel closes.
    @State private var pendingSideWalk: ClawdSide?

    /// A moment of the birth: how far each wall is open, where the pushing mascot is and which way it faces.
    struct BirthFrame {
        var left: Double
        var right: Double
        var pushX: CGFloat = 0
        var facing: CGFloat = 1
        /// Handed over to the resting mascot (default: both walls fully open).
        var done: Bool? = nil
    }

    /// Debug captures freeze the birth at a chosen moment (`Snapshot`); otherwise it starts closed (or done, instant).
    nonisolated(unsafe) static var frozenBirth: BirthFrame?
    private static var startFrame: BirthFrame {
        frozenBirth ?? (Reveal.instant ? BirthFrame(left: 1, right: 1) : BirthFrame(left: 0, right: 0))
    }
    /// Tremblement de toute la pastille à l'impact (naissance) : voir `impact`.
    @State private var shakeX: CGFloat = 0
    /// The burst launch animation (`LaunchBurst`, Settings → Launch animation): when it began, while it plays.
    @State private var burstStart: Date?
    /// The pill has taken over from the burst (its own bars show again).
    @State private var burstHandedOver = false
    /// Its mascot: shown, its mood (hello) and where it looks (each ring in turn).
    @State private var burstMascot = false
    @State private var burstMood: AvatarMood = .idle
    @State private var burstCues = MascotCues()

    private static let forceHalo = ProcessInfo.processInfo.environment["CLAWDIO_FORCEHALO"] != nil

    private var wantsHalo: Bool {
        settings.haloEnabled && mode != .expanded && (launchHalo || sessions.headline >= .waitingReply || Self.forceHalo)
    }

    private var mode: NotchMode { state.mode }
    /// Popup monté : ouvert, ou préchauffé (survol en cours).
    private var showExpanded: Bool { mode == .expanded || state.isWarm }
    /// La forme unique qui pilote TOUT (fond, masque du contenu, masque du verre, halo). Elle calcule elle-même sa
    /// taille et sa position à partir de `progress` (0 = pastille, 1 = popup) et `hover`, et se centre en haut du
    /// cadre qu'on lui donne : la fenêtre entière, de taille fixe. Aucun découpage/cadre SwiftUI à interpoler.
    private var morph: MorphShape {
        MorphShape(
            progress: mode == .expanded ? 1 : 0,
            hover: mode == .hovered ? 1 : 0,
            leftBirth: leftBirth,
            rightBirth: rightBirth,
            collapsed: state.geometry.collapsedSize,
            hoverGrow: state.geometry.hoverGrow,
            popup: state.geometry.expandedSize(rows: usage.rowCount),
            notchWidth: state.geometry.notchSize.width,
            wings: NotchGeometry.wings(clawdOnLeft: settings.clawdSide == .left)
        )
    }

    /// Hover : ressort lent (fluide) mais peu amorti (bounce visible : ~16 % de dépassement).
    private static let bump = Animation.spring(response: 0.42, dampingFraction: 0.5)
    /// Ressorts calés sur l'enregistrement de l'app de référence (mesure image par image à 60 i/s) :
    /// ouverture response 0,48 / damping 0,80 (90 % de la course à ~220 ms, 1,5 % de dépassement) ;
    /// fermeture ~150 ms. Un seul ressort pour largeur, hauteur et arrondis.
    private static let open = Animation.spring(response: 0.48, dampingFraction: 0.8)
    private static let close = Animation.spring(response: 0.26, dampingFraction: 0.95)

    private var hoverAnimation: Animation {
        switch settings.hoverStyle {
        case .off, .subtle: .spring(response: 0.3, dampingFraction: 0.9)
        case .bouncy: Self.bump
        }
    }

    private var sizeAnimation: Animation {
        switch mode {
        case .hovered: hoverAnimation
        case .expanded: Self.open
        case .collapsed: Self.close
        }
    }

    // MARK: Couches

    /// Fond : noir (fusionne avec le notch matériel) → verre liquide à l'ouverture.
    @ViewBuilder private var backgroundLayers: some View {
        let glass = settings.popupStyle == .glass
        // Noir du notch. En mode Verre il s'efface en fondu rapide sous le verre ; en mode Noir il reste :
        // le popup est alors le notch lui-même qui grandit (comme l'app de référence).
        morph.fill(.black)
            .opacity(blackOpacity)
        if showExpanded, glass {
            ZStack(alignment: .top) {
                PanelBackground(shape: morph)
                // Le haut du popup reste noir comme le notch, puis se fond dans le verre.
                LinearGradient(colors: [.black, .black.opacity(0.88), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: state.geometry.notchSize.height + 52)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .mask { morph }
            }
            // Monté (invisible) dès le survol ; visible = simple changement d'opacité.
            .opacity(glassOpacity)
        }
    }

    @ViewBuilder private var contentLayers: some View {
        // Le popup est monté (invisible, non cliquable) dès le survol : au clic il n'y a plus qu'à animer
        // taille et opacité, sans construction de vue pendant l'animation.
        if showExpanded {
            ExpandedContent(usage: usage, local: local, sessions: sessions, settings: settings, state: state, pomodoro: pomodoro, glow: glow)
                .frame(
                    width: NotchGeometry.expandedWidth,
                    height: state.geometry.expandedSize(rows: usage.rowCount).height,
                    alignment: .top
                )
                // Fondu simultané à la croissance (référence : dès 30 ms, plein en ~0,2 s).
                .opacity(mode == .expanded ? 1 : 0)
                .animation(mode == .expanded ? .easeOut(duration: 0.2).delay(0.03) : .easeOut(duration: 0.08), value: mode)
                .allowsHitTesting(mode == .expanded)
        }
        if mode != .expanded {
            // La pastille occupe exactement la taille de la forme au repos / survol.
            let pill = state.geometry.size(for: mode, rows: usage.rowCount)
            CollapsedContent(usage: usage, sessions: sessions, settings: settings, geometry: state.geometry, pomodoro: pomodoro, hovered: mode == .hovered, gaze: state.gaze, leftReady: rightBirth >= 0.999, mascotReady: birthDone, launching: burstStart != nil && !burstHandedOver, onTap: {
                state.setExpanded(true)
            }, onTapPomodoro: {
                state.page = .pomodoro
                state.setExpanded(true)
            })
            .frame(width: pill.width, height: pill.height)
            // Les ailes du notch s'effacent vite à l'ouverture et reviennent à la fermeture.
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.15).delay(0.1)),
                removal: .opacity.animation(.easeOut(duration: 0.08))
            ))
            // Naissance : Clawd pousse au centre, bien visible (les ailes sont encore masquées à cet endroit-là,
            // le Clawd "final" du bord n'apparaît que lorsque le masque atteint sa largeur). Il patine près du bord
            // gauche sans avancer, recule, charge et étend ce bord, puis court étendre le bord droit (voir
            // `birthSequence`) — il s'écrase légèrement à chaque impact. Il disparaît une fois la pastille posée.
            // (Only one mascot at a time: the resting one stays hidden until this one has walked to its spot.)
            if !birthDone {
                AvatarView(scale: CollapsedContent.avatarScale, mood: walkerMood, cues: walkerCues)
                    .scaleEffect(x: pushFacing, y: pushSquash, anchor: .bottom)
                    .offset(x: pushX)
                    // Feet on the pill's bottom edge, like the resting mascot.
                    .frame(width: state.geometry.notchSize.width, height: state.geometry.notchSize.height, alignment: .bottom)
                    .transition(.opacity.animation(.easeOut(duration: 0.18)))
            }
        }
    }

    /// Fondu enchaîné noir → verre. Le verre est entièrement en place (0,15 s) AVANT que le noir ne se retire
    /// (0,12 → 0,42 s) : un fondu simultané passait par un creux de transparence (flash du fond d'écran).
    private func syncFades(entering: Bool, leaving: Bool, animated: Bool = true) {
        let glass = settings.popupStyle == .glass
        func run(_ animation: Animation?, _ change: @escaping () -> Void) {
            if animated, let animation { withAnimation(animation, change) } else { change() }
        }
        if entering {
            run(.easeOut(duration: 0.15)) { glassOpacity = glass ? 1 : 0 }
            run(.easeInOut(duration: 0.3).delay(0.12)) { blackOpacity = glass ? 0 : 1 }
        } else if leaving {
            run(.easeOut(duration: 0.1)) { glassOpacity = 0 }
            run(.easeOut(duration: 0.15)) { blackOpacity = 1 }
        }
    }

    /// Les couches empilées, dans le cadre de la fenêtre (fixe).
    private var layers: some View {
        ZStack(alignment: .top) {
            backgroundLayers
            // Le contenu est de taille fixe et centré ; la forme animée le découpe (masque), à chaque image.
            ZStack(alignment: .top) { contentLayers }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .mask { if Probe.isOff("mask") { Rectangle() } else { morph } }
            // Halo : sur le notch uniquement, jamais sur le popup ouvert.
            if mode != .expanded, haloProgress > 0.001 {
                HaloBorder(morph: morph, progress: haloProgress)
            }
        }
        // La fenêtre est fixe (taille du popup) : tout est centré en haut de ce cadre.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Animations de la forme : ressorts calés sur la référence. Ils pilotent `progress` / `hover` (un seul paramètre) :
    /// taille, position et arrondis suivent forcément la même courbe.
    private var animatedLayers: some View {
        layers
            .animation(sizeAnimation, value: mode)
            // "Pop" doux juste avant la fermeture (+1,5 % sur ~90 ms) : la fermeture démarre par un très léger gonflement.
            // (La référence fait +5 % en une image : trop sec ressenti ; on garde l'idée, en beaucoup plus discret.)
            .scaleEffect(state.isPopping ? 1.015 : 1, anchor: .top)
            .animation(.easeInOut(duration: 0.09), value: state.isPopping)
            // Tremblement du bord à l'impact, à la naissance (voir `impact`) : décalage horizontal bref et amorti.
            .offset(x: shakeX)
    }

    /// A click on a task: up comes where it runs, and the notch gets out of the way. One that runs nowhere any more opens
    /// here instead, to read.
    private func open(_ session: AgentSession) {
        if SessionOpener.open(session) {
            state.setHovering(false)
            state.setExpanded(false)
            state.onTaskOpened?()
        } else {
            withAnimation(.snappy(duration: 0.3)) { state.page = .thread(session.id) }
            state.setExpanded(true)
        }
    }

    /// Not while a bubble is up (it hangs in the same place): the bubble wins, the list comes back after. The limits are
    /// always on it, so it shows with nothing active too.
    private var showsHoverCard: Bool {
        guard mode == .hovered, sessions.announcement == nil else { return false }
        return !sessions.active.isEmpty || !usage.rows.isEmpty || !usage.antigravityGroups.isEmpty || pomodoro.isActive
    }

    /// The hover card's size, as last laid out.
    @State private var cardSize: CGSize?

    private var hoverCard: some View {
        ZStack {
            if showsHoverCard {
                ActiveSessionsCard(usage: usage, sessions: sessions, clock: settings.taskTimer, pomodoro: pomodoro)
                    .contentShape(Rectangle())
                    .onTapGesture { state.setExpanded(true) } // clear of its tasks: like the pill
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
                    // (Reduce Motion: only fades, so its background is always there.)
                    .modifier(DropletModifier(progress: 1, gap: NotchGeometry.hoverCardGap), when: reduceMotion)
                    .transition(.droplet(gap: NotchGeometry.hoverCardGap, calm: reduceMotion))
            }
        }
        .padding(.top, state.geometry.notchSize.height + state.geometry.hoverGrow.height + NotchGeometry.hoverCardGap)
        .animation(.droplet(falling: showsHoverCard, calm: reduceMotion), value: showsHoverCard)
        // By what shows, not by the card's own coming and going: left and entered again at once, the old one goes last.
        .onChange(of: showsHoverCard ? cardSize : nil, initial: true) { _, size in state.hoverCard = size }
    }

    var body: some View {
        let _ = Probe.count("view.root")
        animatedLayers
            // Clawd's speech bubble: hangs under the notch's left wing, tail pointing up at him.
            .overlay(alignment: .top) {
                let onLeft = settings.clawdSide == .left
                ZStack(alignment: onLeft ? .topLeading : .topTrailing) {
                    // Also while hovering: that's when you click the mascot, and his answer must show.
                    if mode != .expanded, let announcement = sessions.announcement {
                        SpeechPopup(announcement: announcement, clawdOnLeft: onLeft)
                            .padding(onLeft ? .leading : .trailing, NotchGeometry.mascotInset) // starts at the pill's edge
                            .transition(.scale(scale: 0.6, anchor: onLeft ? .topLeading : .topTrailing).combined(with: .opacity))
                            .id(announcement.id)
                    }
                }
                .frame(width: state.geometry.collapsedSize.width, alignment: onLeft ? .topLeading : .topTrailing)
                .padding(.top, state.geometry.notchSize.height - 3 + (mode == .hovered ? state.geometry.hoverGrow.height : 0))
                .animation(.spring(response: 0.4, dampingFraction: 0.65), value: sessions.announcement)
                .allowsHitTesting(false)
            }
            // Hovering: every active session, most urgent first, hanging under the pill.
            .overlay(alignment: .top) { hoverCard }
            .environment(\.openSession, open)
            .onChange(of: mode) { _, new in if new == .expanded { sessions.dismissAnnouncement() } }
            .onAppear { state.geometry.hoverGrow = settings.hoverStyle.grow }
            .onChange(of: settings.hoverStyle) { _, style in state.geometry.hoverGrow = style.grow }
            .onChange(of: mode) { old, new in modeChanged(from: old, to: new) }
            // The mascot's wing switched (Settings): it walks across behind the notch rather than teleporting — once
            // the panel has closed, so it can be seen.
            .onChange(of: settings.clawdSide) { old, _ in
                if mode == .expanded { pendingSideWalk = pendingSideWalk ?? old } else { Task { await walkAcross(from: old) } }
            }
            .onChange(of: mode) { _, new in
                guard new != .expanded, let from = pendingSideWalk else { return }
                pendingSideWalk = nil
                // It stands in the old wing as the pill closes, and sets off once the pill has settled.
                Task { await walkAcross(from: from, settle: .milliseconds(450)) }
            }
            .onChange(of: wantsHalo) { _, wants in
                // Arrivée : depuis les flancs vers le centre. Départ : les deux moitiés se rétractent vers les flancs.
                withAnimation(.easeInOut(duration: wants ? 1.0 : 0.85)) { haloProgress = wants ? 1 : 0 }
            }
            // The burst launch animation, over everything while it plays; it fills the notch's own bars where they are
            // laid out (`LaunchBarAnchors`).
            .overlayPreferenceValue(LaunchBarAnchors.self, alignment: .topLeading) { anchors in
                if let burstStart {
                    GeometryReader { proxy in
                        let size = proxy.size
                        let bars = anchors.map { LaunchBar(frame: proxy[$0.bounds], label: $0.label, percent: $0.percent, agent: $0.agent, ring: $0.ring, inner: $0.inner) }
                        let centre = LaunchBurst.mascotCenter(size: size, notch: state.geometry.notchSize)
                        ZStack(alignment: .topLeading) {
                            LaunchBurst(notch: state.geometry.notchSize, pill: pillShape(in: size), bars: bars,
                                        home: mascotHome(in: size), start: burstStart)
                            BurstBars(bars: bars, start: burstStart, font: settings.timeFont, signedOut: usage.needsSignIn)
                            if burstMascot {
                                AvatarView(scale: 3.2, mood: burstMood, cues: burstCues)
                                    .position(centre)
                                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .task { await launchHaloSequence() }
            .task { settings.launchStyle == .burst ? await burstSequence() : await birthSequence() }
            .onChange(of: settings.popupStyle) { _, _ in
                syncFades(entering: mode == .expanded, leaving: false, animated: false)
            }
            // Chaînes de l'interface : lues ici, donc tout le popup se redessine au changement de langue.
            .environment(\.t, settings.t)
            .environment(\.limitStyle, settings.limitStyle)
            .environment(\.avatarCharacter, settings.avatar)
            .environment(\.agentChoice, settings.agents)
            // After a meltdown (ten clicks on the mascot), every avatar sulks for a while.
            .environment(\.mascotSulking, sessions.sulking)
            // Fond toujours sombre → texte toujours clair, quel que soit le thème système.
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
    }

    /// Where the resting mascot stands in a view of `size` (the centre of its figure, feet on the pill's bottom edge, as
    /// `CollapsedContent` lays it out): the burst's mascot dust flies there.
    private func mascotHome(in size: CGSize) -> CGPoint {
        let half = AvatarView.units / 2 * CollapsedContent.avatarScale
        let notch = state.geometry.notchSize
        return CGPoint(x: size.width / 2 + NotchGeometry.mascotHome(notchWidth: notch.width, clawdOnLeft: settings.clawdSide == .left, avatarHalf: half),
                       y: max(notch.height, 2 * half) - half)
    }

    /// The pill's frame and corners at rest in a view of `size` (where the burst's island folds into).
    private func pillShape(in size: CGSize) -> (frame: CGRect, top: CGFloat, bottom: CGFloat) {
        var shape = morph
        shape.progress = 0
        shape.hover = 0
        shape.leftBirth = 1
        shape.rightBirth = 1
        return shape.geometry(in: CGRect(origin: .zero, size: size))
    }

    /// The burst launch animation (`LaunchBurst`): the island opens and bursts, the mascot forms and says hello, looks at
    /// each bar as the stars fill it, glances at its own spot in the pill and dissolves into dust that flies there; the
    /// island folds into the pill, which takes over exactly there (the mascot appearing out of its dust).
    private func burstSequence() async {
        guard !Reveal.instant else { return }
        func wait(until t: Double) async {
            guard let start = burstStart else { return }
            let left = t - Date.now.timeIntervalSince(start)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        }
        burstStart = .now
        // The bars are in the other wing from the mascot: it looks up at them, the top one then the next.
        let side: CGFloat = settings.clawdSide == .left ? 1 : -1
        await wait(until: LaunchBurst.mascotAt)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { burstMascot = true }
        await wait(until: 1.4)
        burstMood = .waiting // hello: its happy move
        await wait(until: 3.35)
        burstCues.gaze = CGSize(width: 0.9 * side, height: -0.8)
        await wait(until: 3.95)
        burstCues.gaze = CGSize(width: 0.9 * side, height: -0.5)
        await wait(until: 4.45)
        // Then up at its own spot in the pill (the other way): where its dust is about to fly.
        burstCues.gaze = CGSize(width: -0.9 * side, height: -0.9)
        await wait(until: LaunchBurst.dissolveAt)
        withAnimation(.easeIn(duration: 0.3)) { burstMascot = false }
        // The folded island is exactly the pill: it takes over, its content fading in as the burst fades out.
        await wait(until: 6.05)
        leftBirth = 1
        rightBirth = 1
        withAnimation(.easeOut(duration: 0.35)) {
            birthDone = true
            burstHandedOver = true
        }
        await wait(until: LaunchBurst.duration + 0.05)
        burstStart = nil
    }

    /// Halo de lancement : au minimum 2,5 s, prolongé (8 s max) tant que l'analyse initiale des logs n'est pas finie.
    /// Not with the burst launch animation: that is the show.
    private func launchHaloSequence() async {
        guard !Reveal.instant, settings.launchStyle != .burst else { return }
        if Self.forceHalo { withAnimation(.easeInOut(duration: 1.0)) { haloProgress = 1 } }
        launchHalo = true
        try? await Task.sleep(for: .seconds(2.5))
        var extra = 0
        while local.stats == nil, extra < 11 {
            try? await Task.sleep(for: .milliseconds(500))
            extra += 1
        }
        launchHalo = false
    }

    /// From its spot in the old wing to its spot in the new one, striding, then it hands over to the resting mascot.
    /// It takes its place in the old wing at once and sets off after `settle`.
    private func walkAcross(from old: ClawdSide, settle: Duration = .milliseconds(120)) async {
        guard birthDone, old != settings.clawdSide else { return }
        let width = state.geometry.notchSize.width, half = 8 * CollapsedContent.avatarScale
        let from = NotchGeometry.mascotHome(notchWidth: width, clawdOnLeft: old == .left, avatarHalf: half)
        let to = NotchGeometry.mascotHome(notchWidth: width, clawdOnLeft: settings.clawdSide == .left, avatarHalf: half)
        walkerMood = AvatarMood(sessions.headline, tool: sessions.headlineTool, verdict: sessions.headlineVerdict)
        walkerCues = MascotCues(walking: false, heading: to > from ? 1 : -1, outward: settings.clawdSide == .left ? -1 : 1)
        pushFacing = 1
        pushSquash = 1
        pushX = from
        birthDone = false
        try? await Task.sleep(for: settle)
        walkerCues.walking = true
        let duration = Double(abs(to - from) / 110)
        withAnimation(.linear(duration: duration)) { pushX = to }
        try? await Task.sleep(for: .seconds(duration))
        walkerCues.walking = false
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeOut(duration: 0.2)) { birthDone = true }
        walkerMood = .pushing
    }

    /// Clawd and Clippy turn their head (the flip animates through 0); the others turn at once — squeezed to a sliver
    /// mid-turn, Pac-Man or HAL just read as a line.
    private var turnAnimation: Animation? {
        settings.avatar == .clawd || settings.avatar == .clippy ? .easeInOut(duration: 0.15) : nil
    }

    /// Naissance au lancement : la pastille part de la largeur exacte de l'encoche (soudée au bezel). Sur un vrai
    /// MacBook à encoche, ce rectangle central correspond au trou physique de la caméra : AUCUN pixel n'y est
    /// affichable, donc tout ce que Clawd fait tant qu'il reste dedans est invisible en vrai (même si nos captures
    /// internes le montrent, elles composent la fenêtre entière). Il faut donc le faire déborder tout de suite dans
    /// le petit bout d'aile qu'on ouvre exprès pour lui — LÀ où il y a de vrais pixels — avant même de le faire
    /// patiner : sinon les 3 premières secondes ne montrent rien du tout.
    private func birthSequence() async {
        guard !Reveal.instant else { return }
        try? await Task.sleep(for: .milliseconds(150)) // laisse la fenêtre s'installer, et Clawd le temps d'apparaître

        let half = state.geometry.notchSize.width / 2
        let wings = NotchGeometry.wings(clawdOnLeft: settings.clawdSide == .left)
        let wing = wings.left
        // Stops just inside the final edge (half his width, arms included, plus a little), or the wall clips him.
        let margin = 8 * CollapsedContent.avatarScale + 3
        let leftWall = -(half + wings.left - margin)  // position finale, aile gauche totalement ouverte
        let rightWall = half + wings.right - margin    // idem à droite
        // Sliver ouvert tout de suite (bien avant que `leftBirth` avance vraiment) : juste assez pour que TOUT le
        // sprite (pas juste un pixel) dépasse le bord physique de l'encoche, avec de la marge — sinon il reste
        // dans la zone centrale, qui sur un vrai MacBook à encoche n'a tout simplement aucun pixel affichable.
        let spriteHalf: CGFloat = 13 * 1.9 / 2 // demi-largeur du Clawd de naissance (cell: 1.9)
        let clearance: CGFloat = 10             // marge en plus, pour être sûr d'être bien au-delà du bord physique
        let peekLeft = -(half + spriteHalf + clearance)
        let peekReveal = min(1, (spriteHalf * 2 + clearance) / wing) // ouvre le masque au moins jusque-là
        let towardCenter = -half * 0.25

        // Orientation animée (pas un flip instantané) : `pushFacing` passe par 0 en s'animant, donc le sprite se
        // comprime puis se retourne, comme une tête qui pivote plutôt qu'un miroir qui claque.
        withAnimation(turnAnimation) { pushFacing = -1 }
        withAnimation(.easeOut(duration: 0.22)) { pushX = peekLeft; leftBirth = peekReveal }
        try? await Task.sleep(for: .seconds(0.24))

        // Phase 1 (≈2.6 s) — ça glisse : déjà visible, dans le bout d'aile ouvert. Il pousse mais patine, aucune
        // prise : `leftBirth` avance à peine (le reste est raconté par le patinage des pieds, côté Clawd.swift).
        withAnimation(.easeInOut(duration: 2.6)) { leftBirth = peekReveal + 0.1 }
        let slipUntil = Date().addingTimeInterval(2.6)
        while Date() < slipUntil {
            withAnimation(.easeInOut(duration: 0.16)) { pushX = peekLeft + 3 }
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.easeInOut(duration: 0.16)) { pushX = peekLeft - 2 }
            try? await Task.sleep(for: .milliseconds(160))
        }

        // Phase 2 — bouge un peu vers le centre (il lâche prise, prend du recul).
        withAnimation(.easeOut(duration: 0.3)) { pushX = towardCenter }
        try? await Task.sleep(for: .seconds(0.34))

        // Phase 3 — revient taper le bord gauche : cette fois ça cède. Le mur s'ouvre EN MÊME TEMPS qu'il fonce
        // dessus (même animation, même durée pour `pushX` et `leftBirth`) : sinon le mur met plus de temps à
        // s'ouvrir que lui à arriver, et il disparaît brièvement juste avant l'impact (rogné par le masque).
        withAnimation(.easeIn(duration: 0.2)) { pushX = leftWall; leftBirth = 1 }
        try? await Task.sleep(for: .seconds(0.2))
        await impactFeedback(side: -1)
        try? await Task.sleep(for: .seconds(0.45)) // souffle avant de repartir : sinon les deux rushs s'enchaînent trop vite

        // Phase 4 — court taper le mur droit pour l'agrandir à son tour, même principe (mur et position ensemble).
        withAnimation(turnAnimation) { pushFacing = 1 } // se retourne (animé) avant de partir
        withAnimation(.easeIn(duration: 0.46)) { pushX = rightWall; rightBirth = 1 }
        try? await Task.sleep(for: .seconds(0.46))
        await impactFeedback(side: 1)

        // Phase 5 — walks to his spot at the outer edge of his wing (behind the camera housing if he has to cross it), then
        // hands over to the resting mascot standing exactly there.
        let onLeft = settings.clawdSide == .left
        let home = NotchGeometry.mascotHome(notchWidth: 2 * half, clawdOnLeft: onLeft, avatarHalf: 8 * CollapsedContent.avatarScale)
        try? await Task.sleep(for: .seconds(0.2))
        withAnimation(turnAnimation) { pushFacing = home < pushX ? -1 : 1 }
        let distance = abs(home - pushX)
        withAnimation(.easeInOut(duration: min(0.9, 0.25 + Double(distance) / 400))) { pushX = home }
        try? await Task.sleep(for: .seconds(min(0.9, 0.25 + Double(distance) / 400)))
        withAnimation(.easeOut(duration: 0.2)) { birthDone = true }
    }

    /// Le mur vient de céder (voir les phases 3/4 ci-dessus, qui l'ouvrent déjà) : Clawd s'écrase brièvement contre
    /// lui, et TOUTE la pastille tremble (secousse horizontale amortie, ça se calme en 4 rebonds) — ça vend le choc
    /// bien mieux qu'un simple écrasement du sprite. `side` = -1 (mur gauche) ou +1 (mur droit) : la première
    /// secousse recule (à l'opposé du mur qui vient de céder), comme un contrecoup.
    private func impactFeedback(side: CGFloat) async {
        withAnimation(.easeOut(duration: 0.08)) { pushSquash = 0.68 }
        let kicks: [(CGFloat, Double)] = [(-side * 3.4, 0.045), (side * 2.2, 0.045), (-side * 1.3, 0.05), (side * 0.6, 0.05)]
        for (dx, dt) in kicks {
            withAnimation(.easeOut(duration: dt)) { shakeX = dx }
            try? await Task.sleep(for: .seconds(dt))
        }
        withAnimation(.easeOut(duration: 0.06)) { shakeX = 0 }
        withAnimation(.easeOut(duration: 0.15)) { pushSquash = 1 }
        try? await Task.sleep(for: .seconds(0.11))
    }

    private func modeChanged(from old: NotchMode, to new: NotchMode) {
        syncFades(entering: new == .expanded, leaving: old == .expanded && new != .expanded)
    }
}

// MARK: - Replié : [donut + heure de reset] · notch · [Clawd + icône de besoin]

private struct CollapsedContent: View {
    /// Points par pixel du sprite dans le notch (aussi pour l'avatar de naissance).
    static let avatarScale: CGFloat = 1.75
    /// Place de l'avatar dans l'aile droite : au-delà, il touche le bord de la pastille ou le haut de l'écran.
    static let avatarBox = CGSize(width: 40, height: 30)
    /// Status bubble scale (12 × 10 px): stays at 1.5 so it fits between the head and the top of the screen.
    static let badgeScale: CGFloat = 1.5

    let usage: UsageModel
    let sessions: SessionStore
    let settings: AppSettings
    let geometry: NotchGeometry
    let pomodoro: PomodoroStore
    let hovered: Bool
    /// Where the pointer is while hovering, seen from the mascot (its eyes follow it): `NotchState.gaze`.
    var gaze: CGSize? = nil
    /// false pendant la naissance de la pastille (voir `birthSequence`) : le donut et l'heure de reset restent
    /// masqués — sinon le fond noir qui grandit les "révèle" par un simple essuyage, pas très joli — puis tombent
    /// d'un coup une fois que Clawd a fini toute la naissance (les deux murs posés, pas juste le gauche).
    var leftReady = true
    /// false during the birth: another mascot is doing the pushing, this one appears once it's done.
    var mascotReady = true
    /// The burst launch animation is filling the bars (its own copies, in these bars' spots): they are laid out, so
    /// it knows where (`LaunchBarAnchors`), but hidden until it hands over.
    var launching = false
    let onTap: () -> Void
    var onTapPomodoro: () -> Void = {}
    /// Compte les survols : avec le réglage « Fixe », Clawd fait un petit saut à chaque survol.
    @State private var hoverCount = 0
    /// Clicks on the mascot (he reacts instead of the panel opening).
    @State private var poke = Poke()
    /// Roaming: how far the mascot has walked from its spot (points, + = right), whether it's walking and which way.
    @State private var roamX: CGFloat = 0
    @State private var roamWalking = false
    @State private var roamHeading: CGFloat = 0
    /// A walk is under way (a stroll, a peek, coming forward): no second one starts on top of it.
    @State private var roamBusy = false
    /// The latest walk: an older one that ends late leaves the stride and `roamBusy` to it.
    @State private var walkID = 0
    @State private var lastPeek = Date.distantPast
    /// Since when the headline state hasn't changed: a mascot that has dozed off doesn't go for strolls.
    @State private var quietSince = Date()
    /// Goes up when a speech bubble appears: the mascot glances down at it.
    @State private var glance = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Au survol la pastille s'élargit de chaque côté : on décale d'autant le contenu pour qu'il
    /// reste immobile par rapport au notch (hover minimaliste : seul le fond bouge).
    private var growHalf: CGFloat { hovered ? geometry.hoverGrow.width / 2 : 0 }
    private var wingWidth: CGFloat { NotchGeometry.wingWidth + growHalf }

    var body: some View {
        let need = sessions.headline
        let scale = Self.avatarScale
        let points = scale
        let avatarHeight = AvatarView.units * points
        let pillHeight = geometry.notchSize.height
        // Feet on the bottom edge of the pill, whatever its height.
        let drop = max(0, (pillHeight - avatarHeight) / 2)
        // Bubble beside the head (bottom-left corner at Clawd's pixel (12, 5)), but never above the screen's top edge.
        let badgeHeight = StatusBadge.units.height * Self.badgeScale
        let badgeBottom = max(2 * drop + 5 * points, badgeHeight + 0.5) // avatar top = 2 × drop
        let clawdOnLeft = settings.clawdSide == .left
        // Clawd right against the notch, his badge on the outer side (beside his head, mirrored on the left so the
        // bubble's tail still points at him). Anchored to the notch: hovering grows the pill outwards, not him.
        let cues = MascotCues(walking: roamWalking, heading: roamHeading, gaze: gaze, glance: glance,
                              outward: clawdOnLeft ? -1 : 1, lateNight: MascotCues.isLateNight())
        let _ = Probe.count("view.collapsed")
        let avatar = AvatarView(scale: scale, mood: AvatarMood(need, tool: sessions.headlineTool, verdict: sessions.headlineVerdict), active: !Probe.isOff("mascot"), nudge: geometry.hoverGrow == .zero ? hoverCount : 0, poke: poke, remind: sessions.reminders, cues: cues)
            // Its frames play on its own layer: SwiftUI doesn't redraw the window for each one (`MascotReel`).
            .environment(\.mascotOnLayer, true)
            .contentShape(Rectangle())
            .onTapGesture { poke = Poke(count: poke.count + 1, reaction: sessions.poke()) }
            .padding(.top, 2 * drop)
        // He stands at the pill's outer edge, his badge on his inner side (towards the notch, still inside the wing).
        // Anchored to that edge: hovering grows the pill outwards by `growHalf`, and he stays put.
        let badge = StatusBadge(state: need, scale: Self.badgeScale, count: sessions.headlineCount, mirrored: !clawdOnLeft,
                                source: sessions.headlineSource)
            .padding(.top, badgeBottom - badgeHeight)
        let clawd = HStack(alignment: .top, spacing: -4 * points) {
            if Probe.isOff("badge") { avatar } else if clawdOnLeft { avatar; badge } else { badge; avatar }
        }
        .frame(height: geometry.notchSize.height, alignment: .top)
        .padding(clawdOnLeft ? .leading : .trailing, NotchGeometry.mascotInset + NotchGeometry.mascotEdgePad + growHalf)
        .offset(x: roamX) // out for a stroll (`roam`)
        .opacity(mascotReady ? 1 : 0)
        .frame(width: wingWidth, alignment: clawdOnLeft ? .leading : .trailing)

        let bars = usage.notchBars(choice: settings.notchBar)
        let rings = settings.limitStyle == .rings ? wingRings : []
        // When Pomodoro is active, Row 2 of the wing shows Promethee-style round dots + live countdown.
        // Otherwise: the task timer (Settings) goes under the main bar, or the second bar / session dots.
        let pomoActive = pomodoro.isActive
        let since = settings.taskTimer ? sessions.workTimerStart : nil
        let pair = usage.notchBarsArePair(choice: settings.notchBar)
        let timer = !pomoActive && settings.taskTimer && (bars.count == 1 || (since != nil && !pair))
        let shown = (pomoActive || timer) ? Array(bars.prefix(1)) : bars
        let dots = !pomoActive && shown.count == 1 ? sessions.sessionDots : []
        let limits = Group {
            if leftReady || launching, !Probe.isOff("bars") {
                // Dimmed when Claude's numbers are more than 20 minutes old (open the panel to see their age).
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let age = usage.snapshot.map { context.date.timeIntervalSince($0.fetchedAt) } ?? 0
                    if settings.limitStyle == .rings {
                        RingWing(rings: rings, height: geometry.notchSize.height, font: settings.timeFont,
                                 stale: age > 20 * 60, signedOut: usage.needsSignIn, dots: rings.count == 1 && !pomoActive ? sessions.sessionDots : [],
                                 since: since, pomodoro: pomodoro, onTapPomodoro: onTapPomodoro)
                            .animation(.easeOut(duration: 0.25), value: pomoActive)
                            .opacity(launching ? 0 : 1)
                            .animation(.easeOut(duration: 0.35), value: launching)
                    } else {
                    // The limit chosen in Settings (Claude's 5h by default); with both agents followed, the other one's
                    // under it; else the task timer, or with several sessions active a dot each under the bar (in the
                    // timer's glyph place when it shows; Fable: in the panel).
                    // Signed out: orange labels, so stale numbers are never mistaken for live ones.
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, bar in
                            QuotaBar(label: bar.label, percent: bar.row?.percent, font: settings.timeFont,
                                     alert: !bar.codex && !bar.antigravity && usage.needsSignIn,
                                     tint: bar.antigravity ? AntigravityLimits.tint : (bar.codex ? CodexLimits.tint : nil),
                                     remaining: bar.remaining)
                                // Codex's & Antigravity's numbers only move when used: never dimmed for age.
                                .opacity(!bar.codex && !bar.antigravity && age > 20 * 60 && !usage.needsSignIn ? 0.45 : 1)
                                .animation(.easeInOut(duration: 0.4), value: age > 20 * 60)
                                .anchorPreference(key: LaunchBarAnchors.self, value: .bounds) {
                                    [LaunchBarAnchors.Entry(bounds: $0, label: bar.label, percent: bar.row?.percent,
                                                            agent: bar.codex ? .codex : bar.antigravity ? .antigravity : .claude)]
                                }
                        }
                        if pomoActive {
                            PomodoroWingRow(store: pomodoro, font: settings.timeFont)
                                .contentShape(Rectangle())
                                .onTapGesture(perform: onTapPomodoro)
                                .transition(.opacity)
                        } else if timer {
                            TurnTimer(since: since, font: settings.timeFont, dots: dots)
                                .transition(.opacity)
                        } else if !dots.isEmpty {
                            SessionDots(dots: dots)
                                .frame(width: 70, height: 10, alignment: .leading)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: pomoActive)
                    .animation(.easeOut(duration: 0.25), value: dots.isEmpty)
                    .animation(.easeOut(duration: 0.25), value: timer)
                    .opacity(launching ? 0 : 1)
                    .animation(.easeOut(duration: 0.35), value: launching)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.62), value: leftReady)
        .padding(clawdOnLeft ? .trailing : .leading, (clawdOnLeft ? 8 : 12) + growHalf + (clawdOnLeft ? RingWing.cornerInset(rings: rings.count, pomodoro: pomoActive) : 0)) // clear of the pill's rounded corner
        .frame(width: wingWidth, alignment: clawdOnLeft ? .trailing : .leading)

        // Clawd in one wing, the limit bars in the other (Settings → Clawd position).
        HStack(spacing: 0) {
            if clawdOnLeft {
                clawd
                Spacer(minLength: 0)
                limits
            } else {
                limits
                Spacer(minLength: 0)
                clawd
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: geometry.notchSize.height)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onChange(of: hovered) { _, isHovered in if isHovered { hoverCount += 1 } }
        .onChange(of: need) { _, _ in quietSince = .now }
        .onChange(of: sessions.announcement?.id) { _, id in if id != nil { glance += 1 } }
        // The main bar's number moved: now and then it goes to have a look at it.
        .onChange(of: Int((settings.limitStyle == .rings ? rings.first?.main.percent : bars.first?.row?.percent) ?? -1)) { old, new in
            guard old >= 0, new != old else { return }
            Task { await peek(onLeft: clawdOnLeft) }
        }
        .task(id: RoamKey(need: need, thinking: sessions.headlineTool == nil && need == .working, onLeft: clawdOnLeft,
                          ready: mascotReady, hovered: hovered, bubble: sessions.announcement != nil)) {
            await roam(need: need, thinking: sessions.headlineTool == nil && need == .working, onLeft: clawdOnLeft)
        }
    }

    /// The wing's rings; with room for one only (a Pomodoro's countdown takes the rest), the agent at work's.
    private var wingRings: [NotchRing] {
        let rings = usage.notchRings(lead: settings.ringLead)
        guard pomodoro.isActive, sessions.headline != .idle else { return rings }
        return rings.filter { $0.agent == sessions.headlineSource } + rings.filter { $0.agent != sessions.headlineSource }
    }

    // MARK: Roaming

    private struct RoamKey: Hashable {
        let need: AgentState
        let thinking: Bool
        let onLeft: Bool
        let ready: Bool
        let hovered: Bool
        let bubble: Bool
    }

    /// The mascot's wanderings in the pill, by state. Home first whenever something changes (a hover, a bubble — its
    /// tail points at the home spot — a new state); then: strolls when idle or waiting, pacing while thinking, a step
    /// forward towards the middle when a session needs you (it stays there until that's answered).
    private func roam(need: AgentState, thinking: Bool, onLeft: Bool) async {
        await walk(to: 0, speed: 60)
        guard mascotReady, !hovered, sessions.announcement == nil, !reduceMotion else { return }
        let inward: CGFloat = onLeft ? 1 : -1
        let night = MascotCues.isLateNight()
        let dozesAfter = night ? AvatarTiming.sleepAfter / 2.5 : AvatarTiming.sleepAfter
        switch need {
        case .needsApproval:
            await rest(0.6...1.0)
            await walk(to: inward * 14, speed: 50)
        case .working:
            guard thinking else { return }
            while !Task.isCancelled {
                await rest(6...10)
                if roamBusy { continue } // out peeking at the numbers
                await walk(to: inward * CGFloat.random(in: 5...11), speed: 16)
                await rest(1...2)
                await walk(to: 0, speed: 16)
            }
        case .idle, .waitingReply:
            while !Task.isCancelled {
                await rest(night ? 30...60 : 12...28)
                // Dozing off (or asleep): it stays put.
                if Date.now.timeIntervalSince(quietSince) > dozesAfter - 20 { return }
                if roamBusy { continue } // out peeking at the numbers
                await walk(to: inward * CGFloat.random(in: 7...18), speed: 22)
                await rest(1.5...3.5)
                if Bool.random() {
                    // A second look round from a little further on.
                    await walk(to: inward * CGFloat.random(in: 2...8), speed: 22)
                    await rest(1...2)
                }
                await walk(to: 0, speed: 22)
            }
        }
    }

    /// Off behind the notch and out the other side, a look at the numbers, and back: when the 5h usage changes, at
    /// most every 5 minutes, and never in the middle of something else.
    private func peek(onLeft: Bool) async {
        guard mascotReady, !hovered, !roamBusy, sessions.announcement == nil, !reduceMotion,
              sessions.headline != .needsApproval, Date.now.timeIntervalSince(lastPeek) > 300 else { return }
        lastPeek = .now
        let inward: CGFloat = onLeft ? 1 : -1
        let home = abs(NotchGeometry.mascotHome(notchWidth: geometry.notchSize.width, clawdOnLeft: onLeft, avatarHalf: 8 * Self.avatarScale))
        // From its spot to just past the far edge of the notch (the camera housing hides it on the way).
        let across = home + geometry.notchSize.width / 2 + 2
        await walk(to: inward * across, speed: 80)
        roamHeading = inward // facing the numbers
        try? await Task.sleep(for: .seconds(1.8))
        await walk(to: 0, speed: 80)
    }

    /// Walks the mascot to `x` (points from its spot) at `speed` points a second; it strides while it goes.
    /// A cancelled roam (its state changed) starts no new walk; the new roam brings it home.
    private func walk(to x: CGFloat, speed: CGFloat) async {
        guard !Task.isCancelled else { return }
        let distance = abs(x - roamX)
        guard distance > 0.5 else { return }
        walkID += 1
        let id = walkID
        roamBusy = true
        let duration = Double(distance / speed)
        roamHeading = x > roamX ? 1 : -1
        roamWalking = true
        withAnimation(.linear(duration: duration)) { roamX = x }
        try? await Task.sleep(for: .seconds(duration))
        guard walkID == id else { return } // another walk took over
        roamWalking = false
        roamBusy = false
    }

    private func rest(_ seconds: ClosedRange<Double>) async {
        try? await Task.sleep(for: .seconds(Double.random(in: seconds)))
    }
}

/// What Clawd says under the notch: a white bubble when a job is done, an orange one when he needs you (or reminds
/// you, minutes later). Same colours as the status badge beside him, so the bubble reads as that badge speaking up;
/// the 5h limit's alerts take the 5h bar's amber / red the same way.
private struct SpeechPopup: View {
    let announcement: Announcement
    /// Which wing Clawd is in: the bubble hangs from that side, tail pointing up at him.
    var clawdOnLeft = true

    @Environment(\.avatarCharacter) private var character

    private var fill: Color {
        // "Done, but…": pale amber, between done's white and needs-you's orange.
        if case .doneBut = announcement.kind { return Color(red: 1.0, green: 0.87, blue: 0.68) }
        // The 5h bar's own colours: the bubble reads as the bar speaking up.
        if case .limit(let level) = announcement.kind { return (level == .critical ? UsageLevel.critical : UsageLevel.warning).color }
        return announcement.isRequest ? Color(red: 1.0, green: 0.60, blue: 0.22) : Color(white: 0.97)
    }

    /// The mascot's own words on top; what it's about (session, tool, result) underneath.
    private var headline: String {
        if let spoken = LineDeck.shared.line(for: announcement, character: character) { return spoken }
        if !announcement.line.isEmpty { return announcement.line }
        return announcement.kind == .done ? "All done!" : ""
    }

    private var detail: String {
        // "Done, but…": what went wrong first ("Tests failed · swift test"), then what Claude said or which conversation.
        if case .doneBut(let verdict) = announcement.kind {
            return [verdict.trouble ?? "", announcement.detail].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        guard LineDeck.shared.line(for: announcement, character: character) != nil else { return announcement.detail }
        switch announcement.kind {
        case .start: return announcement.detail
        // Limit: where the 5h window stands, and when it runs out at this pace.
        case .working, .poked, .annoyed, .doneBut, .limit, .meltdown, .sulk, .pomodoro: return announcement.detail
        case .done: return [announcement.line, announcement.detail].filter { !$0.isEmpty }.joined(separator: "\n")
        // The request, then (reminder) how long it has waited: "May I use Bash? · Waiting 8 min".
        case .needsYou, .reminder: return [announcement.line, announcement.detail].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    var body: some View {
        VStack(alignment: clawdOnLeft ? .leading : .trailing, spacing: 0) {
            // Tail: points up at Clawd (centred about 32 pt in from the pill's edge on his side).
            Triangle()
                .fill(fill)
                .frame(width: 14, height: 7)
                // Under the mascot: his centre is mascotEdgePad + half his width (14) in from the pill's edge.
                .padding(clawdOnLeft ? .leading : .trailing, NotchGeometry.mascotEdgePad + 14 - 7 - 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(headline)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(2)
                if !detail.isEmpty {
                    detailText
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        // Darker on the 5h limit's red, where 65 % left it at ~3.3:1 (~4.6:1 now).
                        .opacity(announcement.kind == .limit(.critical) ? 0.85 : 0.65)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(Color(white: 0.1))
            .truncationMode(.tail)
            .frame(maxWidth: 290, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(fill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        }
        .padding(clawdOnLeft ? .leading : .trailing, 4)
    }

    /// "Done, but…" leads with a symbol for what went wrong: a hand when an action was refused, a cross otherwise.
    private var detailText: Text {
        guard case .doneBut(let verdict) = announcement.kind else { return Text(detail) }
        return Text("\(Image(systemName: verdict.symbol)) \(detail)")
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
    }
}

/// Second row of the wing (Settings → task timer): how long the working session's task has been running (ticks every
/// second while it does). With two or more sessions active, a dot each takes the timer glyph's place.
private struct TurnTimer: View {
    let since: Date?
    let font: TimeFont
    /// Several sessions active: one dot each, in the timer glyph's place (`SessionDots`).
    var dots: [SessionDot] = []

    var body: some View {
        HStack(spacing: 3) {
            // Outside the 1 s timeline below: the dots only change when a session does.
            ZStack(alignment: .leading) {
                if dots.isEmpty {
                    Image(systemName: "timer")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .transition(.opacity)
                } else {
                    SessionDots(dots: dots)
                        .transition(.opacity)
                }
            }
            .frame(width: 25, alignment: .leading)
            .animation(.easeOut(duration: 0.25), value: dots.isEmpty)
            Group {
                if let since {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(Elapsed.clock(context.date.timeIntervalSince(since)))
                    }
                } else {
                    Text("idle")
                }
            }
            .foregroundStyle(.white.opacity(since == nil ? 0.35 : 0.92))
            .monospacedDigit()
            .frame(width: 42, alignment: .trailing)
        }
        .font(font.font(size: font == .minecraft ? 9 : 10))
        .lineLimit(1)
        .fixedSize()
    }
}

/// Durations as the notch shows them.
enum Elapsed {
    /// "0:42", "12:05", "1h 05m".
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s >= 3600 { return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "now", "4 min", "2 h".
    static func ago(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60) min" }
        return "\(s / 3600) h"
    }
}

/// Under the pill while hovering: the active sessions, the one that needs you first at the top; then each agent's limits
/// with their resets, and the 5h pace.
private struct ActiveSessionsCard: View {
    let usage: UsageModel
    let sessions: SessionStore
    /// Working rows say how long their task has run (the task timer is on, Settings).
    var clock = true
    var pomodoro: PomodoroStore = .shared
    @Environment(\.t) private var t
    @Environment(\.openSession) private var open
    /// The card is coming down: its rings fill.
    @State private var revealed = Reveal.instant

    var body: some View {
        let list = Array(sessions.active.prefix(4))
        let limits = AgentLimits.all(usage)
        // One task can be opened: the others leave the arrow's room, so that their times line up.
        let arrows = list.contains(where: SessionOpener.canOpen)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 7) {
                if pomodoro.isActive {
                    PomodoroHoverRow(store: pomodoro)
                    if !list.isEmpty || !limits.isEmpty {
                        Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5)
                    }
                }
                ForEach(list) { session in
                    row(session, now: context.date, arrows: arrows)
                        .contentShape(Rectangle())
                        .onTapGesture { open(session) }
                        .help(t(.openHelp))
                }
                if sessions.active.count > list.count {
                    Text("+\(sessions.active.count - list.count) more")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }
                if !limits.isEmpty {
                    if !list.isEmpty { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
                    ForEach(limits) {
                        AgentLimitsRow(limits: $0, signedOut: usage.needsSignIn, stale: usage.snapshot.map { context.date.timeIntervalSince($0.fetchedAt) > 20 * 60 } ?? false,
                                       now: context.date, revealed: revealed)
                    }
                }
                ForEach(AgentLimits.forecasts(limits)) { PaceLine(forecast: $0) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 290, alignment: .leading)
        }
        // (Its background is the drop it comes down as: `DropletModifier`.)
        .task {
            guard !revealed else { return }
            try? await Task.sleep(for: .milliseconds(180))
            revealed = true
        }
    }

    private func row(_ session: AgentSession, now: Date, arrows: Bool) -> some View {
        HStack(spacing: 8) {
            icon(session)
                .frame(width: 14, height: 14)
            // What's happening first (your prompt, its question, its answer); which conversation underneath.
            VStack(alignment: .leading, spacing: 1) {
                Text(headline(session))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                subline(session)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 6)
            Text(status(session, now: now))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color(session.state))
            if arrows {
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                    .opacity(SessionOpener.canOpen(session) ? 1 : 0)
            }
        }
    }

    private func headline(_ session: AgentSession) -> String {
        switch session.state {
        case .needsApproval:
            return SessionStore.ask(for: session)
        case .waitingReply:
            let gist = SessionStore.gist(of: session.snippet)
            return gist.isEmpty ? "Replied" : gist
        case .working:
            if let prompt = sessions.prompt(for: session) { return "“\(prompt)”" }
            return SessionStore.describe(AvatarActivity(tool: sessions.tool(for: session)))
        case .idle:
            return session.title
        }
    }

    private func subline(_ session: AgentSession) -> Text {
        let count = session.runningAgents
        let agents = count == 0 ? nil : count == 1 ? "1 agent" : "\(count) agents"
        // Only its agents at work: "3 agents" says it better than "Working with sub-agents".
        let doing = session.state == .working && sessions.prompt(for: session) != nil && !(session.waitingOnAgents && agents != nil)
            ? SessionStore.describe(AvatarActivity(tool: sessions.tool(for: session))) : nil
        let name = session.title.isEmpty ? t(.untitled) : session.title
        // Codex's sessions say so (Claude's are the default).
        let agent = session.source == .claude ? nil : session.source.name
        let rest = Text([agent, doing, agents, name, session.project].compactMap { $0 }.joined(separator: " · "))
        // "Done, but…": what went wrong leads, in amber, for as long as the reply waits (the bubble only lasts 12 s).
        guard let trouble = Self.badFinish(session)?.trouble else { return rest }
        return Text(trouble).foregroundStyle(UsageLevel.warning.color.opacity(0.9)) + Text(" · ") + rest
    }

    /// How the turn behind a waiting reply went, when it went badly ("done, but…").
    private static func badFinish(_ session: AgentSession) -> TurnVerdict? {
        guard session.state == .waitingReply, let verdict = session.verdict, verdict.trouble != nil else { return nil }
        return verdict
    }

    @ViewBuilder
    private func icon(_ session: AgentSession) -> some View {
        switch session.state {
        case .needsApproval:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 13)).foregroundStyle(.orange)
        case .waitingReply:
            if let verdict = Self.badFinish(session) {
                // The bubble's symbol, in the 5h bar's amber: a cross when something failed, a hand when it was blocked.
                Image(systemName: verdict.symbol).font(.system(size: 12)).foregroundStyle(UsageLevel.warning.color)
            } else {
                Image(systemName: "ellipsis.bubble.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.9))
            }
        case .working:
            WorkingSpinner(size: 12)
        case .idle:
            EmptyView()
        }
    }

    private func status(_ session: AgentSession, now: Date) -> String {
        switch session.state {
        case .needsApproval: Elapsed.ago(now.timeIntervalSince(session.askedAt))
        case .waitingReply: Elapsed.ago(now.timeIntervalSince(session.ownActivity ?? session.lastActivity))
        // How long its task has run, with the task timer on; otherwise the spinner says it.
        case .working: clock ? sessions.workingSince(session).map { Elapsed.clock(now.timeIntervalSince($0)) } ?? "" : ""
        case .idle: ""
        }
    }

    private func color(_ state: AgentState) -> Color {
        switch state {
        case .needsApproval: .orange
        case .working: ClawdFigure.coralLight
        default: .white.opacity(0.6)
        }
    }
}

/// Compact quota row for the right wing: label, colored bar, percentage.
private struct QuotaBar: View {
    let label: String
    let percent: Double?
    let font: TimeFont
    /// Numbers that can no longer be refreshed (Claude Code signed out): the label turns orange.
    var alert = false
    /// The label's colour for another agent's limit (Codex: `CodexLimits.tint`, Antigravity: `AntigravityLimits.tint`).
    var tint: Color? = nil
    /// True when `percent` is remaining quota rather than used quota.
    var remaining = false
    /// Number changes ease in (false: the burst launch animation sets every frame itself).
    var animated = true

    var body: some View {
        let value = percent ?? 0
        let color = UsageLevel(percent: remaining ? 100 - value : value).color
        // 70 pt in all, as with the old "5h" / "7d" labels: the row must fit in the notch's wing.
        HStack(spacing: 3) {
            Text(label)
                .foregroundStyle(alert ? Color.orange : tint ?? .white.opacity(0.6))
                .minimumScaleFactor(0.7)
                .frame(width: 25, alignment: .leading) // fits "Fable"; same for every row so the bars line up
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(color)
                    // Empty at 0 % (and when unknown); otherwise never thinner than a dot, so 1 % still shows.
                    .frame(width: value <= 0 ? 0 : max(4, 16 * min(value, 100) / 100))
                    .shadow(color: color.opacity(0.55), radius: 2)
            }
            .frame(width: 16, height: 4)
            Text(percent.map { "\(Int($0.rounded()))%" } ?? "–")
                .foregroundStyle(.white.opacity(0.92))
                .contentTransition(.numericText())
                .frame(width: 23, alignment: .trailing)
        }
        .font(font.font(size: font == .minecraft ? 9 : 10))
        .lineLimit(1)
        .fixedSize()
        .animation(animated ? .smooth(duration: 0.8) : nil, value: value)
    }
}

/// The burst launch animation's bars (`LaunchBurst`): the notch's own limit bars, drawn in their own spots, filling to
/// their numbers as the dust streams in; they fade as the pill's bars take over in the same place.
private struct BurstBars: View {
    let bars: [LaunchBar]
    let start: Date
    let font: TimeFont
    let signedOut: Bool

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            ZStack(alignment: .topLeading) {
                ForEach(bars.indices, id: \.self) { index in
                    let bar = bars[index]
                    let fill = LaunchBurst.fill(t, index: index)
                    let alert = bar.agent == .claude && signedOut
                    Group {
                        if bar.ring {
                            UsageRing(agent: bar.agent, percent: bar.percent.map { $0 * fill },
                                      inner: bar.inner.map { UsageRing.Inner(percent: $0.percent.map { $0 * fill }) },
                                      alert: alert, diameter: bar.frame.width, animated: false)
                        } else {
                            QuotaBar(label: bar.label, percent: bar.percent.map { $0 * fill }, font: font,
                                     alert: alert, tint: bar.agent == .claude ? nil : bar.agent.tint, animated: false)
                        }
                    }
                    .position(x: bar.frame.midX, y: bar.frame.midY)
                }
            }
            .opacity(LaunchBurst.smooth5((t - 2.3) / 0.45) * (1 - LaunchBurst.smooth5((t - 6.05) / 0.35)))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Ouvert

private struct ExpandedContent: View {
    let usage: UsageModel
    let local: LocalUsageStore
    let sessions: SessionStore
    let settings: AppSettings
    @Bindable var state: NotchState
    let pomodoro: PomodoroStore
    let glow: Double
    @State private var appeared = Reveal.instant
    @Environment(\.t) private var t

    var body: some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: ExpandedLayout.spacing) {
                HeroView(sessions: sessions, glow: glow, active: state.isExpanded)
                    .reveal(appeared, 0)

                page
                    .frame(height: ExpandedLayout.pageHeight(rows: usage.rowCount), alignment: .top)
                    .id(state.page) // change de page → fondu croisé
                    .transition(.opacity)

                footer.reveal(appeared, 4)
            }
            .padding(.horizontal, ExpandedLayout.horizontalPadding)
            .padding(.top, state.geometry.notchSize.height + ExpandedLayout.topGap)
            .frame(maxHeight: .infinity, alignment: .top)

            // Boutons dans la bande du notch, de part et d'autre de l'encoche : exactement là où se trouvaient
            // les ailes de la pastille, donc elles "deviennent" la barre d'outils (comme l'app de référence).
            TopBand(usage: usage, local: local, sessions: sessions, state: state)
        }
        .animation(.easeOut(duration: 0.22), value: state.page)
        .onAppear { appeared = true }
    }

    @ViewBuilder private var page: some View {
        switch state.page {
        case .stats:
            statsPage
        case .history:
            HistoryPage(store: sessions, state: state)
        case .thread(let id):
            ThreadPage(store: sessions, sessionID: id)
        case .settings:
            SettingsPage(settings: settings, sessions: sessions, usage: usage)
        case .pomodoro:
            PomodoroPage(store: pomodoro)
        }
    }

    private var statsPage: some View {
        let pairs = usage.quotaPairs
        let agGroups = usage.antigravityGroups
        return VStack(alignment: .leading, spacing: ExpandedLayout.spacing) {
            StatsRow(stats: local.stats).reveal(appeared, 1)

            VStack(spacing: 4) {
                MinimalChart(stats: local.stats, metric: state.metric, state: state)
                ChartNote(stats: local.stats, metric: $state.metric)
            }
            .reveal(appeared, 2)

            if pairs.isEmpty && agGroups.isEmpty {
                let emptyText = usage.showClaude
                    ? (usage.statusMessage(t) ?? t(.loading))
                    : (usage.showCodex ? t(.codexNoReading) : "No Antigravity reading yet")
                Text(emptyText)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(3)
                    .frame(height: ExpandedLayout.rowHeight, alignment: .leading)
            } else {
                ForEach(Array(pairs.enumerated()), id: \.offset) { index, pair in
                    QuotaPairRow(pair: pair, revealed: appeared, pace: { usage.forecast($0) }, readAt: usage.codexReadAt)
                        .reveal(appeared, 3 + index)
                }
                ForEach(Array(agGroups.enumerated()), id: \.element.id) { index, group in
                    AntigravityGroupRow(group: group, revealed: appeared, readAt: usage.antigravityReading?.readAt)
                        .reveal(appeared, 3 + pairs.count + index)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if !usage.showClaude {
                // Codex / Antigravity only: its plan/name and when its numbers were read.
                if let newest = usage.codexReadings.max(by: { $0.readAt < $1.readAt }) {
                    UpdatedText(date: newest.readAt, plan: ["Codex", CodexLimits.planName(newest.plan)].compactMap { $0 }.joined(separator: " "), retry: nil)
                } else if let readAt = usage.antigravityReading?.readAt {
                    UpdatedText(date: readAt, plan: "Antigravity", retry: nil)
                }
            } else if usage.needsSignIn || usage.isSigningIn {
                // Claude Code's sign-in has ended (it lasts about 30 days): one click, then approve in the browser.
                Button {
                    Task { await usage.signIn() }
                } label: {
                    Label(usage.isSigningIn ? "Waiting for you in the browser…" : "Claude Code is signed out — Sign in",
                          systemImage: "person.crop.circle.badge.exclamationmark")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .disabled(usage.isSigningIn)
            } else if let days = usage.signInDaysLeft {
                // Heads-up while everything still works: renew at a moment that suits you.
                Button {
                    Task { await usage.signIn() }
                } label: {
                    Label(days == 0 ? "Sign-in ends today — Renew" : "Sign-in ends in \(days) day\(days == 1 ? "" : "s") — Renew",
                          systemImage: "clock.badge.exclamationmark")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange.opacity(0.9))
            } else if usage.passAccountIssue != nil, usage.signInDaysLeft == nil {
                // The safety net is for another account (or unverified): one click to make a new one.
                Button {
                    Task { await usage.setUpYearPass() }
                } label: {
                    Label(usage.isCreatingPass ? "Approve the year pass in your browser…" : "Year pass is for another account — Renew",
                          systemImage: "person.crop.circle.badge.questionmark")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange.opacity(0.9))
                .disabled(usage.isCreatingPass)
            } else if let days = usage.passDaysLeft {
                Button {
                    Task { await usage.setUpYearPass() }
                } label: {
                    Label(days == 0 ? "Year pass ends today — Renew" : "Year pass ends in \(days) day\(days == 1 ? "" : "s") — Renew",
                          systemImage: "clock.badge.exclamationmark")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange.opacity(0.9))
                .disabled(usage.isCreatingPass)
            } else if let snapshot = usage.snapshot, usage.isRateLimited {
                // Pas une alerte : les dernières valeurs restent affichées, le rafraîchissement est juste en pause.
                let when = usage.retryAt.map(t.time) ?? t(.retrySoon)
                Label {
                    UpdatedText(date: snapshot.fetchedAt, plan: nil, retry: when)
                } icon: {
                    Image(systemName: "clock")
                }
                .foregroundStyle(.white.opacity(0.6))
            } else if usage.snapshot != nil, let error = usage.error {
                Label(error.message(t), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if let fetched = usage.snapshot?.fetchedAt {
                UpdatedText(date: fetched, plan: usage.snapshot?.plan, retry: nil)
            }
            Spacer()
            if let manifest = AppUpdater.shared.pendingManifest {
                Button {
                    Task { await AppUpdater.shared.installPending() }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("v\(manifest.version)")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(UsageLevel.calm.color)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Install Ditto v\(manifest.version)")
            }
            // Pomodoro timer toggle right beside Extra Brightness.
            let pomodoroTint: Color = {
                if state.page == .pomodoro { return .white }
                if pomodoro.isActive { return PomodoroColors.tint(for: pomodoro.phase, isPaused: pomodoro.isPaused) }
                return .white.opacity(0.45)
            }()
            Button {
                withAnimation(.snappy(duration: 0.3)) { state.page = state.page == .pomodoro ? .stats : .pomodoro }
            } label: {
                TomatoIcon(color: pomodoroTint)
                    .frame(width: 11, height: 11)
                    .frame(width: 20, height: 18)
                    .overlay(alignment: .topTrailing) {
                        if pomodoro.isActive && state.page != .pomodoro {
                            Circle()
                                .fill(PomodoroColors.tint(for: pomodoro.phase, isPaused: pomodoro.isPaused))
                                .frame(width: 4, height: 4)
                                .offset(x: -2, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Pomodoro")
            // Extra brightness on the XDR display, on or off (strength in Settings).
            let boost = ExtraBrightness.shared
            if boost.supported || boost.enabled {
                Button {
                    boost.setEnabled(!boost.enabled)
                } label: {
                    Image(systemName: boost.enabled ? "sun.max.fill" : "sun.max")
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(boost.enabled ? AnyShapeStyle(ExtraBrightness.tint) : AnyShapeStyle(.white.opacity(0.45)))
                        .frame(width: 20, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t(.brightnessToggle))
            }
            // Ping guard: AWDL (AirDrop / AirPlay radio) off while cloud gaming.
            let guardian = AWDLGuard.shared
            if guardian.supported || guardian.enabled {
                Button {
                    guardian.setEnabled(!guardian.enabled)
                } label: {
                    Image(systemName: guardian.enabled ? "gamecontroller.fill" : "gamecontroller")
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(guardian.enabled ? AnyShapeStyle(AWDLGuard.tint) : AnyShapeStyle(.white.opacity(0.45)))
                        .frame(width: 20, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(guardian.installing ? 0.4 : 1)
                .disabled(guardian.installing)
                .help(t(.awdlToggle))
            }
            Button {
                sessions.setMuted(sessions.soundEnabled)
            } label: {
                Image(systemName: sessions.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t(.soundHelp))
            Button(t(.quit)) { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.45))
        .lineLimit(1)
        .frame(height: ExpandedLayout.footerHeight)
    }
}

// MARK: - Hero : Clawd, besoin de l'agent, boutons

private struct HeroView: View {
    let sessions: SessionStore
    @State private var poke = Poke()
    let glow: Double
    /// false tant que le popup est préchauffé mais invisible : Clawd ne joue aucune scène (chaque scène redessine la fenêtre).
    let active: Bool
    @Environment(\.t) private var t
    @Environment(\.avatarCharacter) private var character
    @Environment(\.openSession) private var open

    /// Taille de l'avatar dans le popup (×2) : 32 × 32 pt.
    private var avatarWidth: CGFloat { AvatarView.units * 2 }
    private var avatarHeight: CGFloat { AvatarView.units * 2 }

    var body: some View {
        let need = sessions.headline
        // No card behind the mascot: it stands on the panel's own background, like the stats below.
        ZStack {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ZStack(alignment: .bottomLeading) {
                    AvatarView(scale: 2, mood: AvatarMood(need, tool: sessions.headlineTool, verdict: sessions.headlineVerdict), greets: true, active: active, poke: poke,
                               cues: MascotCues(lateNight: MascotCues.isLateNight()))
                        .contentShape(Rectangle())
                        .onTapGesture { poke = Poke(count: poke.count + 1, reaction: sessions.poke(speak: false)) }
                    StatusBadge(state: need, scale: 2, source: sessions.headlineSource)
                        .offset(x: avatarWidth - 12, y: 4 - avatarHeight)
                }
                .frame(width: avatarWidth + 24, height: avatarHeight, alignment: .bottomLeading)
                statusText(need)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity) // full width, so the mascot and its line stay centred
        .frame(height: ExpandedLayout.heroHeight)
    }

    private func statusText(_ need: AgentState) -> some View {
        let session = sessions.headlineSession
        let source = session?.source ?? .claude
        let title = session.flatMap { $0.title.isEmpty ? nil : $0.title } ?? source.name
        let text: String
        let color: Color
        switch need {
        case .idle:
            (text, color) = (t(.statusNone), .white.opacity(0.4))
        case .working:
            let working: L10n = switch source {
            case .claude: .statusWorking
            case .codex: .statusWorkingCodex
            case .antigravity: .statusWorkingAntigravity
            }
            (text, color) = (t(working, title), .white.opacity(0.65))
        case .waitingReply:
            // "Done, but…": what went wrong, in amber ("Fix bar · Tests failed · swift test").
            if let trouble = sessions.headlineVerdict?.trouble {
                (text, color) = ("\(title) · \(trouble)", UsageLevel.warning.color)
            } else {
                (text, color) = (t(.statusWaiting, title), .white.opacity(0.85))
            }
        case .needsApproval:
            (text, color) = (
                (source != .claude ? nil : session?.pendingTool).map { t(.statusApprovalTool, $0) } ?? t(.statusApprovalAction, title),
                Color(red: 1.0, green: 0.65, blue: 0.30)
            )
        }
        let target = need == .idle ? nil : session.flatMap { SessionOpener.canOpen($0) ? $0 : nil }
        return HStack(spacing: 4) {
            Text(text).lineLimit(1)
            if target != nil { Image(systemName: "arrow.up.forward").font(.system(size: 8.5, weight: .bold)).opacity(0.7) }
        }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .contentShape(Rectangle())
            .onTapGesture { if let target { open(target) } }
            .help(target == nil ? "" : t(.openHelp))
            .padding(.horizontal, 14)
            .animation(.easeOut(duration: 0.25), value: text)
    }
}

/// "Pro · mis à jour il y a 3 min" / "dernières valeurs : … · réessai 20:02". Rafraîchi toutes les 30 s seulement.
private struct UpdatedText: View {
    let date: Date
    let plan: String?
    let retry: String?
    @Environment(\.t) private var t

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let age = AgeText.phrase(from: date, to: context.date, t: t)
            if let retry {
                Text(t(.rateLimitFooter, age, retry))
            } else if let plan {
                Text(t(.planUpdatedFmt, plan.capitalized, age))
            } else {
                Text(t(.updatedFmt, age))
            }
        }
    }
}

// MARK: - Barre d'outils dans la bande du notch

private struct TopBand: View {
    let usage: UsageModel
    let local: LocalUsageStore
    let sessions: SessionStore
    @Bindable var state: NotchState
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 0) {
            historyButton
            // On laisse libre la zone de l'encoche matérielle.
            Spacer(minLength: state.geometry.notchSize.width + 24)
            HStack(spacing: 2) {
                iconButton("gearshape") {
                    withAnimation(.snappy(duration: 0.3)) { state.page = state.page == .settings ? .stats : .settings }
                }
                iconButton("arrow.clockwise") {
                    Task { await usage.refresh(force: true) }
                    Task { await usage.refreshAntigravity(force: true) }
                    Task { await local.refresh() }
                }
                .rotationEffect(.degrees(usage.isRefreshing ? 360 : 0))
                .animation(
                    usage.isRefreshing ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                    value: usage.isRefreshing
                )
                .disabled(usage.isRefreshing)
                iconButton("chevron.up") { state.setExpanded(false) }
            }
        }
        .padding(.horizontal, 30)
        .frame(width: NotchGeometry.expandedWidth, height: state.geometry.notchSize.height)
    }

    private var historyButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.3)) { state.page = backTarget ?? .history }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: backTarget == nil ? "clock.arrow.circlepath" : "chevron.left")
                Text(backTarget == nil ? t(.history) : t(.back))
                if backTarget == nil, sessions.attentionCount > 0 {
                    Circle().fill(Color(red: 1.0, green: 0.60, blue: 0.22)).frame(width: 6, height: 6)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(.white.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Où mène "Retour" (nil = on est sur la page stats, le bouton ouvre l'historique).
    private var backTarget: PopupPage? {
        switch state.page {
        case .stats: nil
        case .history, .settings, .pomodoro: .stats
        case .thread: .history
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}


// MARK: - Forme animée unique

/// Rectangle "notch" dont la taille est interpolée entre la pastille (`progress` 0) et le popup (`progress` 1), avec un
/// léger grossissement au survol (`hover`). Il se centre en haut du cadre fourni. `progress` peut dépasser 1 (rebond du
/// ressort). Tout ce qui doit épouser la forme (fond, masque, verre, halo) utilise CETTE forme : aucun cadre SwiftUI
/// à interpoler, donc aucune divergence possible entre le fond et son découpage.
struct MorphShape: Shape {
    var progress: Double
    var hover: Double
    /// 0 = bord soudé à l'encoche nue · 1 = bord de la pastille repliée. Indépendants (gauche/droite) pour que
    /// Clawd puisse étendre un côté avant l'autre à la naissance. Uniquement animés une fois, au lancement de
    /// l'app : ensuite toujours à 1 tous les deux.
    var leftBirth: Double
    var rightBirth: Double
    let collapsed: CGSize
    let hoverGrow: CGSize
    let popup: CGSize
    let notchWidth: CGFloat
    /// Wing widths as drawn (the mascot's side is shorter: `NotchGeometry.wings`).
    let wings: (left: CGFloat, right: CGFloat)

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { .init(.init(progress, hover), .init(leftBirth, rightBirth)) }
        set {
            progress = newValue.first.first; hover = newValue.first.second
            leftBirth = newValue.second.first; rightBirth = newValue.second.second
        }
    }

    /// Rectangle courant de la forme (centré en haut de `rect`) et ses deux rayons d'arrondi.
    func geometry(in rect: CGRect) -> (frame: CGRect, top: CGFloat, bottom: CGFloat) {
        let p = min(max(progress, -0.03), 1.15)
        let h = min(max(hover, 0), 1)
        // Pas de plafond sur lb/rb : le ressort de fin de naissance dépasse légèrement 1.
        let lb = max(leftBirth, 0)
        let rb = max(rightBirth, 0)
        // Bords de la naissance (asymétriques tant que lb ≠ rb, et toujours d'un côté : l'aile de la mascotte est
        // plus courte) ; leur centre sert de pivot au survol, puis glisse vers le centre de l'écran avec le popup.
        let leftEdge = rect.midX - notchWidth / 2 - wings.left * lb
        let rightEdge = rect.midX + notchWidth / 2 + wings.right * rb
        let birthWidth = rightEdge - leftEdge
        let birthCenter = (leftEdge + rightEdge) / 2

        let base = CGSize(width: birthWidth + hoverGrow.width * h, height: collapsed.height + hoverGrow.height * h)
        let width = base.width + (popup.width - base.width) * p
        let height = base.height + (popup.height - base.height) * p
        let center = birthCenter + (rect.midX - birthCenter) * min(max(p, 0), 1) // popup: centred under the notch
        let frame = CGRect(x: center - width / 2, y: rect.minY, width: width, height: height)

        // Arrondis : ceux du survol ne s'appliquent que si la pastille grossit réellement.
        let grows = hoverGrow != .zero
        let restTop = 6 + (grows ? 4 * h : 0)
        let restBottom = 12 + (grows ? 5 * h : 0)
        return (frame, restTop + (22 - restTop) * p, restBottom + (32 - restBottom) * p)
    }

    func path(in rect: CGRect) -> Path {
        let (frame, top, bottom) = geometry(in: rect)
        return NotchShape(topRadius: top, bottomRadius: bottom).path(in: frame)
    }
}

#if DEBUG
extension NotchRootView {
    /// Builds `content` with the birth frozen at `frame` (its @State reads `frozenBirth` when created).
    static func frozen<V: View>(_ frame: BirthFrame, @ViewBuilder _ content: () -> V) -> V {
        frozenBirth = frame
        return content()
    }
}
#endif

extension TurnVerdict {
    /// The SF Symbol for a bad finish: a hand when an action was refused, a cross otherwise.
    var symbol: String {
        if case .blocked = self { "hand.raised.fill" } else { "xmark.octagon.fill" }
    }
}

import SwiftUI

/// The pop-culture mascots (HAL 9000, WALL-E, R2-D2, Pac-Man, Marvin, the soot sprites): one behaviour engine, one
/// drawing per character (`MascotFigures.swift`). Same 16 × 16 grid and same rules as Clawd (`ClawdView`): what they
/// do follows the agent's state, they doze off after a quiet while, and each has a signature move (`special`).
/// Continuous motion (HAL's pulse, Pac-Man's chomping, R2's dome…) runs at 15 fps, only while something is going on.
struct MascotView: View {
    let character: AvatarCharacter
    let scale: CGFloat
    var mood: AvatarMood = .idle
    var greets = false
    var active = true
    var nudge = 0
    var poke = Poke()
    /// Goes up on each approval reminder: the insist move again, bigger (`remindAgain`).
    var remind = 0
    /// What goes on around it (walking, the pointer, a bubble, the hour): see `MascotCues`.
    var cues = MascotCues()

    /// Where the pose is going: the target of the latest change (`set`).
    @State private var pose: MascotPose
    /// A pose change under way, played on the mascot's own clock at `PoseCurve.fps` (`PoseMotion`).
    @State private var motion: PoseMotion<MascotPose>?
    /// Since when the figure's own motion has been running (`live`): its clock starts from 0 each time, where the still
    /// frame stands, so it sets off without a jump — and the same frames come round again (`MascotFrames`).
    @State private var liveSince: Date?
    @Environment(\.displayScale) private var displayScale
    @State private var asleep = false
    @State private var quietSince = Date()
    /// The ambient motion (chomping, dome, pulse…) plays in bursts while working, like Clawd's gestures: a second or
    /// two of motion, then a pause. Nonstop motion cost about twice as much CPU.
    @State private var moving = false
    /// The meltdown is playing (`meltdown()`): the behaviour loop leaves the pose to it.
    @State private var melting = false
    @State private var meltdownTask: Task<Void, Never>?
    /// Walking along the pill (`cues.walking`): the stride loop runs, and the figure's own stride (legs, wheels…).
    @State private var striding = false
    @State private var strideHeading: CGFloat = 0
    /// The figure's own motion has run past the frames the cache keeps (`MascotFrames.span`): on the layer, it is drawn
    /// live from there until it stops (as it was before the layer).
    @State private var pastSpan = false
    /// The form its last shape-changing signature took (`transform`), so the next one is another.
    @State private var lastForm = 0
    @Environment(\.mascotSulking) private var sulking
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The notch's mascot: its frames play on its own layer (`MascotReelView`).
    @Environment(\.mascotOnLayer) private var onLayer

    init(character: AvatarCharacter, scale: CGFloat, mood: AvatarMood = .idle, greets: Bool = false, active: Bool = true, nudge: Int = 0, poke: Poke = Poke(), remind: Int = 0, cues: MascotCues = MascotCues()) {
        self.character = character
        self.scale = scale
        self.mood = mood
        self.greets = greets
        self.active = active
        self.nudge = nudge
        self.poke = poke
        self.remind = remind
        self.cues = cues
        _pose = State(initialValue: MascotPose.rest(mood))
    }

    private var activity: AvatarActivity? {
        if case .working(let activity) = mood { return activity }
        return nil
    }

    /// Whether anything moves on its own right now (the figure's clock runs; otherwise its frame is frozen).
    private var live: Bool {
        guard active, !reduceMotion else { return false }
        if striding { return true }
        switch mood {
        case .working, .attention: return moving
        case .pushing: return true
        // Not while asleep: the sleeping pose doesn't move (only the "z"s do, and they have their own clock). A shape
        // change (`style.forms`) is pose steps only: held for seconds, it would otherwise be a picture per clock frame.
        case .idle, .waiting, .worried: return pose.happy > 0.5 || (pose.special > 0.01 && style.forms == 0)
        }
    }

    /// On its own layer now: the notch's mascot, frames from the cache (not while its eyes follow the pointer — every
    /// frame new — nor past the frames the cache keeps; not in `--snapshot` captures, which can't draw a layer).
    private var playsOnLayer: Bool {
        onLayer && MascotReel.enabled && cues.gaze == nil && !pastSpan
    }

    var body: some View {
        let live = live
        // On the layer: Core Animation plays the frames from now on (`MascotReel`); SwiftUI only hears of a change of pose.
        // Otherwise one timeline, ticking only while something moves: the figure's own motion at `fps`, a pose change at
        // `PoseCurve.fps`. A plain timer at the frame rate: an `.animation` timeline wakes on every display refresh (up to
        // 120 Hz) just to check whether a frame is due, which cost more than drawing the frames.
        Group {
            if playsOnLayer {
                let _ = Probe.count("view.reel")
                MascotReelView(reel: reel(live: live))
                    .frame(width: 24 * scale, height: 24 * scale)
                    .padding(-4 * scale)
            } else if Self.displayLinked {
                TimelineView(.animation(minimumInterval: 1 / (motion != nil ? PoseCurve.fps : Self.fps), paused: !live && motion == nil)) { context in
                    frame(at: context.date, live: live)
                }
            } else {
                TimelineView(MascotTicks(fps: motion != nil ? PoseCurve.fps : live ? Self.fps : 0)) { context in
                    frame(at: context.date, live: live)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if asleep { SleepZs(unit: scale).transition(.opacity) }
        }
        .frame(width: AvatarView.units * scale, height: AvatarView.units * scale)
        .onChange(of: live, initial: true) { _, live in
            liveSince = live ? .now : nil
            pastSpan = false
        }
        // On the layer, the frames stop where the cache does: past that, drawn live (`pastSpan`) until it stops moving.
        .task(id: liveSince) {
            guard onLayer, let since = liveSince else { return }
            try? await Task.sleep(for: .seconds(MascotFrames.span - Date.now.timeIntervalSince(since)))
            if !Task.isCancelled, liveSince == since { pastSpan = true }
        }
        .task(id: TaskKey(mood: mood, active: active, sulky: sulky)) { await run() }
        .onChange(of: nudge) { _, _ in
            guard active, !reduceMotion, !sulky, !melting else { return }
            Task { asleep ? await wake() : await signature() }
        }
        .onChange(of: poke) { _, poke in
            guard active, !reduceMotion else { return }
            switch poke.reaction {
            case .meltdown:
                melting = true
                meltdownTask = Task { await meltdown() }
                return
            case .sulk:
                if !melting { Task { await huff() } }
                return
            case .pleased, .annoyed:
                break
            }
            Task {
                if asleep { return await wake() }
                if poke.reaction == .annoyed { return await bristle() }
                // In character: their signature move, with a hop for those who hop and a grin for the cheerful.
                set(.spring(response: 0.25, dampingFraction: 0.6)) { $0.happy = character == .marvin ? 0.2 : 0.8 }
                if style.hops, character != .marvin { await hop(1.8) }
                await signature()
                set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.happy = MascotPose.rest(mood).happy }
            }
        }
        .onChange(of: remind) { _, _ in
            guard active, !reduceMotion, mood == .attention else { return }
            Task { await remindAgain() }
        }
        // Walked along the pill: it strides (and its figure walks), facing where it goes.
        .onChange(of: cues.walking) { _, walking in
            strideHeading = cues.heading
            striding = walking && active && !reduceMotion && !melting
            if striding { Task { await stride() } }
        }
        .onChange(of: cues.heading) { _, heading in strideHeading = heading }
        // Hovering the pill: its eyes follow the pointer; it leaves, they come back.
        .onChange(of: cues.gaze) { _, gaze in
            guard active, !reduceMotion, !asleep, !melting, !striding, !sulky else { return } // sulking: it ignores you
            if let gaze {
                set(.easeOut(duration: 0.18)) { $0.look = CGSize(width: gaze.width * 0.8, height: gaze.height * 0.6) }
            } else {
                set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook }
            }
        }
        // A bubble appeared under it: a glance down at it.
        .onChange(of: cues.glance) { _, _ in
            guard active, !reduceMotion, !asleep, !melting, !striding, !sulky, cues.gaze == nil else { return }
            Task {
                set(.spring(response: 0.3, dampingFraction: 0.75)) { $0.look = CGSize(width: cues.outward * -0.2, height: 0.8) }
                await wait(1.2)
                set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook }
            }
        }
    }

    /// Where its eyes rest in the current mood (and sulk).
    private var restLook: CGSize { (sulky ? MascotPose.sulk(character, mood) : MascotPose.rest(mood)).look }

    /// One step after another while `striding`: a bob and a lean into the walk, eyes (and Pac-Man's mouth) ahead.
    private func stride() async {
        var up = true
        while striding, !Task.isCancelled {
            set(.easeInOut(duration: 0.15)) {
                $0.hop = style.hops ? (up ? 0.6 : 0) : (up ? 0.25 : 0)
                $0.tilt = Double(strideHeading) * (up ? 4 : 1)
                $0.look = CGSize(width: strideHeading * 0.75, height: 0)
            }
            up.toggle()
            await wait(0.15)
        }
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.hop = 0; $0.tilt = MascotPose.rest(mood).tilt; $0.look = restLook }
    }

    private struct TaskKey: Hashable {
        let mood: AvatarMood
        let active: Bool
        let sulky: Bool
    }

    /// Sulking after a meltdown (`\.mascotSulking`), except while a session needs you: that always shows.
    private var sulky: Bool { sulking && mood != .attention && mood != .pushing }

    private var style: MascotStyle { MascotStyle(character) }

    /// The figure at `date`: the pose (mid-change, where the change has got to), and its own motion only while `live`
    /// (otherwise a still frame: no time-based motion shows outside work/alerts/joy).
    @ViewBuilder
    private func frame(at date: Date, live: Bool) -> some View {
        let _ = Probe.count("view.mascot")
        // The figure's clock and the pose change are both read on whole frames (1/fps steps from where they began),
        // so a frame that came before (the same burst, the same blink) is the very same picture.
        let clock = live ? MascotFrames.step(date.timeIntervalSince(liveSince ?? date), fps: Self.fps) : 0
        let scene = reel(live: live).scene(pose: shown(at: date), clock: clock)
        // Past the first seconds of nonstop motion (a long walk, the birth) frames no longer come round again, nor while
        // its eyes follow the pointer (every frame new: rendering them would only push out the ones that do): drawn live.
        if MascotFrames.enabled, clock < MascotFrames.span, cues.gaze == nil, let image = MascotFrames.shared.image(character: character, scene: scene, scale: displayScale) {
            Image(decorative: image, scale: displayScale)
                .frame(width: 24 * scale, height: 24 * scale)
                .padding(-4 * scale)
        } else {
            MascotFigure(character: character, scene: scene)
                // One GPU-rendered layer instead of a dozen Core Animation layers updated separately each frame. The
                // margin keeps hops, sparkles and ghosts from being clipped by the layer's edge.
                .padding(4 * scale)
                .flattened()
                .padding(-4 * scale)
        }
    }

    /// Everything a frame is drawn from, for any moment from now on: what the layer plays (`MascotReelView`), and what
    /// `frame(at:)` builds its scene with.
    private func reel(live: Bool) -> MascotReel {
        MascotReel(character: character, activity: activity, attention: mood == .attention, walking: striding, unit: scale,
                   scale: displayScale, pose: pose, motion: motion, liveSince: live ? liveSince : nil)
    }

    /// Debug builds: CLAWDIO_DISPLAYLINK=1 uses the old display-linked timeline, to measure the difference.
    private static let displayLinked: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["CLAWDIO_DISPLAYLINK"] != nil
        #else
        return false
        #endif
    }()

    /// The pose drawn at `date`: where a change under way has got to, read on whole frames from its start (so the same
    /// change from the same pose goes through the very same in-betweens: `MascotFrames`).
    private func shown(at date: Date) -> MascotPose {
        guard let motion else { return pose }
        return motion.pose(at: motion.start + MascotFrames.step(date.timeIntervalSince(motion.start), fps: PoseCurve.fps))
    }

    /// Frame rate of the ambient motion (debug builds: CLAWDIO_FPS to measure others).
    static let fps: Double = {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["CLAWDIO_FPS"].flatMap(Double.init) { return value }
        #endif
        return 15
    }()

    // MARK: Behaviour

    private func run() async {
        let rest = sulky ? MascotPose.sulk(character, mood) : MascotPose.rest(mood)
        moving = false
        withAnimation(.easeOut(duration: 0.2)) { asleep = false }
        quietSince = .now
        guard active, !reduceMotion else {
            motion = nil
            pose = rest
            return
        }
        // Sulking: he holds the sulk and nothing else plays (no gestures, no timeline) until it's over. A meltdown
        // still playing ends in it by itself.
        if sulky {
            if !melting { set(.spring(response: 0.5, dampingFraction: 0.8)) { $0 = rest } }
            return
        }
        // The sulk is over, or a session needs you: a meltdown still playing stops here.
        if melting {
            meltdownTask?.cancel()
            melting = false
        }
        set(.spring(response: 0.4, dampingFraction: 0.55)) { $0 = rest }
        await wait(0.4)
        if greets {
            // The panel opened: it looks up at it, then does its thing.
            set(.spring(response: 0.35, dampingFraction: 0.75)) { $0.look = CGSize(width: 0, height: -0.9) }
            await wait(0.7)
            set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = rest.look }
            await wait(0.2)
            await signature()
        }
        var round = 0
        while !Task.isCancelled {
            round += 1
            switch mood {
            case .pushing:
                set(.easeInOut(duration: 0.08)) { $0.shake = 0.35; $0.squash = 0.05 }
                await wait(0.08)
                set(.easeInOut(duration: 0.08)) { $0.shake = -0.35; $0.squash = 0 }
                await wait(0.08)
            case .waiting:
                if round == 1 {
                    await wait(0.2...0.4)
                    await celebrate()
                    await wait(3...4)
                } else {
                    if round.isMultiple(of: 2) { await signature() } else { await idleGesture() }
                    await wait(5...8)
                }
            case .worried:
                // Done, but it went badly: a slump instead of the celebration, then the odd blink until it's seen.
                if round == 1 {
                    await wait(0.2...0.4)
                    await slump()
                    await facepalm()
                    await wait(3...4)
                } else {
                    if round % 3 == 0 { await facepalm() } else { await blink() }
                    await wait(4...7)
                }
            case .attention:
                moving = true
                if style.hops { await hop(1.4); await hop(1.4) } else { await signature() }
                await wait(1.2...1.6)
                moving = false
                await wait(round <= 2 ? 1.2...1.8 : 3...5)
            case .working where Probe.isOff("gestures"):
                // Measuring (`Probe`): the tool's motion nonstop, nothing else — a steady 15 frames a second.
                moving = true
                await wait(5)
            case .working where Probe.isOff("script"):
                // Measuring (`Probe`): the same gestures over and over, no ambient motion.
                await hop(1.6); await wait(1)
                await blink(); await wait(1)
                await signature(); await wait(1)
                await lookAround(); await wait(1)
                await wiggle(); await wait(1)
            case .working:
                // A burst of the tool's motion (timeline), then a still pause; now and then a blink or the signature.
                moving = !Probe.isOff("ambient")
                await wait(1.2...1.8)
                moving = false
                await wait(1.5...2.5)
                if Int.random(in: 0..<3) == 0 { await blink() } else if Int.random(in: 0..<5) == 0 { await signature() }
            case .idle:
                if asleep {
                    await wait(5)
                } else if Date.now.timeIntervalSince(quietSince) > sleepAfter {
                    await fallAsleep()
                } else {
                    await wait(4...9)
                    if !Task.isCancelled, !striding { await idleGesture() }
                }
            }
        }
    }

    /// Late at night it dozes off sooner.
    private var sleepAfter: Double { cues.lateNight ? AvatarTiming.sleepAfter / 2.5 : AvatarTiming.sleepAfter }

    private func idleGesture() async {
        let drowsy = cues.lateNight || Date.now.timeIntervalSince(quietSince) > sleepAfter / 2
        let gestures: [(weight: Double, play: () async -> Void)] = [
            (30, blink),
            (22, lookAround),
            (style.signatureWeight * (drowsy ? 0.6 : 1), signature),
            (style.hops ? (drowsy ? 1 : 6) : 0, { await hop(1.6) }),
            (drowsy ? 2 : 6, wiggle),
            (drowsy ? 6 : 12, lean),
            (cues.lateNight ? 16 : 0, yawn),
        ]
        var roll = Double.random(in: 0..<gestures.reduce(0) { $0 + $1.weight })
        for gesture in gestures {
            roll -= gesture.weight
            if roll < 0 { return await gesture.play() }
        }
    }

    private func blink() async {
        // Late at night the lids stay down a beat longer.
        set(.easeIn(duration: cues.lateNight ? 0.16 : 0.07)) { $0.eyeOpen = 0.06 }
        await wait(cues.lateNight ? 0.35 : 0.09)
        set(.easeOut(duration: cues.lateNight ? 0.3 : 0.12)) { $0.eyeOpen = 1 }
        await wait(0.12)
    }

    /// Leans on the pill's outer edge for a while, half-lidded, then stands up straight again.
    private func lean() async {
        let out = Double(cues.outward)
        set(.spring(response: 0.6, dampingFraction: 0.8)) { $0.tilt = 8 * out; $0.shake = 0.7 * cues.outward; $0.eyeOpen = 0.7 }
        await wait(2.5...4.5)
        if Bool.random() { await blink() }
        set(.spring(response: 0.5, dampingFraction: 0.75)) { $0.tilt = MascotPose.rest(mood).tilt; $0.shake = 0; $0.eyeOpen = 1 }
        await wait(0.4)
    }

    /// Late at night: a big yawn — stretched tall, head back, eyes shut, then a little shiver back down.
    private func yawn() async {
        set(.easeInOut(duration: 0.6)) { $0.squash = -0.08; $0.tilt = -3; $0.eyeOpen = 0.08; $0.sleepy = 0.35 }
        await wait(1.2)
        set(.spring(response: 0.45, dampingFraction: 0.6)) { $0.squash = 0.04; $0.tilt = MascotPose.rest(mood).tilt; $0.eyeOpen = 1; $0.sleepy = 0 }
        await wait(0.35)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.squash = 0 }
    }

    /// A bad finish: its own facepalm (`facepalm`, drawn by each figure), a slow shake, and back.
    private func facepalm() async {
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.facepalm = 1 }
        await wait(0.4)
        for angle in [-4.0, 3, -3, -2] {
            set(.easeInOut(duration: 0.28)) { $0.tilt = angle }
            await wait(0.28)
        }
        await wait(0.5)
        set(.spring(response: 0.45, dampingFraction: 0.75)) { $0.facepalm = 0; $0.tilt = MascotPose.rest(mood).tilt }
        await wait(0.4)
    }

    private func lookAround() async {
        let ease = PoseCurve.spring(response: 0.35, dampingFraction: 0.8)
        set(ease) { $0.look = CGSize(width: -0.7, height: 0) }
        await wait(0.9)
        set(ease) { $0.look = CGSize(width: 0.7, height: -0.1) }
        await wait(0.9)
        set(ease) { $0.look = MascotPose.rest(mood).look }
        await wait(0.3)
    }

    private func wiggle() async {
        for angle in [6.0, -5, 3, -1.5, 0] {
            set(.easeInOut(duration: 0.14)) { $0.tilt = angle }
            await wait(0.14)
        }
    }

    private func hop(_ height: CGFloat) async {
        set(.easeOut(duration: 0.09)) { $0.squash = 0.1 }
        await wait(0.09)
        set(.easeOut(duration: 0.17)) { $0.hop = height; $0.squash = -0.06 }
        await wait(0.17)
        set(.easeIn(duration: 0.15)) { $0.hop = 0; $0.squash = 0 }
        await wait(0.15)
        set(.spring(response: 0.25, dampingFraction: 0.45)) { $0.squash = 0.08 }
        await wait(0.06)
        set(.spring(response: 0.3, dampingFraction: 0.5)) { $0.squash = 0 }
        await wait(0.2)
    }

    /// The character's own move (HAL flares, R2 spins his dome, Pac-Man chomps, Marvin sighs…): `special` 0 → 1 → 0.
    private func signature() async {
        if style.forms > 0 { return await transform() }
        set(.easeInOut(duration: style.signatureDuration * 0.45)) { $0.special = 1 }
        await wait(style.signatureDuration * 0.55)
        set(.easeInOut(duration: style.signatureDuration * 0.45)) { $0.special = 0 }
        await wait(style.signatureDuration * 0.45)
    }

    /// A signature that turns it into something for a while (`MascotStyle.forms`: Ditto's Transform, the Grok Bot's
    /// shapes, Jolly's outfits): another form than last time (`MascotPose.form`), held `formHold` s, then back.
    private func transform() async {
        // Already on the way (a click on top of an idle one): it keeps the form it is taking.
        if pose.special < 0.05 {
            var next = 1
            if style.forms > 1 {
                repeat { next = Int.random(in: 1...style.forms) } while next == lastForm
            }
            lastForm = next
        }
        let change = style.signatureDuration * 0.45
        set(.easeInOut(duration: change)) { $0.special = 1; $0.form = lastForm }
        await wait(change + style.formHold)
        set(.easeInOut(duration: change)) { $0.special = 0 }
        await wait(change)
    }

    /// A request left unanswered for minutes (`remind`): the ambient alarm plays (R2's light, HAL's flicker…) while
    /// the signature move comes between two hops; HAL, bolted to the wall, flares twice.
    private func remindAgain() async {
        moving = true
        if style.hops {
            await hop(2)
            await signature()
            await hop(2)
        } else {
            await signature()
            await signature()
        }
        moving = false
    }

    /// Clicked once too often: alarmed and cross (HAL glares, R2 rocks, the sprites scatter…).
    private func bristle() async {
        set(.spring(response: 0.2, dampingFraction: 0.6)) { $0.alert = 1; $0.special = character == .soot ? 1 : $0.special }
        for _ in 0..<3 {
            set(.easeInOut(duration: 0.06)) { $0.shake = 0.4 }
            await wait(0.06)
            set(.easeInOut(duration: 0.06)) { $0.shake = -0.4 }
            await wait(0.06)
        }
        set(.easeOut(duration: 0.1)) { $0.shake = 0 }
        await wait(0.7)
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.alert = MascotPose.rest(mood).alert; $0.special = 0 }
    }

    private func celebrate() async {
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.happy = 1 }
        set(.easeOut(duration: 0.4)) { $0.sparkle = 1 }
        if style.hops { await hop(2.2) } else { await wait(0.5) }
        await signature()
        set(.easeIn(duration: 0.5)) { $0.sparkle = 0 }
        await wait(0.8)
        set(.spring(response: 0.4, dampingFraction: 0.7)) { $0 = MascotPose.rest(mood) }
        await wait(0.3)
    }

    /// Done, but it went badly: a dip and a slow shake, ending in the worried rest pose (dimmer, heavier lids, looking
    /// down). Marvin adds his long sigh: failure is his element.
    private func slump() async {
        let rest = MascotPose.rest(mood)
        set(.easeOut(duration: 0.12)) { $0.squash = 0.12 }
        await wait(0.12)
        set(.spring(response: 0.5, dampingFraction: 0.65)) { $0 = rest; $0.squash = 0.05 }
        await wait(0.45)
        for angle in [-6.0, 4, -5, rest.tilt] {
            set(.easeInOut(duration: 0.24)) { $0.tilt = angle }
            await wait(0.24)
        }
        set(.spring(response: 0.45, dampingFraction: 0.7)) { $0.squash = 0 }
        if character == .marvin { await signature() } else { await wait(0.4) }
    }

    private func fallAsleep() async {
        set(.easeInOut(duration: 1.4)) { $0.sleepy = 0.5; $0.eyeOpen = 0.5 }
        await wait(1.5)
        set(.easeInOut(duration: 0.9)) { $0.sleepy = 1; $0.eyeOpen = 1 }
        withAnimation(.easeIn(duration: 0.6)) { asleep = true }
        await wait(0.9)
    }

    private func wake() async {
        withAnimation(.easeOut(duration: 0.2)) { asleep = false }
        quietSince = .now
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0 = MascotPose.rest(mood); $0.alert = 0.8 }
        if style.hops { await hop(1.8) } else { await wait(0.5) }
        set(.spring(response: 0.4, dampingFraction: 0.7)) { $0.alert = MascotPose.rest(mood).alert }
    }

    // MARK: Meltdown

    /// Ten clicks within 10 s: the character's own collapse, then the sulk (`MascotPose.sulk`) until `\.mascotSulking`
    /// lets go. Pose steps only, no timeline: each figure reads `collapse` (and Pac-Man `ready`) its own way.
    private func meltdown() async {
        moving = false
        set(.easeOut(duration: 0.15)) { $0 = MascotPose.rest(mood) }
        await wait(0.15)
        switch character {
        case .pacMan:
            // The arcade death: a frozen beat, mouth turned up, folding away to nothing; "READY!", and he's back.
            await wait(0.3)
            set(.easeInOut(duration: 0.2)) { $0.collapse = 0.2 }
            await wait(0.3)
            set(.easeIn(duration: 1.2)) { $0.collapse = 1 }
            await wait(1.6)
            set(.easeOut(duration: 0.15)) { $0.ready = 1 }
            await wait(1.2)
            set(.easeOut(duration: 0.06)) { $0.collapse = 0; $0.ready = 0 }
            await hop(1.8)
        case .hal, .glados:
            // Powers down: the eye fades to black, a long dark beat, then a flicker and it slowly comes back on (GLaDOS
            // sags on her rig meanwhile).
            set(.easeIn(duration: 1.8)) { $0.collapse = 1 }
            await wait(3)
            set(.easeOut(duration: 0.1)) { $0.collapse = 0.7 }
            await wait(0.15)
            set(.easeIn(duration: 0.1)) { $0.collapse = 1 }
            await wait(0.4)
            set(.easeIn(duration: 2.2)) { $0.collapse = 0 }
            await wait(2.2)
        case .wallE:
            // Folds into his cube with a clunk; a while later his eyes peek out, look around, and he unfolds.
            set(.easeIn(duration: 0.15)) { $0.eyeOpen = 0.1 }
            set(.easeIn(duration: 0.45)) { $0.collapse = 1 }
            await wait(0.45)
            await thud()
            await wait(1.5)
            set(.easeOut(duration: 0.4)) { $0.collapse = 0.72; $0.eyeOpen = 1 }
            await wait(0.5)
            await lookAround()
            set(.spring(response: 0.45, dampingFraction: 0.6)) { $0.collapse = 0 }
            await wait(0.5)
        case .r2d2:
            // Shuts down: keels over, lights out; then reboots — the lights sputter back and he rights himself.
            set(.easeIn(duration: 0.4)) { $0.collapse = 1 }
            await wait(0.4)
            await thud()
            await wait(1.6)
            for level in [0.8, 1, 0.65, 0.9] as [CGFloat] {
                set(.easeOut(duration: 0.08)) { $0.collapse = level }
                await wait(0.16)
            }
            set(.spring(response: 0.35, dampingFraction: 0.5)) { $0.collapse = 0 }
            await wait(0.4)
            await hop(1.4)
        case .marvin:
            // The long sigh, then he lies down flat on the floor, stays there, and gets up very slowly.
            set(.easeInOut(duration: 1.4)) { $0.sleepy = 0.6; $0.eyeOpen = 0.6 }
            await wait(1.4)
            set(.easeIn(duration: 0.8)) { $0.collapse = 1; $0.eyeOpen = 0.2 }
            await wait(0.8)
            await thud()
            await wait(2.2)
            set(.easeInOut(duration: 1.8)) { $0.collapse = 0 }
            await wait(1.8)
        case .soot:
            // They scatter off the edges in a puff; a while later they creep back to peek in, then scurry home.
            set(.easeIn(duration: 0.3)) { $0.collapse = 1; $0.alert = 1 }
            await wait(1.5)
            set(.easeOut(duration: 0.9)) { $0.collapse = 0.4; $0.alert = 0 }
            await wait(1.4)
            set(.spring(response: 0.5, dampingFraction: 0.75)) { $0.collapse = 0 }
            await wait(0.6)
        case .clawd, .clippy:
            break // their own views
        default:
            // The newer cast: each figure draws its own collapse along `collapse` (Bender loses his head, C-3PO comes
            // apart, the turret tips over, Max breaks up into static…); the same timing for all of them.
            set(.easeIn(duration: 0.7)) { $0.collapse = 1; $0.eyeOpen = 0.3 }
            await wait(0.7)
            await thud()
            await wait(2.4)
            set(.easeInOut(duration: 1.3)) { $0.collapse = 0; $0.eyeOpen = 1 }
            await wait(1.3)
        }
        melting = false
        set(.spring(response: 0.5, dampingFraction: 0.8)) { $0 = MascotPose.sulk(character, mood) }
    }

    /// Lands with a clunk (meltdown): a short squash.
    private func thud() async {
        set(.easeOut(duration: 0.06)) { $0.squash = 0.07 }
        await wait(0.08)
        set(.spring(response: 0.3, dampingFraction: 0.5)) { $0.squash = 0 }
        await wait(0.15)
    }

    /// Clicked while sulking: a curt little huff, nothing more.
    private func huff() async {
        set(.easeOut(duration: 0.08)) { $0.squash = 0.05; $0.shake = -0.25 }
        await wait(0.1)
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.squash = 0; $0.shake = 0 }
    }

    /// Changes the pose along `curve`, from wherever it is now: played by the timeline at `PoseCurve.fps`.
    @MainActor
    private func set(_ curve: PoseCurve, _ change: (inout MascotPose) -> Void) {
        guard !Task.isCancelled else { return }
        var next = pose
        change(&next)
        guard next != pose else { return }
        let move = PoseMotion(to: next, along: curve, from: motion, rest: pose)
        pose = next
        motion = move
        // Over: the timeline stops (unless the figure's own motion keeps it going).
        Task {
            try? await Task.sleep(for: .seconds(curve.duration))
            if motion?.id == move.id { motion = nil }
        }
    }

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func wait(_ range: ClosedRange<Double>) async {
        await wait(Double.random(in: range))
    }
}

/// How a character carries itself: whether it hops (HAL is bolted to the wall) and how much it shows off.
struct MascotStyle {
    var hops = true
    var signatureWeight: Double = 14
    var signatureDuration: Double = 0.9
    /// Signatures that turn it into something for a while (`transform`): how many forms it picks from
    /// (`MascotPose.form`, 1…forms) and how long it holds one (s). 0: an ordinary move along `special`.
    var forms = 0
    var formHold: Double = 0

    init(_ character: AvatarCharacter) {
        switch character {
        case .hal: hops = false; signatureWeight = 25; signatureDuration = 1.4
        case .marvin: signatureWeight = 30; signatureDuration = 2.2 // the long sigh
        case .r2d2: signatureWeight = 22; signatureDuration = 1.2
        case .pacMan: signatureWeight = 20; signatureDuration = 0.8
        case .soot: signatureWeight = 18; signatureDuration = 1.0
        // Bolted down, hanging, gliding or a screen: they don't hop.
        case .glados: hops = false; signatureWeight = 22; signatureDuration = 1.6   // swings on her rig
        case .turret: hops = false; signatureWeight = 18; signatureDuration = 1.2   // panels open, sweep
        case .maxHeadroom: hops = false; signatureWeight = 26; signatureDuration = 1.0 // the glitch-stutter
        case .dalek: hops = false; signatureWeight = 20; signatureDuration = 1.3    // elevates, dome turns, plunger up
        case .happyMac: hops = false; signatureWeight = 18; signatureDuration = 1.2 // the screen flashes a grin
        case .tars: hops = false; signatureWeight = 14; signatureDuration = 1.6     // the cartwheel (a knock when you're needed)
        case .bender: signatureWeight = 22; signatureDuration = 1.5                 // a swig, then the antenna flash
        case .c3po: hops = false; signatureWeight = 20; signatureDuration = 1.2     // arms flap, flustered (a stiff droid: no hops)
        case .johnny5: signatureWeight = 24; signatureDuration = 1.4                // the disco point, brows up
        case .claptrap: signatureWeight = 26; signatureDuration = 1.4               // spins on his wheel, there and back
        case .mrHandy: signatureWeight = 20; signatureDuration = 1.3                // arms twirl, thruster puff
        case .k9: hops = false; signatureWeight = 22; signatureDuration = 1.2       // ears whirr, tail wags (rolls: no hops)
        case .clarus: signatureWeight = 22; signatureDuration = 1.1                 // "Moof!" — a little leap (caption readable)
        // Shape-changers: the form is held a while (`formHold`), so it reads at notch size.
        case .pokemonDitto: signatureWeight = 24; signatureDuration = 1.0; forms = PokemonDittoFigure.forms.count; formHold = 2.4 // Transform
        case .grok: signatureWeight = 18; signatureDuration = 0.8; forms = GrokFigure.shapes; formHold = 1.6       // morphs into another shape
        case .metaMuse: signatureWeight = 18; signatureDuration = 0.8; forms = MetaMuseFigure.outfits; formHold = 2.2 // a change of outfit
        case .rocky: hops = false; signatureWeight = 22; signatureDuration = 1.4   // "Fist my bump" (a stone doesn't hop; his legs bounce)
        case .quiver: signatureWeight = 24; signatureDuration = 1.8                // collar up, a peek over it
        default: break
        }
    }
}

/// Everything that moves, in grid units and degrees. Characters read what applies to them.
struct MascotPose: MixablePose {
    var hop: CGFloat = 0
    var squash: CGFloat = 0
    var tilt: Double = 0
    var shake: CGFloat = 0
    var look = CGSize.zero
    /// 1 open, ~0 shut (blink).
    var eyeOpen: CGFloat = 1
    /// Needs you: brighter, wider eyes, straighter back.
    var alert: CGFloat = 0
    var happy: CGFloat = 0
    var sleepy: CGFloat = 0
    /// The signature move, 0…1.
    var special: CGFloat = 0
    var sparkle: CGFloat = 0
    /// The meltdown, 0…1, each character's own collapse (Pac-Man's death, HAL powering down, WALL-E's cube…).
    var collapse: CGFloat = 0
    /// Pac-Man's "READY!" after his death, 0…1.
    var ready: CGFloat = 0
    /// A bad finish (`AvatarMood.worried`): the character's own facepalm, 0…1 (a hand to the face, or what passes for
    /// one: HAL dims and looks away, the turret droops, Max glitches, Happy Mac turns into the Sad Mac…).
    var facepalm: CGFloat = 0
    /// What a shape-changing signature turns it into (`MascotStyle.forms`, 1…): the cast member Ditto becomes, the Grok
    /// Bot's shape, Jolly's outfit. Figures read it only while `special` > 0 (the frame cache leaves it out otherwise).
    var form = 0

    /// `a` + (`b` − `a`) × `t`, field by field (`t` beyond 0…1 overshoots, as a spring does); `form`, a whole number, is
    /// the one being taken — or, on the way back to none, the one being left.
    static func mix(_ a: MascotPose, _ b: MascotPose, _ t: Double) -> MascotPose {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        var p = MascotPose()
        p.hop = m(a.hop, b.hop)
        p.squash = m(a.squash, b.squash)
        p.tilt = a.tilt + (b.tilt - a.tilt) * t
        p.shake = m(a.shake, b.shake)
        p.look = CGSize(width: m(a.look.width, b.look.width), height: m(a.look.height, b.look.height))
        p.eyeOpen = m(a.eyeOpen, b.eyeOpen)
        p.alert = m(a.alert, b.alert)
        p.happy = m(a.happy, b.happy)
        p.sleepy = m(a.sleepy, b.sleepy)
        p.special = m(a.special, b.special)
        p.sparkle = m(a.sparkle, b.sparkle)
        p.collapse = m(a.collapse, b.collapse)
        p.ready = m(a.ready, b.ready)
        p.facepalm = m(a.facepalm, b.facepalm)
        p.form = b.special > 0 ? b.form : a.form
        return p
    }

    /// Sulking after a meltdown: turned away (outwards, left) and eyes half shut or closed; no joy, no alarm.
    static func sulk(_ character: AvatarCharacter, _ mood: AvatarMood) -> MascotPose {
        var pose = rest(mood)
        pose.happy = 0
        pose.alert = 0
        pose.look.width = -0.8
        pose.eyeOpen = 0.5
        switch character {
        case .hal: pose.sleepy = 0.45                   // dimmed, narrowed, glancing away
        case .wallE: pose.sleepy = 0.45; pose.tilt = -4 // eyes lowered, hurt
        case .r2d2: pose.look.width = 3.5               // dome turned right round: his eye faces away
        case .pacMan: pose.eyeOpen = 0.2                // his back to you, eye shut
        case .marvin: pose.sleepy = 0.5; pose.tilt = -5
        case .soot: pose.eyeOpen = 0.2; pose.sleepy = 0.4   // huddled, eyes shut
        default: pose.sleepy = 0.3                          // the newer cast: turned away, lids heavy
        }
        return pose
    }

    static func rest(_ mood: AvatarMood) -> MascotPose {
        var pose = MascotPose()
        switch mood {
        case .attention: pose.alert = 1
        case .pushing: pose.alert = 0.5
        case .waiting: pose.happy = 0.3
        case .worried: pose.sleepy = 0.45; pose.look = CGSize(width: 0, height: 0.6); pose.tilt = -4 // Pac-Man's mouth shuts (< 0.15)
        case .working(let activity): if activity == .think { pose.look = CGSize(width: 0, height: -0.5) }
        case .idle: break
        }
        return pose
    }
}

/// One frame of a mascot: its pose, what it's doing, and the clock for continuous motion.
struct MascotScene {
    var pose: MascotPose
    var activity: AvatarActivity?
    var working: Bool
    var attention: Bool
    var time: Double
    var unit: CGFloat
    /// Being walked along the pill (`MascotCues.walking`): a stride, legs or wheels turning, while it lasts.
    var walking = false

    static func still(_ pose: MascotPose = MascotPose(), activity: AvatarActivity? = nil, unit: CGFloat) -> MascotScene {
        MascotScene(pose: pose, activity: activity, working: activity != nil, attention: pose.alert > 0.9, time: 0.35, unit: unit)
    }
}

/// The drawing for a character, with the moves every character shares (hop, squash, sway) and the sparkles.
struct MascotFigure: View {
    let character: AvatarCharacter
    let scene: MascotScene

    private static let ground = UnitPoint(x: 0.5, y: 14.5 / 16)
    private static let sparkles: [(CGFloat, CGFloat, CGFloat)] = [(1.6, 4.6, 1.6), (14.4, 4.0, 1.8), (2.8, 1.4, 1.0), (13.2, 1.0, 1.1)]

    var body: some View {
        let p = scene.pose, u = scene.unit
        ZStack(alignment: .topLeading) {
            SoftEllipse(color: .black, opacity: 0.38 - 0.13 * min(p.hop / 2, 1))
                .grid(8, 14.7, 9.6, 1.4, u)
            CastFigure(character: character, scene: scene)
                .scaleEffect(x: 1 + p.squash * 0.5, y: 1 - p.squash, anchor: Self.ground)
                .rotationEffect(.degrees(p.tilt), anchor: Self.ground)
                .offset(x: p.shake * u, y: -p.hop * u)
            // Only while they show: four invisible shapes were redrawn on every frame.
            if p.sparkle > 0.001 {
                ForEach(Self.sparkles.indices, id: \.self) { index in
                    let s = Self.sparkles[index]
                    Sparkle().fill(Color(red: 1, green: 0.84, blue: 0.45))
                        .grid(s.0, s.1 + (1 - p.sparkle) * 1.5, s.2, s.2, u)
                        .scaleEffect(p.sparkle)
                        .opacity(p.sparkle)
                }
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// A character's own drawing, without the moves every character shares (`MascotFigure`): also what Ditto draws when it
/// transforms into another cast member (`PokemonDittoFigure`).
struct CastFigure: View {
    let character: AvatarCharacter
    let scene: MascotScene

    var body: some View {
        switch character {
        case .hal: HALFigure(s: scene)
        case .wallE: WallEFigure(s: scene)
        case .r2d2: R2D2Figure(s: scene)
        case .pacMan: PacManFigure(s: scene)
        case .marvin: MarvinFigure(s: scene)
        case .soot: SootFigure(s: scene)
        case .bender: BenderFigure(s: scene)
        case .c3po: C3POFigure(s: scene)
        case .johnny5: Johnny5Figure(s: scene)
        case .claptrap: ClaptrapFigure(s: scene)
        case .mrHandy: MrHandyFigure(s: scene)
        case .glados: GLaDOSFigure(s: scene)
        case .turret: TurretFigure(s: scene)
        case .tars: TARSFigure(s: scene)
        case .maxHeadroom: MaxHeadroomFigure(s: scene)
        case .dalek: DalekFigure(s: scene)
        case .k9: K9Figure(s: scene)
        case .happyMac: HappyMacFigure(s: scene)
        case .clarus: ClarusFigure(s: scene)
        case .pokemonDitto: PokemonDittoFigure(s: scene)
        case .grok: GrokFigure(s: scene)
        case .metaMuse: MetaMuseFigure(s: scene)
        case .rocky: RockyFigure(s: scene)
        case .quiver: QuiverFigure(s: scene)
        case .clawd: ClawdFigure(pose: ClawdPose(), unit: scene.unit)
        case .clippy: ClippyFigure(pose: ClippyPose(), unit: scene.unit)
        }
    }
}

extension View {
    /// Centred at (x, y), sized w × h — all in grid units of `u` points.
    func grid(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ u: CGFloat) -> some View {
        frame(width: w * u, height: h * u).position(x: x * u, y: y * u)
    }
}

/// A soft-edged ellipse: a radial gradient fading out at the rim. Looks like a blurred ellipse, without the cost of a
/// blur filter on every animation frame.
struct SoftEllipse: View {
    var color: Color
    var opacity: Double

    var body: some View {
        GeometryReader { proxy in
            Ellipse()
                .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.85), color.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: proxy.size.width / 2))
        }
    }
}

extension View {
    /// One GPU-rendered layer (`drawingGroup`). Debug builds can switch it off with CLAWDIO_NO_FLATTEN=1 to measure.
    @ViewBuilder func flattened() -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CLAWDIO_NO_FLATTEN"] != nil { self } else { drawingGroup() }
        #else
        drawingGroup()
        #endif
    }
}

/// Each frame a mascot has drawn, kept as a picture: the figure's own motion replays the same frames burst after burst
/// (its clock restarts at 0), and blinks, hops and signature moves from the same pose go through the same in-betweens.
private struct RenderedMascot: View {
    let character: AvatarCharacter
    let scene: MascotScene

    var body: some View {
        MascotFigure(character: character, scene: scene).padding(4 * scene.unit)
    }
}

/// A frame seen before is a picture swap instead of re-running the whole figure (~3–5 ms for the bigger ones, 2026-10-15).
/// Only the first `span` seconds of nonstop motion are kept (bursts last up to ~1.8 s); at most `limit` plain CPU
/// bitmaps are kept in an LRU cache (copied out of RenderBox's IOSurface so GPU/surface memory doesn't accumulate).
@MainActor
final class MascotFrames {
    static let shared = MascotFrames()
    /// Debug builds: CLAWDIO_FRAME_CACHE=0 draws every frame live, to compare.
    static let enabled: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["CLAWDIO_FRAME_CACHE"] != "0"
        #else
        return true
        #endif
    }()
    static let limit = 128
    nonisolated static let span: Double = 2

    /// `seconds` rounded down to a whole frame at `fps`.
    nonisolated static func step(_ seconds: Double, fps: Double) -> Double {
        (max(0, seconds) * fps).rounded(.down) / fps
    }

    /// Everything that tells one picture from another (numbers to a thousandth).
    struct Key: Hashable {
        let character: AvatarCharacter
        let activity: AvatarActivity?
        let flags: Int
        let numbers: [Int32]
    }

    private struct Entry {
        let image: CGImage
        var lastUsed: UInt64
    }

    private var entries: [Key: Entry] = [:]
    private var tick: UInt64 = 0
    private var renderer: ImageRenderer<RenderedMascot>?

    nonisolated static func key(character: AvatarCharacter, scene: MascotScene, scale: CGFloat) -> Key {
        let p = scene.pose
        func q(_ x: CGFloat) -> Int32 { Int32(clamping: Int((x * 1000).rounded())) }
        return Key(character: character, activity: scene.activity,
                   flags: (scene.working ? 1 : 0) | (scene.attention ? 2 : 0) | (scene.walking ? 4 : 0),
                   numbers: [q(p.hop), q(p.squash), q(p.tilt), q(p.shake), q(p.look.width), q(p.look.height), q(p.eyeOpen),
                             q(p.alert), q(p.happy), q(p.sleepy), q(p.special), q(p.sparkle), q(p.collapse), q(p.ready),
                             q(p.facepalm), q(scene.time), q(scene.unit), q(scale), q(p.special) != 0 ? Int32(p.form) : 0])
    }

    /// The picture for `key` if it has been drawn already (nothing is drawn here).
    func cached(_ key: Key) -> CGImage? {
        guard var entry = entries[key] else { return nil }
        tick &+= 1
        entry.lastUsed = tick
        entries[key] = entry
        return entry.image
    }

    /// Drop cached frames (e.g. when switching mascots so old characters' bitmaps are freed immediately).
    func clear(except character: AvatarCharacter? = nil) {
        if let character {
            entries = entries.filter { $0.key.character == character }
        } else {
            entries.removeAll()
        }
    }

    /// The picture of `scene`: from the cache, or drawn now and kept (`key`: when the caller has it already).
    func image(character: AvatarCharacter, scene: MascotScene, scale: CGFloat, key: Key? = nil) -> CGImage? {
        let key = key ?? Self.key(character: character, scene: scene, scale: scale)
        if let hit = cached(key) {
            Probe.count("frame.hit")
            return hit
        }
        let image = Probe.time("frame.render") { () -> CGImage? in
            autoreleasepool {
                let view = RenderedMascot(character: character, scene: scene)
                let activeRenderer: ImageRenderer<RenderedMascot>
                if let existing = renderer {
                    existing.content = view
                    activeRenderer = existing
                } else {
                    let fresh = ImageRenderer(content: view)
                    renderer = fresh
                    activeRenderer = fresh
                }
                activeRenderer.scale = scale
                activeRenderer.isOpaque = false
                guard let raw = activeRenderer.cgImage else { return nil }
                return Self.cpuCopy(raw)
            }
        }
        guard let image else { return nil }
        tick &+= 1
        entries[key] = Entry(image: image, lastUsed: tick)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
            entries.removeValue(forKey: oldest)
        }
        return image
    }

    /// Copies a RenderBox/IOSurface-backed `CGImage` into a plain CPU bitmap so the underlying IOSurface and Metal
    /// texture are freed immediately when the `autoreleasepool` drains.
    private static func cpuCopy(_ raw: CGImage) -> CGImage {
        let width = raw.width
        let height = raw.height
        guard width > 0, height > 0 else { return raw }
        let space = (raw.colorSpace?.model == .rgb ? raw.colorSpace : nil) ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo) else {
            return raw
        }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? raw
    }
}

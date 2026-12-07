import SwiftUI

/// Clippy, the paper-clip assistant, as the second avatar: vector like `ClawdView`, on the same 16 × 16 grid so it
/// takes the same place in the notch and the popup. No hands, so he shows the tool at work on a chip beside him and
/// says everything else with his eyebrows.
struct ClippyView: View {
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
    @State private var pose: ClippyPose
    /// A pose change under way, played on his own clock at `PoseCurve.fps` (`PoseMotion`).
    @State private var motion: PoseMotion<ClippyPose>?
    @State private var asleep = false
    @State private var quietSince = Date()
    /// The meltdown is playing (`meltdown()`): the behaviour loop leaves the pose to it.
    @State private var melting = false
    @State private var meltdownTask: Task<Void, Never>?
    /// Walking along the pill (`cues.walking`): the stride loop runs while this holds.
    @State private var striding = false
    @State private var strideHeading: CGFloat = 0
    @Environment(\.mascotSulking) private var sulking
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(scale: CGFloat, mood: AvatarMood = .idle, greets: Bool = false, active: Bool = true, nudge: Int = 0, poke: Poke = Poke(), remind: Int = 0, cues: MascotCues = MascotCues()) {
        self.scale = scale
        self.mood = mood
        self.greets = greets
        self.active = active
        self.nudge = nudge
        self.poke = poke
        self.remind = remind
        self.cues = cues
        _pose = State(initialValue: ClippyPose.rest(mood))
    }

    private var tool: AvatarActivity? {
        if case .working(let activity) = mood { return activity }
        return nil
    }

    var body: some View {
        // Ticks only while a pose change plays.
        TimelineView(MascotTicks(fps: motion != nil ? PoseCurve.fps : 0)) { context in
            ClippyFigure(pose: motion?.pose(at: context.date) ?? pose, tool: tool, unit: scale)
        }
            .overlay(alignment: .topLeading) {
                if asleep { SleepZs(unit: scale).transition(.opacity) }
            }
            .task(id: TaskKey(mood: mood, active: active, sulky: sulky)) { await run() }
            .onChange(of: nudge) { _, _ in
                guard active, !reduceMotion, !sulky, !melting else { return }
                Task { asleep ? await wake() : await hop(1.8) }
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
                    if poke.reaction == .annoyed {
                        // Brows down, a stiff shake.
                        set(.spring(response: 0.2, dampingFraction: 0.6)) { $0.brows = -0.4; $0.browTilt = -16 }
                        await wiggle()
                        await wait(0.5)
                        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0 = ClippyPose.rest(mood) }
                    } else if Bool.random() {
                        await browWiggle()
                        await hop(1.8)
                    } else {
                        await delighted()
                    }
                }
            }
            .onChange(of: remind) { _, _ in
                guard active, !reduceMotion, mood == .attention else { return }
                Task { await remindAgain() }
            }
            // Walked along the pill: he hops along on his base, facing where he goes.
            .onChange(of: cues.walking) { _, walking in
                strideHeading = cues.heading
                striding = walking && active && !reduceMotion
                if striding { Task { await stride() } }
            }
            .onChange(of: cues.heading) { _, heading in strideHeading = heading }
            // Hovering the pill: his eyes follow the pointer; it leaves, they come back.
            .onChange(of: cues.gaze) { _, gaze in
                guard active, !reduceMotion, !asleep, !melting, !striding, !sulky else { return } // sulking: it ignores you
                if let gaze {
                    set(.easeOut(duration: 0.18)) { $0.look = CGSize(width: gaze.width * 0.5, height: gaze.height * 0.45) }
                } else {
                    set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook }
                }
            }
            // A bubble appeared under him: a glance down at it, brows up.
            .onChange(of: cues.glance) { _, _ in
                guard active, !reduceMotion, !asleep, !melting, !striding, !sulky, cues.gaze == nil else { return }
                Task {
                    set(.spring(response: 0.3, dampingFraction: 0.75)) { $0.look = CGSize(width: cues.outward * -0.15, height: 0.5); $0.brows = 0.4 }
                    await wait(1.2)
                    set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook; $0.brows = (sulky ? ClippyPose.sulk(mood) : ClippyPose.rest(mood)).brows }
                }
            }
    }

    /// Where his eyes rest in the current mood (and sulk).
    private var restLook: CGSize { (sulky ? ClippyPose.sulk(mood) : ClippyPose.rest(mood)).look }

    /// Little hops on his base while `striding`, swaying into the walk, eyes ahead.
    private func stride() async {
        var up = true
        while striding, !Task.isCancelled {
            set(.easeInOut(duration: 0.15)) {
                $0.hop = up ? 0.7 : 0
                $0.tilt = Double(strideHeading) * (up ? 6 : 1)
                $0.look = CGSize(width: strideHeading * 0.5, height: 0)
            }
            up.toggle()
            await wait(0.15)
        }
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.hop = 0; $0.tilt = ClippyPose.rest(mood).tilt; $0.look = restLook }
    }

    private struct TaskKey: Hashable {
        let mood: AvatarMood
        let active: Bool
        let sulky: Bool
    }

    /// Sulking after a meltdown (`\.mascotSulking`), except while a session needs you: that always shows.
    private var sulky: Bool { sulking && mood != .attention && mood != .pushing }

    // MARK: Behaviour (same rules as Clawd: see `ClawdView`)

    private func run() async {
        let rest = sulky ? ClippyPose.sulk(mood) : ClippyPose.rest(mood)
        withAnimation(.easeOut(duration: 0.2)) { asleep = false }
        quietSince = .now
        guard active, !reduceMotion else {
            motion = nil
            pose = rest
            return
        }
        // Sulking: he holds the sulk and nothing else plays until it's over (a meltdown still playing ends in it).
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
            // The panel opened: he looks up at it, brows up, then his wiggle.
            set(.spring(response: 0.35, dampingFraction: 0.75)) { $0.look = CGSize(width: 0, height: -0.5); $0.brows = 0.6 }
            await wait(0.7)
            set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = rest.look; $0.brows = rest.brows }
            await wait(0.2)
            await wiggle()
        }
        var round = 0
        while !Task.isCancelled {
            round += 1
            switch mood {
            case .pushing:
                set(.easeInOut(duration: 0.08)) { $0.tilt = 5; $0.squash = 0.06 }
                await wait(0.08)
                set(.easeInOut(duration: 0.08)) { $0.tilt = -5; $0.squash = 0 }
                await wait(0.08)
            case .waiting:
                if round == 1 {
                    await wait(0.2...0.4)
                    await delighted()
                    await wait(3...4)
                } else {
                    if round.isMultiple(of: 2) { await browWiggle() } else { await idleGesture() }
                    await wait(5...8)
                }
            case .worried:
                // Done, but it went badly: worried brows instead of the delight.
                if round == 1 {
                    await wait(0.2...0.4)
                    await droop()
                    await facepalm()
                    await wait(3...4)
                } else {
                    if round % 3 == 0 { await facepalm() } else { await blink() }
                    await wait(4...7)
                }
            case .attention:
                await hop(1.4)
                await hop(1.4)
                await wait(round <= 2 ? 1.2...1.8 : 3...5)
            case .working(let activity):
                await work(activity)
                await wait(1.5...3)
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

    /// Late at night he dozes off sooner.
    private var sleepAfter: Double { cues.lateNight ? AvatarTiming.sleepAfter / 2.5 : AvatarTiming.sleepAfter }

    private func idleGesture() async {
        let drowsy = cues.lateNight || Date.now.timeIntervalSince(quietSince) > sleepAfter / 2
        let gestures: [(weight: Double, play: () async -> Void)] = [
            (35, blink),
            (25, lookAround),
            (15, browWiggle),
            (drowsy ? 2 : 10, wiggle),
            (drowsy ? 1 : 6, { await hop(1.6) }),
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

    /// Leans on the pill's outer edge for a while, brows relaxed, then straightens up.
    private func lean() async {
        let out = Double(cues.outward)
        set(.spring(response: 0.6, dampingFraction: 0.8)) { $0.tilt = 9 * out; $0.eyeOpen = 0.7; $0.brows = -0.1 }
        await wait(2.5...4.5)
        if Bool.random() { await blink() }
        set(.spring(response: 0.5, dampingFraction: 0.75)) { let rest = ClippyPose.rest(mood); $0.tilt = rest.tilt; $0.eyeOpen = 1; $0.brows = rest.brows }
        await wait(0.4)
    }

    /// Late at night: a yawn — stretched up, brows up, eyes shut, then back down.
    private func yawn() async {
        set(.easeInOut(duration: 0.6)) { $0.squash = -0.08; $0.tilt = -3; $0.eyes = .closed; $0.brows = 0.6 }
        await wait(1.2)
        set(.spring(response: 0.45, dampingFraction: 0.6)) { let rest = ClippyPose.rest(mood); $0.squash = 0.04; $0.tilt = rest.tilt; $0.eyes = rest.eyes; $0.brows = rest.brows }
        await wait(0.35)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.squash = 0 }
    }

    /// A bad finish: the end of his wire comes up over his eyes, brows down, a slow shake, and back.
    private func facepalm() async {
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.facepalm = 1; $0.eyes = .closed; $0.brows = -0.4 }
        await wait(0.4)
        for angle in [-4.0, 3, -3, -2] {
            set(.easeInOut(duration: 0.28)) { $0.tilt = angle }
            await wait(0.28)
        }
        await wait(0.5)
        set(.spring(response: 0.45, dampingFraction: 0.75)) { let rest = ClippyPose.rest(mood); $0.facepalm = 0; $0.eyes = rest.eyes; $0.brows = rest.brows; $0.tilt = rest.tilt }
        await wait(0.4)
    }

    private func lookAround() async {
        let ease = PoseCurve.spring(response: 0.3, dampingFraction: 0.8)
        set(ease) { $0.look = CGSize(width: -0.5, height: 0) }
        await wait(0.9)
        set(ease) { $0.look = CGSize(width: 0.5, height: -0.1) }
        await wait(0.9)
        set(ease) { $0.look = ClippyPose.rest(mood).look }
        await wait(0.3)
    }

    /// The trademark move: both eyebrows up, twice.
    private func browWiggle() async {
        let rest = ClippyPose.rest(mood).brows
        for _ in 0..<2 {
            set(.spring(response: 0.15, dampingFraction: 0.5)) { $0.brows = rest + 0.8 }
            await wait(0.18)
            set(.spring(response: 0.2, dampingFraction: 0.6)) { $0.brows = rest }
            await wait(0.18)
        }
    }

    /// Sways on his base, like a clip tapped with a finger.
    private func wiggle() async {
        for angle in [8.0, -6, 4, -2, 0] {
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

    /// A request left unanswered for minutes (`remind`): brows up twice, a tap-on-the-glass sway, two hops.
    private func remindAgain() async {
        await browWiggle()
        await wiggle()
        await hop(1.8)
        await hop(1.8)
    }

    private func delighted() async {
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.eyes = .happy; $0.brows = 0.7 }
        set(.easeOut(duration: 0.4)) { $0.sparkle = 1 }
        await hop(2.2)
        await wiggle()
        set(.easeIn(duration: 0.5)) { $0.sparkle = 0 }
        await wait(0.6)
        set(.spring(response: 0.4, dampingFraction: 0.7)) { $0 = ClippyPose.rest(mood) }
        await wait(0.3)
    }

    /// Done, but it went badly: brows up in the middle, he sags on his base and sways slowly, then stays worried.
    private func droop() async {
        let rest = ClippyPose.rest(mood)
        set(.spring(response: 0.25, dampingFraction: 0.6)) { $0.brows = 0.6; $0.browTilt = -22; $0.squash = 0.1 }
        await wait(0.3)
        for angle in [-7.0, 4, -5, rest.tilt] {
            set(.easeInOut(duration: 0.26)) { $0.tilt = angle; $0.squash = 0.04 }
            await wait(0.26)
        }
        set(.spring(response: 0.45, dampingFraction: 0.7)) { $0 = rest }
        await wait(0.4)
    }

    private func work(_ activity: AvatarActivity) async {
        switch activity {
        case .think:
            set(.easeInOut(duration: 0.6)) { $0.tilt = -5; $0.look = CGSize(width: -0.4, height: -0.5); $0.browTilt = 12 }
            await wait(1.0)
            set(.easeInOut(duration: 0.6)) { $0.tilt = 3; $0.look = CGSize(width: 0.4, height: -0.5) }
            await wait(0.9)
            set(.easeInOut(duration: 0.5)) { $0 = ClippyPose.rest(mood) }
            await wait(0.5)
        default:
            // Scanning the work, swaying a little as he reads along.
            for x in [-0.45, 0.45, -0.45, 0.45] {
                set(.easeInOut(duration: 0.35)) { $0.look.width = x; $0.tilt = Double(x) * 5 }
                await wait(0.4)
            }
            set(.easeInOut(duration: 0.3)) { $0.look.width = 0; $0.tilt = 0 }
            await wait(0.3)
            if Bool.random() { await blink() }
        }
    }

    // MARK: Meltdown

    /// Ten clicks within 10 s: brows shoot up, then — boing — he unbends into a straight wire lying on the floor, lies
    /// there, and bends himself back; then the sulk (`ClippyPose.sulk`) until `\.mascotSulking` lets go.
    private func meltdown() async {
        set(.spring(response: 0.15, dampingFraction: 0.5)) { $0 = ClippyPose.rest(mood); $0.brows = 0.9; $0.browTilt = 14 }
        await wait(0.35)
        set(.easeIn(duration: 0.45)) { $0.unbent = 1; $0.eyes = .closed; $0.brows = -0.1; $0.browTilt = 0 }
        await wait(0.45)
        set(.spring(response: 0.2, dampingFraction: 0.4)) { $0.squash = 0.1 }
        await wait(0.15)
        set(.spring(response: 0.3, dampingFraction: 0.5)) { $0.squash = 0 }
        await wait(1.6)
        set(.spring(response: 0.55, dampingFraction: 0.5)) { $0.unbent = 0; $0.eyes = .open; $0.brows = 0 }
        await wait(0.7)
        melting = false
        set(.spring(response: 0.5, dampingFraction: 0.8)) { $0 = ClippyPose.sulk(mood) }
    }

    /// Clicked while sulking: a curt little huff, nothing more.
    private func huff() async {
        set(.easeOut(duration: 0.08)) { $0.squash = 0.06; $0.tilt -= 3 }
        await wait(0.1)
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.squash = 0; $0.tilt += 3 }
    }

    private func fallAsleep() async {
        set(.easeInOut(duration: 1.2)) { $0.eyeOpen = 0.35; $0.brows = -0.3; $0.tilt = 4 }
        await wait(1.4)
        set(.easeInOut(duration: 0.8)) { $0.eyes = .closed; $0.eyeOpen = 1 }
        withAnimation(.easeIn(duration: 0.6)) { asleep = true }
        await wait(0.8)
    }

    private func wake() async {
        withAnimation(.easeOut(duration: 0.2)) { asleep = false }
        quietSince = .now
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0 = ClippyPose.rest(mood); $0.brows = 0.8 }
        await hop(2)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.brows = ClippyPose.rest(mood).brows }
    }

    /// Changes the pose along `curve`, from wherever it is now: played by the timeline at `PoseCurve.fps`. When the
    /// eyes change, their views come and go with transitions that take the curve as a SwiftUI animation.
    @MainActor
    private func set(_ curve: PoseCurve, _ change: (inout ClippyPose) -> Void) {
        guard !Task.isCancelled else { return }
        var next = pose
        change(&next)
        guard next != pose else { return }
        let move = PoseMotion(to: next, along: curve, from: motion, rest: pose)
        if next.sameShape(as: pose) {
            pose = next
            motion = move
        } else {
            withAnimation(curve.animation) {
                pose = next
                motion = move
            }
        }
        // Over: the timeline stops.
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

/// Everything that moves on Clippy, in grid units (1/16 of the avatar) and degrees.
struct ClippyPose: MixablePose {
    enum Eyes: Equatable { case open, happy, closed }

    static func mix(_ a: ClippyPose, _ b: ClippyPose, _ t: Double) -> ClippyPose {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        var p = b
        p.hop = m(a.hop, b.hop)
        p.squash = m(a.squash, b.squash)
        p.tilt = m(a.tilt, b.tilt)
        p.eyeOpen = m(a.eyeOpen, b.eyeOpen)
        p.look = CGSize(width: m(a.look.width, b.look.width), height: m(a.look.height, b.look.height))
        p.brows = m(a.brows, b.brows)
        p.browTilt = m(a.browTilt, b.browTilt)
        p.chip = m(a.chip, b.chip)
        p.sparkle = m(a.sparkle, b.sparkle)
        p.unbent = m(a.unbent, b.unbent)
        p.facepalm = m(a.facepalm, b.facepalm)
        return p
    }

    func sameShape(as other: ClippyPose) -> Bool { eyes == other.eyes }

    var hop: CGFloat = 0
    var squash: CGFloat = 0
    /// Sway around his base.
    var tilt: Double = 0
    var eyes = Eyes.open
    var eyeOpen: CGFloat = 1
    /// Pupils, from the centre of each eye.
    var look = CGSize.zero
    /// Eyebrows raised by (units); negative = frowning.
    var brows: CGFloat = 0
    /// Inner ends up (worried, curious) when positive.
    var browTilt: Double = 0
    /// 0…1: tool chip lifted.
    var chip: CGFloat = 0
    var sparkle: CGFloat = 0
    /// Meltdown, 0…1: unbent into a straight wire lying on the floor.
    var unbent: CGFloat = 0
    /// A bad finish: the end of his wire bent over his eyes, 0…1.
    var facepalm: CGFloat = 0

    /// Sulking after a meltdown: eyes shut, brows down and in (hmph), leaning away.
    static func sulk(_ mood: AvatarMood) -> ClippyPose {
        var pose = rest(mood)
        pose.eyes = .closed
        pose.brows = -0.25
        pose.browTilt = -14
        pose.tilt = -5
        return pose
    }

    static func rest(_ mood: AvatarMood) -> ClippyPose {
        var pose = ClippyPose()
        switch mood {
        case .attention:
            pose.brows = 0.7
            pose.browTilt = 10
            pose.look = CGSize(width: 0.45, height: -0.2) // towards the "!" bubble
        case .pushing:
            pose.brows = -0.3
            pose.browTilt = -14
        case .working(let activity):
            if activity == .think {
                pose.look = CGSize(width: 0, height: -0.5)
                pose.browTilt = 8
            } else {
                pose.look = CGSize(width: 0, height: 0.4) // eyes on the work
            }
        case .waiting:
            pose.brows = 0.3
        case .worried:
            pose.brows = 0.2
            pose.browTilt = -16 // inner ends up: worried (positive tilts them down)
            pose.look = CGSize(width: 0, height: 0.45)
            pose.tilt = -4
        case .idle:
            break
        }
        return pose
    }
}

// MARK: - Drawing

struct ClippyFigure: View {
    var pose: ClippyPose
    var tool: AvatarActivity?
    let unit: CGFloat

    static let steelLight = Color(red: 0.96, green: 0.97, blue: 0.98)
    static let steel = Color(red: 0.74, green: 0.77, blue: 0.81)
    static let steelDark = Color(red: 0.30, green: 0.33, blue: 0.37)
    static let ink = Color(red: 0.10, green: 0.10, blue: 0.12)

    private static let base = UnitPoint(x: 0.5, y: 14.3 / 16)

    var body: some View {
        ZStack(alignment: .topLeading) {
            place(SoftEllipse(color: .black, opacity: 0.38 - 0.13 * min(pose.hop / 2, 1)),
                  x: 7.5, y: 14.5, w: 7.5, h: 1.2)
            ZStack(alignment: .topLeading) {
                wire
                // On the unbent wire (meltdown) the face lies just above the floor.
                ZStack(alignment: .topLeading) {
                    eyes
                    brows
                    if pose.facepalm > 0.01 { palm }
                }
                .offset(y: 7.1 * pose.unbent * unit)
            }
            .scaleEffect(x: 1 + pose.squash * 0.5, y: 1 - pose.squash, anchor: Self.base)
            .rotationEffect(.degrees(pose.tilt), anchor: Self.base)
            .offset(y: -pose.hop * unit)
            sparkles
        }
        .frame(width: 16 * unit, height: 16 * unit, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: tool)
    }

    private func place(_ view: some View, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        view.frame(width: w * unit, height: h * unit).position(x: x * unit, y: y * unit)
    }

    /// The paper clip: one wire, three bends, wound inwards.
    private var wire: some View {
        let path = ClipWire(unbent: pose.unbent)
        return ZStack {
            path.stroke(Self.steelDark, style: StrokeStyle(lineWidth: 1.25 * unit, lineCap: .round, lineJoin: .round))
            path.stroke(
                LinearGradient(colors: [Self.steelLight, Self.steel, Color(red: 0.6, green: 0.63, blue: 0.68)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                style: StrokeStyle(lineWidth: 0.85 * unit, lineCap: .round, lineJoin: .round)
            )
            // Glint along the wire.
            path.stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 0.22 * unit, lineCap: .round, lineJoin: .round))
                .offset(x: -0.14 * unit, y: -0.14 * unit)
                .mask(path.stroke(style: StrokeStyle(lineWidth: 0.85 * unit, lineCap: .round, lineJoin: .round)))
        }
        .frame(width: 16 * unit, height: 16 * unit)
    }

    /// The facepalm: a short bend of wire laid across his eyes (rising into place with `facepalm`).
    private var palm: some View {
        let f = pose.facepalm
        let bend = ClippyPalm()
        return ZStack {
            bend.stroke(Self.steelDark, style: StrokeStyle(lineWidth: 1.15 * unit, lineCap: .round))
            bend.stroke(LinearGradient(colors: [Self.steelLight, Self.steel], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 0.75 * unit, lineCap: .round))
        }
        .frame(width: 5.6 * unit, height: 2.2 * unit)
        .position(x: 8.2 * unit, y: (5.0 + (1 - f) * 3) * unit)
        .opacity(min(1, f * 1.6))
    }

    private var eyes: some View {
        ZStack(alignment: .topLeading) {
            eye(x: 6.7)
            eye(x: 9.6)
        }
    }

    @ViewBuilder
    private func eye(x: CGFloat) -> some View {
        let y: CGFloat = 5.1
        switch pose.eyes {
        case .open:
            place(
                Ellipse()
                    .fill(.white)
                    .overlay(Ellipse().strokeBorder(Self.ink.opacity(0.85), lineWidth: 0.22 * unit))
                    .overlay {
                        Circle()
                            .fill(Self.ink)
                            .frame(width: 1.15 * unit, height: 1.15 * unit)
                            .overlay(alignment: .topTrailing) {
                                Circle().fill(.white.opacity(0.9)).frame(width: 0.35 * unit, height: 0.35 * unit)
                            }
                            .offset(x: pose.look.width * unit, y: pose.look.height * unit)
                    }
                    .clipShape(Ellipse())
                    .scaleEffect(x: 1, y: max(pose.eyeOpen, 0.06), anchor: .center),
                x: x, y: y, w: 2.5, h: 3.0
            )
        case .happy, .closed:
            place(
                EyeArc(happy: pose.eyes == .happy)
                    .stroke(Self.ink, style: StrokeStyle(lineWidth: 0.5 * unit, lineCap: .round)),
                x: x, y: y, w: 2.2, h: 1.4
            )
        }
    }

    private var brows: some View {
        ZStack(alignment: .topLeading) {
            brow(x: 6.6, left: true)
            brow(x: 9.7, left: false)
        }
    }

    private func brow(x: CGFloat, left: Bool) -> some View {
        place(
            Capsule().fill(Self.ink),
            x: x, y: 2.75 - pose.brows, w: 2.5, h: 0.62
        )
        .rotationEffect(.degrees(left ? pose.browTilt : -pose.browTilt), anchor: UnitPoint(x: x / 16, y: (2.75 - pose.brows) / 16))
    }

    private var sparkles: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array([(2.4, 4.0, 1.6), (13.8, 3.2, 1.8), (3.0, 1.2, 1.0), (12.8, 0.8, 1.1)].enumerated()), id: \.offset) { _, s in
                place(Sparkle().fill(Color(red: 1, green: 0.84, blue: 0.45)),
                      x: s.0, y: s.1 + (1 - pose.sparkle) * 1.5, w: s.2, h: s.2)
                    .scaleEffect(pose.sparkle)
                    .opacity(pose.sparkle)
            }
        }
    }
}

/// Clip outline in a 16 × 16 grid: from the inner end, down, a small bend, up, the top bend, down the long right
/// leg, the wide bottom bend, and up to the outer end.
private struct ClipWire: Shape {
    /// Meltdown: 0 the clip … 1 a straight wire lying on the floor (animatable: it unbends smoothly).
    var unbent: CGFloat = 0
    var animatableData: CGFloat {
        get { unbent }
        set { unbent = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let u = min(rect.width, rect.height) / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * u, y: rect.minY + y * u) }
        if abs(unbent) > 0.001 {
            // Each point of the clip slides to its place along the straight wire (in the same order).
            var path = Path()
            for (i, point) in Self.samples.enumerated() {
                let t = CGFloat(i) / CGFloat(Self.samples.count - 1)
                let target = CGPoint(x: 15.2 - 14.4 * t, y: 14.2)
                let at = p(point.x + (target.x - point.x) * unbent, point.y + (target.y - point.y) * unbent)
                if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
            }
            return path
        }
        var path = Path()
        path.move(to: p(8.15, 6.6))
        path.addLine(to: p(8.15, 10.6))
        path.addArc(tangent1End: p(8.15, 11.7), tangent2End: p(7.05, 11.7), radius: 1.1 * u)
        path.addArc(tangent1End: p(5.95, 11.7), tangent2End: p(5.95, 10.6), radius: 1.1 * u)
        path.addLine(to: p(5.95, 4.3))
        path.addArc(tangent1End: p(5.95, 2.1), tangent2End: p(8.15, 2.1), radius: 2.2 * u)
        path.addArc(tangent1End: p(10.35, 2.1), tangent2End: p(10.35, 4.3), radius: 2.2 * u)
        path.addLine(to: p(10.35, 11.4))
        path.addArc(tangent1End: p(10.35, 14.3), tangent2End: p(7.45, 14.3), radius: 2.9 * u)
        path.addArc(tangent1End: p(4.55, 14.3), tangent2End: p(4.55, 11.4), radius: 2.9 * u)
        path.addLine(to: p(4.55, 6.9))
        return path
    }

    /// The clip as 65 points evenly spaced along it, in grid units (worked out once).
    private static let samples: [CGPoint] = {
        let clip = ClipWire().path(in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return (0...64).map { clip.trimmedPath(from: 0, to: CGFloat($0) / 64).currentPoint ?? CGPoint(x: 8.15, y: 6.6) }
    }()
}

/// Happy ◠ or closed ◡.
private struct EyeArc: Shape {
    let happy: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = happy ? rect.maxY : rect.minY
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: y),
                          control: CGPoint(x: rect.midX, y: happy ? rect.minY - rect.height * 0.6 : rect.maxY + rect.height * 0.6))
        return path
    }
}


/// Clippy's facepalm: an arch of wire (his "hand") over both eyes.
private struct ClippyPalm: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6))
        return path
    }
}

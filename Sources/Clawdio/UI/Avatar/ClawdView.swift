import SwiftUI

/// Clawd, drawn with vector shapes (no sprites): crisp at any size, animated with springs instead of frames.
/// Laid out on the same 16 × 16 grid as the pixel sprites (one unit = `scale` points), so it takes exactly the
/// place of the pixel avatar and the status badge still sits beside his head.
///
/// What plays when: cheer then the odd wave while waiting for a reply, raised hand
/// and hops for an approval, a prop per tool while working, calm eye gestures when idle, asleep after 3 minutes.
/// Between gestures nothing animates, so he costs nothing at rest.
struct ClawdView: View {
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
    @State private var pose = ClawdPose()
    /// A pose change under way, played on his own clock at `PoseCurve.fps` (`PoseMotion`).
    @State private var motion: PoseMotion<ClawdPose>?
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
        _pose = State(initialValue: ClawdPose.rest(mood)) // first frame already in the mood's pose
    }

    /// What he holds while working; put away for the meltdown (it would be squashed into the puddle with him).
    private var prop: AvatarActivity? {
        guard !melting, case .working(let activity) = mood, activity != .think else { return nil }
        return activity
    }

    var body: some View {
        // Ticks only while a pose change plays.
        TimelineView(MascotTicks(fps: motion != nil ? PoseCurve.fps : 0)) { context in
            ClawdFigure(pose: motion?.pose(at: context.date) ?? pose, prop: prop, unit: scale)
        }
            .overlay(alignment: .topLeading) {
                if asleep { SleepZs(unit: scale).transition(.opacity) }
            }
            .task(id: TaskKey(mood: mood, active: active, sulky: sulky)) { await run() }
            .onChange(of: nudge) { _, _ in
                guard active, !reduceMotion, !sulky, !melting else { return }
                Task { asleep ? await wake() : await hop(height: 2.2) }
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
                    if poke.reaction == .annoyed { return await grumble() }
                    switch Int.random(in: 0..<3) {
                    case 0: await cheer()
                    case 1: await wave()
                    default: await giggle()
                    }
                }
            }
            .onChange(of: remind) { _, _ in
                guard active, !reduceMotion, mood == .attention else { return }
                Task { await remindAgain() }
            }
            // Walked along the pill: he strides, facing where he goes.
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
                    set(.easeOut(duration: 0.18)) { $0.look = CGSize(width: gaze.width * 0.8, height: gaze.height * 0.6) }
                } else {
                    set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook }
                }
            }
            // A bubble appeared under him: a glance down at it.
            .onChange(of: cues.glance) { _, _ in
                guard active, !reduceMotion, !asleep, !melting, !striding, !sulky, cues.gaze == nil else { return }
                Task {
                    set(.spring(response: 0.3, dampingFraction: 0.75)) { $0.look = CGSize(width: cues.outward * -0.2, height: 0.8) }
                    await wait(1.2)
                    set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = restLook }
                }
            }
    }

    /// Where his eyes rest in the current mood (and sulk).
    private var restLook: CGSize { (sulky ? ClawdPose.sulk(mood) : ClawdPose.rest(mood)).look }

    /// One step after another while `striding`: a bob, a lean into the walk, eyes ahead.
    private func stride() async {
        var up = true
        while striding, !Task.isCancelled {
            set(.easeInOut(duration: 0.14)) {
                $0.hop = up ? 0.6 : 0
                $0.tilt = Double(strideHeading) * (up ? 4 : 1)
                $0.look = CGSize(width: strideHeading * 0.7, height: 0)
            }
            up.toggle()
            await wait(0.14)
        }
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.hop = 0; $0.tilt = ClawdPose.rest(mood).tilt; $0.look = restLook }
    }

    private struct TaskKey: Hashable {
        let mood: AvatarMood
        let active: Bool
        let sulky: Bool
    }

    /// Sulking after a meltdown (`\.mascotSulking`), except while a session needs you: that always shows.
    private var sulky: Bool { sulking && mood != .attention && mood != .pushing }

    // MARK: Behaviour

    private func run() async {
        let rest = sulky ? ClawdPose.sulk(mood) : ClawdPose.rest(mood)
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
        // Mood change: a little dip, then he springs into the new pose.
        set(.easeOut(duration: 0.08)) { $0.squash = 0.1 }
        await wait(0.08)
        set(.spring(response: 0.38, dampingFraction: 0.55)) { $0 = rest }
        await wait(0.35)
        if greets {
            // The panel opened: he looks up at it, then says hello.
            set(.spring(response: 0.35, dampingFraction: 0.75)) { $0.look = CGSize(width: 0, height: -0.9) }
            await wait(0.7)
            set(.spring(response: 0.4, dampingFraction: 0.8)) { $0.look = rest.look }
            await wait(0.2)
            await wave()
        }
        var round = 0
        while !Task.isCancelled {
            round += 1
            switch mood {
            case .pushing:
                await push()
            case .waiting:
                if round == 1 {
                    await wait(0.2...0.4)
                    await cheer()
                    await wait(3...4)
                } else {
                    if round.isMultiple(of: 2) { await wave() } else { await idleGesture() }
                    await wait(5...8)
                }
            case .worried:
                // Done, but it went badly: no cheer. He slumps, then sighs now and then until you've seen it.
                if round == 1 {
                    await wait(0.2...0.4)
                    await slump()
                    await facepalm()
                    await wait(3...4)
                } else {
                    if round % 3 == 0 { await facepalm() } else { await sigh() }
                    await wait(4...7)
                }
            case .attention:
                await insist()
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
            (10, { await blink(); await wait(0.15); await blink() }),
            (25, lookAround),
            (drowsy ? 14 : 5, stretch),
            (drowsy ? 1 : 6, { await hop(height: 2) }),
            (drowsy ? 1 : 4, wave),
            (drowsy ? 1 : 3, cheer),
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
        set(.easeIn(duration: cues.lateNight ? 0.16 : 0.07)) { $0.eyeOpen = 0.08 }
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
        set(.spring(response: 0.5, dampingFraction: 0.75)) { $0.tilt = ClawdPose.rest(mood).tilt; $0.shake = 0; $0.eyeOpen = 1 }
        await wait(0.4)
    }

    /// Late at night: a big yawn — stretched tall, head back, eyes squeezed, then a little shiver back down.
    private func yawn() async {
        set(.easeInOut(duration: 0.6)) { $0.squash = -0.1; $0.tilt = -3; $0.eyes = .closed; $0.leftArm = 30; $0.rightArm = 30 }
        await wait(1.2)
        set(.spring(response: 0.45, dampingFraction: 0.6)) {
            let rest = ClawdPose.rest(mood)
            $0.squash = 0.04; $0.tilt = rest.tilt; $0.eyes = rest.eyes; $0.leftArm = rest.leftArm; $0.rightArm = rest.rightArm
        }
        await wait(0.35)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.squash = 0 }
    }

    /// A bad finish: his hand comes up over his eyes, a slow shake of the head, and down again.
    private func facepalm() async {
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.facepalm = 1; $0.rightArm = 35; $0.eyeOpen = 0.15 }
        await wait(0.4)
        for angle in [-4.0, 3, -3, -2] {
            set(.easeInOut(duration: 0.28)) { $0.tilt = angle }
            await wait(0.28)
        }
        await wait(0.5)
        set(.spring(response: 0.45, dampingFraction: 0.75)) {
            let rest = ClawdPose.rest(mood)
            $0.facepalm = 0; $0.rightArm = rest.rightArm; $0.eyeOpen = rest.eyeOpen; $0.tilt = rest.tilt
        }
        await wait(0.4)
    }

    private func lookAround() async {
        let ease = PoseCurve.spring(response: 0.3, dampingFraction: 0.8)
        set(ease) { $0.look = CGSize(width: -0.7, height: 0) }
        await wait(0.9)
        set(ease) { $0.look = CGSize(width: 0.7, height: -0.1) }
        await wait(0.9)
        set(ease) { $0.look = ClawdPose.rest(mood).look }
        await wait(0.3)
    }

    private func hop(height: CGFloat) async {
        set(.easeOut(duration: 0.09)) { $0.squash = 0.14 }
        await wait(0.09)
        set(.easeOut(duration: 0.17)) { $0.hop = height; $0.squash = -0.08 }
        await wait(0.17)
        set(.easeIn(duration: 0.15)) { $0.hop = 0; $0.squash = 0 }
        await wait(0.15)
        set(.spring(response: 0.25, dampingFraction: 0.45)) { $0.squash = 0.1 }
        await wait(0.06)
        set(.spring(response: 0.3, dampingFraction: 0.5)) { $0.squash = 0 }
        await wait(0.2)
    }

    private func wave() async {
        let rest = ClawdPose.rest(mood)
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.rightArm = 70; $0.holding = false }
        await wait(0.25)
        for _ in 0..<3 {
            set(.easeInOut(duration: 0.16)) { $0.rightArm = 40 }
            await wait(0.16)
            set(.easeInOut(duration: 0.16)) { $0.rightArm = 70 }
            await wait(0.16)
        }
        set(.spring(response: 0.35, dampingFraction: 0.7)) { $0.rightArm = rest.rightArm; $0.holding = rest.holding }
        await wait(0.3)
    }

    private func cheer() async {
        set(.spring(response: 0.3, dampingFraction: 0.6)) {
            $0.leftArm = 60; $0.rightArm = 60; $0.eyes = .happy; $0.holding = false
        }
        set(.easeOut(duration: 0.4)) { $0.sparkle = 1 }
        await hop(height: 2.6)
        await hop(height: 1.6)
        set(.easeIn(duration: 0.5)) { $0.sparkle = 0 }
        await wait(0.6)
        set(.spring(response: 0.4, dampingFraction: 0.7)) { $0 = ClawdPose.rest(mood) }
        await wait(0.3)
    }

    private func stretch() async {
        set(.easeInOut(duration: 0.5)) { $0.leftArm = 72; $0.rightArm = 72; $0.eyeOpen = 0.08; $0.squash = -0.06 }
        await wait(1.1)
        set(.spring(response: 0.45, dampingFraction: 0.7)) {
            let rest = ClawdPose.rest(mood)
            $0.leftArm = rest.leftArm; $0.rightArm = rest.rightArm; $0.eyeOpen = 1; $0.squash = 0
        }
        await wait(0.4)
    }

    /// Done, but it went badly: a dip, arms drop, a slow shake of the head; he stays deflated (the rest pose).
    private func slump() async {
        let rest = ClawdPose.rest(mood)
        set(.easeOut(duration: 0.12)) { $0.squash = 0.14; $0.eyeOpen = 0.3 }
        await wait(0.14)
        set(.spring(response: 0.5, dampingFraction: 0.65)) { $0 = rest; $0.squash = 0.06 }
        await wait(0.45)
        for angle in [-6.0, 5, -4, rest.tilt] {
            set(.easeInOut(duration: 0.24)) { $0.tilt = angle }
            await wait(0.24)
        }
        set(.spring(response: 0.45, dampingFraction: 0.7)) { $0.squash = 0 }
        await wait(0.4)
    }

    /// A small sigh: eyes shut a moment, shoulders drop and come back.
    private func sigh() async {
        let rest = ClawdPose.rest(mood)
        set(.easeInOut(duration: 0.35)) { $0.eyeOpen = 0.1; $0.squash = 0.08 }
        await wait(0.6)
        set(.easeInOut(duration: 0.45)) { $0.eyeOpen = rest.eyeOpen; $0.squash = 0 }
        await wait(0.45)
    }

    /// Needs an approval: hand already up (rest pose), two quick hops.
    private func insist() async {
        await hop(height: 1.6)
        await hop(height: 1.6)
    }

    /// A request left unanswered for minutes (`remind`): he waves the raised hand, then hops higher, twice.
    private func remindAgain() async {
        await wave()
        await hop(height: 2.4)
        await hop(height: 2.4)
    }

    /// Birth of the pill: arms out against the walls, straining, a little shake.
    private func push() async {
        for _ in 0..<2 {
            set(.easeInOut(duration: 0.07)) { $0.shake = 0.3; $0.squash = 0.05 }
            await wait(0.07)
            set(.easeInOut(duration: 0.07)) { $0.shake = -0.3; $0.squash = 0 }
            await wait(0.07)
        }
        set(.easeOut(duration: 0.07)) { $0.shake = 0 }
        await wait(0.07)
    }

    private func work(_ activity: AvatarActivity) async {
        switch activity {
        case .think:
            set(.easeInOut(duration: 0.6)) { $0.tilt = -4; $0.look = CGSize(width: -0.6, height: -0.6) }
            await wait(0.9)
            set(.easeInOut(duration: 0.6)) { $0.tilt = 3; $0.look = CGSize(width: 0.6, height: -0.6) }
            await wait(0.9)
            set(.easeInOut(duration: 0.5)) { $0.tilt = 0; $0.look = ClawdPose.rest(mood).look }
            await wait(0.5)
        case .read:
            for x in [-0.6, 0.6, -0.6, 0.6] {
                set(.easeInOut(duration: 0.35)) { $0.look.width = x }
                await wait(0.45)
            }
            set(.easeInOut(duration: 0.3)) { $0.look.width = 0 }
            await wait(0.3)
        case .write, .run:
            for i in 0..<8 {
                set(.easeOut(duration: 0.07)) { $0.typing = i.isMultiple(of: 2) ? 1 : -1 }
                await wait(0.09)
            }
            set(.easeOut(duration: 0.1)) { $0.typing = 0 }
            await wait(0.1)
        case .web:
            set(.easeInOut(duration: 1.4)) { $0.spin += 1 }
            await wait(1.4)
        case .delegate:
            for i in 0..<4 {
                set(.spring(response: 0.18, dampingFraction: 0.6)) { $0.minis = i.isMultiple(of: 2) ? 1 : -1 }
                await wait(0.22)
            }
            set(.spring(response: 0.25, dampingFraction: 0.7)) { $0.minis = 0 }
            await wait(0.2)
        }
    }

    /// Clicked: happy eyes and a little wiggle.
    private func giggle() async {
        set(.spring(response: 0.2, dampingFraction: 0.5)) { $0.eyes = .happy; $0.squash = 0.12 }
        await wait(0.1)
        for angle in [7.0, -6, 4, -2, 0] {
            set(.easeInOut(duration: 0.1)) { $0.tilt = angle; $0.squash = 0 }
            await wait(0.1)
        }
        await wait(0.3)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.eyes = ClawdPose.rest(mood).eyes }
    }

    /// Clicked once too often: > < eyes, a cross little shake.
    private func grumble() async {
        set(.spring(response: 0.2, dampingFraction: 0.6)) { $0.eyes = .strain; $0.squash = 0.08 }
        for _ in 0..<3 {
            set(.easeInOut(duration: 0.06)) { $0.shake = 0.4 }
            await wait(0.06)
            set(.easeInOut(duration: 0.06)) { $0.shake = -0.4 }
            await wait(0.06)
        }
        set(.easeOut(duration: 0.1)) { $0.shake = 0; $0.squash = 0 }
        await wait(0.6)
        set(.spring(response: 0.3, dampingFraction: 0.7)) { $0.eyes = ClawdPose.rest(mood).eyes }
    }

    // MARK: Meltdown

    /// Ten clicks within 10 s: a wobble, a dramatic flop into a puddle with stars circling his head, back up — and
    /// the sulk (`ClawdPose.sulk`) until `\.mascotSulking` lets go.
    private func meltdown() async {
        set(.easeOut(duration: 0.15)) { $0 = ClawdPose.rest(mood); $0.eyes = .strain }
        for angle in [-9.0, 8, -6] {
            set(.easeInOut(duration: 0.12)) { $0.tilt = angle }
            await wait(0.12)
        }
        set(.spring(response: 0.3, dampingFraction: 0.45)) {
            $0.tilt = 0; $0.squash = 0.45; $0.leftArm = 0; $0.rightArm = 0; $0.holding = false; $0.eyes = .dizzy
        }
        set(.easeOut(duration: 0.3)) { $0.dazed = 1 }
        set(.linear(duration: 2.4)) { $0.orbit += 3 }
        await wait(2.4)
        set(.easeIn(duration: 0.25)) { $0.dazed = 0 }
        set(.spring(response: 0.35, dampingFraction: 0.5)) { $0 = ClawdPose.rest(mood) }
        await hop(height: 1.6)
        melting = false
        set(.spring(response: 0.5, dampingFraction: 0.8)) { $0 = ClawdPose.sulk(mood) }
    }

    /// Clicked while sulking: a curt little huff, nothing more.
    private func huff() async {
        set(.easeOut(duration: 0.08)) { $0.squash = 0.06; $0.shake = -0.25 }
        await wait(0.1)
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0.squash = 0; $0.shake = 0 }
    }

    private func fallAsleep() async {
        set(.easeInOut(duration: 1.2)) { $0.eyeOpen = 0.4; $0.squash = 0.04 }
        await wait(1.4)
        set(.easeInOut(duration: 0.8)) { $0.eyes = .closed; $0.eyeOpen = 1 }
        withAnimation(.easeIn(duration: 0.6)) { asleep = true }
        await wait(0.8)
    }

    private func wake() async {
        withAnimation(.easeOut(duration: 0.2)) { asleep = false }
        quietSince = .now
        set(.spring(response: 0.3, dampingFraction: 0.6)) { $0 = ClawdPose.rest(mood) }
        await hop(height: 2.4)
    }

    // MARK: Helpers

    /// Changes the pose along `curve`, from wherever it is now: played by the timeline at `PoseCurve.fps`. When the
    /// eyes or the prop change, their views come and go with transitions that take the curve as a SwiftUI animation.
    @MainActor
    private func set(_ curve: PoseCurve, _ change: (inout ClawdPose) -> Void) {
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

/// Everything that moves on Clawd. All in grid units (1/16 of the avatar), angles in degrees.
struct ClawdPose: MixablePose {
    enum Eyes: Equatable { case open, happy, strain, closed, dizzy }

    static func mix(_ a: ClawdPose, _ b: ClawdPose, _ t: Double) -> ClawdPose {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        var p = b
        p.hop = m(a.hop, b.hop)
        p.squash = m(a.squash, b.squash)
        p.shake = m(a.shake, b.shake)
        p.tilt = m(a.tilt, b.tilt)
        p.eyeOpen = m(a.eyeOpen, b.eyeOpen)
        p.look = CGSize(width: m(a.look.width, b.look.width), height: m(a.look.height, b.look.height))
        p.leftArm = m(a.leftArm, b.leftArm)
        p.rightArm = m(a.rightArm, b.rightArm)
        p.typing = m(a.typing, b.typing)
        p.spin = m(a.spin, b.spin)
        p.minis = m(a.minis, b.minis)
        p.sparkle = m(a.sparkle, b.sparkle)
        p.dazed = m(a.dazed, b.dazed)
        p.orbit = m(a.orbit, b.orbit)
        p.facepalm = m(a.facepalm, b.facepalm)
        return p
    }

    func sameShape(as other: ClawdPose) -> Bool { eyes == other.eyes && holding == other.holding }

    var hop: CGFloat = 0
    /// > 0 flattens, < 0 stretches (anchored at the feet).
    var squash: CGFloat = 0
    var shake: CGFloat = 0
    var tilt: Double = 0
    var eyes = Eyes.open
    /// 1 = open, ~0 = shut (blink).
    var eyeOpen: CGFloat = 1
    var look = CGSize.zero
    /// Arm angles above horizontal: -25 hanging, 0 straight out, 65 raised (higher hides it behind the head).
    var leftArm: Double = -25
    var rightArm: Double = -25
    /// Holding a prop: arms tucked behind it, hands on its sides.
    var holding = false
    /// -1…1: which hand is down while typing.
    var typing: CGFloat = 0
    /// Globe rotation, in turns.
    var spin: Double = 0
    /// -1…1: which mini Clawd is hopping.
    var minis: CGFloat = 0
    var sparkle: CGFloat = 0
    /// Dizzy after the meltdown's flop: stars circling his head (`dazed` 0…1 how visible, `orbit` in turns).
    var dazed: CGFloat = 0
    var orbit: Double = 0
    /// A bad finish: his hand over his eyes, 0…1.
    var facepalm: CGFloat = 0

    /// Sulking after a meltdown: eyes half shut, looking away and up (nose in the air), leaning away.
    static func sulk(_ mood: AvatarMood) -> ClawdPose {
        var pose = rest(mood)
        pose.look = CGSize(width: -0.8, height: -0.4)
        pose.eyeOpen = 0.45
        pose.tilt = -4
        return pose
    }

    static func rest(_ mood: AvatarMood) -> ClawdPose {
        var pose = ClawdPose()
        switch mood {
        case .attention:
            pose.rightArm = 65
        case .pushing:
            pose.leftArm = 0
            pose.rightArm = 0
            pose.eyes = .strain
        case .working(let activity):
            switch activity {
            case .think: pose.look = CGSize(width: 0, height: -0.5)
            case .read: pose.look = CGSize(width: 0, height: 0.5); pose.holding = true
            case .write, .run, .web: pose.look = CGSize(width: 0, height: 0.4); pose.holding = true
            case .delegate: pose.leftArm = 20; pose.rightArm = 20
            }
        case .worried:
            // Arms hanging low, eyes half shut and down, leaning a little.
            pose.leftArm = -45
            pose.rightArm = -45
            pose.look = CGSize(width: 0, height: 0.6)
            pose.eyeOpen = 0.6
            pose.tilt = -3
        case .idle, .waiting:
            break
        }
        return pose
    }
}

// MARK: - Drawing

/// One still image of Clawd in a given pose. `unit` = points per grid unit (16 units across).
struct ClawdFigure: View {
    var pose: ClawdPose
    var prop: AvatarActivity?
    let unit: CGFloat
    /// The prop frozen partway through being put away, 0…1 (the gallery; live, the removal transition drives it).
    var putAway: CGFloat = 0

    // The Claude coral, lit from above.
    static let coralLight = Color(red: 0.965, green: 0.663, blue: 0.541)  // F6A98A
    static let coral = Color(red: 0.851, green: 0.467, blue: 0.341)       // D97757
    static let coralDeep = Color(red: 0.765, green: 0.380, blue: 0.267)   // C36144
    static let limb = Color(red: 0.690, green: 0.322, blue: 0.227)        // B0523A
    static let ink = Color(red: 0.11, green: 0.07, blue: 0.06)

    /// Feet line: squash and tilt pivot here so he stays on the ground.
    private static let feet = UnitPoint(x: 0.5, y: 13.6 / 16)

    var body: some View {
        ZStack(alignment: .topLeading) {
            groundShadow
            ZStack(alignment: .topLeading) {
                legs
                // Holding nothing (the prop put away, or a mood change on its way): the arms show.
                if !pose.holding || prop == nil {
                    arm(left: true, angle: pose.leftArm)
                    arm(left: false, angle: pose.rightArm)
                }
                torso
                face
                if pose.facepalm > 0.01 { palm }
                // Put away at the end of the work rather than popping out: the laptop's lid closes, the book shuts,
                // the terminal minimises, the globe rolls off (`PutAway`).
                if let prop {
                    PropView(activity: prop, pose: pose, unit: unit, part: .item)
                        .modifier(PutAway(activity: prop, progress: putAway))
                        .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .putAway(prop)))
                    // His hands stay with him: they let go at once, and his arms take over.
                    if putAway == 0 {
                        PropView(activity: prop, pose: pose, unit: unit, part: .hands)
                            .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .identity))
                    }
                }
            }
            .scaleEffect(x: 1 + pose.squash * 0.6, y: 1 - pose.squash, anchor: Self.feet)
            .rotationEffect(.degrees(pose.tilt), anchor: Self.feet)
            .offset(x: pose.shake * unit, y: -pose.hop * unit)
            sparkles
            if pose.dazed > 0.01 {
                DizzyStars(turns: pose.orbit)
                    .fill(Color(red: 1, green: 0.84, blue: 0.45))
                    .frame(width: 16 * unit, height: 16 * unit)
                    .opacity(pose.dazed)
            }
            if prop == .delegate { minis.transition(.scale(scale: 0.3, anchor: .bottom).combined(with: .opacity)) }
        }
        .frame(width: 16 * unit, height: 16 * unit, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: prop)
    }

    /// Centres `view` at (x, y), sized w × h, all in units.
    private func place(_ view: some View, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        view.frame(width: w * unit, height: h * unit).position(x: x * unit, y: y * unit)
    }

    private var groundShadow: some View {
        let lift = min(pose.hop / 3, 1)
        return place(
            SoftEllipse(color: .black, opacity: 0.4 - 0.17 * lift),
            x: 8, y: 14.1, w: 10.5 * (1 - 0.25 * lift), h: 1.5
        )
    }

    private var torso: some View {
        let shape = RoundedRectangle(cornerRadius: 2.7 * unit, style: .continuous)
        return place(
            shape
                .fill(LinearGradient(colors: [Self.coralLight, Self.coral, Self.coralDeep], startPoint: .top, endPoint: .bottom))
                // Rim light along the top edge, fading out by mid-height.
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: 0.35 * unit
                ))
                // Soft sheen on the top of the head.
                .overlay(alignment: .top) {
                    SoftEllipse(color: .white, opacity: 0.3)
                        .frame(width: 7.2 * unit, height: 1.8 * unit)
                        .offset(y: 0.4 * unit)
                },
            x: 8, y: 8.3, w: 10.8, h: 9.2
        )
    }

    private var legs: some View {
        ZStack(alignment: .topLeading) {
            ForEach([4.9, 6.85, 9.15, 11.1], id: \.self) { x in
                place(
                    RoundedRectangle(cornerRadius: 0.55 * unit, style: .continuous)
                        .fill(LinearGradient(colors: [Self.limb, Self.limb.opacity(0.85)], startPoint: .top, endPoint: .bottom)),
                    x: x, y: 12.6, w: 1.2, h: 2.2
                )
            }
        }
    }

    /// Arm pivoting at the shoulder, behind the body.
    private func arm(left: Bool, angle: Double) -> some View {
        let length: CGFloat = 3.6, thickness: CGFloat = 1.75
        let shoulderX: CGFloat = left ? 3.0 : 13.0
        let shoulderY: CGFloat = 8.4
        // Frame spans from the shoulder outwards; rotation around the shoulder end. Raising = towards the head.
        let centerX = shoulderX + (left ? -1 : 1) * (length / 2 - 0.4)
        return place(
            Capsule(style: .continuous)
                .fill(LinearGradient(colors: [Self.coral, Self.coralDeep], startPoint: .top, endPoint: .bottom)),
            x: centerX, y: shoulderY, w: length, h: thickness
        )
        .rotationEffect(
            .degrees(left ? angle : -angle),
            anchor: UnitPoint(x: shoulderX / 16, y: shoulderY / 16)
        )
    }

    /// The facepalm: his right hand pressed over his eyes (it rises into place with `facepalm`).
    private var palm: some View {
        let f = pose.facepalm
        return place(
            Ellipse()
                .fill(LinearGradient(colors: [Self.coralLight, Self.coral], startPoint: .top, endPoint: .bottom))
                .overlay(Ellipse().strokeBorder(Self.coralDeep.opacity(0.7), lineWidth: 0.25 * unit))
                .shadow(color: .black.opacity(0.25), radius: 0.25 * unit, y: 0.15 * unit),
            x: 8.9 + (1 - f) * 3, y: 8.0 + (1 - f) * 2.5, w: 4.2, h: 2.8
        )
        .opacity(min(1, f * 1.6))
    }

    private var face: some View {
        let y: CGFloat = 8.0 + pose.look.height
        let dx = pose.look.width
        return ZStack(alignment: .topLeading) {
            eye(x: 6.15 + dx, y: y, right: false)
            eye(x: 9.85 + dx, y: y, right: true)
            // Faint blush.
            ForEach([4.6, 11.4], id: \.self) { x in
                place(SoftEllipse(color: Color(red: 1, green: 0.55, blue: 0.5), opacity: 0.32),
                      x: x, y: 10.0, w: 1.6, h: 0.8)
            }
        }
    }

    @ViewBuilder
    private func eye(x: CGFloat, y: CGFloat, right: Bool) -> some View {
        switch pose.eyes {
        case .open:
            place(
                Capsule(style: .continuous)
                    .fill(Self.ink)
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(.white.opacity(0.9))
                            .frame(width: 0.5 * unit, height: 0.5 * unit)
                            .offset(x: -0.15 * unit, y: 0.3 * unit)
                            .opacity(pose.eyeOpen > 0.5 ? 1 : 0)
                    }
                    .scaleEffect(x: 1, y: max(pose.eyeOpen, 0.08), anchor: .center),
                x: x, y: y, w: 1.25, h: 2.5
            )
        case .happy, .strain, .closed, .dizzy:
            place(
                EyeStroke(kind: pose.eyes, right: right)
                    .stroke(Self.ink, style: StrokeStyle(lineWidth: 0.6 * unit, lineCap: .round, lineJoin: .round)),
                x: x, y: y, w: 1.9, h: 1.5
            )
        }
    }

    private var sparkles: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array([(1.5, 5.0, 1.6), (14.5, 4.4, 1.9), (2.6, 1.8, 1.1), (13.4, 1.4, 1.2)].enumerated()), id: \.offset) { _, s in
                place(
                    Sparkle().fill(Color(red: 1, green: 0.84, blue: 0.45)),
                    x: s.0, y: s.1 + (1 - pose.sparkle) * 1.5, w: s.2, h: s.2
                )
                .scaleEffect(pose.sparkle)
                .opacity(pose.sparkle)
            }
        }
    }

    private var minis: some View {
        ZStack(alignment: .topLeading) {
            MiniClawd(unit: unit).position(x: 1.8 * unit, y: (13.2 - max(pose.minis, 0) * 1.4) * unit)
            MiniClawd(unit: unit).position(x: 14.2 * unit, y: (13.2 - max(-pose.minis, 0) * 1.4) * unit)
        }
    }
}

/// Happy ^, straining > <, asleep ‿, dizzy × — drawn in a box the size of an eye.
private struct EyeStroke: Shape {
    let kind: ClawdPose.Eyes
    let right: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch kind {
        case .happy:
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - rect.height * 0.15))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - rect.height * 0.15),
                              control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.55))
        case .strain:
            let tip = right ? rect.minX + rect.width * 0.1 : rect.maxX - rect.width * 0.1
            let back = right ? rect.maxX - rect.width * 0.1 : rect.minX + rect.width * 0.1
            path.move(to: CGPoint(x: back, y: rect.minY))
            path.addLine(to: CGPoint(x: tip, y: rect.midY))
            path.addLine(to: CGPoint(x: back, y: rect.maxY))
        case .closed:
            path.move(to: CGPoint(x: rect.minX, y: rect.midY - rect.height * 0.1))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY - rect.height * 0.1),
                              control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.2))
        case .dizzy:
            let inset = rect.width * 0.12
            path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY))
            path.move(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY))
        case .open:
            break
        }
        return path
    }
}

/// Four-pointed star.
struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2, k = r * 0.22
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
        return path
    }
}

/// Three little stars circling above his flattened head (meltdown), `turns` round so far. A shape, so they really go
/// round while `turns` animates (positions would only slide straight from start to end).
private struct DizzyStars: Shape {
    var turns: Double
    var animatableData: Double {
        get { turns }
        set { turns = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let u = rect.width / 16
        var path = Path()
        for i in 0..<3 {
            let a = (turns + Double(i) / 3) * 2 * .pi
            // A flat ellipse (seen from the side); the near ones, lower down, a little bigger.
            let r = (0.75 + 0.2 * sin(a)) * u
            let c = CGPoint(x: (8 + 4.2 * cos(a)) * u, y: (6.6 + 0.9 * sin(a)) * u)
            path.addPath(Sparkle().path(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)))
        }
        return path
    }
}

/// Sub-agent: a tiny Clawd.
private struct MiniClawd: View {
    let unit: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 0.9 * unit, style: .continuous)
                .fill(LinearGradient(colors: [ClawdFigure.coralLight, ClawdFigure.coralDeep], startPoint: .top, endPoint: .bottom))
                .frame(width: 3.2 * unit, height: 2.4 * unit)
                .overlay {
                    HStack(spacing: 0.8 * unit) {
                        Capsule().fill(ClawdFigure.ink).frame(width: 0.45 * unit, height: 0.85 * unit)
                        Capsule().fill(ClawdFigure.ink).frame(width: 0.45 * unit, height: 0.85 * unit)
                    }
                }
            HStack(spacing: 0.9 * unit) {
                Capsule().fill(ClawdFigure.limb).frame(width: 0.5 * unit, height: 0.6 * unit)
                Capsule().fill(ClawdFigure.limb).frame(width: 0.5 * unit, height: 0.6 * unit)
            }
            .offset(y: -0.15 * unit)
        }
    }
}

/// What he holds while working, in front of his belly, with his hands on its sides. Drawn in two parts, the item and
/// the hands on it, so the item can be put away (`PutAway`) without taking his hands along.
private struct PropView: View {
    enum Part { case item, hands }

    let activity: AvatarActivity
    let pose: ClawdPose
    let unit: CGFloat
    let part: Part

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch part {
            case .item:
                item
            case .hands:
                if activity != .think && activity != .delegate {
                    hand(x: 3.9, down: pose.typing > 0)
                    hand(x: 12.1, down: pose.typing < 0)
                }
            }
        }
        .frame(width: 16 * unit, height: 16 * unit, alignment: .topLeading)
    }

    private func place(_ view: some View, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        view.frame(width: w * unit, height: h * unit).position(x: x * unit, y: y * unit)
    }

    private func hand(x: CGFloat, down: Bool) -> some View {
        place(
            Circle()
                .fill(LinearGradient(colors: [ClawdFigure.coralLight, ClawdFigure.coral], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.25), radius: 0.2 * unit, y: 0.1 * unit),
            x: x, y: 11.0 + (down ? 0.5 : 0), w: 1.7, h: 1.7
        )
    }

    @ViewBuilder
    private var item: some View {
        switch activity {
        case .read: book
        case .write: laptop
        case .run: terminal
        case .web: globe
        case .think, .delegate: EmptyView()
        }
    }

    private var book: some View {
        ZStack(alignment: .topLeading) {
            place(RoundedRectangle(cornerRadius: 0.5 * unit, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.33, green: 0.47, blue: 0.82), Color(red: 0.2, green: 0.31, blue: 0.62)], startPoint: .top, endPoint: .bottom)),
                  x: 8, y: 11.1, w: 8.0, h: 4.6)
            ForEach([6.05, 9.95], id: \.self) { x in
                place(
                    RoundedRectangle(cornerRadius: 0.35 * unit, style: .continuous)
                        .fill(Color(red: 0.98, green: 0.96, blue: 0.91))
                        .overlay {
                            VStack(spacing: 0.45 * unit) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Capsule().fill(Color(red: 0.75, green: 0.71, blue: 0.63)).frame(height: 0.32 * unit)
                                }
                            }
                            .padding(.horizontal, 0.55 * unit)
                        },
                    x: x, y: 10.95, w: 3.7, h: 4.0
                )
            }
        }
    }

    private var laptop: some View {
        ZStack(alignment: .topLeading) {
            place(RoundedRectangle(cornerRadius: 0.6 * unit, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.86, green: 0.88, blue: 0.91), Color(red: 0.66, green: 0.69, blue: 0.74)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().fill(.white.opacity(0.85)).frame(width: 1.0 * unit, height: 1.0 * unit)),
                  x: 8, y: 10.9, w: 8.0, h: 4.8)
            // Screen glow on his face.
            place(SoftEllipse(color: Color(red: 0.62, green: 0.8, blue: 0.95), opacity: 0.3),
                  x: 8, y: 8.2, w: 7, h: 1.4)
        }
    }

    private var terminal: some View {
        ZStack(alignment: .topLeading) {
            place(
                RoundedRectangle(cornerRadius: 0.7 * unit, style: .continuous)
                    .fill(Color(red: 0.11, green: 0.14, blue: 0.19))
                    .overlay(RoundedRectangle(cornerRadius: 0.7 * unit, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.15 * unit))
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 0.5 * unit) {
                            HStack(spacing: 0.3 * unit) {
                                ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) { c in
                                    Circle().fill(c).frame(width: 0.55 * unit, height: 0.55 * unit)
                                }
                            }
                            HStack(spacing: 0.35 * unit) {
                                Chevron().stroke(Color(red: 0.49, green: 0.91, blue: 0.53),
                                                 style: StrokeStyle(lineWidth: 0.32 * unit, lineCap: .round, lineJoin: .round))
                                    .frame(width: 0.6 * unit, height: 0.9 * unit)
                                Capsule().fill(.white.opacity(0.55)).frame(width: 2.6 * unit, height: 0.32 * unit)
                            }
                            Capsule().fill(.white.opacity(0.3)).frame(width: 3.8 * unit, height: 0.32 * unit)
                        }
                        .padding(0.55 * unit)
                    },
                x: 8, y: 10.9, w: 8.0, h: 5.0
            )
        }
    }

    private var globe: some View {
        let phase = pose.spin.truncatingRemainder(dividingBy: 1)
        return place(
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.5, green: 0.75, blue: 1), Color(red: 0.2, green: 0.47, blue: 0.86)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 3.5 * unit))
                .overlay {
                    ZStack {
                        Ellipse().stroke(.white.opacity(0.55), lineWidth: 0.22 * unit)
                            .frame(width: 5.2 * unit * abs(cos(phase * .pi)))
                        Ellipse().stroke(.white.opacity(0.35), lineWidth: 0.22 * unit)
                            .frame(width: 5.2 * unit * abs(sin(phase * .pi)))
                        Rectangle().fill(.white.opacity(0.45)).frame(height: 0.22 * unit)
                    }
                    .clipShape(Circle())
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.2 * unit)),
            x: 8, y: 10.6, w: 5.6, h: 5.6
        )
    }
}

private struct Chevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

/// "z z z" rising from his head while he sleeps: 10 fps, a fixed font scaled rather than resized (no text re-layout
/// per frame), and after two minutes it settles into a still "z z z" — asleep is where he spends most of the day.
struct SleepZs: View {
    let unit: CGFloat
    @State private var settled = false

    var body: some View {
        // A plain 10 fps timer: an `.animation` timeline wakes on every display refresh to see whether a frame is due.
        TimelineView(MascotTicks(fps: settled ? 0 : 10)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                ForEach(0..<3, id: \.self) { i in
                    // Settled: the three "z" frozen along their path, small to large.
                    let t = settled ? 0.2 + 0.3 * Double(i) : (time / 2.7 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Text("z")
                        .font(.system(size: 3.4 * unit, weight: .heavy, design: .rounded))
                        .scaleEffect(0.53 + 0.47 * t)
                        .foregroundStyle(.white)
                        .opacity(settled ? 0.75 : sin(.pi * t) * 0.9)
                        .position(x: (11.8 + 2.6 * t) * unit, y: (4.6 - 4.4 * t) * unit)
                }
            }
        }
        .frame(width: 16 * unit, height: 16 * unit)
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .seconds(120))
            withAnimation(.easeInOut(duration: 0.6)) { settled = true }
        }
    }
}

// MARK: - Putting the tool away

/// How Clawd's prop leaves when the work ends: the laptop's lid closes down onto its base, the book shuts, the terminal
/// window minimises into its corner, the globe rolls off. `progress` 0 = in hand, 1 = gone.
private struct PutAway: ViewModifier {
    let activity: AvatarActivity
    let progress: CGFloat

    func body(content: Content) -> some View {
        let p = progress
        switch activity {
        case .write:
            content
                .scaleEffect(x: 1, y: 1 - 0.9 * p, anchor: UnitPoint(x: 0.5, y: 13.2 / 16))
                .opacity(1 - Double(p) * 0.8)
        case .read:
            content
                .scaleEffect(x: 1 - 0.85 * p, y: 1 - 0.15 * p, anchor: UnitPoint(x: 0.5, y: 11 / 16))
                .offset(y: p * 12)
                .opacity(1 - Double(p) * 0.9)
        case .run:
            content
                .scaleEffect(1 - 0.85 * p, anchor: UnitPoint(x: 0.82, y: 0.92))
                .opacity(1 - Double(p) * 0.7)
        case .web:
            content
                .rotationEffect(.degrees(140 * Double(p)), anchor: UnitPoint(x: 0.5, y: 10.6 / 16))
                .offset(x: p * 34)
                .opacity(1 - Double(p))
        case .think, .delegate:
            content.opacity(1 - Double(p))
        }
    }
}

extension AnyTransition {
    /// Clawd's prop going away in character (`PutAway`).
    fileprivate static func putAway(_ activity: AvatarActivity) -> AnyTransition {
        .modifier(active: PutAway(activity: activity, progress: 1), identity: PutAway(activity: activity, progress: 0))
    }
}

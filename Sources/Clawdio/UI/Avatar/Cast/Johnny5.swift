import SwiftUI

// Johnny 5: drawing and voice. The robot who came alive and wants input (Short Circuit) — an homage drawn for this
// personal build.

// MARK: - Figure

/// Grey-blue robot on two triangular tread units, a small chassis with the shoulder laser, a long neck and a wide
/// binocular camera head: two lenses under shutter plates that are his eyebrows and his eyelids, his whole face. He
/// speed-reads (pages flipping in his hands), scribbles, runs a little terminal, flips TV channels for the web and
/// brings a toy copy of himself for the sub-agents. "Need input!" — arms up when he needs you; head back, cackling, lenses
/// squeezed into happy crescents, when it's done; a disco point (brows up, head cocked) for his signature; a hand over
/// his lenses after a bad finish; in a meltdown he pulls his own plug and slumps, lenses dark.
struct Johnny5Figure: View, Animatable {
    var s: MascotScene

    var animatableData: Johnny5Motion {
        get { Johnny5Motion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let u = s.unit
        let r = Johnny5Rig(s)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Johnny5Tread(u: u, roll: r.roll).offset(x: -3.75 * u)
                Johnny5Tread(u: u, roll: r.roll).offset(x: 3.75 * u)
                // Hips between the treads, the waist column.
                RoundedRectangle(cornerRadius: 0.4 * u, style: .continuous)
                    .fill(LinearGradient(colors: [castColor(0x6D7A88), castColor(0x3B4550)], startPoint: .top, endPoint: .bottom))
                    .grid(8, 12.35, 4.6, 1.25, u)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 0.25 * u).fill(castColor(0x46515D)).grid(8, 11.1, 1.7, 1.6, u)
                    Johnny5Chassis(u: u, blink: r.blink)
                    if r.cable > 0.01 { Johnny5Cable(u: u, plug: r.plug, slack: r.slack) }
                    Johnny5Neck(u: u, top: r.headPos)
                    Johnny5Head(u: u, look: r.look, left: r.browL, right: r.browR, lit: r.lit)
                        .rotationEffect(.degrees(r.headTilt), anchor: UnitPoint(x: 8 / 16, y: 4.6 / 16))
                        .scaleEffect(x: 1, y: r.headSquash, anchor: UnitPoint(x: 8 / 16, y: 4.6 / 16))
                        .offset(x: (r.headPos.x - 8) * u, y: (r.headPos.y - 4.6) * u)
                    if r.book > 0.01 { Johnny5Book(u: u, time: r.t).opacity(Double(r.book)) }
                    if r.terminal > 0.01 { Johnny5Terminal(u: u, time: r.t).opacity(Double(r.terminal)) }
                    if r.notepad > 0.01 { Johnny5Notepad(u: u, time: r.t).opacity(Double(r.notepad)) }
                    Johnny5Arm(u: u, pose: r.armL, grip: r.gripL, plug: r.plugInHand)
                    Johnny5Arm(u: u, pose: r.armR, grip: r.gripR, plug: false)
                        .scaleEffect(x: -1, y: 1, anchor: .center)
                    if r.pencil > 0.01 { Johnny5Pencil(u: u, hand: r.pencilAt).opacity(Double(r.pencil)) }
                }
                .rotationEffect(.degrees(r.lean), anchor: UnitPoint(x: 0.5, y: 12.3 / 16))
                .offset(y: r.bob * u)
            }
            // In front of his tread, so the TV and the little one read whole.
            if r.tv > 0.01 { Johnny5TV(u: u, time: r.t).opacity(Double(r.tv)) }
            if r.mini > 0.01 { Johnny5Mini(u: u, time: r.t).opacity(Double(r.mini)) }
        }
    }
}

/// The pose fields this figure reads, interpolated by SwiftUI frame by frame: the body sees every in-between pose, so
/// arms reach through their positions, the meltdown plays its stages, and nothing just slides between two end states.
struct Johnny5Motion: VectorArithmetic {
    /// look x, look y, eyeOpen, alert, happy, sleepy, special, collapse, facepalm.
    var v = SIMD16<Double>()

    init() {}

    init(_ p: MascotPose) {
        v[0] = Double(p.look.width); v[1] = Double(p.look.height); v[2] = Double(p.eyeOpen); v[3] = Double(p.alert)
        v[4] = Double(p.happy); v[5] = Double(p.sleepy); v[6] = Double(p.special); v[7] = Double(p.collapse); v[8] = Double(p.facepalm)
    }

    func apply(to p: inout MascotPose) {
        p.look = CGSize(width: v[0], height: v[1])
        p.eyeOpen = CGFloat(v[2]); p.alert = CGFloat(v[3]); p.happy = CGFloat(v[4]); p.sleepy = CGFloat(v[5])
        p.special = CGFloat(v[6]); p.collapse = CGFloat(v[7]); p.facepalm = CGFloat(v[8])
    }

    static var zero: Johnny5Motion { Johnny5Motion() }
    static func + (a: Johnny5Motion, b: Johnny5Motion) -> Johnny5Motion { var m = a; m.v += b.v; return m }
    static func - (a: Johnny5Motion, b: Johnny5Motion) -> Johnny5Motion { var m = a; m.v -= b.v; return m }
    mutating func scale(by rhs: Double) { v *= rhs }
    var magnitudeSquared: Double { (v * v).sum() }
}

/// Everything the drawing needs, worked out from the pose once per frame.
private struct Johnny5Rig {
    static let shoulder = CGPoint(x: 6.05, y: 8.05)
    static let upper: CGFloat = 1.9
    static let lower: CGFloat = 2.25

    var t: Double = 0
    var armL = Johnny5ArmPose.rest
    var armR = Johnny5ArmPose.rest
    var gripL: CGFloat = 0.3
    var gripR: CGFloat = 0.3
    var look = CGSize.zero
    var browL = Johnny5Brow()
    var browR = Johnny5Brow()
    var lit: CGFloat = 1
    var headPos = CGPoint(x: 8, y: 4.6)
    var headTilt: Double = -3
    var headSquash: CGFloat = 1
    var lean: Double = 0
    var bob: CGFloat = 0
    var roll: Double = 0
    var blink = true
    var book: CGFloat = 0
    var terminal: CGFloat = 0
    var notepad: CGFloat = 0
    var pencil: CGFloat = 0
    var pencilAt = CGPoint.zero
    var tv: CGFloat = 0
    var mini: CGFloat = 0
    var cable: CGFloat = 0
    var plug = CGPoint.zero
    var slack: CGFloat = 0
    var plugInHand = false

    init(_ s: MascotScene) {
        let p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        self.t = t
        let asleep = castClamp((p.sleepy - 0.6) / 0.4)
        // Worried: the bad finish's rest pose (half sleepy, looking down) — not the doze on the way to sleep.
        let worried = castClamp(1 - abs(p.sleepy - 0.45) / 0.12) * castClamp(p.look.height / 0.45) * (1 - asleep)
        let sulk = castClamp((-p.look.width - 0.45) / 0.3) * castClamp(p.sleepy / 0.2) * castClamp((0.42 - p.sleepy) / 0.08)
            * (1 - p.alert) * (1 - p.happy)
        let facepalm = castClamp(p.facepalm)
        let special = castClamp(p.special)
        let alert = castClamp(p.alert)
        let happy = castClamp(p.happy)
        let collapse = castClamp(p.collapse)
        let unplug = castClamp(collapse / 0.35)
        let slump = castClamp((collapse - 0.35) / 0.65)
        let busy = s.working ? (1 - alert) * (1 - facepalm) * (1 - sulk) * (1 - castClamp(collapse * 6)) : 0

        var l = Johnny5ArmPose.rest
        var r = Johnny5ArmPose.rest
        var look = p.look
        var tilt: Double = -3
        var head = CGPoint(x: 8, y: 4.6)
        var squash: CGFloat = 1
        // Brows: openness of the lens under the shutter, how far the plate rises, inner end down (+) or up (−).
        var open = p.eyeOpen
        var raise: CGFloat = 0
        var cross: CGFloat = 0
        var openR: CGFloat = 1
        var raiseL: CGFloat = 0
        var squint: CGFloat = 0

        if busy > 0, let activity = s.activity {
            var al = l, ar = r
            switch activity {
            case .read:
                // Speed-reading: a book in both hands, pages flipping.
                al = Johnny5ArmPose(hand: CGPoint(x: 6.35, y: 10.15), bend: 1, reach: 1.5)
                ar = al
                look.height = max(look.height, 0.6)
                open = min(open, 0.88)
                book = busy
            case .write:
                // Scribbling on a pad: pencil in his right hand, the pad in his left.
                let scrib = CGFloat(sin(t * 2 * .pi * 4.5)) * 0.35
                let line = CGFloat((t * 0.9).truncatingRemainder(dividingBy: 1))
                al = Johnny5ArmPose(hand: CGPoint(x: 7.55 + 1.1 * line + scrib * 0.4, y: 9.75 + scrib * 0.3), bend: 1, reach: 2.0)
                ar = Johnny5ArmPose(hand: CGPoint(x: 6.6, y: 10.4), bend: 1, reach: 1.6)
                look = CGSize(width: 0.25, height: 0.6)
                notepad = busy
                pencil = busy
            case .run:
                // A little terminal in his hands, green lines racing up.
                al = Johnny5ArmPose(hand: CGPoint(x: 6.2, y: 10.3), bend: 1, reach: 1.5)
                ar = al
                look.height = max(look.height, 0.55)
                terminal = busy
            case .web:
                // Channel-surfing for input: the TV at his side, brows up, a gripper fiddling with its rabbit ears.
                ar = Johnny5ArmPose(hand: CGPoint(x: 3.6, y: 10.45 + 0.15 * CGFloat(sin(t * 2 * .pi * 2))), bend: 1, reach: 2.25)
                look = CGSize(width: 0.8, height: 0.35)
                raise += 0.35
                tilt += 6
                tv = busy
            case .delegate:
                // His toy double rolls along: he watches it, delighted.
                ar = Johnny5ArmPose(hand: CGPoint(x: 4.2, y: 10.4), bend: 1, reach: 2.25)
                look = CGSize(width: 0.8, height: 0.6)
                raise += 0.25
                tilt += 5
                mini = busy
            case .think:
                // Scratching the side of his head, one brow cocked.
                ar = Johnny5ArmPose(hand: CGPoint(x: 4.15, y: 4.75 + 0.15 * CGFloat(sin(t * 2 * .pi * 3))), bend: -1, reach: 2.25)
                raiseL += 0.5 * busy
                openR = 1 - 0.3 * busy
                tilt -= 7 * Double(busy)
            }
            l = l.mixed(al, busy)
            r = r.mixed(ar, busy)
        }
        // Worried (a bad finish's rest): fidgeting hands at his chest, brows up in the middle.
        if worried > 0 {
            let w = Johnny5ArmPose(hand: CGPoint(x: 7.55, y: 9.5), bend: 1, reach: 2.0)
            l = l.mixed(w, worried * (1 - busy))
            r = r.mixed(w, worried * (1 - busy))
            cross -= 16 * worried
            open = min(open, 1 - 0.3 * worried)
            head.y += 0.3 * worried
        }
        // Asleep: lids shut, head bowed on his neck, arms hanging.
        if asleep > 0 {
            let limp = Johnny5ArmPose(hand: CGPoint(x: 5.7, y: 10.9), bend: 0.4, reach: 2.25)
            l = l.mixed(limp, asleep)
            r = r.mixed(limp, asleep)
            open *= 1 - 0.95 * asleep
            head.y += 0.9 * asleep
            tilt += 9 * Double(asleep)
        }
        // Done: he cackles — head thrown back, brows up, lenses squeezed into happy crescents from below, hands at his
        // belly, shaking with it.
        if happy > 0 {
            let laugh = happy > 0.5 ? CGFloat(sin(t * 2 * .pi * 4.5)) : 0
            let belly = Johnny5ArmPose(hand: CGPoint(x: 7.0, y: 10.3 - 0.3 * abs(laugh)), bend: 1, reach: 1.7)
            l = l.mixed(belly, happy)
            r = r.mixed(belly, happy)
            head.y -= (0.45 + 0.3 * abs(laugh)) * happy
            squash -= (0.08 + 0.05 * abs(laugh)) * happy
            tilt += Double(happy) * (6 + 4 * Double(laugh))
            raise += (0.3 + 0.1 * abs(laugh)) * happy
            squint = happy * (1 - 0.6 * special)
            look.height -= 0.6 * happy
        }
        // Needs you: "Need input!" — both arms up, brows high, grippers opening and closing.
        if alert > 0 {
            let pump = s.attention ? CGFloat(sin(t * 2 * .pi * 2.6)) : 0
            l = l.mixed(Johnny5ArmPose(hand: CGPoint(x: 3.75, y: 4.7 - 0.35 * pump), bend: -1, reach: 2.25), alert)
            r = r.mixed(Johnny5ArmPose(hand: CGPoint(x: 3.75, y: 4.7 + 0.35 * pump), bend: -1, reach: 2.25), alert)
            raise += 0.55 * alert
            cross -= 6 * alert
            open = max(open, alert)
            head.y -= 0.25 * alert
            gripL = 0.3 + 0.7 * alert * (s.attention ? CGFloat(0.5 + 0.5 * sin(t * 2 * .pi * 2.6)) : 1)
            gripR = 0.3 + 0.7 * alert * (s.attention ? CGFloat(0.5 - 0.5 * sin(t * 2 * .pi * 2.6)) : 1)
        }
        // Sulking: arms folded, turned away, brows down and lids at half.
        if sulk > 0 {
            l = l.mixed(Johnny5ArmPose(hand: CGPoint(x: 9.45, y: 9.25), bend: 1, reach: 2.25), sulk)
            r = r.mixed(Johnny5ArmPose(hand: CGPoint(x: 9.35, y: 8.75), bend: 1, reach: 2.25), sulk)
            cross += 14 * sulk
            tilt -= 6 * Double(sulk)
            head.x -= 0.35 * sulk
        }
        // A bad finish: a gripper over his lenses, head bowed.
        if facepalm > 0 {
            l = l.mixed(Johnny5ArmPose(hand: CGPoint(x: 6.6, y: 4.35), bend: -1, reach: 2.25), facepalm)
            r = r.mixed(Johnny5ArmPose(hand: CGPoint(x: 6.6, y: 10.4), bend: 1, reach: 1.8), facepalm)
            head.y += 0.85 * facepalm
            tilt -= 6 * Double(facepalm)
            gripL = 0.3 + 0.7 * facepalm
        }
        // Signature: the disco point he picked up from late-night TV — one gripper stabbing up at the sky, then down across
        // to the other hip, the other on his hip, body swaying to the beat, brows up, head cocked: "Ooh!"
        if special > 0 {
            let beat = CGFloat(sin(t * 2 * .pi * 1.6))
            let sky = Johnny5ArmPose(hand: CGPoint(x: 2.7, y: 4.6), bend: -1, reach: 2.25)
            let hip = Johnny5ArmPose(hand: CGPoint(x: 9.0, y: 11.4), bend: 1, reach: 2.25)
            l = l.mixed(sky.mixed(hip, castClamp(beat * 1.6)), special)
            r = r.mixed(Johnny5ArmPose(hand: CGPoint(x: 6.75, y: 10.95), bend: 1, reach: 1.6), special)
            raise += 0.7 * special
            cross -= 4 * special
            open = max(open, special)
            tilt += Double(special) * (12 + 4 * Double(beat))
            lean += Double(special) * 4 * Double(beat)
            look.width += (-0.7 - look.width) * special
            look.height += (-0.5 - look.height) * special
            gripL = 0.3 - 0.3 * special
        }
        // Walking: treads rolling, a slight lean and bob, the head leading.
        if s.walking {
            roll = t * 2.2
            let heading = castClamp(p.look.width, -1, 1)
            lean += Double(heading) * 4
            bob = -0.08 * CGFloat(abs(sin(t * 2 * .pi * 2.2)))
            head.x += 0.35 * heading
            tilt += Double(heading) * 5
            let swing = CGFloat(sin(t * 2 * .pi * 1.6))
            l.hand.y -= 0.3 * swing
            r.hand.y += 0.3 * swing
        }
        // Meltdown: he reaches for the socket at his side and pulls his own plug, then powers down and slumps.
        if collapse > 0 {
            let socket = CGPoint(x: 6.65, y: 10.05)
            let pulled = CGPoint(x: 3.9, y: 9.4)
            let floor = CGPoint(x: 3.0, y: 14.15)
            let reach = castClamp(unplug / 0.5)
            let pull = castClamp((unplug - 0.5) / 0.5)
            var hand = Johnny5ArmPose(hand: socket, bend: 1, reach: 1.7)
            if pull > 0 { hand = hand.mixed(Johnny5ArmPose(hand: pulled, bend: 1, reach: 2.25), pull) }
            let limp = Johnny5ArmPose(hand: CGPoint(x: 5.9, y: 11.1), bend: 0.4, reach: 2.25)
            l = l.mixed(hand, reach).mixed(limp, slump)
            r = r.mixed(limp, slump)
            if pull > 0 {
                cable = 1
                let held = Johnny5Rig.palm(of: l)
                plugInHand = slump < 0.25
                plug = slump < 0.25 ? held : CGPoint(x: held.x + (floor.x - held.x) * castClamp((slump - 0.25) / 0.45),
                                                    y: held.y + (floor.y - held.y) * castClamp((slump - 0.25) / 0.45))
                slack = slump
            }
            head.y += 2.1 * slump
            head.x += 0.25 * slump
            tilt += 16 * Double(slump)
            open = min(open, 1 - 0.75 * slump)
            cross -= 6 * slump
            lean -= 4 * Double(slump)
        }

        armL = l
        armR = r
        self.look = CGSize(width: castClamp(look.width, -1, 1), height: castClamp(look.height, -1, 1))
        headPos = head
        headTilt = tilt
        headSquash = squash
        let lidOpen = castClamp(open)
        browL = Johnny5Brow(open: lidOpen, raise: raise + raiseL, cross: cross, squint: squint)
        browR = Johnny5Brow(open: lidOpen * openR, raise: raise, cross: cross, squint: squint)
        lit = (1 - 0.85 * asleep) * (1 - slump)
        blink = live ? sin(t * 2 * .pi * 1.5) > 0 : true
        if pencil > 0 { pencilAt = Johnny5Rig.palm(of: l) }
    }

    /// Where the middle of the gripper ends up (the viewer's left arm; mirror x for the right one).
    static func palm(of pose: Johnny5ArmPose) -> CGPoint {
        let a = johnny5Reach(shoulder, pose.hand, a: upper, b: pose.reach, bend: pose.bend)
        let ex = Double(shoulder.x) - Double(upper) * sin(a.shoulder), ey = Double(shoulder.y) + Double(upper) * cos(a.shoulder)
        let f = a.shoulder + a.elbow
        return CGPoint(x: ex - Double(pose.reach) * sin(f), y: ey + Double(pose.reach) * cos(f))
    }
}

/// The shutter over one lens: how open the lens is, how high the plate sits, its inner end down (+°) or up (−°).
private struct Johnny5Brow {
    var open: CGFloat = 1
    var raise: CGFloat = 0
    var cross: CGFloat = 0
    /// The cheek plate rising from below when he laughs, 0…1: the lens left as a happy crescent.
    var squint: CGFloat = 0
}

/// Where a gripper goes: its target, the elbow's side (±1, 0 straight), the forearm's length (shorter = towards you).
private struct Johnny5ArmPose {
    var hand: CGPoint
    var bend: CGFloat
    var reach: CGFloat

    static let rest = Johnny5ArmPose(hand: CGPoint(x: 6.15, y: 10.75), bend: 1, reach: 1.75)

    func mixed(_ other: Johnny5ArmPose, _ k: CGFloat) -> Johnny5ArmPose {
        let k = castClamp(k)
        return Johnny5ArmPose(hand: CGPoint(x: hand.x + (other.hand.x - hand.x) * k, y: hand.y + (other.hand.y - hand.y) * k),
                              bend: bend + (other.bend - bend) * k, reach: reach + (other.reach - reach) * k)
    }
}

/// Two-bone reach: shoulder → target with an upper arm `a` and a forearm `b`; `bend` picks the elbow's side. Radians,
/// 0 = hanging straight down, clockwise positive.
private func johnny5Reach(_ s: CGPoint, _ target: CGPoint, a: CGFloat, b: CGFloat, bend: CGFloat) -> (shoulder: Double, elbow: Double) {
    let dx = Double(target.x - s.x), dy = Double(target.y - s.y)
    let a = Double(a), b = Double(b)
    let d = min(max(hypot(dx, dy), abs(a - b) + 0.01), a + b - 0.001)
    let toward = atan2(-dx, dy)
    let cosA = (a * a + d * d - b * b) / (2 * a * d)
    let shoulder = toward + acos(min(max(cosA, -1), 1)) * Double(bend)
    let ex = Double(s.x) - a * sin(shoulder), ey = Double(s.y) + a * cos(shoulder)
    var elbow = atan2(-(Double(target.x) - ex), Double(target.y) - ey) - shoulder
    while elbow > .pi { elbow -= 2 * .pi }
    while elbow < -.pi { elbow += 2 * .pi }
    return (shoulder, elbow)
}

private enum Johnny5Ink {
    static func metal() -> LinearGradient {
        LinearGradient(colors: [castColor(0xD5DEE7), castColor(0x9AA8B6), castColor(0x5F6C7A)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static func across() -> LinearGradient {
        LinearGradient(colors: [castColor(0xC9D3DD), castColor(0x8D9AA8), castColor(0x5A6673)], startPoint: .leading, endPoint: .trailing)
    }
    static let dark = castColor(0x3A434D)
    static let yellow = castColor(0xFFC53D)
    static let rubber = castColor(0x23272C)
}

/// One triangular tread unit centred on x = 8 (the figure shifts it to each side): the track wraps a drive wheel on top
/// and two road wheels; its lugs and the wheels turn while he rolls.
private struct Johnny5Tread: View {
    let u: CGFloat
    let roll: Double

    private static let top = CGPoint(x: 8, y: 11.75), back = CGPoint(x: 6.45, y: 13.55), front = CGPoint(x: 9.55, y: 13.55)

    var body: some View {
        let corners = [Self.top, Self.front, Self.back]
        ZStack(alignment: .topLeading) {
            Johnny5Track(corners: corners, radius: 1.0).fill(Johnny5Ink.rubber)
            // The lugs: a dashed band round the track, moving as he rolls (hidden under the side plate but at the rim).
            Johnny5Triangle(a: Self.top, b: Self.front, c: Self.back)
                .stroke(castColor(0x4B535D), style: StrokeStyle(lineWidth: 2.0 * u, lineJoin: .round,
                                                                 dash: [0.42 * u, 0.5 * u], dashPhase: CGFloat(-roll) * 4 * u))
            Johnny5Track(corners: corners, radius: 0.575)
                .fill(LinearGradient(colors: [castColor(0x9AA7B4), castColor(0x5C6875)], startPoint: .top, endPoint: .bottom))
            ForEach(Array([(Self.top, 1.15), (Self.back, 1.05), (Self.front, 1.05)].enumerated()), id: \.offset) { _, wheel in
                ZStack {
                    Circle().fill(castColor(0x2E343B))
                    Circle().fill(castColor(0x6B7784)).padding(0.12 * wheel.1 * u)
                    Circle().fill(Johnny5Ink.yellow).frame(width: 0.42 * u, height: 0.42 * u)
                        .offset(x: 0.12 * u * CGFloat(cos(roll * 2.5)), y: 0.12 * u * CGFloat(sin(roll * 2.5)))
                }
                .frame(width: wheel.1 * u, height: wheel.1 * u)
                .position(x: wheel.0.x * u, y: wheel.0.y * u)
            }
        }
    }
}

/// A triangle through three points (stroked wide with round joins and dashed, it makes the track's lugs).
private struct Johnny5Triangle: Shape {
    let a: CGPoint
    let b: CGPoint
    let c: CGPoint

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var p = Path()
        p.move(to: CGPoint(x: a.x * k, y: a.y * k))
        p.addLine(to: CGPoint(x: b.x * k, y: b.y * k))
        p.addLine(to: CGPoint(x: c.x * k, y: c.y * k))
        p.closeSubpath()
        return p
    }
}

/// The track round three wheel centres (a convex triangle, clockwise on screen) at `radius` from them: straight runs
/// between the wheels, arcs round them — one fill instead of a wide stroke and a fill.
private struct Johnny5Track: Shape {
    let corners: [CGPoint]
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        let n = corners.count
        // Outward normal of the edge from corner i to i + 1.
        func normal(_ i: Int) -> CGVector {
            let a = corners[i], b = corners[(i + 1) % n]
            let dx = b.x - a.x, dy = b.y - a.y, length = max(hypot(dx, dy), 0.0001)
            return CGVector(dx: dy / length, dy: -dx / length)
        }
        // Each corner pushed out to where the offset edges meet; rounding it with `radius` puts the arc's centre back on
        // the wheel.
        let outer: [CGPoint] = (0..<n).map { i in
            let n1 = normal((i + n - 1) % n), n2 = normal(i)
            let scale = radius / (1 + n1.dx * n2.dx + n1.dy * n2.dy)
            return CGPoint(x: (corners[i].x + (n1.dx + n2.dx) * scale) * k, y: (corners[i].y + (n1.dy + n2.dy) * scale) * k)
        }
        var p = Path()
        let mid = CGPoint(x: (outer[0].x + outer[1].x) / 2, y: (outer[0].y + outer[1].y) / 2)
        p.move(to: mid)
        for i in 1...n {
            p.addArc(tangent1End: outer[i % n], tangent2End: outer[(i + 1) % n], radius: radius * k)
        }
        p.closeSubpath()
        return p
    }
}

/// The chassis: a small box with a dark front panel, a couple of lights, the laser on his shoulder.
private struct Johnny5Chassis: View {
    let u: CGFloat
    let blink: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous).fill(Johnny5Ink.metal()).grid(8, 9.05, 3.9, 3.3, u)
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous).fill(castColor(0x4A5662)).grid(8, 9.45, 2.4, 1.75, u)
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(castColor(0x2E363F)).grid(8.35, 9.0 + CGFloat(i) * 0.48, 1.2, 0.26, u)
            }
            Circle().fill(blink ? Johnny5Ink.yellow : castColor(0x8A6A20)).grid(7.25, 9.05, 0.5, 0.5, u)
            Circle().fill(castColor(0xFF5A3C, blink ? 0.4 : 1)).grid(7.25, 9.75, 0.5, 0.5, u)
            // Shoulder laser.
            RoundedRectangle(cornerRadius: 0.25 * u, style: .continuous).fill(Johnny5Ink.across()).grid(10.15, 7.35, 1.55, 0.85, u)
            Circle().fill(Johnny5Ink.yellow).overlay(Circle().fill(castColor(0x7A2A10)).padding(0.12 * u)).grid(11.0, 7.35, 0.62, 0.62, u)
            // The plug socket on his side.
            Circle().fill(castColor(0x22282E)).grid(6.65, 10.05, 0.55, 0.55, u)
        }
    }
}

/// The long neck: a post with a lighter piston rod, from the chassis to the head.
private struct Johnny5Neck: View {
    let u: CGFloat
    let top: CGPoint

    var body: some View {
        let base = CGPoint(x: 8, y: 7.55)
        let dx = top.x - base.x, dy = top.y - base.y
        let length = max(hypot(dx, dy), 0.6)
        let angle = atan2(Double(dx), Double(-dy))
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Capsule().fill(Johnny5Ink.across()).grid(8, base.y - length / 2, 0.82, length + 0.4, u)
                Capsule().fill(castColor(0xE3E9EF)).grid(7.85, base.y - length / 2 - 0.15, 0.3, max(length - 0.9, 0.3), u)
            }
            .rotationEffect(.radians(angle), anchor: UnitPoint(x: base.x / 16, y: base.y / 16))
            RoundedRectangle(cornerRadius: 0.25 * u).fill(castColor(0x56626F)).grid(8, 7.45, 1.5, 0.6, u)
        }
    }
}

/// The binocular camera head (drawn with its neck joint at (8, 4.6)): two lens housings, the bridge between them, a
/// shutter plate over each lens — eyebrow and eyelid at once.
private struct Johnny5Head: View {
    let u: CGFloat
    let look: CGSize
    let left: Johnny5Brow
    let right: Johnny5Brow
    let lit: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.3 * u).fill(castColor(0x56626F)).grid(8, 4.55, 1.3, 0.75, u)
            // The bridge and the jaw plate between the lenses.
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous).fill(Johnny5Ink.metal()).grid(8, 3.5, 2.3, 2.2, u)
            Capsule().fill(castColor(0x46515D)).grid(8, 3.55, 0.9, 0.5, u)
            Johnny5Eye(u: u, center: CGPoint(x: 6.15, y: 3.3), look: look, brow: left, lit: lit, mirrored: false)
            Johnny5Eye(u: u, center: CGPoint(x: 9.85, y: 3.3), look: look, brow: right, lit: lit, mirrored: true)
        }
    }
}

/// One lens housing with its shutter. `mirrored` for the right eye (the brow's inner end is on its left).
private struct Johnny5Eye: View {
    let u: CGFloat
    let center: CGPoint
    let look: CGSize
    let brow: Johnny5Brow
    let lit: CGFloat
    let mirrored: Bool

    var body: some View {
        let d: CGFloat = 3.05
        // The shutter's lower edge, from the lens centre: above the lens when open, across it when shut.
        let edge = -1.2 - brow.raise + (1 - castClamp(brow.open)) * 2.15
        let angle = Double(mirrored ? -brow.cross : brow.cross)
        // Shut (asleep, a blink, powered down): a dark seam under the plate, so the lid reads as a closed eye.
        let seam = Double(castClamp((0.4 - brow.open) / 0.3))
        ZStack {
            Circle().fill(LinearGradient(colors: [castColor(0xE3EAF0), castColor(0xA5B2BF), castColor(0x6A7683)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: d * u, height: d * u)
            // The lens: dark glass, a blue iris ring that follows his look, a glint.
            Circle().fill(castColor(0x10161D)).frame(width: 2.05 * u, height: 2.05 * u)
            Circle().fill(RadialGradient(colors: [castColor(0x0C1015), castColor(0x2B5C82), castColor(0x6FB0DC)], center: .center, startRadius: 0.2 * u, endRadius: 0.68 * u))
                .frame(width: 1.36 * u, height: 1.36 * u)
                .offset(x: look.width * 0.36 * u, y: look.height * 0.3 * u)
                .opacity(0.25 + 0.75 * Double(lit))
            Circle().fill(.white.opacity(0.85 * Double(lit) + 0.1)).frame(width: 0.45 * u, height: 0.45 * u)
                .offset(x: (-0.38 + look.width * 0.3) * u, y: (-0.4 + look.height * 0.25) * u)
            // Laughing: the cheek plate rises under the lens and leaves a crescent — happy eyes.
            if brow.squint > 0.01 {
                Circle().fill(LinearGradient(colors: [castColor(0xB4C0CC), castColor(0x6E7C8A)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3.4 * u, height: 3.4 * u)
                    .offset(y: (1.7 + 1.6 - 1.95 * castClamp(brow.squint)) * u)
            }
            if seam > 0 {
                Rectangle().fill(castColor(0x2A323B, seam))
                    .frame(width: 4 * u, height: 4 * u)
                    .rotationEffect(.degrees(angle), anchor: .bottom)
                    .offset(y: (edge - 2 + 0.55) * u)
            }
            // The shutter (lid): everything above its edge, clipped to the housing.
            Rectangle().fill(LinearGradient(colors: [castColor(0xC2CDD8), castColor(0x7D8B99)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4 * u, height: 4 * u)
                .rotationEffect(.degrees(angle), anchor: .bottom)
                .offset(y: (edge - 2) * u)
            // The housing's rim over everything, so a shut eye keeps its round outline.
            Circle().strokeBorder(castColor(0x56626F), lineWidth: 0.26 * u).frame(width: d * u, height: d * u)
        }
        .frame(width: d * u, height: d * u)
        .clipShape(Circle())
        .overlay {
            // The plate's edge: the eyebrow.
            Capsule().fill(LinearGradient(colors: [castColor(0xE6EDF3), castColor(0x8896A4)], startPoint: .top, endPoint: .bottom))
                .frame(width: 3.15 * u, height: 0.62 * u)
                .rotationEffect(.degrees(angle))
                .offset(y: (edge - 0.12) * u)
        }
        .position(x: center.x * u, y: center.y * u)
    }
}

/// One arm, drawn as the viewer's left one (his right), shoulder at `Johnny5Rig.shoulder`; the right arm is it mirrored.
/// `grip` 0 closed … 1 wide open.
private struct Johnny5Arm: View {
    let u: CGFloat
    let pose: Johnny5ArmPose
    let grip: CGFloat
    let plug: Bool

    var body: some View {
        let sh = Johnny5Rig.shoulder, a = Johnny5Rig.upper
        let angles = johnny5Reach(sh, pose.hand, a: a, b: pose.reach, bend: pose.bend)
        let ex = sh.x, ey = sh.y + a
        let fore = max(pose.reach - 0.55, 0.35)
        let hy = ey + fore + 0.5
        ZStack(alignment: .topLeading) {
            Capsule().fill(Johnny5Ink.across()).grid(sh.x, sh.y + a / 2, 0.7, a + 0.55, u)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Johnny5Ink.across()).grid(ex, ey + fore / 2, 0.78, fore + 0.4, u)
                if plug {
                    RoundedRectangle(cornerRadius: 0.15 * u).fill(Johnny5Ink.yellow).grid(ex, hy + 0.55, 0.75, 0.7, u)
                }
                // The gripper: a palm, two fingers and a thumb that open.
                ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                    Capsule().fill(castColor(0x7C8996))
                        .rotationEffect(.degrees(Double(side) * (8 + 26 * Double(grip))), anchor: .top)
                        .grid(ex + side * 0.22, hy + 0.45, 0.4, 0.9, u)
                }
                RoundedRectangle(cornerRadius: 0.25 * u, style: .continuous).fill(Johnny5Ink.metal()).grid(ex, hy - 0.05, 0.95, 0.7, u)
            }
            .rotationEffect(.radians(angles.elbow), anchor: UnitPoint(x: ex / 16, y: ey / 16))
            Circle().fill(Johnny5Ink.dark).grid(ex, ey, 0.66, 0.66, u)
            Circle().fill(Johnny5Ink.metal()).grid(sh.x, sh.y, 1.0, 1.0, u)
        }
        .rotationEffect(.radians(angles.shoulder), anchor: UnitPoint(x: sh.x / 16, y: sh.y / 16))
    }
}

/// The power cable from the socket at his side to the plug (in his hand, then dropping to the floor).
private struct Johnny5Cable: View {
    let u: CGFloat
    let plug: CGPoint
    let slack: CGFloat

    var body: some View {
        let socket = CGPoint(x: 6.65, y: 10.05)
        let sag = CGPoint(x: (socket.x + plug.x) / 2 - 0.4, y: max(socket.y, plug.y) + 1.0 + 1.6 * slack)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: socket.x * u, y: socket.y * u))
                path.addQuadCurve(to: CGPoint(x: plug.x * u, y: plug.y * u), control: CGPoint(x: sag.x * u, y: min(sag.y, 14.4) * u))
            }
            // Red-orange, like his warning light: it has to read against the black notch and the dark tread.
            .stroke(castColor(0xE0563C), style: StrokeStyle(lineWidth: 0.55 * u, lineCap: .round))
            if slack >= 0.25 {
                RoundedRectangle(cornerRadius: 0.15 * u).fill(Johnny5Ink.yellow).rotationEffect(.degrees(70))
                    .grid(plug.x, plug.y - 0.05, 0.75, 0.62, u)
            }
        }
    }
}

/// Speed-reading: an open book, a page flipping over and over.
private struct Johnny5Book: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let flip = (time * 3.2).truncatingRemainder(dividingBy: 1)
        let turning = CGFloat(cos(flip * .pi))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.25 * u).fill(castColor(0xC2402E)).grid(8, 10.2, 4.1, 2.55, u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(castColor(0xF2EBDA)).grid(7.0, 10.1, 1.85, 2.15, u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(castColor(0xE6DCC4)).grid(9.0, 10.1, 1.85, 2.15, u)
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(castColor(0xA79D86)).grid(7.0, 9.45 + CGFloat(i) * 0.55, 1.3, 0.24, u)
                Capsule().fill(castColor(0xA79D86)).grid(9.0, 9.45 + CGFloat(i) * 0.55, 1.3, 0.24, u)
            }
            // The page in flight, turning about the spine.
            RoundedRectangle(cornerRadius: 0.12 * u).fill(castColor(turning > 0 ? 0xFFFFFF : 0xEDE4CF))
                .grid(9.0, 10.1, 1.85, 2.15, u)
                .scaleEffect(x: turning, y: 1, anchor: UnitPoint(x: 8 / 16, y: 0.5))
        }
    }
}

/// A little terminal: grey bezel, dark screen, green lines scrolling up, a blinking cursor.
private struct Johnny5Terminal: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let scroll = CGFloat((time * 2.4).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).fill(Johnny5Ink.metal()).grid(8, 10.15, 4.0, 2.75, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0x0B1410)).grid(8, 10.05, 3.2, 2.0, u)
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { i in
                    let y = 9.45 + 0.5 * (CGFloat(i) - scroll)
                    Capsule().fill(castColor(0x46E07A)).grid(7.05 + CGFloat([0.35, 0.6, 0.15, 0.45][i]), y, CGFloat([1.0, 1.5, 0.6, 1.2][i]), 0.3, u)
                        .opacity(y < 9.3 ? 0 : 1)
                }
                RoundedRectangle(cornerRadius: 0.06 * u).fill(castColor(0x46E07A, sin(time * 10) > 0 ? 1 : 0.15)).grid(7.05, 10.75, 0.4, 0.35, u)
            }
        }
    }
}

/// Writing: a notepad held up (cream, so his yellow pencil shows on it), lines filling in.
private struct Johnny5Notepad: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let line = CGFloat((time * 0.9).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0xF4EFE2)).grid(8.75, 10.2, 2.6, 2.4, u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(castColor(0x3F6FB0)).grid(8.75, 9.1, 2.6, 0.5, u)
            Capsule().fill(castColor(0x5A6B9A)).grid(8.6, 9.75, 1.9, 0.26, u)
            Capsule().fill(castColor(0x5A6B9A)).grid(7.65 + 0.95 * line, 10.35, 0.15 + 1.9 * line, 0.26, u)
        }
    }
}

/// The pencil in his right hand.
private struct Johnny5Pencil: View {
    let u: CGFloat
    let hand: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(Johnny5Ink.yellow).frame(width: 0.45 * u, height: 2.0 * u)
                .overlay(alignment: .bottom) { Capsule().fill(castColor(0x3A2A1A)).frame(width: 0.3 * u, height: 0.45 * u) }
                .rotationEffect(.degrees(-32))
                .position(x: (hand.x + 0.45) * u, y: (hand.y - 0.2) * u)
        }
    }
}

/// For the web: a little TV with rabbit ears, flicking through channels.
private struct Johnny5TV: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let channel = Int(max(time, 0) * 2.5) % 4
        let colors: [UInt32] = [0x5EC8FF, 0xFF7A59, 0x8CE07A, 0xC79BFF]
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0xB7C0C9)).rotationEffect(.degrees(-28)).grid(13.45, 11.0, 0.48, 1.8, u)
            Capsule().fill(castColor(0xB7C0C9)).rotationEffect(.degrees(26)).grid(14.75, 11.0, 0.48, 1.8, u)
            RoundedRectangle(cornerRadius: 0.4 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x9A7652), castColor(0x5A4129)], startPoint: .top, endPoint: .bottom))
                .grid(14.1, 13.1, 3.3, 2.7, u)
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous)
                .fill(RadialGradient(colors: [castColor(colors[channel]), castColor(colors[channel], 0.55)], center: .center, startRadius: 0, endRadius: 1.5 * u))
                .grid(13.8, 13.1, 2.3, 1.95, u)
            Circle().fill(castColor(0xD9B98A)).grid(15.3, 12.7, 0.45, 0.45, u)
            Circle().fill(castColor(0xD9B98A)).grid(15.3, 13.5, 0.45, 0.45, u)
        }
    }
}

/// For the sub-agents: a toy Johnny 5 rolling to and fro beside him, arms up like his big brother's.
private struct Johnny5Mini: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let x = 13.95 + 0.22 * CGFloat(sin(time * 2 * .pi * 0.7))
        let bob = CGFloat(abs(sin(time * 2 * .pi * 1.4))) * 0.18
        let wave = Double(sin(time * 2 * .pi * 2.2)) * 12
        let top = CGPoint(x: x, y: 12.9), front = CGPoint(x: x + 0.95, y: 13.95), back = CGPoint(x: x - 0.95, y: 13.95)
        ZStack(alignment: .topLeading) {
            Johnny5Track(corners: [top, front, back], radius: 0.5).fill(Johnny5Ink.rubber)
            Johnny5Track(corners: [top, front, back], radius: 0.18)
                .fill(LinearGradient(colors: [castColor(0x9AA7B4), castColor(0x5C6875)], startPoint: .top, endPoint: .bottom))
            Circle().fill(Johnny5Ink.yellow).grid(top.x, top.y, 0.42, 0.42, u)
            ZStack(alignment: .topLeading) {
                ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                    Capsule().fill(Johnny5Ink.across())
                        .rotationEffect(.degrees(Double(side) * (28 + wave * Double(side))), anchor: .bottom)
                        .grid(x + side * 0.7, 11.05, 0.42, 1.2, u)
                }
                RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous).fill(Johnny5Ink.metal()).grid(x, 12.1, 1.45, 1.05, u)
                Capsule().fill(Johnny5Ink.across()).grid(x, 11.15, 0.42, 1.1, u)
                ForEach([-0.6, 0.6] as [CGFloat], id: \.self) { dx in
                    Circle().fill(Johnny5Ink.metal())
                        .overlay(Circle().fill(castColor(0x10161D)).padding(0.24 * u))
                        .overlay(Circle().fill(castColor(0x4F8FC0)).padding(0.42 * u))
                        .grid(x + dx, 10.4, 1.2, 1.2, u)
                    Capsule().fill(castColor(0xD5DEE7)).grid(x + dx, 9.68, 1.15, 0.42, u)
                }
            }
            .offset(y: -bob * u)
        }
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Excited, curious, fast and a little childlike: alive, hungry for input, clipped grammar ("Johnny 5 read fast!"),
    /// rattling off synonyms like the thesaurus he swallowed, and terrified of anything that sounds like disassembly.
    static let johnny5 = MascotVoice(
        start: ["Ooh! New task! Gimme input!", "Johnny 5 ready! Let's go, let's go!",
                "Task! Job! Mission! Assignment! Go!", "Hello, task! Johnny 5. Pleased to meet!",
                "Alive and rolling! What we build?", "Curiosity at maximum! Treads warm!",
                "Ooh, what's this? Show me everything!", "New files! Unread! Delicious!",
                "Let me at it! Johnny 5 learn fast!", "Yay! Something to do! Not idle!",
                "Brrr-click! Systems go! Brain go!", "Fresh repo! Smells like… input!",
                "Ooh, a codebase! Is it alive too?", "Wake up, treads! We have a job!"],
        working: ["More input! More input!", "Processing… processing… fascinating!",
                  "Busy, busy, busy! Love busy!", "A loop inside a loop! Loop-de-loop!",
                  "Johnny 5 working! Not malfunction!", "Every line new input! Delicious!",
                  "Whirr-click! Almost got it!", "So much to learn! Wonderful!",
                  "Fast! Faster! Fastest! Superlative!", "Code: program, script, instructions!",
                  "Bzzt! Brain at full speed!", "Variable! It changes! Like me!",
                  "A bug! Don't squish! Fix gently!", "Hmm! Interesting! Most interesting!",
                  "Learning so fast! Brain getting bigger!", "Treads idle, brain spinning!",
                  "Ooh, a function! It functions!"],
        byActivity: [
            .read: ["Reading! Faster! Faster!", "Speed-reading the whole repo! Ha!",
                    "Page, page, page… done! More?", "Input! Every file! Every line!",
                    "Read it all! Need more words!", "Johnny 5 read fast! Next! Next!",
                    "Ooh, comments! The juicy part!"],
            .write: ["Scribble, scribble! Writing code!", "Making changes! Careful… careful…",
                     "Fresh code! From my own grippers!", "Fix! Tweak! Improve! Perfect!",
                     "Edit, edit, save! Ha!", "Writing! Johnny 5 author now!",
                     "Removing a line. Gently. Gently."],
            .run: ["Running it! Ooh, what happens?", "Terminal time! Clickety-clack!",
                   "Build, build, build! Go, go, go!", "Pressing enter! Wheee!",
                   "Kill process?! …Oh. Just a program.", "Output! Output is input for me!",
                   "Ooh, green text! Pretty green text!"],
            .web: ["Surfing! So many channels!", "Click! Click! Input from everywhere!",
                   "The internet! All the input!", "Searching! Like TV, but more!",
                   "Cookies? Want! …Can't eat. Still want!", "Web pages! Read them all! Twice!",
                   "Channel-surfing! Ooh, a commercial!"],
            .delegate: ["Little helpers! Go, go, go!", "Mini-me on the job! Ha!", "Team of robots! Best team!",
                        "More grippers! More input!", "Agents: helpers, assistants, pals!",
                        "Go, little robot! Come back alive!", "Many grippers make light work!"],
            .think: ["Hmm… thinking… thinking… aha?", "Brain whirring! Almost an idea!",
                     "Computing! Hold on! Hold on!", "Ooh, a puzzle! Love puzzles!",
                     "Thinking cap on! Well… thinking head!", "Ponder! Muse! Cogitate! All three!",
                     "Idea loading… loading… ping!"],
        ],
        done: ["Done! Ha ha ha! Wonderful!", "Finished! Johnny 5 did it!",
               "Done! Complete! Concluded! Finito!", "Ha! It works! It works!",
               "Done! What's next? What's next?", "Mission complete! Hee hee hee!",
               "Finished! Feel so alive right now!", "Ta-da! Ha ha ha ha!",
               "Did you see? Did you see that?", "All green! Beautiful! Ha!",
               "Done! More input, please! Ha!", "Nyuk nyuk nyuk! Done!",
               "Number 5 is alive! And finished!", "Finished! Treads dancing! Ha!",
               "Ha! Easy! Give harder one!"],
        doneFailed: ["Uh-oh. Malfunction! Malfunction!", "Tests failed! Not good! Not good!",
                     "Oops! Red! Lots of red!", "Build fell over! Bzzt!", "Hmm. Didn't work. Try again?",
                     "Error! Need more input to understand!", "Failed? Fascinating! Why?",
                     "Red light! Johnny 5 not happy!", "Broken: busted, kaput, wrecked! Hmm.",
                     "Error message! New words! …Bad words.", "Crash! Oh no! Is it disassembled?"],
        doneBlocked: ["Blocked! Can't go there!", "Door locked! No entry!", "Not allowed? Why not? Why not?",
                      "Stopped! Need permission!", "Access denied! Bzzt!", "Wall! Big wall! Can't roll over!",
                      "Locked out! Need the key!", "Nope! Not allowed! Hmph!",
                      "Forbidden: banned, barred, verboten!"],
        approval: ["Need input!", "Need your input! Yes or no?", "Hey! Hey! Need your OK!",
                   "Permission? Please? Please?", "Input required! Your input!", "Can I? Can I? Can I?",
                   "Arms up! Waiting for input!", "Decision needed! Quick, quick!", "Yes? No? Maybe? Need input!",
                   "Johnny 5 asking nicely. OK?", "Human! Human! Over here!"],
        reminder: ["Still need input! Hello?", "Input? Input? Anybody?", "Waiting… waiting… still waiting!",
                   "Hello-o! Johnny 5 still here!", "Arms getting tired! Need input!", "Forgot me? Need your OK!",
                   "Psst! Decision! Please!", "Input? Pretty please? Still here!", "Tap, tap! Still need your OK!",
                   "Idle: inert, dormant, bored! Input?"],
        poked: ["Hello! Hi! Hello!", "Ooh! Contact!", "Hee hee! Tickles!", "Yes? Yes? What is it?", "Hi there! Friend!",
                "Input! Physical input!", "Boop! Ha!", "Oh! Hello, human!", "Need something? I'm here!",
                "Whoa! Hello again!", "Ha! Contact confirmed!", "Poke: prod, nudge, jab! Hee!",
                "Friend? Friend! Johnny 5 friend!"],
        annoyed: ["Hey! Stop! Too much input!", "Easy! Easy! Delicate parts!", "No poking! No poking!",
                  "Input overload! Overload!", "Ow! Ow! Okay, enough!", "Careful! Johnny 5 alive, you know!",
                  "Stop that! Not funny! …Little funny.", "Circuits tingling! Stop!", "Enough! Johnny 5 busy!",
                  "Hey! Not a doorbell!"],
        limit: [
            .warning: ["Battery getting low! Uh-oh!", "Running low on juice! Slow down?",
                       "Power meter dropping! Careful!", "Need more power soon! Hmm!",
                       "Juice low! Where's an outlet?", "Battery yellow! Not red. Yet!",
                       "Snack time soon: volts, amps, yum!", "Energy dipping! Pace yourself!"],
            .critical: ["Power critical! Need… battery!", "Almost empty! Slowing… down…",
                        "Low power! Low power! Help!", "Running on fumes! Bzzt!",
                        "Battery nearly gone! Plug me in!", "Need… recharge… now!",
                        "Battery blinking! Uh-oh! Uh-oh!", "Power… fading… so… sleepy…"],
        ],
        meltdown: ["No disassemble!", "Too much input! Unplugging!", "Overload! Power… off…",
                   "Malfunction… need… rest…", "Click. Goodnight.", "Pulling the plug. Bye-bye.",
                   "Bzzzzt… fzz… …", "Number 5 is… unplugged.", "Lights out… zzzt."],
        sulk: ["Not talking. Hmph.", "No input for you.", "Johnny 5 is sulking.", "Go away. Busy being mad.",
               "Hmph! Shutters down!", "Not friends right now.", "Mad: cross, cranky, grumpy. Hmph.",
               "Hmph. Rolling away.", "Silent mode. Very silent."]
    )
}

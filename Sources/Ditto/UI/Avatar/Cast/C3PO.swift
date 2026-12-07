import SwiftUI

// C-3PO: drawing and voice. The fretful gold protocol droid of Star Wars — an homage drawn for this personal build.

// MARK: - Figure

/// The gold protocol droid, facing you: a domed head with two round glowing eyes in a dark mask and a mouth slot, a
/// chest plate, the wiring at his midriff, stiff arms and legs (one shin silver; the limbs shaded as tubes so they read
/// across his chest). He frets over a datapad while working (wrings his hands while commands run, cups an ear to the
/// web, has a little astromech take the sub-agents), throws his hands up when he needs you, clasps them in relief when
/// it's done, clutches his face ("Oh no") after a bad finish and puts a hand to it for the facepalm, flaps them for his
/// signature, folds his arms to sulk, and comes apart in a meltdown: head, arms and legs on the floor, eyes still lit
/// and mouth still going.
struct C3POFigure: View, Animatable {
    var s: MascotScene

    var animatableData: C3POMotion {
        get { C3POMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let u = s.unit
        let r = C3PORig(s)
        ZStack(alignment: .topLeading) {
            if r.droid > 0.01 {
                C3POAstromech(u: u, time: r.t).opacity(Double(r.droid))
            }
            // In a meltdown every piece flies to its own spot on the floor, all inside the frame: an arm at each
            // end, the head propped in front (eyes still lit, still talking), the torso sitting up, one leg flat and
            // the other left standing on its own.
            ZStack(alignment: .topLeading) {
                C3POLeg(u: u, silver: true)
                    .offset(y: -r.liftL * u)
                    .rotationEffect(.degrees(r.legL), anchor: UnitPoint(x: 7.0 / 16, y: 10.4 / 16))
                    .modifier(C3POScatter(c: r.apart(0.15, 0.85), from: CGPoint(x: 7.0, y: 12.4), to: CGPoint(x: 12.0, y: 13.95),
                                          spin: -96, arc: 1.4, u: u))
                C3POLeg(u: u, silver: false)
                    .offset(y: -r.liftR * u)
                    .rotationEffect(.degrees(r.legR), anchor: UnitPoint(x: 7.0 / 16, y: 10.4 / 16))
                    .scaleEffect(x: -1, y: 1, anchor: .center)
                    .modifier(C3POScatter(c: r.apart(0.2, 0.8), from: CGPoint(x: 9.0, y: 12.4), to: CGPoint(x: 14.5, y: 12.5),
                                          spin: 12, arc: 1.0, u: u))
                C3POTorso(u: u)
                    .modifier(C3POScatter(c: r.apart(0.1, 0.9), from: CGPoint(x: 8, y: 8.0), to: CGPoint(x: 8.3, y: 11.85),
                                          spin: -14, arc: 0.5, u: u))
                C3POHead(u: u, look: r.look, glow: r.glow, open: r.open, mouth: r.mouth)
                    .rotationEffect(.degrees(r.headTilt), anchor: UnitPoint(x: 8 / 16, y: 5.3 / 16))
                    .offset(x: r.headShift.width * u, y: r.headShift.height * u)
                    .modifier(C3POScatter(c: r.apart(0, 0.75), from: CGPoint(x: 8, y: 3.3), to: CGPoint(x: 4.6, y: 12.45),
                                          spin: -24, arc: 3.2, u: u))
                    .zIndex(r.collapse > 0.3 ? 2 : 0)
                if r.pad > 0.01 {
                    C3PODatapad(u: u, time: r.t, writing: r.writing).opacity(Double(r.pad))
                }
                if r.waves > 0.01 {
                    C3POWaves(u: u, time: r.t).opacity(Double(r.waves))
                }
                C3POArm(u: u, pose: r.armL)
                    .modifier(C3POScatter(c: r.apart(0.05, 0.8), from: CGPoint(x: 5.4, y: 8.2), to: CGPoint(x: 3.55, y: 13.85),
                                          spin: 84, arc: 1.8, u: u))
                C3POArm(u: u, pose: r.armR)
                    .scaleEffect(x: -1, y: 1, anchor: .center)
                    .modifier(C3POScatter(c: r.apart(0.1, 0.85), from: CGPoint(x: 10.6, y: 8.2), to: CGPoint(x: 10.4, y: 14.05),
                                          spin: -88, arc: 2.2, u: u))
            }
            .offset(y: r.bob * u)
        }
    }
}

/// The pose fields this figure reads, interpolated by SwiftUI frame by frame: the body sees every in-between pose, so
/// arms reach through their positions, the meltdown plays its stages, and nothing just slides between two end states.
struct C3POMotion: VectorArithmetic {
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

    static var zero: C3POMotion { C3POMotion() }
    static func + (a: C3POMotion, b: C3POMotion) -> C3POMotion { var m = a; m.v += b.v; return m }
    static func - (a: C3POMotion, b: C3POMotion) -> C3POMotion { var m = a; m.v -= b.v; return m }
    mutating func scale(by rhs: Double) { v *= rhs }
    var magnitudeSquared: Double { (v * v).sum() }
}

/// Everything the drawing needs, worked out from the pose once per frame.
private struct C3PORig {
    static let shoulder = CGPoint(x: 5.4, y: 6.0)
    static let upper: CGFloat = 2.0
    /// Elbow to the middle of the palm, arm straight.
    static let lower: CGFloat = 2.45

    var t: Double = 0
    var armL = C3POArmPose.rest
    var armR = C3POArmPose.rest
    var look = CGSize.zero
    var glow: CGFloat = 0.75
    var open: CGFloat = 1
    /// The mouth slot: 1 agape ("Oh my!"), 0 at rest, -1 pursed (sulking, fretting).
    var mouth: CGFloat = 0
    var headShift = CGSize.zero
    var headTilt: Double = 0
    var bob: CGFloat = 0
    var legL: Double = 0
    var legR: Double = 0
    var liftL: CGFloat = 0
    var liftR: CGFloat = 0
    var pad: CGFloat = 0
    var writing = false
    var droid: CGFloat = 0
    var waves: CGFloat = 0
    var collapse: CGFloat = 0

    /// One piece's share of the meltdown: it starts flying at `start` and has landed by `end` (eased).
    func apart(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
        let x = castClamp((collapse - start) / (end - start))
        return x * x * (3 - 2 * x)
    }

    init(_ s: MascotScene) {
        let p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        self.t = t
        collapse = p.collapse
        let asleep = castClamp((p.sleepy - 0.6) / 0.4)
        // Worried: the bad finish's rest pose (half sleepy, looking down) — not the doze on the way to sleep.
        let worried = castClamp(1 - abs(p.sleepy - 0.45) / 0.12) * castClamp(p.look.height / 0.45) * (1 - asleep)
        // The sulk (`MascotPose.sulk`): turned away, lids at half, a little sleepy — arms folded, chin up.
        let sulk = castClamp((-p.look.width - 0.45) / 0.3) * castClamp(p.sleepy / 0.2) * castClamp((0.42 - p.sleepy) / 0.08)
            * (1 - p.alert) * (1 - p.happy)
        let facepalm = castClamp(p.facepalm)
        let flail = castClamp(p.special)
        let alert = castClamp(p.alert)
        let happy = castClamp(p.happy)
        let busy = s.working ? (1 - alert) * (1 - flail) * (1 - facepalm) * (1 - sulk) : 0

        var l = C3POArmPose.rest
        var r = C3POArmPose.rest
        var look = p.look
        var tilt: Double = 0
        var shift = CGSize.zero
        var mouth: CGFloat = 0

        // Working: the tool's own business.
        if busy > 0, let activity = s.activity {
            var al = l, ar = r
            switch activity {
            case .read, .write:
                // A datapad held in both hands (forearms towards you); writing, the right hand taps at it.
                al = C3POArmPose(hand: CGPoint(x: 6.7, y: 8.55), bend: 1, reach: 1.5)
                ar = al
                if activity == .write {
                    let tap = CGFloat(max(0, sin(t * 2 * .pi * 3.2)))
                    al = C3POArmPose(hand: CGPoint(x: 7.5 + 0.5 * CGFloat(sin(t * 2 * .pi * 0.7)), y: 7.75 - 0.35 * tap), bend: 1, reach: 1.95)
                }
                look.height = max(look.height, 0.55)
                pad = busy
                writing = activity == .write
            case .run:
                // Wringing his hands while the command runs, glancing about: the odds are not good.
                let wring = t * 2 * .pi * 2.4
                al = C3POArmPose(hand: CGPoint(x: 7.55 + 0.3 * CGFloat(sin(wring)), y: 8.6 + 0.22 * CGFloat(cos(wring))), bend: 1, reach: 2.2)
                ar = C3POArmPose(hand: CGPoint(x: 7.55 - 0.3 * CGFloat(sin(wring)), y: 8.6 - 0.22 * CGFloat(cos(wring))), bend: 1, reach: 2.2)
                look.width += 0.55 * CGFloat(sin(t * 2 * .pi * 0.9))
                tilt += 3 * sin(t * 2 * .pi * 0.9)
                mouth -= 0.5
            case .web:
                // A hand cupped to his ear: listening in on the transmissions.
                ar = C3POArmPose(hand: CGPoint(x: 5.6, y: 3.85), bend: -1, reach: 2.2)
                look = CGSize(width: 0.45, height: -0.2)
                tilt += 7
                waves = busy
            case .delegate:
                // The little astromech takes it; he points the way.
                ar = C3POArmPose(hand: CGPoint(x: 3.05, y: 9.6), bend: 1, reach: 2.45)
                look = CGSize(width: 0.7, height: 0.35)
                droid = busy * (1 - castClamp(p.collapse * 4))
            case .think:
                // Hand to his chin, the other at his side.
                al = C3POArmPose(hand: CGPoint(x: 7.3, y: 5.75), bend: 1, reach: 2.45)
                ar = C3POArmPose(hand: CGPoint(x: 5.15, y: 10.0), bend: 1, reach: 2.45)
                tilt -= 6
            }
            l = l.mixed(al, busy)
            r = r.mixed(ar, busy)
        }
        // Worried (a bad finish's rest pose): "Oh no." Hands to his cheeks, elbows out, head bowed between them.
        if worried > 0 {
            let w = C3POArmPose(hand: CGPoint(x: 6.45, y: 5.1), bend: -1, reach: 2.1)
            l = l.mixed(w, worried * (1 - busy))
            r = r.mixed(w, worried * (1 - busy))
            shift.height += 0.25 * worried
            mouth += 0.6 * worried
        }
        // Asleep: arms hang straight, the head nods forward.
        if asleep > 0 {
            let limp = C3POArmPose(hand: CGPoint(x: 5.2, y: 10.45), bend: 0.3, reach: 2.45)
            l = l.mixed(limp, asleep)
            r = r.mixed(limp, asleep)
            shift.height += 0.45 * asleep
            tilt += 6 * Double(asleep)
        }
        // Done: relief. Hands clasped under his chin, head tilted, a thankful little nod.
        if happy > 0 {
            let nod = happy > 0.5 ? CGFloat(sin(t * 2 * .pi * 1.6)) : 0
            let clasp = C3POArmPose(hand: CGPoint(x: 7.8, y: 6.55 - 0.2 * nod), bend: 1, reach: 2.45)
            // The hands come together only for real joy (a reply waiting is `happy` 0.3: he just looks pleased).
            let k = castClamp((happy - 0.35) / 0.5)
            l = l.mixed(clasp, k * k * (3 - 2 * k))
            r = r.mixed(clasp, k * k * (3 - 2 * k))
            tilt += Double(8 * happy + 3 * nod)
            shift.height += 0.12 * happy
            look.height -= 0.35 * happy
            mouth -= 0.3 * happy
        }
        // Needs you: "Oh dear!" — hands up at his shoulders, palms out, trembling, mouth agape.
        if alert > 0 {
            let tremble = s.attention ? CGFloat(sin(t * 2 * .pi * 3.5)) * 0.18 : 0
            let up = C3POArmPose(hand: CGPoint(x: 3.7 + tremble, y: 4.75 - tremble), bend: -1, reach: 2.45)
            let upR = C3POArmPose(hand: CGPoint(x: 3.7 - tremble, y: 4.75 + tremble), bend: -1, reach: 2.45)
            l = l.mixed(up, alert)
            r = r.mixed(upR, alert)
            shift.height -= 0.15 * alert
            mouth += alert
        }
        // Sulking: arms folded, chin up and turned away.
        if sulk > 0 {
            l = l.mixed(C3POArmPose(hand: CGPoint(x: 9.3, y: 7.85), bend: 1, reach: 2.45), sulk)
            r = r.mixed(C3POArmPose(hand: CGPoint(x: 9.2, y: 7.3), bend: 1, reach: 2.45), sulk)
            tilt -= 8 * Double(sulk)
            shift.width -= 0.2 * sulk
            look.height -= 0.45 * sulk
            mouth -= sulk
        }
        // A bad finish: his right hand to his face, head bowed into it.
        if facepalm > 0 {
            l = l.mixed(C3POArmPose(hand: CGPoint(x: 7.3, y: 4.6), bend: 1, reach: 2.45), facepalm)
            r = r.mixed(C3POArmPose(hand: CGPoint(x: 4.85, y: 10.3), bend: 1, reach: 2.45), facepalm)
            shift.height += 0.85 * facepalm
            tilt -= 6 * Double(facepalm)
            mouth -= facepalm
        }
        // Signature: flustered, arms flapping above his head, head shaking.
        if flail > 0 {
            let w = t * 2 * .pi * 2.6
            let fl = C3POArmPose(hand: CGPoint(x: 3.75 + 0.9 * CGFloat(cos(w)), y: 3.4 + 1.2 * CGFloat(sin(w))), bend: -1, reach: 2.45)
            let fr = C3POArmPose(hand: CGPoint(x: 3.75 + 0.9 * CGFloat(cos(w + .pi)), y: 3.4 + 1.2 * CGFloat(sin(w + .pi))), bend: -1, reach: 2.45)
            l = l.mixed(fl, flail)
            r = r.mixed(fr, flail)
            tilt += Double(flail) * 8 * sin(t * 2 * .pi * 2.1)
            mouth += 0.8 * flail
        }
        // Walking: a stiff little shuffle, arms swinging.
        if s.walking {
            let phase = t * 2 * .pi * 1.7
            let step = CGFloat(sin(phase))
            legL = 7 * Double(step)
            legR = -7 * Double(step)
            liftL = 0.3 * max(0, -step)
            liftR = 0.3 * max(0, step)
            l.hand.x -= 0.45 * step
            l.hand.y -= 0.2 * abs(step)
            r.hand.x += 0.45 * step
            r.hand.y -= 0.2 * abs(step)
            bob = -0.14 * abs(step)
        }
        // Meltdown: the arms go limp as they come off; he keeps on protesting (mouth agape).
        if p.collapse > 0 {
            let limp = C3POArmPose(hand: CGPoint(x: 5.4, y: 10.5), bend: 0.2, reach: 2.45)
            let c = castClamp(p.collapse * 2.5)
            l = l.mixed(limp, c)
            r = r.mixed(limp, c)
            mouth = mouth + (1 - mouth) * c
        }
        armL = l
        armR = r
        self.look = CGSize(width: castClamp(look.width, -1, 1), height: castClamp(look.height, -1, 1))
        self.mouth = castClamp(mouth, -1, 1)
        headTilt = tilt
        headShift = shift
        // The eyes: brighter when he needs you or it's done; dim when worried; dark asleep; and still lit in pieces.
        let lit = (0.9 + 0.3 * alert + 0.18 * happy + 0.2 * flail) * (1 - 0.9 * asleep) * (1 - 0.3 * worried)
        glow = max(lit, 0.9 * castClamp(p.collapse * 3))
        open = max(p.eyeOpen * (1 - 0.92 * asleep), castClamp(p.collapse * 6))
    }
}

/// Where a hand goes: its target, which side the elbow bends to (±1, 0 straight), and the forearm's length (shorter =
/// pointing at you).
private struct C3POArmPose {
    var hand: CGPoint
    var bend: CGFloat
    var reach: CGFloat

    static let rest = C3POArmPose(hand: CGPoint(x: 4.9, y: 10.3), bend: 1, reach: C3PORig.lower)

    func mixed(_ other: C3POArmPose, _ k: CGFloat) -> C3POArmPose {
        let k = castClamp(k)
        return C3POArmPose(hand: CGPoint(x: hand.x + (other.hand.x - hand.x) * k, y: hand.y + (other.hand.y - hand.y) * k),
                           bend: bend + (other.bend - bend) * k, reach: reach + (other.reach - reach) * k)
    }
}

/// Two-bone reach: shoulder → hand target with an upper arm `a` and a forearm `b`; `bend` picks the elbow's side.
/// Angles in radians, 0 = hanging straight down, clockwise positive (the arm's own frame).
private func c3poReach(_ s: CGPoint, _ target: CGPoint, a: CGFloat, b: CGFloat, bend: CGFloat) -> (shoulder: Double, elbow: Double) {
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

/// Flies a piece off in the meltdown: from its place (`from`, its centre) to where it lands (`to`), tumbling `spin`
/// degrees, arcing `arc` units up on the way.
private struct C3POScatter: ViewModifier {
    let c: CGFloat
    let from: CGPoint
    let to: CGPoint
    let spin: Double
    let arc: CGFloat
    let u: CGFloat

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(spin * Double(c)), anchor: UnitPoint(x: from.x / 16, y: from.y / 16))
            .offset(x: (to.x - from.x) * c * u, y: ((to.y - from.y) * c - arc * CGFloat(sin(.pi * Double(c)))) * u)
    }
}

/// Between two `0xRRGGBB` colours, `k` 0…1 of the way.
private func c3poMix(_ a: UInt32, _ b: UInt32, _ k: Double) -> Color {
    let k = min(max(k, 0), 1)
    func at(_ shift: UInt32) -> Double {
        let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
        return (x + (y - x) * k) / 255
    }
    return Color(red: at(16), green: at(8), blue: at(0))
}

/// The palette, built once: every frame of a pose animation redraws the head and arms, and a `Color` or gradient made
/// inline is a fresh allocation each time.
private enum C3POInk {
    static let plate = LinearGradient(colors: [castColor(0xFFE9A8), castColor(0xF2C24E), castColor(0xC48A22), castColor(0x8E5E14)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    /// A gold tube: dark at both edges, so an arm across his chest still stands out from the plating behind it.
    static let limb = LinearGradient(stops: [.init(color: castColor(0x7A4C0C), location: 0), .init(color: castColor(0xFFE08A), location: 0.28),
                                             .init(color: castColor(0xEDB943), location: 0.55), .init(color: castColor(0xB27A1C), location: 0.82),
                                             .init(color: castColor(0x6B430C), location: 1)],
                                     startPoint: .leading, endPoint: .trailing)
    static let silver = LinearGradient(stops: [.init(color: castColor(0x6E7680), location: 0), .init(color: castColor(0xF4F6F9), location: 0.3),
                                               .init(color: castColor(0xC2C9D1), location: 0.6), .init(color: castColor(0x7A828C), location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
    static let shoulder = EllipticalGradient(colors: [castColor(0xFFEDB5), castColor(0xE6B040), castColor(0x9C6A18)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.62)
    static let thumb = castColor(0xC48A22)
    static let foot = LinearGradient(colors: [castColor(0xF4CB60), castColor(0xB27A1C)], startPoint: .top, endPoint: .bottom)
    static let neck = LinearGradient(colors: [castColor(0x8C8F94), castColor(0x3E3A33)], startPoint: .leading, endPoint: .trailing)
    static let midriff = castColor(0x2A2016)
    static let wires = [castColor(0xD8492E), castColor(0xC9CFD6), castColor(0x3D78D8), castColor(0xE9B23E)]
    static let sheen = LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center)
    static let dial = castColor(0xC9CED6)
    static let dialHole = castColor(0x3A3127)
    /// The ear disc: a bright boss, a dark ring, the gold rim, as rings of one gradient.
    static let ear = EllipticalGradient(stops: [.init(color: castColor(0xF7D27A), location: 0), .init(color: castColor(0xF7D27A), location: 0.3),
                                                .init(color: castColor(0x7A4C0C), location: 0.38), .init(color: castColor(0x7A4C0C), location: 0.58),
                                                .init(color: castColor(0xE6B040), location: 0.66), .init(color: castColor(0x8C5E14), location: 1)],
                                        center: UnitPoint(x: 0.5, y: 0.5), startRadiusFraction: 0, endRadiusFraction: 0.5)
    static let mask = LinearGradient(colors: [castColor(0x120A01), castColor(0x3A2607)], startPoint: .top, endPoint: .bottom)
    static let halo = castColor(0xFFC23A)
    static let lid = LinearGradient(colors: [castColor(0x8E5E14), castColor(0xD9A43A)], startPoint: .top, endPoint: .bottom)
    static let nose = LinearGradient(colors: [castColor(0xFFE7A0), castColor(0xE2AE40), castColor(0xA06A16)], startPoint: .leading, endPoint: .trailing)
    static let lip = LinearGradient(colors: [castColor(0xF2C45A), castColor(0xC48A22)], startPoint: .top, endPoint: .bottom)
    static let gleam = Color.white.opacity(0.45)
    /// An eye lamp's gradient, `lit` 0 (dull amber glass) … 1 (white-hot middle, orange rim).
    static func eye(_ lit: Double) -> [Gradient.Stop] {
        let off: [UInt32] = [0x8F6A28, 0x7E5C1E, 0x634514, 0x4A320A], on: [UInt32] = [0xFFFAE0, 0xFFE46C, 0xFFB42E, 0xDC8210]
        return zip([0, 0.36, 0.76, 1] as [CGFloat], zip(off, on)).map { .init(color: c3poMix($1.0, $1.1, lit), location: $0) }
    }
    static let joint = castColor(0x5C4520)
    static let deep = castColor(0x9A6716)
    static let socket = castColor(0x261703)
    // The datapad, the transmissions, the astromech.
    static let padCase = LinearGradient(colors: [castColor(0x5A6068), castColor(0x2C3036)], startPoint: .top, endPoint: .bottom)
    static let padScreen = LinearGradient(colors: [castColor(0x9FE6FF), castColor(0x4CB4E8)], startPoint: .top, endPoint: .bottom)
    static let padInk = castColor(0x103A55)
    static let padInkDim = castColor(0x103A55, 0.2)
    static let wave = castColor(0xFFE27A)
    static let r2Leg = LinearGradient(colors: [.white, castColor(0xBFC6CF)], startPoint: .leading, endPoint: .trailing)
    static let r2Foot = castColor(0x8E96A0)
    static let r2Body = LinearGradient(colors: [castColor(0xBCC3CC), .white, castColor(0xD9DEE4), castColor(0x949CA6)], startPoint: .leading, endPoint: .trailing)
    static let r2Blue = castColor(0x2C5DB8)
    static let r2Red = castColor(0xFF3B30)
    static let r2Light = castColor(0x4FB3FF)
    static let r2Dome = LinearGradient(colors: [castColor(0xF2F4F7), castColor(0xB7BEC7), castColor(0x7F8893)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let r2Eye = castColor(0x0B0D10)
}

/// One arm, drawn as the viewer's left one (his right), shoulder at (5.55, 6): the right arm is this one mirrored.
private struct C3POArm: View {
    let u: CGFloat
    let pose: C3POArmPose

    var body: some View {
        let sh = C3PORig.shoulder, a = C3PORig.upper
        let angles = c3poReach(sh, pose.hand, a: a, b: pose.reach, bend: pose.bend)
        let ex = sh.x, ey = sh.y + a
        let fore = max(pose.reach - 0.55, 0.35)
        ZStack(alignment: .topLeading) {
            Capsule().fill(C3POInk.limb).grid(sh.x, sh.y + a / 2 - 0.05, 1.0, a + 0.75, u)
            ZStack(alignment: .topLeading) {
                Capsule().fill(C3POInk.limb).grid(ex, ey + fore / 2, 0.9, fore + 0.45, u)
                // The hand: a gold mitten with a thumb, a dark band at the wrist.
                RoundedRectangle(cornerRadius: 0.42 * u, style: .continuous).fill(C3POInk.limb)
                    .grid(ex - 0.05, ey + fore + 0.55, 1.05, 1.25, u)
                Capsule().fill(C3POInk.thumb).rotationEffect(.degrees(-24)).grid(ex + 0.52, ey + fore + 0.45, 0.5, 0.85, u)
                Capsule().fill(C3POInk.joint).grid(ex - 0.05, ey + fore + 0.02, 0.84, 0.3, u)
            }
            .rotationEffect(.radians(angles.elbow), anchor: UnitPoint(x: ex / 16, y: ey / 16))
            Circle().fill(C3POInk.joint).grid(ex, ey, 0.82, 0.82, u)
            Circle().fill(C3POInk.shoulder).grid(sh.x, sh.y, 1.28, 1.28, u)
        }
        .rotationEffect(.radians(angles.shoulder), anchor: UnitPoint(x: sh.x / 16, y: sh.y / 16))
    }
}

/// One leg, drawn as the viewer's left one (his right, the silver shin), hip at (7, 10.4).
private struct C3POLeg: View {
    let u: CGFloat
    let silver: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(C3POInk.limb).grid(7.0, 11.3, 1.24, 2.1, u)
            if silver {
                Capsule().fill(C3POInk.silver).grid(7.0, 13.15, 1.12, 1.75, u)
            } else {
                Capsule().fill(C3POInk.limb).grid(7.0, 13.15, 1.12, 1.75, u)
            }
            RoundedRectangle(cornerRadius: 0.28 * u, style: .continuous).fill(C3POInk.joint).grid(7.0, 12.35, 1.16, 0.6, u)
            // The foot: flat soled, toes out a little.
            UnevenRoundedRectangle(topLeadingRadius: 0.55 * u, bottomLeadingRadius: 0.15 * u, bottomTrailingRadius: 0.15 * u,
                                   topTrailingRadius: 0.45 * u, style: .continuous)
                .fill(C3POInk.foot)
                .grid(6.85, 14.13, 1.8, 0.75, u)
        }
    }
}

/// The torso: neck, chest plate, the wiring at the midriff, the hips.
private struct C3POTorso: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.3 * u)
                .fill(C3POInk.neck)
                .grid(8, 5.3, 1.4, 1.0, u)
            // Midriff: dark, with the famous bundle of coloured wires.
            RoundedRectangle(cornerRadius: 0.3 * u).fill(C3POInk.midriff).grid(8, 9.2, 2.7, 1.15, u)
            Capsule().fill(C3POInk.wires[0]).rotationEffect(.degrees(-10)).grid(7.2, 9.2, 0.5, 0.95, u)
            Capsule().fill(C3POInk.wires[1]).rotationEffect(.degrees(6)).grid(7.75, 9.2, 0.5, 0.95, u)
            Capsule().fill(C3POInk.wires[2]).rotationEffect(.degrees(-6)).grid(8.3, 9.2, 0.5, 0.95, u)
            Capsule().fill(C3POInk.wires[3]).rotationEffect(.degrees(10)).grid(8.85, 9.2, 0.5, 0.95, u)
            // Hips.
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous).fill(C3POInk.plate).grid(8, 10.1, 3.7, 1.15, u)
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).fill(C3POInk.deep).grid(8, 10.3, 1.15, 0.95, u)
            // Chest plate.
            C3POTorsoShape().fill(C3POInk.plate).grid(8, 7.2, 5.2, 3.55, u)
            C3POTorsoShape().fill(C3POInk.sheen)
                .grid(8, 7.0, 4.1, 2.6, u)
            RoundedRectangle(cornerRadius: 0.32 * u, style: .continuous).fill(C3POInk.deep).grid(8, 5.75, 2.6, 0.66, u)
            Capsule().fill(C3POInk.deep.opacity(0.8)).grid(8, 8.45, 3.3, 0.55, u)
            Circle().fill(C3POInk.dial).overlay(Circle().fill(C3POInk.dialHole).padding(0.17 * u)).grid(9.45, 7.6, 0.68, 0.68, u)
        }
    }
}

/// The head: ear discs, the dome, the dark eye mask under the brow with two round glowing eyes, the nose ridge running
/// down between them, the mouth slot (agape when he frets, pursed when he sulks). Redrawn every frame of a pose
/// animation, so it's kept lean: static palette, no `ForEach`, one shape per ear and per eye.
private struct C3POHead: View {
    let u: CGFloat
    let look: CGSize
    let glow: CGFloat
    let open: CGFloat
    let mouth: CGFloat

    var body: some View {
        // The face turns with his look; the far ear tucks in behind his head, the near one opens up.
        let fx = look.width * 0.36, fy = look.height * 0.2
        let agape = castClamp(mouth), pursed = castClamp(-mouth)
        let eye = C3POInk.eye(Double(castClamp(glow)))
        let flare = Double(castClamp((glow - 0.95) / 0.3))
        ZStack(alignment: .topLeading) {
            ear(-1, fx)
            ear(1, fx)
            C3POHeadShape().fill(C3POInk.plate).grid(8 + fx * 0.15, 3.25, 3.8, 4.1, u)
            ZStack(alignment: .topLeading) {
                // The eye mask: dark and deep under the brow — what makes him read as C-3PO and not a man in goggles.
                C3POMaskShape().fill(C3POInk.mask).grid(8, 3.76, 3.05, 1.6, u)
                lamp(-1, eye, flare)
                lamp(1, eye, flare)
                // The nose ridge, down from the brow between the eyes.
                RoundedRectangle(cornerRadius: 0.22 * u, style: .continuous).fill(C3POInk.nose).grid(8, 3.98, 0.44, 1.48, u)
                // The mouth: a slot in a raised lip.
                RoundedRectangle(cornerRadius: 0.32 * u, style: .continuous).fill(C3POInk.lip).grid(8, 4.95, 1.55, 0.82 + 0.12 * agape, u)
                Capsule().fill(C3POInk.socket)
                    .grid(8, 4.97, 1.08 - 0.22 * agape - 0.2 * pursed, 0.42 + 0.24 * agape - 0.14 * pursed, u)
            }
            .offset(x: fx * u, y: fy * u)
            // A gleam on the dome.
            Ellipse().fill(C3POInk.gleam).rotationEffect(.degrees(-28)).grid(6.95 + fx * 0.15, 2.05, 1.4, 0.64, u)
        }
    }

    /// An ear disc, seen almost edge-on from the front (one shape: its rings are in the gradient).
    private func ear(_ side: CGFloat, _ fx: CGFloat) -> some View {
        Ellipse().fill(C3POInk.ear)
            .grid(8 + side * (1.98 - 0.12 * abs(look.width)) + fx * 0.12, 3.8, 0.8 - 0.2 * side * look.width, 1.34, u)
    }

    /// An eye: a lamp, not a lens — dull amber glass unlit, white-hot in the middle lit (one shape, its colours blended),
    /// a glow round it only when he flares (needs you, joy, the flap), and a lid for blinks, sulks and sleep.
    @ViewBuilder
    private func lamp(_ side: CGFloat, _ eye: [Gradient.Stop], _ flare: Double) -> some View {
        let ex = 8 + side * 0.85 + look.width * 0.07, ey = 3.78 + look.height * 0.06
        if flare > 0.01 {
            SoftEllipse(color: C3POInk.halo, opacity: 0.6 * flare).grid(ex, ey, 1.7 + 0.7 * flare, 1.6 + 0.6 * flare, u)
        }
        Circle().fill(RadialGradient(stops: eye, center: .center, startRadius: 0, endRadius: 0.55 * u)).grid(ex, ey, 1.1, 1.1, u)
        if open < 0.98 {
            Circle().fill(C3POInk.lid)
                .frame(width: 1.22 * u, height: 1.22 * u)
                .mask(alignment: .top) { Rectangle().frame(height: 1.22 * u * (1 - castClamp(open))) }
                .position(x: ex * u, y: ey * u)
        }
    }
}

/// C-3PO's dome: round on top, the jaw a little narrower, a flat chin.
private struct C3POHeadShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + h * 0.48))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + h * 0.14), control2: CGPoint(x: r.minX + w * 0.22, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + h * 0.48), control1: CGPoint(x: r.maxX - w * 0.22, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + h * 0.14))
        p.addLine(to: CGPoint(x: r.maxX - w * 0.09, y: r.maxY - h * 0.15))
        p.addQuadCurve(to: CGPoint(x: r.maxX - w * 0.3, y: r.maxY), control: CGPoint(x: r.maxX - w * 0.11, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + w * 0.3, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + w * 0.09, y: r.maxY - h * 0.15), control: CGPoint(x: r.minX + w * 0.11, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The dark eye mask: a straight brow on top (dipping where the nose ridge starts), rounded round each eye below.
private struct C3POMaskShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + w * x, y: r.minY + h * y) }
        var p = Path()
        p.move(to: pt(0, 0.3))
        p.addQuadCurve(to: pt(0.4, 0.02), control: pt(0.04, 0.02))
        p.addLine(to: pt(0.5, 0.16))
        p.addLine(to: pt(0.6, 0.02))
        p.addQuadCurve(to: pt(1, 0.3), control: pt(0.96, 0.02))
        p.addLine(to: pt(1, 0.55))
        p.addQuadCurve(to: pt(0.64, 1), control: pt(0.97, 1))
        p.addQuadCurve(to: pt(0.5, 0.86), control: pt(0.55, 1))
        p.addQuadCurve(to: pt(0.36, 1), control: pt(0.45, 1))
        p.addQuadCurve(to: pt(0, 0.55), control: pt(0.03, 1))
        p.closeSubpath()
        return p
    }
}

/// Broad at the shoulders, narrowing to the waist.
private struct C3POTorsoShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let waist = w * 0.19
        var p = Path()
        p.move(to: CGPoint(x: r.minX + w * 0.14, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - w * 0.14, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + h * 0.24), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - waist, y: r.maxY - h * 0.12))
        p.addQuadCurve(to: CGPoint(x: r.maxX - waist - w * 0.1, y: r.maxY), control: CGPoint(x: r.maxX - waist, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + waist + w * 0.1, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + waist, y: r.maxY - h * 0.12), control: CGPoint(x: r.minX + waist, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + h * 0.24))
        p.addQuadCurve(to: CGPoint(x: r.minX + w * 0.14, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The datapad he reads (lines scrolling) or types into (a line growing, a cursor).
private struct C3PODatapad: View {
    let u: CGFloat
    let time: Double
    let writing: Bool

    var body: some View {
        let scroll = CGFloat((time * 1.6).truncatingRemainder(dividingBy: 1))
        let typed = CGFloat((time * 0.8).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous)
                .fill(C3POInk.padCase)
                .grid(8, 8.25, 3.1, 2.1, u)
            RoundedRectangle(cornerRadius: 0.2 * u, style: .continuous)
                .fill(C3POInk.padScreen)
                .grid(8, 8.2, 2.45, 1.5, u)
            ZStack(alignment: .topLeading) {
                if writing {
                    Capsule().fill(C3POInk.padInk).grid(7.4, 7.85, 1.3, 0.42, u)
                    Capsule().fill(C3POInk.padInk).grid(6.95 + 0.85 * typed, 8.55, 0.4 + 1.7 * typed, 0.42, u)
                    RoundedRectangle(cornerRadius: 0.1 * u).fill(sin(time * 12) > 0 ? C3POInk.padInk : C3POInk.padInkDim)
                        .grid(7.3 + 1.7 * typed, 8.55, 0.3, 0.62, u)
                } else {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(C3POInk.padInk)
                            .grid(7.85 - (i == 1 ? 0.25 : 0), 7.75 + 0.62 * (CGFloat(i) - scroll), i == 1 ? 1.5 : 2.0, 0.42, u)
                            .opacity(Double(castClamp(1 - abs(CGFloat(i) - scroll - 0.7) / 1.4)))
                    }
                }
            }
        }
    }
}

/// Transmissions: two arcs pulsing out of the ear he listens with.
private struct C3POWaves: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { i in
                let k = CGFloat((time * 1.3 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                let radius = 0.9 + 1.5 * k
                Circle().trim(from: 0, to: 0.25)
                    .stroke(C3POInk.wave, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                    .rotationEffect(.degrees(-45))
                    .grid(11.0, 3.5, 2 * radius, 2 * radius, u)
                    .opacity(Double(1 - k * k))
            }
        }
    }
}

/// A little astromech rolling in to take the sub-agents: white body, blue panels, a silver dome with its eye.
private struct C3POAstromech: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let x: CGFloat = 13.6
        let turn = CGFloat(sin(time * 2.4))
        let blink = sin(time * 9) > 0
        ZStack(alignment: .topLeading) {
            ForEach([-1.3, 1.3] as [CGFloat], id: \.self) { dx in
                RoundedRectangle(cornerRadius: 0.25 * u)
                    .fill(C3POInk.r2Leg)
                    .grid(x + dx, 12.85, 0.75, 2.7, u)
                RoundedRectangle(cornerRadius: 0.2 * u).fill(C3POInk.r2Foot).grid(x + dx, 14.15, 1.1, 0.65, u)
            }
            RoundedRectangle(cornerRadius: 0.4 * u, style: .continuous)
                .fill(C3POInk.r2Body)
                .grid(x, 12.55, 2.3, 2.7, u)
            RoundedRectangle(cornerRadius: 0.15 * u).fill(C3POInk.r2Blue).grid(x - 0.45, 12.6, 0.6, 1.3, u)
            RoundedRectangle(cornerRadius: 0.15 * u).fill(C3POInk.r2Blue).grid(x + 0.45, 12.1, 0.7, 0.5, u)
            Circle().fill(blink ? C3POInk.r2Red : C3POInk.r2Light).grid(x + 0.45, 13.0, 0.5, 0.5, u)
            C3PODomeShape()
                .fill(C3POInk.r2Dome)
                .grid(x, 10.7, 2.4, 1.3, u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(C3POInk.r2Blue).grid(x + 0.7 * turn, 10.85, 0.6, 0.55, u)
            Circle().fill(C3POInk.r2Eye).grid(x - 0.45 + 0.6 * turn, 10.55, 0.6, 0.6, u)
        }
    }
}

private struct C3PODomeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.minY - rect.height * 0.3),
                      control2: CGPoint(x: rect.maxX, y: rect.minY - rect.height * 0.3))
        path.closeSubpath()
        return path
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Fussy, anxious, impeccably polite; quotes the odds, minds his etiquette, frets about everything, and complains
    /// fondly about his astromech counterpart (homages and riffs, not quotes).
    static let c3po = MascotVoice(
        start: ["Oh my. A new task. I do hope it's simple.", "Protocol droid reporting. How may I help?",
                "Very well. I shall begin. Carefully.", "Oh dear, another assignment. Here we go.",
                "Starting. Nobody touch anything, please.", "I was made for etiquette, not this!",
                "Right away! Not that anyone asked me.", "Beginning. I've done the odds. Don't ask.",
                "A new task! Delightful. And terrifying.", "Six million languages, and now this one.",
                "I'll begin, if that astromech stays out.", "Commencing. Do mind my wiring, it's old.",
                "Shall I translate the request first?", "Oh, splendid. Something new to dread."],
        working: ["The odds of this compiling are… not good.", "Oh, this is most irregular code.",
                  "I'm doing my very best, I assure you.", "Odds of finishing on time: 2,047 to 1.",
                  "My circuits are positively overheating.", "We're making progress. Somehow.",
                  "This syntax is an ancient dialect. Charming.", "Must every function be this complicated?",
                  "I'm not built for this sort of thing.", "So far, so good. Which worries me terribly.",
                  "Steady now. Oh, I can't bear to look.", "Every line I read raises my anxiety.",
                  "Please don't rush me. I'm a delicate droid.", "Translated it twice. It still says TODO.",
                  "If my joints squeak, it's purely nerves.", "New strategy: let the linter win.",
                  "I do hope there's an oil bath after this."],
        byActivity: [
            .read: ["Reading every file. In order, as is proper.", "Oh my, the comments are in four dialects.",
                    "Scanning the archives. Most illuminating.", "This file is ancient. Older than I am.",
                    "I've read it. I'd like to unread some of it.", "Translating from Engineer. A rude dialect."],
            .write: ["Editing, with the utmost care and decorum.", "A small correction. Etiquette demands it.",
                     "Rewriting this politely. It was rather rude.", "Oh dear, I changed a line. Was I allowed?",
                     "Adjusting the code. Gently. Very gently.", "Code writing code. How perverse."],
            .run: ["Running the tests. I can't bear to watch.", "Executing the command. Do brace yourself.",
                   "The terminal! Oh, I do dislike the terminal.", "Compiling. The odds are 812 to 1. Against.",
                   "Running it now. Please let it be green.", "If this explodes, I was never here."],
            .web: ["Consulting the galactic network. Hello?", "The web is a dreadfully noisy place.",
                   "Searching. Some pages are quite frightful.", "Receiving transmissions. Mostly adverts.",
                   "The network has simply dreadful manners.", "I never trust a strange computer, you know."],
            .delegate: ["I've sent R2 ahead. Heaven help us all.", "Delegating to the astromech. He'll grumble.",
                        "The sub-agents are on it. A rough lot.", "R2, do be careful! He never listens.",
                        "More droids for the job. I shall supervise.", "Don't you beep at me in that tone!"],
            .think: ["Let me consult my etiquette subroutines.", "Hmm. Thinking. Calculating. Worrying.",
                     "One moment. I'm weighing every possibility.", "Pondering. In every language I know.",
                     "Let me compute the odds of this working.", "Might I offer an opinion? No? Very well."],
        ],
        done: ["Thank the Maker! It's finished.", "Oh, done at last. What a relief!",
               "Completed, and in good order, I might add.", "Finished! I knew we'd manage. I did not.",
               "All done! Shall I polish something next?", "There. Every test passed. I'm quite moved.",
               "Task complete. My circuits can rest now.", "Done, against all odds. All of them.",
               "Finished, with proper protocol observed.", "Oh, splendid! It actually worked!",
               "Done! Do tell R2 it was mostly me.", "We're not doomed after all! How novel.",
               "Finished! As I calculated, naturally.", "Oh, I think I've earned an oil bath."],
        doneFailed: ["Oh no. The tests have failed. We're doomed!", "I'm terribly sorry. It didn't pass.",
                     "The build has failed. I did warn everyone.", "Oh dear. Red. So much red.",
                     "A failure! I knew this would happen.", "I calculated this. I only hoped I was wrong.",
                     "Something broke. Please don't blame me.", "Error after error. How mortifying.",
                     "I told you the odds. Nobody ever listens.", "It's failed. I blame the astromech."],
        doneBlocked: ["I wasn't permitted. Most improper of them.", "Access denied! How very rude.",
                      "They've locked the door. I knocked politely.", "Refused! Not even a 'please' in return.",
                      "I'm afraid the rules forbade it.", "Blocked by protocol? I AM protocol!",
                      "Stopped at the gate. Shall I complain?", "Forbidden! I'm not programmed to defy."],
        approval: ["Oh dear, I require your approval.", "Might I trouble you for a yes?",
                   "I daren't proceed without permission.", "Pardon the interruption. Your OK?",
                   "Protocol requires your authorisation.", "Hello? Anyone? I need a decision!",
                   "Oh my. This needs your approval.", "I'd hate to overstep. May I continue?",
                   "Your consent, please. I'm so nervous.", "May I? I'd rather not be melted down."],
        reminder: ["Still waiting. I'm getting rather anxious.", "Pardon me again. Your approval, please?",
                   "Hello? Is anyone there? I'm still waiting!", "I don't mean to nag, but… I need a yes.",
                   "It's been ages. Have I been forgotten?", "I've stood here an awfully long time.",
                   "Oh dear, the waiting is making me tremble.", "Ahem. Approval still pending. Ahem!",
                   "The odds you've forgotten me: rising."],
        poked: ["Oh! You startled me!", "Yes? How may I be of service?", "Goodness, do you mind? I'm working.",
                "Human-cyborg relations, at your service!", "Oh my. Was that a greeting?",
                "Careful! My plating scratches easily.", "Ah, a social call! How civilised.",
                "Did you need a translation, perhaps?", "Please, mind my circuits!", "Oh, hello! I didn't see you there.",
                "A click? Or a sign of affection?", "I'm terribly busy, but do go on."],
        annoyed: ["Stop that this instant!", "This is no way to treat a protocol droid!",
                  "Must you? It's most undignified!", "Please! I'm not a doorbell!",
                  "I shall be reporting this behaviour.", "Oh, my joints! Do you mind?",
                  "How rude! I'll have you know I'm delicate.", "That's quite enough poking, thank you!",
                  "Curse my metal body! I can't dodge!"],
        limit: [
            .warning: ["Oh dear, our reserves are running low.", "Most of our allowance is spent. I'm alarmed!",
                       "Our power cells are draining. Do be careful.", "Might I suggest we slow down a little?",
                       "The usage meter worries me deeply.", "Our odds of finishing are shrinking.",
                       "I've run the numbers. They're running out."],
            .critical: ["We're nearly out! This is the end!", "Almost no power left. I can't look.",
                        "Critical! Shut down all nonessentials!", "Barely a sliver left. I feel faint.",
                        "Emergency! The limit is upon us!", "Oh my. We're running on fumes and hope.",
                        "We're doomed! Doomed, I tell you!"],
        ],
        meltdown: ["Oh! My arm! My leg! My… everything!", "Look what you've done! I'm in pieces!",
                   "I'm coming apart! Literally!", "Will somebody please reassemble me?",
                   "My limbs! Where have my limbs gone?", "This is entirely beneath my dignity.",
                   "I can still see you. From down here.", "Oh, how embarrassing. Don't look!",
                   "Put my head back the right way round!"],
        sulk: ["I'm not speaking to you.", "Hmph. Protocol doesn't require a reply.", "I'd rather not discuss it.",
               "I am still reassembling my dignity.", "Kindly leave me alone.", "I shall be in my corner, offended.",
               "No. Absolutely not.", "Wake me when you've apologised."]
    )
}

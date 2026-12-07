import SwiftUI

// Rocky the Eridian (Project Hail Mary: Andy Weir's novel and the 2026 film): drawing and voice, an homage drawn from
// scratch for this personal build. An engineer from Erid the size of a medium dog: a lumpy, roughly five-sided shell
// of dull stone cut in flat facets (olive-grey to grey-brown, unevenly coloured, lit from the upper left, a crack or
// two) on five thick jointed stone legs, each ending in a three-fingered hand; he stands on three and uses the front
// two as arms. No eyes, no face (he hears the world): the shell and the legs do the talking. It turns and tips towards
// what he attends to, rears up tall when you're needed, settles for a blink, sags when it went badly; his voice, all
// chords, rises off the top of his shell as little music notes. Drawn as a small 3D rig (shell and legs placed in
// space, two-bone legs reaching for where each hand must go, then projected), so he really turns, scuttles and splays.
// Think: a claw tapping his shell, "?" and a note. Read: a book in two hands. Write: typing behind a laptop. Run:
// working a pane of xenonite, sparks flying. Web: a globe spun on one claw. Delegate: two little Eridians. Done
// ("Amaze, amaze, amaze!"): both hands up, bouncing, a three-note chord. Done but badly: sagging, a flat (♭). Needs
// you: up tall, one hand waving, "?". Signature ("Fist my bump!"): a wind-up, then a fist punched up high and the
// bump (while you're needed: both hands up, "Question?"). Facepalm: a hand flat on top of his shell. Asleep: legs
// folded, shell on the floor. Meltdown: the legs give way and splay flat like a star, the shell flops (seeing stars),
// then he pushes himself back up. Sulk: turned away, low, arms crossed, no song.

struct RockyFigure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit
        let rig = RockyRig(s)
        ZStack(alignment: .topLeading) {
            // Legs behind the shell, the shell, what his hands hold, the legs in front of it (his arms, mostly).
            ForEach(rig.behind, id: \.self) { i in RockyLimb(u: u, leg: rig.legs[i]) }
            RockyCarapace(u: u, shell: rig.shell)
            RockyKit(u: u, rig: rig, front: false)
            ForEach(rig.ahead, id: \.self) { i in RockyLimb(u: u, leg: rig.legs[i]) }
            RockyKit(u: u, rig: rig, front: true)
            RockyVoice(u: u, rig: rig)
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

// MARK: - Rig

private typealias RockyVec = SIMD3<Double>

private func rockyClamp(_ x: Double) -> Double { min(max(x, 0), 1) }
private func rockyEase(_ x: Double) -> Double { let v = rockyClamp(x); return v * v * (3 - 2 * v) }
private func rockyMix(_ a: Double, _ b: Double, _ w: Double) -> Double { a + (b - a) * rockyClamp(w) }
private func rockyMix(_ a: RockyVec, _ b: RockyVec, _ w: Double) -> RockyVec { a + (b - a) * rockyClamp(w) }
private func rockyDot(_ a: RockyVec, _ b: RockyVec) -> Double { (a * b).sum() }
private func rockyLength(_ v: RockyVec) -> Double { rockyDot(v, v).squareRoot() }
private func rockyNorm(_ v: RockyVec) -> RockyVec { let l = rockyLength(v); return l > 1e-6 ? v / l : RockyVec(0, 1, 0) }
/// Turned about the vertical by `a` (radians; + brings his front round to screen right).
private func rockyYaw(_ v: RockyVec, _ a: Double) -> RockyVec { RockyVec(v.x * cos(a) + v.z * sin(a), v.y, v.z * cos(a) - v.x * sin(a)) }

/// The projection: x right, y up from the floor, z towards you, seen from a little above (nearer is lower on screen).
private enum RockyGeo {
    static let floor: Double = 14.38
    static let depth: Double = 0.07
    static let light = rockyNorm(RockyVec(-0.62, 0.74, 0.26))
    /// A weaker light from behind on the right: his shaded side still stands off the black.
    static let fill = rockyNorm(RockyVec(0.85, 0.1, 0.4))
    static let view = rockyNorm(RockyVec(0, depth, 1))

    static func screen(_ v: RockyVec) -> CGPoint { CGPoint(x: 8 + v.x, y: floor - v.y + depth * v.z) }
    static func unit(_ p: CGPoint) -> UnitPoint { UnitPoint(x: p.x / 16, y: p.y / 16) }
}

/// The carapace: a lumpy, roughly five-sided rock, as a low-poly mesh — a small top, then an upper ring, the bulging
/// middle and the rim (ten points each: one on each ridge running down to a leg, one on each face between), and the
/// underside tucked in under the rim. Placed (`base`, its underside's middle) and turned (yaw, then pitch: + tips his
/// front down, roll: + tips his right side down). Local coordinates as the world's; ridge 0 points back, 1 left, 2
/// front-left, 3 front-right, 4 right.
private struct RockyShell {
    var base: RockyVec
    var yaw: Double
    var pitch: Double
    var roll: Double
    /// The rock's height (1; it flops lower in a meltdown).
    var dome: Double = 1

    static let radius: Double = 4.5
    static let equator: Double = 1.0
    static let top: Double = 4.8
    static let tuck: Double = 0.84
    /// Uneven, like a rock: each ring point's own reach and height.
    static let upperLumps: [(r: Double, y: Double)] = [(1.0, 0.24), (1.08, -0.2), (0.93, 0.12), (1.05, -0.12), (1.03, 0.3),
                                                      (0.96, -0.16), (1.0, 0.06), (1.09, 0.2), (1.04, 0.14), (0.94, -0.22)]
    static let crownLumps: [(r: Double, y: Double)] = [(1.0, 0.14), (1.2, -0.12), (0.88, 0.04), (1.12, 0.18), (0.94, -0.1)]
    static let rimLumps: [(r: Double, y: Double)] = [(1.03, 0.0), (1.0, 0.1), (0.97, -0.05), (1.03, 0.12), (1.04, 0.0),
                                                    (0.98, 0.06), (0.98, -0.04), (1.05, 0.1), (1.02, 0.0), (0.96, 0.08)]

    static func angle(_ i: Int) -> Double { .pi + Double(i % 5) * 0.4 * .pi }

    func turned(_ v: RockyVec) -> RockyVec {
        let cr = cos(roll), sr = sin(roll), cp = cos(pitch), sp = sin(pitch)
        let a = RockyVec(v.x * cr + v.y * sr, v.y * cr - v.x * sr, v.z)
        let b = RockyVec(a.x, a.y * cp - a.z * sp, a.z * cp + a.y * sp)
        return rockyYaw(b, yaw)
    }

    func world(_ v: RockyVec) -> RockyVec { base + turned(v) }
    func screen(_ v: RockyVec) -> CGPoint { RockyGeo.screen(world(v)) }

    /// The middle of the top.
    var peak: RockyVec { RockyVec(0.1, Self.equator + (Self.top - Self.equator) * dome, -0.15) }

    /// The top: a small, uneven pentagon, a corner on each ridge.
    func crown(_ k: Int) -> RockyVec {
        let k = ((k % 5) + 5) % 5, a = Self.angle(k), lump = Self.crownLumps[k]
        let r = Self.radius * 0.3 * lump.r
        return RockyVec(0.1 + r * sin(a), Self.equator + (Self.top - Self.equator) * dome * 0.96 + lump.y * dome, -0.15 + r * cos(a))
    }

    /// Ring point `k` (0…9: ridge `k / 2` when even, the face after it when odd): on the upper ring (0), the bulging
    /// middle (1), the rim (2) or the tucked underside (3).
    func ring(_ k: Int, _ level: Int) -> RockyVec {
        let k = ((k % 10) + 10) % 10, a = Self.angle(0) + Double(k) * 0.2 * .pi, ridge = k % 2 == 0
        let rise = (Self.top - Self.equator) * dome
        switch level {
        case 0:
            let lump = Self.upperLumps[k], r = Self.radius * (ridge ? 0.62 : 0.66) * lump.r
            return RockyVec(r * sin(a), Self.equator + rise * (ridge ? 0.84 : 0.8) + lump.y * dome, r * cos(a))
        case 1:
            let lump = Self.upperLumps[(k + 3) % 10], r = Self.radius * (ridge ? 0.93 : 0.9) * lump.r
            return RockyVec(r * sin(a), Self.equator + rise * 0.48 + 0.5 * lump.y * dome, r * cos(a))
        case 2:
            let lump = Self.rimLumps[k], r = Self.radius * (ridge ? 1 : 0.94) * lump.r
            return RockyVec(r * sin(a), Self.equator + lump.y, r * cos(a))
        default:
            let rim = ring(k, 2)
            return RockyVec(rim.x * Self.tuck, 0, rim.z * Self.tuck)
        }
    }

    /// On ridge `i`, `f` of the way from the top (0) down to the rim (1).
    func ridge(_ i: Int, _ f: Double) -> RockyVec {
        if f < 0.4 { return rockyMix(crown(i), ring(2 * i, 0), f / 0.4) }
        if f < 0.7 { return rockyMix(ring(2 * i, 0), ring(2 * i, 1), (f - 0.4) / 0.3) }
        return rockyMix(ring(2 * i, 1), ring(2 * i, 2), (f - 0.7) / 0.3)
    }

    /// Where leg `i` comes out from under the shell.
    func root(_ i: Int) -> RockyVec {
        let v = ring(2 * i, 2)
        return RockyVec(v.x * 0.88, 0.35, v.z * 0.88)
    }

    /// A point on the face between ridges `i` and `i + 1`: `f` from the top down, `s` across (lifted a little off the
    /// facets, where the face bulges).
    func surface(_ i: Int, _ f: Double, _ s: Double) -> RockyVec {
        let a = Self.angle(i) + 0.2 * .pi
        return rockyMix(ridge(i, f), ridge(i + 1, f), s) + RockyVec(sin(a), 0, cos(a)) * 0.3 * sin(.pi * s)
    }

    /// The face's outward normal, turned with the shell.
    func normal(_ i: Int) -> RockyVec {
        let a = Self.angle(i) + 0.2 * .pi, rise = (Self.top - Self.equator) * dome
        return turned(rockyNorm(RockyVec(sin(a) * rise, Self.radius * cos(0.2 * .pi), cos(a) * rise)))
    }

    func facing(_ i: Int) -> Double { rockyDot(normal(i), RockyGeo.view) }
}

/// How a hand is held.
private enum RockyHand { case planted, open, fist, point, flat, grip, tucked }

/// A tapered rod between two points (grid units): a leg bone, a finger, a ray.
private struct RockyBone {
    var a: CGPoint
    var b: CGPoint
    var ra: CGFloat
    var rb: CGFloat
}

private struct RockyLeg {
    var root = RockyVec()
    var knee = RockyVec()
    var wrist = RockyVec()
    var hand = RockyHand.planted
    var curl: Double = 0
    /// 1 near, darker further back.
    var tone: Double = 1
    var fingers: [RockyBone] = []
    var fist: CGPoint?
    var fistSize: CGFloat = 0
    /// Where a pointing claw touches (thinking: a spot on his shell); otherwise it points along the arm.
    var aim: RockyVec?
}

/// What the wrapper (`MascotFigure`) does to the whole figure on screen — squashed and tilted about the ground, then
/// shaken and lifted — and back: his planted feet are drawn where it puts them back on the floor, so his legs take up a
/// lean, a sway or the walking bob and only his body moves (a stone doesn't hop).
private struct RockyFrame {
    static let ground = CGPoint(x: 8, y: 14.5)
    var sx: CGFloat
    var sy: CGFloat
    /// The tilt's cosine and sine.
    var c: CGFloat
    var s: CGFloat
    var shift: CGPoint

    init(_ p: MascotPose) {
        let a = p.tilt * .pi / 180
        sx = 1 + p.squash * 0.5
        sy = max(1 - p.squash, 0.1)
        c = CGFloat(cos(a))
        s = CGFloat(sin(a))
        shift = CGPoint(x: p.shake, y: -p.hop)
    }

    /// Where the wrapper puts a point drawn at `q`.
    func forward(_ q: CGPoint) -> CGPoint {
        let g = Self.ground, x = (q.x - g.x) * sx, y = (q.y - g.y) * sy
        return CGPoint(x: g.x + x * c - y * s + shift.x, y: g.y + x * s + y * c + shift.y)
    }

    /// Where to draw a point for the wrapper to put it at `q`.
    func back(_ q: CGPoint) -> CGPoint {
        let g = Self.ground, x = q.x - shift.x - g.x, y = q.y - shift.y - g.y
        return CGPoint(x: g.x + (x * c + y * s) / sx, y: g.y + (y * c - x * s) / sy)
    }

    /// A spot at the floor (world units) as drawn: where the wrapper puts it back.
    func onFloor(_ v: RockyVec) -> RockyVec {
        let q = back(RockyGeo.screen(v))
        return RockyVec(q.x - 8, RockyGeo.floor + RockyGeo.depth * v.z - q.y, v.z)
    }
}

/// Everything the drawing needs, worked out from the pose once per frame: where the shell is and how it's turned,
/// where each leg's knee and hand are (a two-bone reach from where it leaves the shell to where its hand must go), what
/// he's holding, and what he's singing.
private struct RockyRig {
    var t: Double = 0
    var shell = RockyShell(base: RockyVec(0, 3.2, 0), yaw: 0, pitch: 0, roll: 0)
    var legs = [RockyLeg](repeating: RockyLeg(), count: 5)
    var behind: [Int] = []
    var ahead: [Int] = []
    /// His turn (radians, shell and arms), and his middle (x, the shell's underside height).
    var turn: Double = 0
    var middle = RockyVec(0, 3.2, 0)
    var tool: AvatarActivity?
    var held: Double = 0
    var song: Double = 0
    var ponder: Double = 0
    var asking: Double = 0
    var askBig: Double = 0
    var burst: Double = 0
    var dizzy: Double = 0
    var gloom: Double = 0

    /// Bone lengths: shoulder to knee, knee to wrist (the fingers take the last bit to the floor).
    static let upper: Double = 2.9
    static let lower: Double = 4.2
    /// Where each foot stands at rest (degrees round him from his front, + to the right) and how far out, and how far
    /// out it splays when he goes down flat.
    static let stand: [(angle: Double, reach: Double, splay: Double)] = [(180, 5.7, 7.2), (-102, 6.4, 7.2), (-36, 4.8, 6.8),
                                                                        (36, 4.8, 6.8), (102, 6.4, 7.2)]
    /// The scuttle: these legs step together, then the other two.
    static let firstStep = [true, false, true, false, true]

    init(_ s: MascotScene) {
        let p = s.pose
        // Continuous motion only while something is going on (the frame is frozen otherwise).
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        self.t = t
        let c = Double(castClamp(p.collapse))
        let lw = Double(castClamp(p.look.width, -1, 1)), lh = Double(castClamp(p.look.height, -1, 1))
        let sleepy = Double(castClamp(p.sleepy))
        // Asleep; sulking (`MascotPose.sulk`: lids at half, heavy, turned well away — not merely done badly and glancing
        // at the pointer on his left); done but badly (heavy, looking down); dozing off.
        let asleep = rockyEase((sleepy - 0.55) / 0.4)
        let sulk = rockyClamp(1 - abs(sleepy - 0.3) / 0.12) * rockyClamp(1 - abs(Double(p.eyeOpen) - 0.5) / 0.3)
            * rockyClamp((-lw - 0.4) / 0.35) * (1 - asleep)
        let worry = rockyClamp((sleepy - 0.2) / 0.25) * rockyClamp((lh - 0.15) / 0.3) * (1 - sulk) * (1 - asleep)
        let drowse = rockyClamp((sleepy - 0.3) / 0.6) * (1 - worry) * (1 - sulk)
        let alert = Double(castClamp(p.alert)) * (1 - asleep)
        let joy = rockyClamp((Double(p.happy) - 0.4) / 0.4) * (1 - asleep)
        let content = rockyClamp(Double(p.happy) / 0.3) * (1 - joy)
        let palm = Double(castClamp(p.facepalm))
        let sp = Double(castClamp(p.special))
        // The signature: the fist bump; while you're needed, a smaller move (both hands up: "Question?").
        let bump = s.attention ? 0 : sp
        let ask = s.attention ? sp : 0
        let waving = s.attention ? alert : 0
        let settle = 1 - Double(castClamp(p.eyeOpen))
        let walking = s.walking && c < 0.01
        // The meltdown: the legs buckle, he goes down flat (a star), the shell flops.
        let buckle = rockyEase(c / 0.45)
        let flat = rockyEase((c - 0.3) / 0.45)
        let flop = rockyEase((c - 0.7) / 0.3)
        // The tool is put down for the big gestures (and gone at once in a meltdown).
        let busy = max(joy, bump, ask, palm, waving, sulk, asleep)
        tool = s.working && !walking ? s.activity : nil
        held = tool == nil ? 0 : rockyClamp(1 - 4 * c) * (1 - busy)

        // The shell: up tall when you're needed, bouncing with joy, low when it went badly, sulking or dozing, on the
        // floor asleep or flattened; a little settle for a blink.
        let gait = walking ? t / 0.6 : 0
        // The wrapper's lean, sway and walking bob move his body; his feet stay where they stand (`RockyFrame`).
        let frame = RockyFrame(p)
        let bounce = joy * 0.55 * abs(sin(t * 2 * .pi * 1.4))
        var h = 3.6 + 0.25 * content + 1.4 * alert + 0.7 * joy + bounce + 0.6 * bump + 0.5 * ask
        h -= 1.3 * worry + 1.5 * sulk + 0.35 * settle + 1.2 * drowse
        h = rockyMix(h, 0.3, asleep)
        h = rockyMix(h, 2.1, buckle)
        h = rockyMix(h, 0.18, flat)
        // Turned towards what he attends to (the shell and his arms swivel on planted feet); walking, his whole stance
        // turns into the heading; sulking, away.
        let heading: Double = lw < 0 ? -1 : 1
        let stance = (walking ? 0.5 * heading * rockyClamp(abs(lw) / 0.5) : 0) - 0.75 * sulk
        let swivel = walking ? 0 : 0.5 * lw * (1 - sulk) + 0.22 * bump
        let turn = stance + swivel
        var pitch = 0.14 + 0.12 * lh + 0.16 * worry - 0.08 * alert - 0.06 * joy + 0.1 * palm - 0.1 * sulk + 0.06 * settle
        pitch = rockyMix(rockyMix(pitch, 0.06, asleep), 0.24, flop)
        var roll = (walking ? 0.05 * sin(gait * 2 * .pi) : 0.06 * lw * (1 - sulk)) + 0.12 * bump - 0.16 * sulk - 0.07 * palm
        roll += 0.22 * flop
        let dx = walking ? 0.25 * heading : 0.35 * lw * (1 - sulk) - 0.3 * sulk
        let shell = RockyShell(base: RockyVec(dx, h, 0), yaw: turn, pitch: pitch, roll: roll, dome: 1 - 0.16 * flop)
        self.shell = shell
        self.turn = turn
        let center = RockyVec(dx, h, 0)
        middle = center
        func near(_ x: Double, _ y: Double, _ z: Double) -> RockyVec { center + rockyYaw(RockyVec(x, y, z), turn) }

        let up = RockyVec(0, 1, 0)
        let tuck = max(0.7 * sulk, asleep)
        for i in 0..<5 {
            var leg = RockyLeg()
            leg.root = shell.world(shell.root(i))
            let rest = Self.stand[i]
            let angle = rest.angle * .pi / 180 + stance
            let out = RockyVec(sin(angle), 0, cos(angle))
            var reach = rest.reach * (1 - 0.07 * alert + 0.1 * worry + 0.12 * buckle)
            if (i == 1 || i == 4) && tool == .delegate { reach -= 2.2 * held }
            reach = rockyMix(reach, 3.6, tuck)
            reach = rockyMix(reach, rest.splay, flat)
            var wrist = frame.onFloor(out * reach + RockyVec(0, rockyMix(rockyMix(0.7, 0.4, tuck), 0.4, flat), 0))
            if walking {
                // The scuttle: one group swings forward, lifted, while the other pushes back along the floor.
                let phase = (gait + (Self.firstStep[i] ? 0 : 0.5)).truncatingRemainder(dividingBy: 1)
                let swing = phase < 0.5
                let q = swing ? phase / 0.5 : (phase - 0.5) / 0.5
                wrist += RockyVec(1.5 * heading * (swing ? q - 0.5 : 0.5 - q), swing ? 0.9 * sin(.pi * q) : 0, 0)
            }
            let planted = wrist
            var hand: RockyHand = tuck > 0.5 ? .tucked : .planted
            var raised = 0.0
            let isArm = i == 2 || i == 3
            let side: Double = i == 0 ? 0 : (i < 3 ? -1 : 1)
            if isArm {
                let right = i == 3, root = leg.root
                // Reaching out along a direction (turned with him), `ext` of the arm's length: a gesture.
                func toward(_ x: Double, _ y: Double, _ z: Double, _ ext: Double) -> RockyVec {
                    root + rockyNorm(rockyYaw(RockyVec(x, y, z), turn)) * ext * (Self.upper + Self.lower)
                }
                // The tool in hand.
                if let tool, held > 0.001, let grip = Self.grip(tool, right: right, t: t, shell: shell, near: near, toward: toward) {
                    wrist = rockyMix(wrist, grip.0, held)
                    if held > 0.5 { hand = grip.1 }
                    raised = max(raised, held * (grip.1 == .tucked ? 0.6 : 1))
                    // Thinking: the claw comes down on a spot on his shell.
                    if tool == .think, right, held > 0.5 { leg.aim = shell.world(shell.surface(3, 0.3, 0.35)) }
                }
                // Done but badly: the hands hang, curled, close in front.
                wrist = rockyMix(wrist, out * 3.7 + RockyVec(0, 0.55, 0), worry)
                if worry > 0.5 { hand = .tucked }
                // Sulking: arms crossed over his front.
                wrist = rockyMix(wrist, near(right ? -1.5 : 1.5, right ? 1.3 : 1.8, 4.5), sulk)
                if sulk > 0.5 { hand = .tucked }
                raised = max(raised, sulk)
                // Needs you: the right hand waves high, the left reaches out to you; startled, both come up in front.
                if s.attention {
                    let wave = sin(t * 2 * .pi * 1.8)
                    wrist = rockyMix(wrist, right ? toward(0.42 + 0.3 * wave, 0.9, 0.12, 0.94) : toward(-0.62, 0.38, 0.7, 0.86), alert)
                } else {
                    wrist = rockyMix(wrist, toward(0.66 * side, 0.45, 0.6, 0.8), 0.9 * alert)
                }
                if alert > 0.5 { hand = .open }
                raised = max(raised, alert)
                // Done: both hands up, waving with the bounce.
                let cheer = sin(t * 2 * .pi * 1.4 + (right ? 0 : 0.8))
                wrist = rockyMix(wrist, toward((0.5 + 0.12 * cheer) * side, 0.86, 0.2, 0.93), joy)
                if joy > 0.5 { hand = .open }
                raised = max(raised, joy)
                // Needs you, the signature's turn: both hands up, flapping.
                wrist = rockyMix(wrist, toward((0.45 + 0.22 * sin(t * 2 * .pi * 3 + (right ? 0 : .pi))) * side, 0.88, 0.2, 0.93), ask)
                if ask > 0.5 { hand = .open }
                raised = max(raised, ask)
                if right {
                    // The fist bump: wound up low and back, closing, then punched up high.
                    let blow = rockyMix(toward(0.85, 0.0, -0.3, 0.55), toward(0.34, 0.88, 0.34, 0.97), rockyEase((sp - 0.3) / 0.45))
                    wrist = rockyMix(wrist, blow, rockyEase(bump / 0.3))
                    if bump > 0.12 { hand = .fist; leg.curl = rockyClamp(bump / 0.4) }
                    raised = max(raised, bump)
                    // Facepalm: the right hand flat on top of his shell.
                    let rise = RockyShell.equator + (RockyShell.top - RockyShell.equator) * shell.dome
                    wrist = rockyMix(wrist, shell.world(RockyVec(0.9, rise + 0.35, 0.7)), rockyEase(palm))
                    if palm > 0.5 { hand = .flat }
                    raised = max(raised, palm)
                }
                // In a meltdown the arms go down with the rest.
                wrist = rockyMix(wrist, planted, buckle)
                if buckle > 0.5 { hand = .planted }
                raised *= 1 - max(buckle, tuck)
            }
            // Knees up and out (the front pair's out to the sides); folded out along the floor when tucked; bent
            // sideways, flat, in a meltdown; elbows out to the sides when the arms are at work.
            var bendAside = RockyVec(out.z, 0, -out.x)
            if bendAside.x * out.x < 0 { bendAside = -bendAside }
            let elbow = rockyYaw(RockyVec(side, -0.3, 0.1), turn)
            var pole = rockyMix(rockyNorm((isArm ? elbow * 0.8 + out * 0.3 : out) + up * 0.75),
                                rockyNorm((isArm ? RockyVec(elbow.x, 0, elbow.z) : out) + up * 0.1), tuck)
            pole = rockyMix(pole, rockyNorm(bendAside + up * 0.2), flat)
            pole = rockyMix(pole, rockyNorm(elbow), raised)
            let bones = Self.reach(from: leg.root, to: wrist, pole: rockyNorm(pole), upper: Self.upper * (1 - 0.25 * tuck),
                                   lower: Self.lower * (1 - 0.5 * tuck))
            // (Never through the floor.)
            let kneeFloor = frame.onFloor(RockyVec(bones.knee.x, 0.42, bones.knee.z)).y
            let wristFloor = frame.onFloor(RockyVec(bones.wrist.x, 0.3, bones.wrist.z)).y
            leg.knee = RockyVec(bones.knee.x, max(bones.knee.y, kneeFloor), bones.knee.z)
            leg.wrist = RockyVec(bones.wrist.x, max(bones.wrist.y, wristFloor), bones.wrist.z)
            leg.hand = hand
            // Further back is darker: the back leg stands in the shade under him.
            leg.tone = 0.74 + 0.26 * rockyClamp((leg.root.z + 3.6) / 4)
            Self.shape(&leg, side: side, frame: frame)
            legs[i] = leg
        }
        let order = (0..<5).sorted { legs[$0].root.z < legs[$1].root.z }
        behind = order.filter { legs[$0].root.z < -0.25 }
        ahead = order.filter { legs[$0].root.z >= -0.25 }

        // What he sings and signs.
        song = joy * (1 - flat)
        ponder = tool == .think ? held : 0
        asking = waving
        askBig = ask
        burst = rockyEase((bump - 0.7) / 0.25)
        dizzy = rockyEase((c - 0.6) / 0.2)
        gloom = worry * (1 - 0.6 * palm)
    }

    /// Where an arm's hand goes for the tool (`near`: relative to his middle, turned with him), and how it holds it.
    private static func grip(_ tool: AvatarActivity, right: Bool, t: Double, shell: RockyShell,
                             near: (Double, Double, Double) -> RockyVec,
                             toward: (Double, Double, Double, Double) -> RockyVec) -> (RockyVec, RockyHand)? {
        switch tool {
        case .read:
            return (near(right ? 2.3 : -2.3, 2.2, 5.4), .grip)
        case .write:
            // Typing behind the lid, the two hands in turn.
            let tap = max(0, sin(t * 2 * .pi * 2.6 + (right ? .pi : 0)))
            let at = near(right ? 1.2 : -1.2, 0, 5.0)
            return (RockyVec(at.x, 3.25 + 0.75 * tap, at.z), .tucked)
        case .run:
            // The left hand holds the pane up, the right works its edge: lifted, then down on it (sparks).
            if !right { return (near(-2.6, 1.0, 5.0), .grip) }
            let q = (t / 0.55).truncatingRemainder(dividingBy: 1)
            let raise = q > 0.3 ? sin(.pi * min(1, (q - 0.3) / 0.7)) : 0
            return (near(1.0 + 0.3 * raise, 2.4 + 1.0 * raise, 5.2), .point)
        case .web:
            return right ? (toward(0.4, 0.9, 0.25, 0.86), .point) : nil
        case .think:
            // A claw tapping the top of his shell (`aim`), the hand lifting off it in between.
            guard right else { return nil }
            let tap = max(0, sin(t * 2 * .pi * 2.5))
            return (shell.world(shell.surface(3, 0.3, 0.35)) + shell.normal(3) * (0.9 + 0.45 * tap) + RockyVec(0.3, 1.0, 0), .point)
        case .delegate:
            return nil
        }
    }

    /// A two-bone reach: the knee where the bones meet, bent towards `pole` (straight, pointing, when out of reach).
    private static func reach(from root: RockyVec, to target: RockyVec, pole: RockyVec, upper: Double,
                              lower: Double) -> (knee: RockyVec, wrist: RockyVec) {
        var d = target - root
        var len = rockyLength(d)
        guard len > 1e-4 else { return (root + pole * upper, target) }
        let most = (upper + lower) * 0.999, least = abs(upper - lower) + 0.05
        if len > most || len < least {
            let clamped = min(max(len, least), most)
            d = d / len * clamped
            len = clamped
        }
        let dir = d / len
        let along = (upper * upper - lower * lower + len * len) / (2 * len)
        let out = max(0, upper * upper - along * along).squareRoot()
        let bend = rockyNorm(pole - dir * rockyDot(pole, dir))
        return (root + dir * along + bend * out, root + d)
    }

    /// The hand at the wrist, on screen: three toes down to the floor, open fingers, a fist, a claw pointing…
    private static func shape(_ leg: inout RockyLeg, side: Double, frame: RockyFrame) {
        let w = RockyGeo.screen(leg.wrist), k = RockyGeo.screen(leg.knee)
        let len = max(0.001, hypot(w.x - k.x, w.y - k.y))
        let dx = (w.x - k.x) / len, dy = (w.y - k.y) / len
        func ray(_ degrees: Double, _ length: CGFloat, _ ra: CGFloat = 0.42, _ rb: CGFloat = 0.32) -> RockyBone {
            let a = degrees * .pi / 180
            let ux = dx * cos(a) - dy * sin(a), uy = dx * sin(a) + dy * cos(a)
            return RockyBone(a: w, b: CGPoint(x: w.x + ux * length, y: w.y + uy * length), ra: ra, rb: rb)
        }
        switch leg.hand {
        case .planted:
            // Down to the floor where he's seen (the wrapper may lean him), drawn back (`RockyFrame`).
            let f = frame.forward(w), gy = RockyGeo.floor + RockyGeo.depth * leg.wrist.z - 0.26
            let o = CGFloat(side == 0 ? 0.8 : side)
            leg.fingers = [(0.85, -0.02), (0.12, 0.06), (-0.62, -0.04)].map { (dx: CGFloat, dy: CGFloat) in
                RockyBone(a: w, b: frame.back(CGPoint(x: f.x + dx * o, y: gy + dy)), ra: 0.42, rb: 0.32)
            }
        case .open:
            leg.fingers = [ray(-38, 1.3), ray(0, 1.45), ray(38, 1.3)]
        case .point:
            if let aim = leg.aim {
                let tip = RockyGeo.screen(aim)
                leg.fingers = [RockyBone(a: w, b: tip, ra: 0.42, rb: 0.32), ray(-62, 0.6), ray(62, 0.6)]
            } else {
                leg.fingers = [ray(0, 1.5), ray(-62, 0.6), ray(62, 0.6)]
            }
        case .flat:
            // Spread over the top of his shell, draping down his front.
            leg.fingers = [-38.0, 0, 36].map { a in
                let r = a * .pi / 180, length: CGFloat = a == 0 ? 1.55 : 1.35
                return RockyBone(a: w, b: CGPoint(x: w.x + CGFloat(sin(r)) * length, y: w.y + CGFloat(cos(r)) * length), ra: 0.42, rb: 0.32)
            }
        case .grip:
            leg.fingers = [ray(-75, 0.85), ray(72, 0.85), ray(0, 0.55)]
        case .tucked:
            leg.fingers = [ray(-35, 0.6), ray(0, 0.65), ray(35, 0.6)]
        case .fist:
            let curl = CGFloat(leg.curl)
            leg.fingers = curl > 0.95 ? [] : [ray(-30 * (1 - curl), 1.3 - 0.9 * curl), ray(0, 1.45 - 1.0 * curl),
                                             ray(30 * (1 - curl), 1.3 - 0.9 * curl)]
            leg.fist = CGPoint(x: w.x + dx * 0.55, y: w.y + dy * 0.55)
            leg.fistSize = 1.7 * curl
        }
    }
}

// MARK: - Drawing

/// Several closed outlines in grid units, as one path.
private struct RockyOutlines: Shape {
    var polygons: [[CGPoint]]

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        for polygon in polygons where polygon.count > 2 {
            path.addLines(polygon.map { CGPoint(x: rect.minX + $0.x * k, y: rect.minY + $0.y * k) })
            path.closeSubpath()
        }
        return path
    }
}

/// Open polylines in grid units (ridges, cracks, small legs).
private struct RockyLines: Shape {
    var lines: [[CGPoint]]

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        for line in lines {
            guard let first = line.first else { continue }
            path.move(to: CGPoint(x: rect.minX + first.x * k, y: rect.minY + first.y * k))
            for p in line.dropFirst() { path.addLine(to: CGPoint(x: rect.minX + p.x * k, y: rect.minY + p.y * k)) }
        }
        return path
    }
}

/// Tapered rods with round ends (grid units), all in one path.
private struct RockyBones: Shape {
    var bones: [RockyBone]

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        for bone in bones {
            let len = max(0.0001, hypot(bone.b.x - bone.a.x, bone.b.y - bone.a.y))
            let d = CGPoint(x: (bone.b.x - bone.a.x) / len, y: (bone.b.y - bone.a.y) / len)
            let n = CGPoint(x: -d.y, y: d.x)
            var points: [CGPoint] = []
            for j in 0...8 {
                let a = Double(j) / 8 * .pi
                points.append(CGPoint(x: bone.b.x + (n.x * cos(a) + d.x * sin(a)) * bone.rb, y: bone.b.y + (n.y * cos(a) + d.y * sin(a)) * bone.rb))
            }
            for j in 0...8 {
                let a = Double(j) / 8 * .pi
                points.append(CGPoint(x: bone.a.x - (n.x * cos(a) + d.x * sin(a)) * bone.ra, y: bone.a.y - (n.y * cos(a) + d.y * sin(a)) * bone.ra))
            }
            path.addLines(points.map { CGPoint(x: rect.minX + $0.x * k, y: rect.minY + $0.y * k) })
            path.closeSubpath()
        }
        return path
    }
}

/// The shell: a weathered boulder cut in flat facets — the uneven top, two rows of them down each of the five faces
/// between the ridges, the skirt in shadow underneath — each lit as it faces the light and each its own shade of the
/// stone (a rock is unevenly coloured), back to front. Over them: the light catching the top of his outline, and two
/// cracks on the faces turned to you.
private struct RockyCarapace: View {
    let u: CGFloat
    let shell: RockyShell

    private struct Facet {
        var points: [CGPoint]
        var color: Color
    }

    private static let cracks: [(face: Int, path: [(Double, Double)])] = [(2, [(0.6, 0.2), (0.68, 0.32), (0.75, 0.28), (0.88, 0.4)]),
                                                                           (3, [(0.74, 0.66), (0.84, 0.56), (0.95, 0.6)])]

    var body: some View {
        let facets = facets()
        let outline = outline()
        let facing = (0..<5).map { shell.facing($0) }
        ZStack(alignment: .topLeading) {
            // The stone in shadow under the facets: what the hairline seams between them show.
            RockyOutlines(polygons: [outline.all]).fill(rockyStone(0.42, warm: 0.4))
            ForEach(facets.indices, id: \.self) { k in
                RockyOutlines(polygons: [facets[k].points]).fill(facets[k].color)
            }
            // The light catching the top of his outline, from the left.
            RockyLines(lines: [outline.top])
                .stroke(LinearGradient(colors: [castColor(0xEDE3C8, 0.8), castColor(0xEDE3C8, 0.4), castColor(0xEDE3C8, 0)],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round, lineJoin: .round))
            RockyLines(lines: Self.cracks.compactMap { crack -> [CGPoint]? in
                guard facing[crack.face] > 0.15 else { return nil }
                return crack.path.map { shell.screen(shell.surface(crack.face, $0.0, $0.1)) }
            })
            .stroke(castColor(0x15160F, 0.75), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round, lineJoin: .round))
        }
    }

    /// His outline on screen: the hull round every point of the rock, and its upper edge, left to right.
    private func outline() -> (all: [CGPoint], top: [CGPoint]) {
        var rock: [RockyVec] = (0..<5).map(shell.crown)
        for k in 0..<10 {
            for level in 0..<4 { rock.append(shell.ring(k, level)) }
        }
        let projected: [CGPoint] = rock.map { shell.screen($0) }
        let points = projected.sorted { (a: CGPoint, b: CGPoint) -> Bool in a.x < b.x || (a.x == b.x && a.y < b.y) }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var hull: [CGPoint] = []
            for p in points {
                while hull.count >= 2 {
                    let a = hull[hull.count - 2], b = hull[hull.count - 1]
                    if (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) <= 0 { hull.removeLast() } else { break }
                }
                hull.append(p)
            }
            return hull
        }
        let top = half(points), bottom = half(points.reversed())
        return (top + bottom.dropFirst().dropLast(), top)
    }

    /// The top, two rows of facets down each face (split at its middle) and the skirt, back to front, each lit by how it
    /// faces the light (its normal from its own corners: the rock is lumpy) and given its own grain of the stone.
    private func facets() -> [Facet] {
        var facets: [(depth: Double, facet: Facet)] = []
        func add(_ id: Int, _ corners: [RockyVec], dim: Double = 1) {
            // Newell's normal (the corners needn't lie flat), turned outwards and then with the shell.
            var n = RockyVec()
            for (i, a) in corners.enumerated() {
                let b = corners[(i + 1) % corners.count]
                n += RockyVec((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
            }
            let mid = corners.reduce(RockyVec(), +) / Double(corners.count)
            if rockyDot(n, mid - RockyVec(0.1, 1.6, -0.15)) < 0 { n = -n }
            n = shell.turned(rockyNorm(n))
            guard rockyDot(n, RockyGeo.view) > -0.05 else { return }
            // Its grain, olive to brown, lighter or darker: by its number, so it keeps it as he moves.
            let seed = Double(id)
            let lum = (0.28 + 0.78 * max(0, rockyDot(n, RockyGeo.light)) + 0.24 * max(0, rockyDot(n, RockyGeo.fill))) * dim
                + 0.06 * sin(seed * 2.3)
            let depth = corners.map { shell.turned($0).z }.reduce(0, +) / Double(corners.count)
            facets.append((depth, Facet(points: corners.map(shell.screen), color: rockyStone(lum, warm: 0.45 + 0.3 * sin(seed * 1.7 + 0.4)))))
        }
        for j in 0..<5 {
            let (a, b, c) = (2 * j, 2 * j + 1, 2 * j + 2)
            add(6 * j, [shell.crown(j), shell.crown(j + 1), shell.ring(c, 0), shell.ring(b, 0), shell.ring(a, 0)])
            for (side, (l, r)) in [(a, b), (b, c)].enumerated() {
                add(6 * j + 1 + side, [shell.ring(l, 0), shell.ring(r, 0), shell.ring(r, 1), shell.ring(l, 1)])
                add(6 * j + 3 + side, [shell.ring(l, 1), shell.ring(r, 1), shell.ring(r, 2), shell.ring(l, 2)])
            }
            add(6 * j + 5, [shell.ring(a, 2), shell.ring(b, 2), shell.ring(c, 2), shell.ring(c, 3), shell.ring(b, 3), shell.ring(a, 3)], dim: 0.62)
        }
        add(30, (0..<5).map(shell.crown))
        return facets.sorted { $0.depth < $1.depth }.map(\.facet)
    }
}

/// The stone, from shadow to light (`lum` 0.1…1.1), olive-grey (`warm` 0) to grey-brown (1): dull, a little greenish,
/// a warmer glint where the light hits.
private func rockyStone(_ lum: Double, warm: Double = 0.5) -> Color {
    let olive: [UInt32] = [0x1C1E19, 0x272A22, 0x33362C, 0x404337, 0x4E5042, 0x5D5E4D, 0x6E6E5A, 0x807E67, 0x938F76, 0xA6A086, 0xB9B297]
    let brown: [UInt32] = [0x211E1A, 0x2D2923, 0x3A342C, 0x484036, 0x574E41, 0x675B4C, 0x7A6C59, 0x8D7E68, 0xA08F77, 0xB3A087, 0xC5B298]
    let x = min(max((lum - 0.1) / 0.1, 0), Double(olive.count - 1))
    let i = min(Int(x), olive.count - 2), f = x - Double(i), w = rockyClamp(warm)
    func channel(_ shift: UInt32) -> Double {
        func at(_ ramp: [UInt32], _ k: Int) -> Double { Double((ramp[k] >> shift) & 0xFF) / 255 }
        let lo = at(olive, i) + (at(brown, i) - at(olive, i)) * w, hi = at(olive, i + 1) + (at(brown, i + 1) - at(olive, i + 1)) * w
        return lo + (hi - lo) * f
    }
    return Color(red: channel(16), green: channel(8), blue: channel(0))
}

/// One leg, in the stone of his shell: the thick upper segment over the shin at the knee, each cut in two flat sides
/// (lit and shaded, like the shell's facets, a worn edge catching the light), each joint a dark crease where the
/// segments meet, and the three-fingered hand. Lit across from the upper left.
private struct RockyLimb: View {
    let u: CGFloat
    let leg: RockyLeg

    var body: some View {
        let r = RockyGeo.screen(leg.root), k = RockyGeo.screen(leg.knee), w = RockyGeo.screen(leg.wrist)
        let crease = rockyStone(0.22 * leg.tone, warm: 0.3)
        ZStack(alignment: .topLeading) {
            // The fingers, edged in the crease's dark so a hand on his shell (thinking, the facepalm) stands out on it.
            RockyBones(bones: leg.fingers.map { RockyBone(a: $0.a, b: $0.b, ra: $0.ra + 0.14, rb: $0.rb + 0.14) }).fill(crease)
            RockyBones(bones: leg.fingers)
                .fill(LinearGradient(colors: [rockyStone(0.92 * leg.tone, warm: 0.7), rockyStone(0.5 * leg.tone, warm: 0.4)],
                                     startPoint: RockyGeo.unit(CGPoint(x: w.x - 0.4, y: w.y - 0.8)),
                                     endPoint: RockyGeo.unit(CGPoint(x: w.x + 0.4, y: w.y + 1.1))))
            RockyBones(bones: [RockyBone(a: w, b: w, ra: 0.6, rb: 0.6)]).fill(crease)
            RockyBones(bones: [RockyBone(a: k, b: w, ra: 0.66, rb: 0.5)]).fill(sides(k, w, 0.66))
            RockyBones(bones: [RockyBone(a: k, b: k, ra: 0.92, rb: 0.92), RockyBone(a: r, b: r, ra: 0.98, rb: 0.98)]).fill(crease)
            RockyBones(bones: [RockyBone(a: r, b: k, ra: 0.86, rb: 0.74)]).fill(sides(r, k, 0.86))
            if let fist = leg.fist, leg.fistSize > 0.05 {
                Circle()
                    .fill(RadialGradient(colors: [rockyStone(1.0 * leg.tone, warm: 0.7), rockyStone(0.7 * leg.tone),
                                                  rockyStone(0.42 * leg.tone, warm: 0.3)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.75 * leg.fistSize * u))
                    .grid(fist.x, fist.y, leg.fistSize, leg.fistSize, u)
            }
        }
    }

    /// Across a segment: a worn edge of light on its upper-left side, the lit side, then the shaded one.
    private func sides(_ a: CGPoint, _ b: CGPoint, _ half: CGFloat) -> LinearGradient {
        let len = max(0.001, hypot(b.x - a.x, b.y - a.y))
        var n = CGPoint(x: -(b.y - a.y) / len, y: (b.x - a.x) / len)
        if n.x * -0.5 + n.y * -0.85 < 0 { n = CGPoint(x: -n.x, y: -n.y) }
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let edge = rockyStone(0.94 * leg.tone, warm: 0.7), lit = rockyStone(0.76 * leg.tone, warm: 0.55)
        let shade = rockyStone(0.48 * leg.tone, warm: 0.35)
        return LinearGradient(stops: [.init(color: edge, location: 0), .init(color: edge, location: 0.14), .init(color: lit, location: 0.2),
                                      .init(color: lit, location: 0.5), .init(color: shade, location: 0.56), .init(color: shade, location: 1)],
                              startPoint: RockyGeo.unit(CGPoint(x: mid.x + n.x * half, y: mid.y + n.y * half)),
                              endPoint: RockyGeo.unit(CGPoint(x: mid.x - n.x * half, y: mid.y - n.y * half)))
    }
}

/// What his hands hold for the tool at work: between his shell and his arms (the book, the xenonite pane), or in front
/// (the laptop's lid, the globe on his claw, the little Eridians).
private struct RockyKit: View {
    let u: CGFloat
    let rig: RockyRig
    let front: Bool

    var body: some View {
        if let tool = rig.tool, rig.held > 0.01 {
            Group {
                switch (tool, front) {
                case (.read, false): book
                case (.run, false): pane
                case (.write, true): laptop
                case (.web, true): globe
                case (.delegate, true):
                    RockyMini(u: u, x: 1.3, t: rig.t, phase: 0)
                    RockyMini(u: u, x: 14.7, t: rig.t, phase: 2.1)
                default: EmptyView()
                }
            }
            .opacity(rig.held)
        }
    }

    private var book: some View {
        let l = RockyGeo.screen(rig.legs[2].wrist), r = RockyGeo.screen(rig.legs[3].wrist)
        let w = min(max(r.x - l.x + 0.6, 4.2), 5.4), h: CGFloat = 3.2
        let angle = atan2(r.y - l.y, r.x - l.x)
        // A page turning now and then (right to left, over the spine).
        let q = (rig.t / 1.8).truncatingRemainder(dividingBy: 1)
        let turning = q < 0.35 ? CGFloat(cos(.pi * q / 0.35)) : 1
        return ZStack {
            RockyBookShape(part: 0).fill(LinearGradient(colors: [castColor(0xA4553A), castColor(0x6E3322)], startPoint: .top, endPoint: .bottom))
            RockyBookShape(part: 1).fill(LinearGradient(colors: [castColor(0xE6DCC6), castColor(0xFFFBF1)], startPoint: .leading, endPoint: .trailing))
            RockyBookShape(part: 2).fill(LinearGradient(colors: [castColor(0xFFFBF1), castColor(0xE6DCC6)], startPoint: .leading, endPoint: .trailing))
            RockyBookShape(part: 3).fill(castColor(0x8E877C, 0.9))
            if q < 0.35 {
                RockyBookShape(part: 2).fill(castColor(0xFFFDF7))
                    .scaleEffect(x: turning, y: 1, anchor: .center)
                    .opacity(0.95)
            }
        }
        .frame(width: w * u, height: h * u)
        .rotationEffect(.radians(Double(angle)))
        .position(x: (l.x + r.x) / 2 * u, y: ((l.y + r.y) / 2 - 0.4) * u)
    }

    private var pane: some View {
        let grip = RockyGeo.screen(rig.legs[2].wrist)
        let center = CGPoint(x: grip.x + 1.5, y: grip.y - 1.7)
        let tip = rig.legs[3].fingers.first?.b ?? center
        let q = (rig.t / 0.55).truncatingRemainder(dividingBy: 1)
        let spark = q < 0.45 ? q / 0.45 : 1
        return ZStack(alignment: .topLeading) {
            ZStack {
                RockyPaneShape()
                    .fill(LinearGradient(colors: [castColor(0xF2FFFF, 0.78), castColor(0x9FDDEA, 0.42), castColor(0xD3F5FF, 0.62)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Capsule().fill(.white.opacity(0.55)).frame(width: 0.6 * u, height: 4.6 * u).rotationEffect(.degrees(28)).offset(x: -0.5 * u)
                    .mask(RockyPaneShape())
                RockyPaneShape().stroke(castColor(0xF4FFFF, 0.95), lineWidth: 0.5 * u)
            }
            .frame(width: 3.2 * u, height: 4.0 * u)
            .rotationEffect(.degrees(-8))
            .position(x: center.x * u, y: center.y * u)
            if spark < 1 {
                // Sparks off the edge where the claw comes down.
                SoftEllipse(color: castColor(0xFFE9A0), opacity: Double(0.9 * (1 - spark))).grid(tip.x, tip.y, 2.0, 2.0, u)
                ForEach(0..<3, id: \.self) { j in
                    let a = (-150 + Double(j) * 55) * .pi / 180
                    let r = 0.5 + 1.7 * spark
                    Sparkle().fill(castColor(j == 1 ? 0xFFF4C8 : 0xFFC94D))
                        .grid(tip.x + CGFloat(cos(a)) * r, tip.y + CGFloat(sin(a)) * r, 1.3 - 0.5 * spark, 1.3 - 0.5 * spark, u)
                        .opacity(Double(1 - spark * spark))
                }
            }
        }
    }

    private var laptop: some View {
        let c = RockyGeo.screen(RockyVec(rig.middle.x, 0, 0) + rockyYaw(RockyVec(0, 1.6, 5.3), rig.turn))
        return ZStack(alignment: .topLeading) {
            Capsule().fill(LinearGradient(colors: [castColor(0x7A8189), castColor(0x4A4F56)], startPoint: .top, endPoint: .bottom))
                .grid(c.x, c.y + 1.55, 5.6, 0.6, u)
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xE2E6EA), castColor(0xA4ABB3)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.7)).frame(height: 0.4 * u).padding(.horizontal, 0.4 * u) }
                .grid(c.x, c.y, 5.0, 3.1, u)
            // His sticker on the lid: a note.
            RockyNoteShape().fill(castColor(0x7D858F)).grid(c.x, c.y + 0.1, 1.85, 2.1, u)
        }
    }

    private var globe: some View {
        let tip = rig.legs[3].fingers.first?.b ?? RockyGeo.screen(rig.legs[3].wrist)
        // Spun on his claw: the lands come round from the left, cross and go behind, the meridian turning with them.
        let spin = rig.t * 2 * .pi * 0.45
        return ZStack {
            Circle().fill(RadialGradient(colors: [castColor(0x8FDDFF), castColor(0x2A86D8)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 1.7 * u))
            ForEach(0..<2, id: \.self) { j in
                let a = spin + Double(j) * .pi, near = CGFloat(cos(a))
                if near > 0.05 {
                    Ellipse().fill(castColor(0x56C48A, 0.92))
                        .frame(width: (0.2 + 1.1 * near) * u, height: (j == 0 ? 1.0 : 0.8) * u)
                        .offset(x: 1.2 * CGFloat(sin(a)) * u, y: (j == 0 ? -0.4 : 0.5) * u)
                }
            }
            Ellipse().stroke(.white.opacity(0.9), lineWidth: 0.5 * u).frame(width: (0.5 + 1.2 * abs(CGFloat(sin(spin)))) * u)
            Capsule().fill(.white.opacity(0.9)).frame(height: 0.5 * u)
        }
        .clipShape(Circle())
        .grid(tip.x, tip.y - 1.6, 3.1, 3.1, u)
    }
}

/// An open book seen from the front: 0 the cover, 1 and 2 the left and right pages (dipping into the spine), 3 the
/// lines of text on both.
private struct RockyBookShape: Shape {
    var part: Int

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        switch part {
        case 0:
            path.move(to: p(0.5, 0.2))
            path.addQuadCurve(to: p(0, 0.1), control: p(0.24, 0.02))
            path.addLine(to: p(0, 0.92))
            path.addQuadCurve(to: p(0.5, 1), control: p(0.26, 0.86))
            path.addQuadCurve(to: p(1, 0.92), control: p(0.74, 0.86))
            path.addLine(to: p(1, 0.1))
            path.addQuadCurve(to: p(0.5, 0.2), control: p(0.76, 0.02))
        case 1, 2:
            let m: CGFloat = part == 1 ? 1 : -1, x0: CGFloat = 0.5
            path.move(to: p(x0, 0.24))
            path.addQuadCurve(to: p(x0 - m * 0.46, 0.08), control: p(x0 - m * 0.24, 0.0))
            path.addLine(to: p(x0 - m * 0.46, 0.82))
            path.addQuadCurve(to: p(x0, 0.92), control: p(x0 - m * 0.24, 0.76))
        default:
            for (x, y, len) in [(0.1, 0.32, 0.3), (0.1, 0.5, 0.3), (0.1, 0.68, 0.2), (0.6, 0.32, 0.3), (0.6, 0.5, 0.3), (0.6, 0.68, 0.22)] as [(CGFloat, CGFloat, CGFloat)] {
                path.addRoundedRect(in: CGRect(x: rect.minX + x * w, y: rect.minY + y * h - 0.08 * h, width: len * w, height: 0.16 * h),
                                    cornerSize: CGSize(width: 0.08 * h, height: 0.08 * h))
            }
        }
        path.closeSubpath()
        return path
    }
}

/// The xenonite pane: a slab with its corners knocked off.
private struct RockyPaneShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect, c = min(r.width, r.height) * 0.22
        var path = Path()
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + c * 0.4))
        path.addLine(to: CGPoint(x: r.maxX - c * 0.3, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY - c * 0.5))
        path.addLine(to: CGPoint(x: r.minX + c * 0.2, y: r.minY + c))
        path.closeSubpath()
        return path
    }
}

/// A little Eridian (sub-agents): a small faceted stone on arched stone legs like his, scuttling on the spot (the legs
/// in two groups, in turn).
private struct RockyMini: View {
    let u: CGFloat
    let x: CGFloat
    let t: Double
    let phase: Double

    /// Each leg (across from his middle; up from the shell's underside, then the floor): where it leaves the shell, its
    /// knee, its foot, and whether it steps with the first group. The outer pair arch high, the front pair stand under.
    private static let legs: [(root: CGPoint, knee: CGPoint, foot: CGFloat, first: Bool)] = [
        (CGPoint(x: -1.15, y: -0.35), CGPoint(x: -2.05, y: -1.05), -2.25, true), (CGPoint(x: 1.15, y: -0.35), CGPoint(x: 2.05, y: -1.05), 2.25, false),
        (CGPoint(x: -0.55, y: -0.1), CGPoint(x: -1.15, y: -0.35), -0.95, false), (CGPoint(x: 0.55, y: -0.1), CGPoint(x: 1.15, y: -0.35), 0.95, true),
    ]

    var body: some View {
        let step = CGFloat(sin(t * 2 * .pi * 2.4 + phase))
        let top: CGFloat = 10.9 - 0.15 * abs(step), base = top + 2.0
        let bones = Self.legs.flatMap { leg -> [RockyBone] in
            let lift = 0.4 * max(0, leg.first ? step : -step)
            let knee = at(leg.knee.x, base + leg.knee.y - lift)
            return [RockyBone(a: at(leg.root.x, base + leg.root.y), b: knee, ra: 0.46, rb: 0.4),
                    RockyBone(a: knee, b: at(leg.foot, 14.2 - lift), ra: 0.4, rb: 0.3)]
        }
        ZStack(alignment: .topLeading) {
            RockyBones(bones: bones)
                .fill(LinearGradient(colors: [rockyStone(0.82, warm: 0.6), rockyStone(0.44, warm: 0.35)],
                                     startPoint: RockyGeo.unit(at(0, base - 1.2)), endPoint: RockyGeo.unit(at(0, 14.4))))
            // The stone: its lit top, the front turned to the light, the side in shade.
            RockyOutlines(polygons: [[at(-1.45, top + 0.9), at(-0.7, top + 0.1), at(0.45, top), at(1.3, top + 0.7), at(0.25, top + 1.1),
                                      at(-0.6, top + 1.2)]])
                .fill(rockyStone(0.95, warm: 0.6))
            RockyOutlines(polygons: [[at(-1.55, base - 0.3), at(-1.45, top + 0.9), at(-0.6, top + 1.2), at(0.25, top + 1.1), at(0.15, base + 0.1)]])
                .fill(rockyStone(0.72, warm: 0.45))
            RockyOutlines(polygons: [[at(0.25, top + 1.1), at(1.3, top + 0.7), at(1.6, base - 0.35), at(0.15, base + 0.1)]])
                .fill(rockyStone(0.52, warm: 0.3))
        }
    }

    private func at(_ dx: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y) }
}

/// An eighth note (or two beamed), stems and flags thick enough for the notch.
private struct RockyNoteShape: Shape {
    var beamed = false

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        func head(_ cx: CGFloat, _ cy: CGFloat) {
            let head = Path(ellipseIn: CGRect(x: -0.3 * w, y: -0.15 * h, width: 0.6 * w, height: 0.3 * h))
            path.addPath(head, transform: CGAffineTransform(rotationAngle: -0.4).concatenating(CGAffineTransform(translationX: rect.minX + cx, y: rect.minY + cy)))
        }
        if beamed {
            let stem = 0.21 * w
            head(0.24 * w, 0.84 * h)
            head(0.74 * w, 0.76 * h)
            path.addRect(CGRect(x: rect.minX + 0.4 * w, y: rect.minY + 0.12 * h, width: stem, height: 0.72 * h))
            path.addRect(CGRect(x: rect.minX + 0.9 * w - stem, y: rect.minY + 0.04 * h, width: stem, height: 0.72 * h))
            path.move(to: CGPoint(x: rect.minX + 0.4 * w, y: rect.minY + 0.12 * h))
            path.addLine(to: CGPoint(x: rect.minX + 0.9 * w, y: rect.minY + 0.04 * h))
            path.addLine(to: CGPoint(x: rect.minX + 0.9 * w, y: rect.minY + 0.24 * h))
            path.addLine(to: CGPoint(x: rect.minX + 0.4 * w, y: rect.minY + 0.32 * h))
            path.closeSubpath()
        } else {
            let stem = 0.27 * w
            head(0.36 * w, 0.82 * h)
            path.addRect(CGRect(x: rect.minX + 0.58 * w, y: rect.minY + 0.06 * h, width: stem, height: 0.74 * h))
            path.move(to: CGPoint(x: rect.minX + 0.58 * w + stem, y: rect.minY + 0.06 * h))
            path.addQuadCurve(to: CGPoint(x: rect.minX + w, y: rect.minY + 0.5 * h), control: CGPoint(x: rect.minX + 1.02 * w, y: rect.minY + 0.18 * h))
            path.addQuadCurve(to: CGPoint(x: rect.minX + 0.58 * w + stem, y: rect.minY + 0.32 * h), control: CGPoint(x: rect.minX + 0.9 * w, y: rect.minY + 0.3 * h))
            path.closeSubpath()
        }
        return path
    }
}

/// A flat sign (♭): a stem, and a belly at its foot.
private struct RockyFlatShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.addRect(CGRect(x: rect.minX, y: rect.minY, width: 0.34 * w, height: h))
        path.move(to: p(0.3, 0.5))
        path.addCurve(to: p(0.3, 1), control1: p(1.25, 0.34), control2: p(1.1, 0.8))
        path.addLine(to: p(0.3, 0.86))
        path.addCurve(to: p(0.3, 0.64), control1: p(0.78, 0.74), control2: p(0.8, 0.52))
        path.closeSubpath()
        return path
    }
}

/// His voice and his signs: music notes rising off the top of his shell, "?" (thinking, or asking you), his chord gone
/// flat when it went badly, the burst of the fist bump, the stars he sees flattened.
private struct RockyVoice: View {
    let u: CGFloat
    let rig: RockyRig

    var body: some View {
        let top = rig.shell.screen(rig.shell.peak)
        let ink = LinearGradient(colors: [castColor(0xFFF7E4), castColor(0xF3CF86)], startPoint: .top, endPoint: .bottom)
        ZStack(alignment: .topLeading) {
            if rig.song > 0.01 {
                // "Amaze, amaze, amaze!": a three-note chord rising.
                ForEach(0..<3, id: \.self) { j in
                    let q = (rig.t / 1.2 + Double(j) / 3).truncatingRemainder(dividingBy: 1)
                    let x = top.x + [-2.4, 0.3, 2.5][j] + CGFloat(0.3 * sin(2 * .pi * (q + Double(j) * 0.3)))
                    let y = top.y - 1.0 - 2.3 * CGFloat(q)
                    let k = 0.95 + 0.15 * CGFloat(q)
                    RockyNoteShape(beamed: j == 1).fill(ink)
                        .grid(x, y, (j == 1 ? 2.5 : 2.0) * k, 2.6 * k, u)
                        .opacity(rig.song * pow(sin(.pi * q), 0.5))
                }
            }
            if rig.ponder > 0.01 {
                let bob = CGFloat(sin(rig.t * 2 * .pi * 0.8)) * 0.25
                RockyNoteShape().fill(ink).grid(top.x - 3.4, top.y - 1.2 + bob, 1.9, 2.5, u).opacity(rig.ponder)
                question(top.x - 0.6, top.y - 2.4 - bob, 3.0).opacity(rig.ponder)
            }
            if rig.asking > 0.01 {
                question(top.x - 3.2, top.y - 2.0, 3.2 + 0.6 * CGFloat(rig.askBig)).opacity(rig.asking)
                if rig.askBig > 0.3 {
                    RockyNoteShape(beamed: true).fill(ink).grid(top.x - 0.4, top.y - 2.6, 2.4, 2.4, u).opacity(rig.askBig)
                }
            }
            if rig.burst > 0.01, let fist = rig.legs[3].fist {
                // The bump: rays round the fist.
                let pulse = 0.15 * CGFloat(sin(rig.t * 2 * .pi * 3))
                RockyBones(bones: (0..<6).map { j in
                    let a = (Double(j) * 60 + 15) * .pi / 180
                    let c = CGFloat(cos(a)), s = CGFloat(sin(a))
                    return RockyBone(a: CGPoint(x: fist.x + c * 1.2, y: fist.y + s * 1.2),
                                     b: CGPoint(x: fist.x + c * (2.0 + pulse), y: fist.y + s * (2.0 + pulse)), ra: 0.3, rb: 0.26)
                })
                .fill(castColor(0xFFD866))
                .opacity(rig.burst)
            }
            if rig.gloom > 0.01 {
                // "Bad bad bad": his chord goes flat.
                RockyFlatShape().fill(castColor(0xB4BDC9)).grid(top.x - 3.4, top.y - 1.0, 1.5, 2.6, u).opacity(0.8 * rig.gloom)
            }
            if rig.dizzy > 0.01 {
                ForEach(0..<3, id: \.self) { j in
                    let a = (Double(rig.dizzy) * 1.2 + Double(j) / 3) * 2 * .pi
                    Sparkle().fill(castColor(j == 1 ? 0xFFF4C8 : 0xFFD866))
                        .grid(top.x + 2.6 * CGFloat(cos(a)), top.y - 1.3 + 0.6 * CGFloat(sin(a)), 1.4, 1.4, u)
                        .opacity(rig.dizzy)
                }
            }
        }
    }

    private func question(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat) -> some View {
        Text("?")
            .font(.system(size: size * u, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .fixedSize()
            .position(x: x * u, y: y * u)
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Rocky's English: plain words, few articles, ", question?" to end a question, what matters said three times
    /// ("Amaze, amaze, amaze!", "Bad bad bad."). An earnest engineer and a fast friend: science, xenonite, solving the
    /// problem, fist bumps. He hears rather than sees, sings his words in chords, counts in base six, and someone
    /// should always watch a sleeper.
    static let rocky = MascotVoice(
        start: ["Good good good! We begin!", "New problem! I like problems.", "I am engineer. I start now.",
                "Task, question? Yes. I do task.", "Science time! Best time!", "I make plan. Plan is good.",
                "We start now. No waiting.", "Ready! Five hands ready.", "You give job. I do job. Is fair.",
                "Begin! I bring xenonite.", "Problem heard. Problem soon solved.", "Friend has task! I help, yes yes.",
                "We work together. Good team.", "New task, question? Amaze!", "Hello, friend! Is work time!",
                "I listen. I understand. I begin."],
        working: ["Work work work.", "Is going good. Good good.", "I am busy. Happy busy.", "Solve, solve, solve.",
                  "Is hard problem. I like hard.", "Progress! Small, but progress.", "Hum hum hum. Eridian work song.",
                  "Five hands. All working.", "I hear problem. Problem is close.", "Engineering! Best thing.",
                  "No sleep. Work first. Sleep later.", "Many lines. Like Astrophage. Many!",
                  "Patience. Good work is slow work.", "I make it strong. Strong like xenonite.",
                  "Still working. Still happy.", "Numbers are good. I check twice."],
        byActivity: [
            .read: ["I read. I learn human words fast.", "Many words. I know most words now.",
                    "Read read read. Is good file.", "I listen to file. File tells story.",
                    "This word, I not know. I learn it.", "No eyes. Still read good. Amaze.",
                    "File is long. Rocky is patient."],
            .write: ["I type. Five hands, very fast.", "Write write write.", "I fix code. Fix good.",
                     "I build new line. Strong line.", "Click click click. Keyboard music!",
                     "I change this. Better now, yes.", "Your laptop is small, friend."],
            .run: ["Run command! Go go go!", "Test is running. I hear it hum.", "Build! I am engineer. Building is me.",
                   "Sparks! Is normal. Probably.", "Machine does thing now. Good machine.",
                   "I shape xenonite. Also run tests.", "Run, run, run!"],
            .web: ["I search web. Is big, like space.", "Internet talks much. I listen.", "I listen far. Far like Erid.",
                   "Web search! Many many pages.", "Answer is out there. I find it.", "Search search search.",
                   "Your planet has much information."],
            .delegate: ["Little helpers! Fast fast fast!", "I send crew. Crew is good.", "More Eridians! More hands!",
                        "Team work. Like Erid engineers.", "Helpers work. I listen to them work.",
                        "Many hands make work small.", "Small friends help. Good friends."],
            .think: ["Think think think.", "Hmm. Is puzzle, question?", "I calculate. Base six is easier.",
                     "Thinking. Please no talk.", "Wait. I have idea. Wait. Two ideas.", "Big think. Is science.",
                     "I make model in head. Almost."],
        ],
        done: ["Amaze, amaze, amaze!", "Done! Fist my bump!", "Good good good! Is finished!", "Task done. We are good team.",
               "Is done! I am happy happy happy.", "Finish! Clean like good math.", "Problem solved! Science wins!",
               "Done. You check, question?", "All work done. Now we celebrate.", "Success! Erid would be proud.",
               "Is complete. Good job, friend.", "Amaze! It works! I knew it.", "Done done done!",
               "Finished. Now I sing happy song."],
        doneFailed: ["Bad bad bad.", "Test fail. Is sad. We fix.", "Not work. Why, question?", "Failure is data. Data is good.",
                     "Broken. I am engineer. I fix broken.", "Bad. Not very bad. Medium bad.",
                     "Test says no. Test is honest.", "Is not working. We try again.", "Sad sad sad. Then fix fix fix.",
                     "Problem is stubborn. I am more."],
        doneBlocked: ["Not allowed. Is rule, question?", "Blocked. I wait. You decide.", "They say no. I respect no.",
                      "Blocked. Bad bad. Not your fault.", "Door is closed. I wait for key.",
                      "Is forbidden. Why, question?", "Rule says stop. I stop.", "Cannot go there. Other way, then."],
        approval: ["You say yes, question?", "I need your answer, friend.", "Is okay I do this, question?",
                   "Please decide. I wait here.", "Question! Important question!", "Yes or no, question?",
                   "Your choice. You are boss.", "I ask permission. Is polite.", "Friend! Need you! Need you!",
                   "Rocky asks: may I, question?"],
        reminder: ["Still need answer, question?", "You sleep, question? Is fine. I watch.", "I wait. I wait good. Still wait.",
                   "Hello hello hello! Question!", "I count seconds. Many many seconds.", "Tap tap tap. You hear, question?",
                   "Rocky is patient. Less patient now.", "You forget me, question? Sad.", "Waiting is bad bad bad."],
        poked: ["Friend! You visit Rocky!", "You touch shell, question? Is fine.", "I hear you! I always hear you.", "Fist my bump!",
                "Hello! Good to see you. I mean hear.", "Yes? You need Rocky, question?", "Eridians not ticklish. Ha.",
                "Click is nice sound. Again!", "You are friend. Friend may click.", "Hi! I am busy, but hi!",
                "Tap tap. I know this tap. Is you.", "Good good. Hello."],
        annoyed: ["Stop, please. Is too much click.", "Bad bad bad. No more poke.", "Carapace is not button!",
                  "Why you poke, question? Stop.", "I am engineer, not drum.", "Too much! Too much! Too much!",
                  "Poke poke poke. Is not science.", "You poke more, I sing loud.", "Enough! Rocky needs quiet."],
        limit: [
            .warning: ["Fuel is low. Eighty percent used.", "Careful. Resources go down.", "Like Astrophage tank. Getting empty.",
                       "We use much. Slow down, question?", "Budget getting small. Small small.",
                       "I do math. Fuel not last long.", "Save energy. Is good engineering."],
            .critical: ["Almost empty! Bad bad bad!", "Fuel critical. Last little bit.", "Danger! Five percent only!",
                        "Tank nearly empty. Choose well.", "Very little left. Save your work!",
                        "No more fuel soon. Is emergency.", "Stop big tasks. Is critical, friend."],
        ],
        meltdown: ["Too much! Legs not work!", "Rocky falls down. Bad bad bad.", "Is fine. I am flat now. Is fine.",
                   "Even Erid gravity not this bad!", "Ow ow ow. Many legs, all tired.", "I lie down now. Not sleep. Just lie.",
                   "Five legs, zero working.", "Down! Flat like star. Ha. Ow."],
        sulk: ["Talk later. Maybe.", "Hmph. Go away.", "Rocky is upset. Upset upset.", "No song for you.",
               "You poke too much. I remember.", "I am quiet now. Quiet quiet.", "No fist bump. No.",
               "Bad friend. Little bit bad."]
    )
}

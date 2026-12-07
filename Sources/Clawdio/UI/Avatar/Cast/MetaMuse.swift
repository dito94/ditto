import SwiftUI

// Jolly, the mascot of Meta's agent Muse (2026): drawing and voice — a homage drawn from scratch for this personal
// build. A fuzzy little egg of a plush in plush ivory, its outline tufted, with beady black eyes, rosy cheeks and a
// small upward smile, stubby arms and two stubby feet. It shows its work the way Muse does: the status pill over its
// head while it thinks (Muse's three-peaked squiggle and busy dots, a paw tapping its cheek), a book or a laptop in its
// paws, its cloud computer's terminal and its watchable browser floating up beside it, mini Jollys in their own hats
// for sub-agents, and Sentinel's shield while it waits for your permission, waving both arms. Done, it throws its paws
// up with a happy squint and glowing cheeks; done but badly, it sags with sad lids, a frown and a bead of sweat, and
// facepalms (a paw to its brow, eyes screwed shut). It waddles when walked. Signature: a change of outfit — a twirl in
// a puff, and out it pops dressed up (the toga and laurel wreath, a party hat and bow tie, a beret and a striped top,
// shades and a lei, a crown and an ermine-trimmed cape), holds the pose, and twirls back. Meltdown: it topples over
// like a dropped plush, X-eyed and seeing stars, and gets back up. Sulking, it turns away with its arms folded and its
// cheeks puffed.

struct MetaMuseFigure: View {
    let s: MascotScene

    /// How many outfits its signature puts on (`MascotPose.form` 1…outfits): the toga and laurel wreath, a party hat and
    /// bow tie, a beret and a striped top, shades and a lei, a crown and cape.
    static let outfits = 5

    var body: some View {
        JollyPlush(s: s, k: JollyLook(s))
    }
}

// MARK: - Pose

/// An arm: how far it's raised (degrees out from hanging straight down; negative swings it in, across the body) and how
/// far it reaches (units, root to paw — a plush arm gives a little).
private struct JollyArm {
    var raise: Double
    var length: CGFloat

    func mixed(_ other: JollyArm, _ weight: CGFloat) -> JollyArm {
        let w = castClamp(weight)
        return JollyArm(raise: raise + (other.raise - raise) * Double(w), length: length + (other.length - length) * w)
    }

    /// The arm from `root` with its paw on `target` (`left`: the arm on the figure's left).
    static func reaching(from root: CGPoint, to target: CGPoint, left: Bool) -> JollyArm {
        let dx = target.x - root.x, dy = target.y - root.y
        let angle = atan2(Double(-dx), Double(dy)) * 180 / .pi
        return JollyArm(raise: left ? angle : -angle, length: max(sqrt(dx * dx + dy * dy), 1))
    }
}

/// From `a` towards `b` by `weight` (0…1).
private func jollyMix(_ a: CGPoint, _ b: CGPoint, _ weight: CGFloat) -> CGPoint {
    let w = castClamp(weight)
    return CGPoint(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w)
}

/// 0…1 → 0…1, eased in and out.
private func jollySmooth(_ x: CGFloat) -> CGFloat {
    let v = castClamp(x)
    return v * v * (3 - 2 * v)
}

/// 0…1 → 0…1 past 1 and back (a pop).
private func jollyOvershoot(_ x: CGFloat) -> CGFloat {
    let v = castClamp(x) - 1
    return 1 + 2.7 * v * v * v + 1.7 * v * v
}

/// Everything the drawing derives from the pose, worked out once per frame.
private struct JollyLook {
    /// The figure's clock (0, frozen, when nothing is going on).
    var t: Double = 0
    var crash: CGFloat = 0      // meltdown 0…1
    var fall: Double = 0        // its topple (degrees): a wobble, then over onto its side
    var flop: CGFloat = 0       // lying there, squashed flat 0…1
    var asleep: CGFloat = 0
    var droop: CGFloat = 0      // lids heavy, arms limp (worried, dozing off)
    var worry: CGFloat = 0      // done, but: head hung, a frown, a drop of sweat
    var sulky: CGFloat = 0
    var yawn: CGFloat = 0
    var palm: CGFloat = 0
    var joy: CGFloat = 0
    var alert: CGFloat = 0
    var asking = false          // needs you: Sentinel's shield up, both arms waving (while its clock runs)
    var open: CGFloat = 1       // eyes (blink)
    // The signature, on `special` alone (its clock doesn't run meanwhile).
    var crouch: CGFloat = 0
    var twirl: CGFloat = 0      // 0…1…0: narrowing as it turns
    var puff: CGFloat = 0
    var dressed: CGFloat = 0
    var pop: CGFloat = 1
    var tada: CGFloat = 0
    var outfit = 0              // 0 none, 1…outfits
    /// The tool it's using (none in a meltdown), and whether its paws hold it (book, laptop).
    var prop: AvatarActivity?
    var holding = false
    var walking = false
    var stride: Double = 0      // step phase (radians)
    var face = CGPoint.zero     // the face, slid round the body (units)
    var gaze = CGPoint.zero     // the beads, looking a little further

    init(_ s: MascotScene) {
        let p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5
        t = live ? s.time : 0
        crash = castClamp(p.collapse)
        fall = -13 * sin(.pi * Double(castClamp(crash / 0.3))) + 94 * Double(jollySmooth((crash - 0.18) / 0.55))
        flop = castClamp((crash - 0.72) / 0.28)
        asleep = castClamp((p.sleepy - 0.55) / 0.35)
        // Sulking: turned well away with heavy lids (`MascotPose.sulk`); not worried (lids heavier), not walking left.
        sulky = castClamp((-p.look.width - 0.5) / 0.25) * castClamp((p.sleepy - 0.15) / 0.1)
            * (1 - castClamp((p.sleepy - 0.38) / 0.06))
        // Late at night it yawns (`sleepy` ~0.35, eyes shut).
        yawn = castClamp((p.sleepy - 0.2) / 0.1) * (1 - castClamp((p.sleepy - 0.4) / 0.05))
            * castClamp((0.35 - p.eyeOpen) / 0.2) * (1 - sulky)
        droop = castClamp(p.sleepy / 0.45) * (1 - asleep) * (1 - sulky) * (1 - yawn)
        worry = droop * castClamp((p.look.height - 0.3) / 0.2)
        palm = castClamp(p.facepalm)
        joy = castClamp((p.happy - 0.4) / 0.4) * (1 - crash)
        alert = castClamp(p.alert) * (1 - asleep) * (1 - crash)
        asking = s.attention && crash < 0.01
        open = castClamp(p.eyeOpen)

        // A crouch, a twirl in a puff (the outfit goes on halfway, hidden in it), and out it pops: ta-da.
        let sp = castClamp(p.special)
        let swirl = castClamp((sp - 0.08) / 0.62)
        twirl = CGFloat(sin(.pi * Double(swirl)))
        let spin = CGFloat(sin(2 * .pi * Double(swirl)))    // −1…1: its face going round
        puff = CGFloat(sin(.pi * Double(castClamp((sp - 0.15) / 0.65))))
        crouch = CGFloat(sin(.pi * Double(castClamp(sp / 0.22))))
        dressed = castClamp((sp - 0.45) / 0.12)
        pop = 0.55 + 0.45 * jollyOvershoot((sp - 0.45) / 0.35)
        tada = castClamp((sp - 0.62) / 0.3)
        if sp > 0.001, p.form > 0 { outfit = (p.form - 1) % MetaMuseFigure.outfits + 1 }

        walking = s.walking && crash < 0.01
        stride = walking ? t * 2 * .pi / 0.6 : 0
        prop = s.working && crash < 0.01 ? s.activity : nil
        holding = (prop == .read || prop == .write) && sulky < 0.5 && joy < 0.5 && alert < 0.5 && palm < 0.5

        // Where it looks: the face slides round the body as it turns, the beads look a little further; the tools draw
        // its eyes to them.
        let lx = castClamp(p.look.width, -1, 1), ly = castClamp(p.look.height, -1, 1)
        var fx = lx + 1.3 * spin, fy = 0.55 * ly + 0.35 * asleep + 0.15 * droop * (1 - worry)
        var gx = 0.22 * lx, gy = 0.2 * ly
        if let prop, sulky < 0.5 {
            switch prop {
            case .read:
                gx += 0.28 * CGFloat(sin(t * 2 * .pi / 1.3)); gy += 0.3; fy += 0.25
            case .write:
                gy += 0.3; fy += 0.2
            case .run:
                gx += 0.32; gy -= 0.18; fx += 0.45; fy -= 0.15
            case .web:
                gx -= 0.32; gy -= 0.18; fx -= 0.45; fy -= 0.15
            case .delegate:
                let side = CGFloat(sin(t * 2 * .pi / 2.4))
                gx += 0.3 * side; fx += 0.4 * side; gy += 0.15
            case .think:
                // Eyes up and drifting, mulling it over.
                gx += 0.12 + 0.14 * CGFloat(sin(t * 2 * .pi / 2.2)); gy -= 0.1
            }
        }
        face = CGPoint(x: castClamp(fx, -1.5, 1.5), y: castClamp(fy, -0.7, 0.7))
        gaze = CGPoint(x: castClamp(gx, -0.4, 0.4), y: castClamp(gy, -0.35, 0.4))
    }
}

// MARK: - Ink

private enum JollyInk {
    static let furLight = castColor(0xFFFCF5)
    static let fur = castColor(0xFAF0DC)
    static let furShade = castColor(0xEBDBBD)
    static let furDeep = castColor(0xD5BD95)
    /// The tufted rim: a warm tan, so the outline (and an arm across the body) reads against the cream.
    static let rim = castColor(0xB4966A, 0.9)
    static let eye = castColor(0x1C1416)
    static let mouthIn = castColor(0x5A2530)
    static let tongue = castColor(0xFF8DA3)
    static let cheek = castColor(0xFF7D99)
    static let museLight = castColor(0x0082FB)
    static let muse = castColor(0x0064E0)
    static let museDeep = castColor(0x0040DC)
    static let gold = castColor(0xF4C542)
    static let goldDeep = castColor(0xB8860B)

    /// Round and lit from the upper left: ivory on top, a warmer cream round the edges.
    static func plush(_ center: UnitPoint, _ radius: CGFloat) -> RadialGradient {
        RadialGradient(stops: [.init(color: furLight, location: 0), .init(color: fur, location: 0.42),
                               .init(color: furShade, location: 0.78), .init(color: furDeep, location: 1)],
                       center: center, startRadius: 0, endRadius: radius)
    }

    /// Muse's blue, left to right.
    static var museStroke: LinearGradient {
        LinearGradient(colors: [museLight, muse, museDeep], startPoint: .leading, endPoint: .trailing)
    }
}

// MARK: - The plush

private struct JollyPlush: View {
    let s: MascotScene
    let k: JollyLook

    /// Its egg of a body (the head is the body), where its arms hang from, and where it stands.
    static let center = CGPoint(x: 8, y: 8.85)
    static let size = CGSize(width: 9.6, height: 10.3)
    static let rootL = CGPoint(x: 4.2, y: 9.7)
    static let rootR = CGPoint(x: 11.8, y: 9.7)
    static let armWidth: CGFloat = 1.75
    static let ground = UnitPoint(x: 0.5, y: 14.5 / 16)

    /// The body without its tufts, a hair inside them: what its clothes are cut to.
    static func skin(_ u: CGFloat) -> some View {
        JollyFuzz(depth: 0).grid(center.x, center.y, 0.96 * size.width, 0.96 * size.height, u)
    }

    var body: some View {
        let u = s.unit, c = k.crash
        let arms = armPose()
        // Sagging when worried, slumped asleep, crouching before the twirl, standing tall when it needs you; narrowing
        // as it twirls.
        let sx = (1 + 0.045 * k.worry + 0.06 * k.asleep + 0.05 * k.crouch) * (1 - 0.55 * k.twirl)
        let sy = 1 - 0.055 * k.worry - 0.07 * k.asleep - 0.07 * k.crouch + 0.035 * k.alert
        // A waddle while it walks, a happy sway when pleased.
        let rock = (k.walking ? 6 * sin(k.stride) : 0) + 3 * Double(k.joy) * sin(k.t * 2 * .pi * 1.2)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if k.outfit == 5, k.dressed > 0.01 { dressedUp(JollyCape(u: u)) }
                feet(u)
                if arms.left.raise >= 0 { arm(u, arms.left, left: true, root: arms.rootL) }
                if arms.right.raise >= 0 { arm(u, arms.right, left: false, root: arms.rootR) }
                plushBody(u)
                face(u)
                if k.outfit > 0, k.dressed > 0.01 { dressedUp(outfit(u)) }
                if k.worry > 0.4 { sweat(u) }
                if k.holding, k.prop == .read { JollyBook(u: u, t: k.t) }
                if k.holding, k.prop == .write { JollyLaptop(u: u) }
                if arms.left.raise < 0 { arm(u, arms.left, left: true, root: arms.rootL) }
                if arms.right.raise < 0 { arm(u, arms.right, left: false, root: arms.rootR) }
            }
            .scaleEffect(x: sx, y: sy, anchor: Self.ground)
            .rotationEffect(.degrees(rock), anchor: Self.ground)
            // Meltdown: a wobble, then over onto its side, flattening like a dropped plush (and back up the same way).
            .rotationEffect(.degrees(k.fall), anchor: UnitPoint(x: 0.5, y: Self.center.y / 16))
            .offset(y: 0.7 * castClamp((c - 0.18) / 0.55) * u)
            .scaleEffect(x: 1 + 0.07 * k.flop, y: 1 - 0.12 * k.flop, anchor: Self.ground)
            // What Muse shows while it works: the status pill over its head, its cloud computer's terminal and its
            // browser floating up beside it (a paw reaching up to them).
            if k.prop == .think { JollyStatusPill(u: u, t: k.t) }
            if k.prop == .run { JollyTerminal(u: u, t: k.t) }
            if k.prop == .web { JollyBrowser(u: u, t: k.t) }
            if k.prop == .delegate {
                // Mini Jollys in their own outfits, bobbing along.
                JollyMini(u: u, x: 2.3, hat: 2, bob: 0.5 * CGFloat(max(0, sin(k.t * 2 * .pi * 1.6))))
                JollyMini(u: u, x: 13.7, hat: 3, bob: 0.5 * CGFloat(max(0, sin(k.t * 2 * .pi * 1.6 + .pi))))
            }
            if k.asking { JollyShield(u: u, t: k.t) }
            if k.puff > 0.01 { puffRing(u) }
            if c > 0.8 { sparkles(u, Self.stars, grown: castClamp((c - 0.8) / 0.15), color: 0xFFD84A) }
        }
    }

    // MARK: Body

    private func plushBody(_ u: CGFloat) -> some View {
        let c = Self.center, size = Self.size
        let fuzz = JollyFuzz()
        return ZStack(alignment: .topLeading) {
            fuzz.fill(JollyInk.plush(UnitPoint(x: 0.38, y: 0.3), 0.76 * size.width * u))
                .overlay(fuzz.stroke(JollyInk.rim, lineWidth: 0.3 * u))
                .grid(c.x, c.y, size.width, size.height, u)
            // A soft sheen up on the left.
            SoftEllipse(color: .white, opacity: 0.7)
                .rotationEffect(.degrees(-35))
                .grid(5.9, 6.1, 3.4, 2.0, u)
        }
    }

    /// Two stubby feet peeking out from under it; walking, they take turns.
    private func feet(_ u: CGFloat) -> some View {
        let step = k.walking ? CGFloat(sin(k.stride)) : 0
        return ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                let lift = 1.0 * max(0, side < 0 ? step : -step)
                Ellipse()
                    .fill(JollyInk.plush(UnitPoint(x: 0.4, y: 0.2), 1.9 * u))
                    .overlay(Ellipse().stroke(JollyInk.rim, lineWidth: 0.3 * u))
                    .grid(8 + 2.15 * side, 13.72 - lift, 2.9, 1.55, u)
            }
        }
    }

    /// A stubby arm: a soft capsule from its root (at the body's edge) to the paw (chunkier at its brow).
    private func arm(_ u: CGFloat, _ a: JollyArm, left: Bool, root: CGPoint) -> some View {
        let w = Self.armWidth + (left ? 0 : 0.4 * k.palm), h = a.length + w
        return Capsule()
            .fill(LinearGradient(colors: [JollyInk.furShade, JollyInk.fur, JollyInk.furLight], startPoint: .top, endPoint: .bottom))
            .overlay(Capsule().stroke(JollyInk.rim, lineWidth: 0.3 * u))
            .frame(width: w * u, height: h * u)
            .rotationEffect(.degrees(left ? a.raise : -a.raise), anchor: UnitPoint(x: 0.5, y: w / 2 / h))
            .position(x: root.x * u, y: (root.y - w / 2 + h / 2) * u)
    }

    /// Both arms for this frame, and where they're rooted (they shift for folded arms and the facepalm).
    private func armPose() -> (left: JollyArm, right: JollyArm, rootL: CGPoint, rootR: CGPoint) {
        let t = k.t
        var l = JollyArm(raise: 30, length: 2.6), r = l
        var rootL = Self.rootL, rootR = Self.rootR
        // Both arms towards `raise` (the left one `swing` further, the right one `swing` less) by `weight`.
        func both(_ raise: Double, _ length: CGFloat, _ weight: CGFloat, swing: Double = 0) {
            l = l.mixed(JollyArm(raise: raise + swing, length: length), weight)
            r = r.mixed(JollyArm(raise: raise - swing, length: length), weight)
        }
        if k.walking {
            let swing = 26 * sin(k.stride)
            l.raise += swing
            r.raise -= swing
        }
        if let prop = k.prop {
            switch prop {
            case .think:
                // A paw up to its cheek, tapping it.
                let tap = 0.3 * CGFloat(max(0, sin(t * 2 * .pi * 1.4)))
                l = .reaching(from: rootL, to: CGPoint(x: 5.6 + 0.5 * k.face.x, y: 11.0 + k.face.y - tap), left: true)
            case .read where k.holding:
                l = .reaching(from: rootL, to: CGPoint(x: 5.0, y: 11.8), left: true)
                r = .reaching(from: rootR, to: CGPoint(x: 11.0, y: 11.8), left: false)
            case .write where k.holding:
                // Typing behind the lid, paws bobbing in turn.
                let tap = sin(t * 2 * .pi * 2.6)
                l = .reaching(from: rootL, to: CGPoint(x: 5.5, y: 10.5 - 0.45 * CGFloat(max(0, tap))), left: true)
                r = .reaching(from: rootR, to: CGPoint(x: 10.5, y: 10.5 - 0.45 * CGFloat(max(0, -tap))), left: false)
            case .run:
                r = JollyArm(raise: 138 + 9 * sin(t * 2 * .pi * 2.3), length: 2.7)
            case .web:
                l = JollyArm(raise: 138 + 7 * sin(t * 2 * .pi * 1.7), length: 2.7)
            case .delegate:
                // Patting its minis on the head as they bob along.
                let pat = 7 * sin(t * 2 * .pi * 1.6)
                l = JollyArm(raise: 50 + pat, length: 2.5)
                r = JollyArm(raise: 50 - pat, length: 2.5)
            default:
                break
            }
        }
        // Ta-da (the outfit's on): arms out wide — unless its paws are busy.
        if !k.holding { both(80, 2.7, k.tada) }
        // Done: both paws up, wiggling. Needs you: waving both arms over its head (up in alarm when clicked once too
        // often).
        both(148, 2.7, k.joy, swing: 12 * sin(t * 2 * .pi * 2.4))
        both(132, 2.7, k.alert, swing: k.asking ? 24 * sin(t * 2 * .pi * 2.6) : 0)
        // A big stretch with the yawn; limp when worried or dozing off; resting asleep; tucked in for the twirl.
        both(165, 2.9, k.yawn)
        both(10, 2.7, k.droop)
        both(16, 2.5, k.asleep)
        both(6, 2.2, k.twirl)
        // Sulking: arms folded over its tummy, from its sides.
        if k.sulky > 0.01 {
            let foldL = CGPoint(x: 4.3, y: 11.3), foldR = CGPoint(x: 11.7, y: 11.1)
            l = l.mixed(.reaching(from: foldL, to: CGPoint(x: 9.9, y: 11.95), left: true), k.sulky)
            r = r.mixed(.reaching(from: foldR, to: CGPoint(x: 6.1, y: 11.6), left: false), k.sulky)
            rootL = jollyMix(rootL, foldL, k.sulky)
            rootR = jollyMix(rootR, foldR, k.sulky)
        }
        // Facepalm: the right paw up to its brow from its shoulder (eyes screwed shut), the other arm hanging.
        if k.palm > 0.01 {
            let shoulder = CGPoint(x: 12.4, y: 10.0)
            let brow = CGPoint(x: 9.9 + k.face.x, y: 7.5 + k.face.y)
            r = r.mixed(.reaching(from: shoulder, to: brow, left: false), k.palm)
            rootR = jollyMix(rootR, shoulder, k.palm)
            l = l.mixed(JollyArm(raise: 12, length: 2.6), k.palm)
        }
        // Meltdown: arms flung up, then flopped as it lies there (the top one draped over it, the other under it).
        if k.crash > 0.001 {
            both(140, 2.7, k.crash / 0.15)
            l = l.mixed(JollyArm(raise: -16, length: 2.7), (k.crash - 0.45) / 0.4)
            r = r.mixed(JollyArm(raise: 175, length: 2.6), (k.crash - 0.45) / 0.4)
        }
        return (l, r, rootL, rootR)
    }

    // MARK: Face

    private func face(_ u: CGFloat) -> some View {
        let fx = 8 + k.face.x, fy = 8.5 + k.face.y
        let spread = 1.5 - 0.15 * abs(k.face.x)
        let dizzy = castClamp((k.crash - 0.3) / 0.12)
        let shock = castClamp(k.crash / 0.08) * (1 - dizzy)
        var style = JollyEye.Style.bead
        if k.palm > 0.5 {
            style = .squint
        } else if dizzy > 0.5 {
            style = .dizzy
        } else if k.asleep > 0.5 || k.yawn > 0.5 {
            style = .shut
        } else if (k.joy > 0.5 || k.tada > 0.5) && k.open > 0.3 {
            style = .happy
        } else if k.open < 0.3 {
            style = .shut
        }
        let size = 1 + 0.25 * max(k.alert, shock)
        // Heavy lids: slanting sadly when worried, a little crossly when sulking.
        let lid = max(0.6 * k.sulky, 0.5 * k.droop)
        let sad = 18 * Double(k.worry) - 6 * Double(k.sulky)
        // The mouth: a smile; a frown when worried, a pout when sulking; a grin with joy; an "o" in alarm, a yawn, asleep.
        var curve: CGFloat = 1
        curve += (-0.85 - curve) * k.worry
        curve += (-0.7 - curve) * k.sulky
        curve += (-1 - curve) * k.palm
        var open = max(0.75 * k.joy, 0.6 * k.tada)
        let oh = max(0.55 * k.alert, k.yawn, 0.7 * shock, 0.45 * dizzy, 0.3 * k.asleep)
        let round = oh > open
        if round { open = oh }
        let glow = castClamp(0.8 + 0.2 * k.joy + 0.2 * k.alert + 0.15 * k.sulky + 0.15 * k.tada - 0.3 * k.asleep)
        let puffed = 1 + 0.12 * k.joy + 0.22 * k.sulky
        return ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                let x = fx + side * (2.95 - 0.35 * abs(k.face.x))
                if k.joy > 0.05 {
                    // Glowing with joy.
                    SoftEllipse(color: JollyInk.cheek, opacity: 0.45 * Double(k.joy)).grid(x, fy + 1.25, 3.4, 2.4, u)
                }
                Ellipse()
                    .fill(EllipticalGradient(colors: [JollyInk.cheek.opacity(0.85 * Double(glow)),
                                                      JollyInk.cheek.opacity(0.55 * Double(glow)),
                                                      JollyInk.cheek.opacity(0)], center: .center))
                    .grid(x, fy + 1.25, 2.2 * puffed, 1.35 * puffed, u)
                // Dizzy, the X stays an X as it topples.
                JollyEye(unit: u, style: style, open: k.open, size: size, lid: lid, lidTilt: Double(side) * sad, flip: side > 0,
                         turn: -k.fall)
                    .position(x: (fx + side * spread + k.gaze.x) * u, y: (fy + k.gaze.y) * u)
            }
            JollyMouth(unit: u, curve: curve, open: open, round: round)
                .position(x: fx * u, y: (fy + 1.45) * u)
        }
        // Mid-twirl it shows its back for a moment.
        .opacity(Double(1 - castClamp((k.twirl - 0.8) / 0.15)))
    }

    /// Done, but it went badly: a nervous drop of sweat.
    private func sweat(_ u: CGFloat) -> some View {
        JollyDrop()
            .fill(LinearGradient(colors: [castColor(0xBFEAFF), castColor(0x4FB3F0)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) {
                Circle().fill(.white.opacity(0.85)).frame(width: 0.34 * u, height: 0.34 * u).offset(x: -0.12 * u, y: -0.3 * u)
            }
            .grid(4.95 + 0.3 * k.face.x, 6.5, 1.05, 1.5, u)
            .opacity(Double(castClamp((k.worry - 0.4) / 0.4)))
    }

    // MARK: Outfits

    /// An outfit part popping on as the puff clears.
    private func dressedUp(_ part: some View) -> some View {
        part.scaleEffect(k.pop, anchor: UnitPoint(x: 0.5, y: Self.center.y / 16)).opacity(Double(k.dressed))
    }

    /// What its signature puts on (the cape, behind it, is drawn with the feet).
    @ViewBuilder
    private func outfit(_ u: CGFloat) -> some View {
        let head = 8 + 0.35 * k.face.x
        let fx = 8 + k.face.x, fy = 8.5 + k.face.y
        switch k.outfit {
        case 1:
            JollyToga(u: u)
            JollyLaurel(u: u, x: head)
        case 2:
            JollyBowTie(u: u).grid(fx, fy + 2.55, 2.8, 1.5, u)
            JollyPartyHat(u: u, x: head)
        case 3:
            JollyBreton(u: u)
            JollyBeret(u: u, x: head)
        case 4:
            JollyLei(u: u)
            JollyShades(u: u, x: fx, y: fy, spread: 1.5 - 0.15 * abs(k.face.x))
        default:
            JollyCrown(u: u, x: head)
        }
    }

    // MARK: Signature and meltdown extras

    /// The puff it twirls in: a ring of soft little clouds (bigger near the floor), swooshes going round, a few
    /// sparkles. Soft-edged, so as it clears it thins out like smoke.
    private func puffRing(_ u: CGFloat) -> some View {
        let grow = 0.45 + 0.75 * k.puff
        return ZStack(alignment: .topLeading) {
            ForEach(0..<Self.puffs.count, id: \.self) { i in
                let puff = Self.puffs[i]
                let a = puff.angle * .pi / 180
                let size = puff.size * grow
                Circle()
                    .fill(RadialGradient(stops: [.init(color: .white, location: 0), .init(color: castColor(0xFFF8EC, 0.95), location: 0.55),
                                                 .init(color: castColor(0xF4E9D6, 0), location: 1)],
                                         center: .center, startRadius: 0, endRadius: size / 2 * u))
                    .grid(8 + (4.4 + 1.1 * k.puff) * CGFloat(cos(a)), 9.4 + (4.2 + 0.9 * k.puff) * CGFloat(sin(a)), size, size, u)
            }
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                JollySwoosh(side: side)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 0.55 * u, lineCap: .round))
                    .opacity(Double(k.twirl))
            }
            sparkles(u, Self.puffSparkles, grown: k.puff, color: 0xFFE58A)
        }
        .opacity(Double(castClamp(k.puff * 1.6)))
    }

    /// The little clouds of the puff: where round it (degrees, 0 = right, clockwise) and how big.
    private static let puffs: [(angle: Double, size: CGFloat)] = [
        (0, 2.6), (35, 3.0), (65, 3.4), (95, 3.6), (125, 3.2), (155, 2.9), (190, 2.5), (225, 2.2), (262, 2.4), (300, 2.1), (330, 2.4),
    ]
    private static let puffSparkles: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(2.0, 4.0, 1.8), (14.2, 3.2, 2.0), (14.4, 9.0, 1.4)]
    /// Seeing stars, lying there (meltdown).
    private static let stars: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(6.2, 4.4, 1.6), (9.0, 3.2, 2.0), (11.8, 4.6, 1.5)]

    /// A few sparkles at `spots`, grown to `grown` of their size.
    private func sparkles(_ u: CGFloat, _ spots: [(x: CGFloat, y: CGFloat, size: CGFloat)], grown: CGFloat, color: UInt32) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(spots.indices, id: \.self) { i in
                Sparkle().fill(castColor(color)).grid(spots[i].x, spots[i].y, spots[i].size * grown, spots[i].size * grown, u)
            }
        }
    }
}

// MARK: - Shapes

/// The plush's outline: an egg (a touch narrower on top, fuller below) with a rim of little tufts of three sizes, so it
/// reads fuzzy even at notch size; `depth` 0: the plain egg.
private struct JollyFuzz: Shape {
    var tufts = 30
    var depth: CGFloat = 0.042
    var egg: CGFloat = 0.1

    func path(in rect: CGRect) -> Path {
        let rx = rect.width / 2 * (1 - depth), ry = rect.height / 2 * (1 - depth)
        func point(_ a: Double, _ k: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + rx * k * CGFloat(cos(a)) * (1 + egg * CGFloat(sin(a))), y: rect.midY + ry * k * CGFloat(sin(a)))
        }
        let step = 2 * Double.pi / Double(tufts)
        var path = Path()
        path.move(to: point(-.pi / 2, 1))
        for i in 0..<tufts {
            let a = -.pi / 2 + Double(i) * step
            let bulge: CGFloat = 1 + depth * [2.7, 1.7, 2.2][i % 3]
            path.addQuadCurve(to: point(a + step, 1), control: point(a + step / 2, bulge))
        }
        path.closeSubpath()
        return path
    }
}

/// A swoosh going round it while it twirls (grid units): an arc hugging its left (`side` −1) or right (1) side.
private struct JollySwoosh: Shape {
    var side: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        let mid: Double = side < 0 ? 180 : 0
        path.addArc(center: CGPoint(x: rect.minX + 8 * k, y: rect.minY + 9.2 * k), radius: 4.0 * k,
                    startAngle: .degrees(mid - 38), endAngle: .degrees(mid + 38), clockwise: false)
        return path
    }
}

/// Muse's mark: one thick stroke like a fluid "M" — up from the left, three peaks, out to the right.
private struct JollySquiggle: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: p(0, 0.9))
        path.addCurve(to: p(0.22, 0.08), control1: p(0.07, 0.62), control2: p(0.12, 0.08))
        path.addCurve(to: p(0.38, 0.92), control1: p(0.31, 0.08), control2: p(0.33, 0.92))
        path.addCurve(to: p(0.53, 0.08), control1: p(0.43, 0.92), control2: p(0.45, 0.08))
        path.addCurve(to: p(0.68, 0.92), control1: p(0.61, 0.08), control2: p(0.63, 0.92))
        path.addCurve(to: p(0.84, 0.08), control1: p(0.73, 0.92), control2: p(0.76, 0.08))
        path.addCurve(to: p(1, 0.9), control1: p(0.92, 0.08), control2: p(0.95, 0.62))
        return path
    }
}

/// A drop of sweat, point up.
private struct JollyDrop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.4))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.4))
        path.closeSubpath()
        return path
    }
}

/// A wide grin: flat-ish on top, round below.
private struct JollyGrin: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.12))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.12))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.12),
                      control1: CGPoint(x: rect.maxX - rect.width * 0.05, y: rect.maxY + rect.height * 0.25),
                      control2: CGPoint(x: rect.minX + rect.width * 0.05, y: rect.maxY + rect.height * 0.25))
        path.closeSubpath()
        return path
    }
}

// MARK: - Face parts

/// A beady eye: a black bead with a glint (two when wide-eyed); `lid` cuts it on top, along a line tilted `lidTilt`
/// degrees (sad, cross). Or a happy arc, a sleepy one, screwed shut, or an X.
private struct JollyEye: View {
    enum Style { case bead, happy, shut, squint, dizzy }

    let unit: CGFloat
    var style = Style.bead
    var open: CGFloat = 1
    var size: CGFloat = 1
    var lid: CGFloat = 0
    var lidTilt: Double = 0
    /// The right eye: a squint points the other way ("<").
    var flip = false
    /// The X turned this far (degrees).
    var turn: Double = 0

    var body: some View {
        let u = unit
        let line = StrokeStyle(lineWidth: 0.5 * u, lineCap: .round, lineJoin: .round)
        ZStack {
            switch style {
            case .happy, .shut:
                // An arc: up, happy; down, shut.
                let y: CGFloat = style == .happy ? 1.15 : 0.8, bend: CGFloat = style == .happy ? 0.1 : 1.6
                Path { path in
                    path.move(to: CGPoint(x: 0.35 * u, y: y * u))
                    path.addQuadCurve(to: CGPoint(x: 1.45 * u, y: y * u), control: CGPoint(x: 0.9 * u, y: bend * u))
                }
                .stroke(JollyInk.eye, style: line)
            case .squint:
                Path { path in
                    path.move(to: CGPoint(x: 0.45 * u, y: 0.4 * u))
                    path.addLine(to: CGPoint(x: 1.35 * u, y: 0.9 * u))
                    path.addLine(to: CGPoint(x: 0.45 * u, y: 1.4 * u))
                }
                .stroke(JollyInk.eye, style: line)
                .scaleEffect(x: flip ? -1 : 1, y: 1)
            case .dizzy:
                Path { path in
                    path.move(to: CGPoint(x: 0.45 * u, y: 0.45 * u))
                    path.addLine(to: CGPoint(x: 1.35 * u, y: 1.35 * u))
                    path.move(to: CGPoint(x: 1.35 * u, y: 0.45 * u))
                    path.addLine(to: CGPoint(x: 0.45 * u, y: 1.35 * u))
                }
                .stroke(JollyInk.eye, style: line)
                .rotationEffect(.degrees(turn))
            case .bead:
                let w = 1.05 * size * u, h = 1.32 * size * u
                let shown = min(castClamp(open), 1 - 0.45 * lid)
                ZStack {
                    Ellipse().fill(LinearGradient(colors: [castColor(0x30262A), castColor(0x0B0809)], startPoint: .top, endPoint: .bottom))
                    Circle().fill(.white)
                        .frame(width: 0.44 * size * u, height: 0.44 * size * u)
                        .offset(x: 0.16 * size * u, y: -0.26 * size * u)
                    if size > 1.1 {
                        Circle().fill(.white.opacity(0.85))
                            .frame(width: 0.24 * size * u, height: 0.24 * size * u)
                            .offset(x: -0.2 * size * u, y: 0.3 * size * u)
                    }
                }
                .frame(width: w, height: h)
                .mask {
                    Rectangle().frame(width: 2 * w, height: 2 * h)
                        .offset(y: h * (1.5 - shown))
                        .rotationEffect(.degrees(lid > 0.05 ? lidTilt : 0), anchor: UnitPoint(x: 0.5, y: 0.75 - shown / 2))
                }
                if lid > 0.05 {
                    Capsule().fill(JollyInk.eye)
                        .frame(width: w + 0.4 * u, height: 0.45 * u)
                        .rotationEffect(.degrees(lidTilt))
                        .offset(y: h / 2 - h * shown)
                        .opacity(Double(castClamp(lid * 2)))
                }
            }
        }
        .frame(width: 1.8 * u, height: 1.8 * u)
    }
}

/// The mouth: a small smile (or frown) when closed; open, a grin or an "o".
private struct JollyMouth: View {
    let unit: CGFloat
    var curve: CGFloat = 1      // closed: 1 a smile … −1 a frown
    var open: CGFloat = 0       // 0 closed … 1 wide open
    var round = false           // an "o" (alarm, a yawn, asleep) rather than a grin

    var body: some View {
        let u = unit
        ZStack {
            if open < 0.08 {
                Path { path in
                    path.move(to: CGPoint(x: 0.35 * u, y: 1.0 * u))
                    path.addQuadCurve(to: CGPoint(x: 1.85 * u, y: 1.0 * u), control: CGPoint(x: 1.1 * u, y: (1.0 + 0.75 * curve) * u))
                }
                .stroke(JollyInk.mouthIn, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            } else if round {
                let w = (0.7 + 0.4 * open) * u, h = (0.55 + 0.85 * open) * u
                Ellipse().fill(JollyInk.mouthIn)
                    .overlay(alignment: .bottom) { Ellipse().fill(JollyInk.tongue).frame(width: w * 0.75, height: h * 0.42) }
                    .clipShape(Ellipse())
                    .frame(width: w, height: h)
            } else {
                let w = (1.5 + 0.5 * open) * u, h = (0.45 + 0.85 * open) * u
                JollyGrin().fill(JollyInk.mouthIn)
                    .overlay(alignment: .bottom) { Ellipse().fill(JollyInk.tongue).frame(width: w * 0.55, height: h * 0.5).offset(y: h * 0.12) }
                    .clipShape(JollyGrin())
                    .frame(width: w, height: h)
                    .offset(y: 0.15 * u)
            }
        }
        .frame(width: 2.2 * u, height: 2.2 * u)
    }
}

// MARK: - Work (Muse's own way)

/// Thinking: Muse's status pill over its head — the squiggle and three dots taking turns.
private struct JollyStatusPill: View {
    let u: CGFloat
    let t: Double

    var body: some View {
        let lit = Int(t * 3) % 3
        let c = CGPoint(x: 8, y: 2.25)
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(colors: [.white, castColor(0xE6ECF6)], startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().strokeBorder(castColor(0xB9C6DA), lineWidth: 0.3 * u))
                .grid(c.x, c.y, 7.0, 2.6, u)
            JollySquiggle()
                .stroke(JollyInk.museStroke, style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round, lineJoin: .round))
                .grid(c.x - 1.65, c.y, 2.7, 1.35, u)
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(i == lit ? JollyInk.muse : castColor(0xAEBBD0))
                    .grid(c.x + 0.75 + 0.95 * CGFloat(i), c.y - (i == lit ? 0.15 : 0), 0.72, 0.72, u)
            }
        }
    }
}

/// Reading: an open book in its paws, a page turning now and then.
private struct JollyBook: View {
    let u: CGFloat
    let t: Double

    var body: some View {
        let c = CGPoint(x: 8, y: 11.8)
        let phase = CGFloat((t / 1.8).truncatingRemainder(dividingBy: 1))
        let turn = jollySmooth((phase - 0.6) / 0.3)
        let page = RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The cover, in Muse blue, peeking out round the pages.
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous)
                .fill(LinearGradient(colors: [JollyInk.museLight, JollyInk.museDeep], startPoint: .top, endPoint: .bottom))
                .grid(c.x, c.y + 0.2, 6.9, 3.8, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                page.fill(LinearGradient(colors: side < 0 ? [castColor(0xF4F6FA), .white] : [.white, castColor(0xF4F6FA)],
                                         startPoint: .leading, endPoint: .trailing))
                    .grid(c.x + 1.6 * side, c.y, 3.1, 3.3, u)
                ForEach(0..<3, id: \.self) { row in
                    Capsule().fill(castColor(0x9AA6B8))
                        .grid(c.x + 1.65 * side - (row == 2 ? 0.4 : 0), c.y - 0.85 + 0.85 * CGFloat(row), row == 2 ? 1.4 : 2.2, 0.5, u)
                }
            }
            // The spine.
            Capsule().fill(castColor(0xB8C2D2)).grid(c.x, c.y, 0.5, 3.2, u)
            if turn > 0.001 && turn < 0.999 {
                // A page turning over, right to left, hinged on the spine.
                page.fill(LinearGradient(colors: [castColor(0xE3E8F0), .white], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 3.1 * u, height: 3.3 * u)
                    .scaleEffect(x: CGFloat(cos(.pi * Double(turn))), y: 1, anchor: .leading)
                    .position(x: (c.x + 1.55) * u, y: c.y * u)
            }
        }
    }
}

/// Writing: a laptop held up in front of it, Muse's squiggle on the lid (the screen faces Jolly).
private struct JollyLaptop: View {
    let u: CGFloat

    var body: some View {
        let lid = RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
        ZStack(alignment: .topLeading) {
            lid.fill(LinearGradient(colors: [castColor(0xE9ECF0), castColor(0xB3BAC4)], startPoint: .top, endPoint: .bottom))
                .overlay(lid.strokeBorder(castColor(0x8790A0), lineWidth: 0.3 * u))
                .grid(8, 11.7, 5.9, 3.7, u)
            JollySquiggle()
                .stroke(JollyInk.museStroke, style: StrokeStyle(lineWidth: 0.55 * u, lineCap: .round, lineJoin: .round))
                .grid(8, 11.6, 2.4, 1.2, u)
            // The keyboard deck, its front edge towards us under the hinge.
            JollyDeckShape()
                .fill(LinearGradient(colors: [castColor(0xC4CAD3), castColor(0x7D8591)], startPoint: .top, endPoint: .bottom))
                .overlay(JollyDeckShape().stroke(castColor(0x6A7280), lineWidth: 0.25 * u))
                .grid(8, 13.85, 7.0, 0.8, u)
        }
    }
}

/// A window floating beside it (4.8 × 3.8, centred on `c`): a soft shadow under it, the pane, the title bar — what's in
/// it goes on top, then its frame.
private func jollyWindow(_ u: CGFloat, _ c: CGPoint, pane: [Color], bar: Color, shadowX: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
        SoftEllipse(color: castColor(0x4A3A22), opacity: 0.35).grid(c.x + shadowX, c.y + 1.5, 5.4, 2.0, u)
        RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous)
            .fill(LinearGradient(colors: pane, startPoint: .top, endPoint: .bottom))
            .grid(c.x, c.y, 4.8, 3.8, u)
        UnevenRoundedRectangle(topLeadingRadius: 0.55 * u, topTrailingRadius: 0.55 * u, style: .continuous)
            .fill(bar)
            .grid(c.x, c.y - 1.45, 4.8, 0.9, u)
    }
}

/// Running things: its cloud computer's terminal, floating at its right — a prompt, lines going by, a blinking cursor.
private struct JollyTerminal: View {
    let u: CGFloat
    let t: Double

    static let widths: [CGFloat] = [2.6, 1.5, 3.1, 2.0, 1.2, 2.8, 1.8]

    var body: some View {
        let c = CGPoint(x: 13.45, y: 5.0), left = c.x - 2.4
        let rate = 1.6
        let tick = Int(t * rate)
        let typed = 0.5 + 2.4 * CGFloat((t * rate).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            jollyWindow(u, c, pane: [castColor(0x272B34), castColor(0x111419)], bar: castColor(0x3B414C), shadowX: -0.3)
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(castColor([0xFF5F57, 0xFEBC2E, 0x28C840][i]))
                    .grid(left + 0.6 + 0.62 * CGFloat(i), c.y - 1.45, 0.5, 0.5, u)
            }
            // Two lines of output going up, the command being typed below them.
            ForEach(0..<2, id: \.self) { row in
                let width = Self.widths[(tick + row) % Self.widths.count]
                Capsule().fill(castColor(0xC9D4E2))
                    .grid(left + 0.5 + width / 2, c.y - 0.45 + 0.85 * CGFloat(row), width, 0.5, u)
            }
            JollyChevron().fill(castColor(0x3DF08A)).grid(left + 0.75, c.y + 1.25, 0.55, 0.7, u)
            Capsule().fill(castColor(0x3DF08A)).grid(left + 1.2 + typed / 2, c.y + 1.25, typed, 0.5, u)
            if Int(t * 4) % 2 == 0 {
                Rectangle().fill(castColor(0x3DF08A)).grid(left + 1.55 + typed, c.y + 1.25, 0.45, 0.65, u)
            }
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous)
                .strokeBorder(castColor(0x5C6573), lineWidth: 0.3 * u).grid(c.x, c.y, 4.8, 3.8, u)
        }
    }
}

/// Searching the web: its browser, floating at its left (Muse lets you watch it browse) — a page, and the pointer
/// gliding from link to link, clicking.
private struct JollyBrowser: View {
    let u: CGFloat
    let t: Double

    static let stops: [CGPoint] = [CGPoint(x: 0.95, y: -0.15), CGPoint(x: -1.0, y: 0.75), CGPoint(x: 1.2, y: 1.15)]

    var body: some View {
        let c = CGPoint(x: 2.55, y: 5.0)
        // The pointer: a glide to the next link, then a click.
        let leg = t / 0.9
        let n = Int(leg) % Self.stops.count
        let from = Self.stops[n], to = Self.stops[(n + 1) % Self.stops.count]
        let along = jollySmooth(CGFloat(leg.truncatingRemainder(dividingBy: 1)) / 0.6)
        let click = castClamp((CGFloat(leg.truncatingRemainder(dividingBy: 1)) - 0.6) / 0.4)
        let at = CGPoint(x: c.x + from.x + (to.x - from.x) * along, y: c.y + from.y + (to.y - from.y) * along)
        ZStack(alignment: .topLeading) {
            jollyWindow(u, c, pane: [.white, castColor(0xEEF2F8)], bar: castColor(0xD9E0EB), shadowX: 0.3)
            // The address bar, in Muse blue.
            Capsule().fill(castColor(0xCFE3FF))
                .overlay(Capsule().strokeBorder(JollyInk.museLight, lineWidth: 0.3 * u))
                .grid(c.x + 0.35, c.y - 1.45, 3.4, 0.6, u)
            // The page: a picture and a few lines of text.
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x6FB6FF), JollyInk.muse], startPoint: .topLeading, endPoint: .bottomTrailing))
                .grid(c.x - 1.1, c.y + 0.45, 1.9, 1.9, u)
            ForEach(0..<3, id: \.self) { row in
                Capsule().fill(castColor(row == 0 ? 0x5B6B82 : 0xAEB9CA))
                    .grid(c.x + 1.1, c.y - 0.15 + 0.65 * CGFloat(row), row == 1 ? 1.4 : 1.8, 0.5, u)
            }
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous)
                .strokeBorder(castColor(0xA7B3C6), lineWidth: 0.3 * u).grid(c.x, c.y, 4.8, 3.8, u)
            if click > 0.01 {
                Circle().stroke(JollyInk.museLight, lineWidth: 0.35 * u)
                    .grid(at.x, at.y, 0.6 + 1.2 * click, 0.6 + 1.2 * click, u)
                    .opacity(Double(1 - click))
            }
            JollyPointer().fill(castColor(0x15171C))
                .overlay(JollyPointer().stroke(.white, lineWidth: 0.25 * u))
                .frame(width: 1.0 * u, height: 1.45 * u)
                .position(x: (at.x + 0.4) * u, y: (at.y + 0.6) * u)
        }
    }
}

/// Needs you: Sentinel, Muse's permission guard — a blue shield with a keyhole, pulsing.
private struct JollyShield: View {
    let u: CGFloat
    let t: Double

    var body: some View {
        let beat = 1 + 0.08 * CGFloat(max(0, sin(t * 2 * .pi * 1.6)))
        let c = CGPoint(x: 13.5, y: 3.5)
        ZStack(alignment: .topLeading) {
            SoftEllipse(color: castColor(0x5AA9FF), opacity: 0.6).grid(c.x, c.y, 5.2, 5.2, u)
            JollyShieldShape()
                .fill(LinearGradient(colors: [castColor(0x3AA0FF), JollyInk.muse, JollyInk.museDeep], startPoint: .top, endPoint: .bottom))
                .overlay(JollyShieldShape().stroke(.white, lineWidth: 0.35 * u))
                .grid(c.x, c.y, 3.2, 3.7, u)
            JollyKeyhole().fill(.white).grid(c.x, c.y - 0.15, 1.05, 1.8, u)
        }
        .scaleEffect(beat, anchor: UnitPoint(x: c.x / 16, y: c.y / 16))
    }
}

/// A mini Jolly (sub-agents), in a hat of its own (2 a party hat, 3 a beret, as the outfits go): Jolly simplified,
/// drawn on the full grid and scaled down.
private struct JollyMini: View {
    let u: CGFloat
    let x: CGFloat
    let hat: Int
    let bob: CGFloat

    var body: some View {
        let fuzz = JollyFuzz(tufts: 16, depth: 0.06)
        let c = JollyPlush.center, size = JollyPlush.size
        ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                Ellipse().fill(JollyInk.furShade)
                    .overlay(Ellipse().stroke(JollyInk.rim, lineWidth: 0.9 * u))
                    .grid(8 + 2.3 * side, 13.6, 3.2, 1.9, u)
            }
            fuzz.fill(JollyInk.plush(UnitPoint(x: 0.38, y: 0.3), 7.5 * u))
                .overlay(fuzz.stroke(JollyInk.rim, lineWidth: 0.9 * u))
                .grid(c.x, c.y, size.width, size.height, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                Ellipse().fill(JollyInk.cheek.opacity(0.8)).grid(8 + 2.9 * side, 10.0, 2.4, 1.5, u)
                Ellipse().fill(JollyInk.eye).grid(8 + 1.7 * side, 8.6, 1.7, 2.1, u)
            }
            if hat == 3 { JollyBeret(u: u, x: 8) } else { JollyPartyHat(u: u, x: 8) }
        }
        .scaleEffect(0.4, anchor: UnitPoint(x: 0.5, y: 14.5 / 16))
        .offset(x: (x - 8) * u, y: -bob * u)
    }
}

/// The laptop's deck seen from the front: a flat trapezoid, wider at the front.
private struct JollyDeckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = rect.width * 0.06, r = rect.height * 0.35
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The ">" of the prompt.
private struct JollyChevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The mouse pointer: an arrow, tip at the top left.
private struct JollyPointer: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: p(0, 0))
        path.addLine(to: p(0, 0.82))
        path.addLine(to: p(0.27, 0.62))
        path.addLine(to: p(0.45, 1))
        path.addLine(to: p(0.62, 0.92))
        path.addLine(to: p(0.45, 0.56))
        path.addLine(to: p(0.85, 0.56))
        path.closeSubpath()
        return path
    }
}

/// A heater shield: a flat top with soft corners, sides curving in to a point.
private struct JollyShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: p(0.5, 0.06))
        path.addQuadCurve(to: p(1, 0.14), control: p(0.8, -0.02))
        path.addCurve(to: p(0.5, 1), control1: p(1, 0.62), control2: p(0.72, 0.88))
        path.addCurve(to: p(0, 0.14), control1: p(0.28, 0.88), control2: p(0, 0.62))
        path.addQuadCurve(to: p(0.5, 0.06), control: p(0.2, -0.02))
        path.closeSubpath()
        return path
    }
}

/// A keyhole: a round top and a flared slot.
private struct JollyKeyhole: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        var path = Path(ellipseIn: CGRect(x: rect.minX, y: rect.minY, width: 2 * r, height: 2 * r))
        path.move(to: CGPoint(x: rect.midX - 0.28 * rect.width, y: rect.minY + 1.4 * r))
        path.addLine(to: CGPoint(x: rect.midX + 0.28 * rect.width, y: rect.minY + 1.4 * r))
        path.addLine(to: CGPoint(x: rect.midX + 0.42 * rect.width, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX - 0.42 * rect.width, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Outfits

/// The toga (with the laurel wreath, the outfit Jolly first showed off on stage): a white drape wound diagonally up from
/// its left hip and over its right shoulder, falling to its feet like a robe, a purple border, a gold brooch, folds.
private struct JollyToga: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            JollyDrapeShape()
                .fill(LinearGradient(colors: [.white, castColor(0xE9EDF4), castColor(0xC6CFDD)],
                                     startPoint: UnitPoint(x: 0.75, y: 0.55), endPoint: UnitPoint(x: 0.3, y: 0.95)))
            JollyDrapeShape(part: .folds)
                .stroke(castColor(0xAAB5C8), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            JollyDrapeShape(part: .hem)
                .stroke(castColor(0x7A3FA8), style: StrokeStyle(lineWidth: 0.65 * u, lineCap: .round, lineJoin: .round))
        }
        // The body, and below it the robe falling straight to its feet.
        .mask {
            ZStack(alignment: .topLeading) {
                JollyPlush.skin(u)
                RoundedRectangle(cornerRadius: 1.5 * u, style: .continuous).grid(8, 12.2, 8.3, 3.3, u)
            }
        }
        .overlay {
            Circle()
                .fill(RadialGradient(colors: [castColor(0xFFF0B0), JollyInk.gold, JollyInk.goldDeep], center: UnitPoint(x: 0.35, y: 0.3),
                                     startRadius: 0, endRadius: 0.6 * u))
                .grid(11.75, 8.9, 1.1, 1.1, u)
        }
    }
}

/// The drape (grid units): its border runs from low on the left, under the face, up over the right shoulder.
private struct JollyDrapeShape: Shape {
    enum Part { case cloth, hem, folds }

    var part = Part.cloth

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        if part == .folds {
            path.move(to: p(4.4, 13.7)); path.addQuadCurve(to: p(10.0, 11.5), control: p(7.2, 13.1))
            path.move(to: p(7.4, 13.9)); path.addQuadCurve(to: p(11.7, 10.9), control: p(10.0, 13.0))
            return path
        }
        path.move(to: p(1.6, 13.4))
        path.addQuadCurve(to: p(10.6, 10.6), control: p(6.6, 12.6))
        path.addQuadCurve(to: p(12.2, 6.4), control: p(12.0, 10.0))
        if part == .hem { return path }
        path.addLine(to: p(14.6, 6.0))
        path.addLine(to: p(14.6, 15.5))
        path.addLine(to: p(1.6, 15.5))
        path.closeSubpath()
        return path
    }
}

/// A laurel wreath round the top of its head: leaves along a ring, in two greens.
private struct JollyLaurel: View {
    let u: CGFloat
    let x: CGFloat

    var body: some View {
        let n = 14, rx: CGFloat = 3.05, ry: CGFloat = 0.95, y: CGFloat = 4.85
        ZStack(alignment: .topLeading) {
            ForEach(0..<n, id: \.self) { i in
                let a = Double(i) / Double(n) * 2 * .pi
                let tangent = atan2(Double(ry) * cos(a), -Double(rx) * sin(a))
                Ellipse()
                    .fill(LinearGradient(colors: i % 2 == 0 ? [castColor(0x8BD46E), castColor(0x3E8E41)] : [castColor(0x6CBF55), castColor(0x2E7032)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 1.4 * u, height: 0.7 * u)
                    .rotationEffect(.radians(tangent + (i % 2 == 0 ? 0.55 : -0.55)))
                    .position(x: (x + rx * CGFloat(cos(a))) * u, y: (y + ry * CGFloat(sin(a))) * u)
            }
        }
    }
}

/// A party hat (striped cone, pom-pom), worn at a jaunty angle.
private struct JollyPartyHat: View {
    let u: CGFloat
    let x: CGFloat

    var body: some View {
        let cone = JollyConeShape(base: CGPoint(x: x - 0.25, y: 4.5), tip: CGPoint(x: x + 0.55, y: 1.6), width: 3.6)
        ZStack(alignment: .topLeading) {
            cone.fill(LinearGradient(colors: [castColor(0xFF7AB8), castColor(0xE0368A)], startPoint: .leading, endPoint: .trailing))
            ZStack(alignment: .topLeading) {
                ForEach(0..<2, id: \.self) { i in
                    Rectangle().fill(castColor(0xFFD84A))
                        .frame(width: 6 * u, height: 0.62 * u)
                        .rotationEffect(.degrees(-16))
                        .position(x: x * u, y: (2.7 + 1.15 * CGFloat(i)) * u)
                }
            }
            .mask(cone)
            cone.stroke(castColor(0xA61E62), lineWidth: 0.25 * u)
            Circle()
                .fill(RadialGradient(colors: [.white, castColor(0xFFE680), castColor(0xF2B705)], center: UnitPoint(x: 0.38, y: 0.35),
                                     startRadius: 0, endRadius: 0.75 * u))
                .grid(x + 0.55, 1.55, 1.35, 1.35, u)
        }
    }
}

/// A cone from a slightly curved base (`width` wide, centred on `base`) up to `tip`, in grid units.
private struct JollyConeShape: Shape {
    var base: CGPoint
    var tip: CGPoint
    var width: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(tip.x, tip.y))
        path.addLine(to: p(base.x + width / 2, base.y - 0.2))
        path.addQuadCurve(to: p(base.x - width / 2, base.y - 0.2), control: p(base.x, base.y + 0.55))
        path.closeSubpath()
        return path
    }
}

/// A bow tie, in Muse blue.
private struct JollyBowTie: View {
    let u: CGFloat

    var body: some View {
        ZStack {
            JollyBowShape()
                .fill(LinearGradient(colors: [castColor(0x3AA0FF), JollyInk.museDeep], startPoint: .top, endPoint: .bottom))
                .overlay(JollyBowShape().stroke(castColor(0x002C9E), lineWidth: 0.25 * u))
            RoundedRectangle(cornerRadius: 0.2 * u, style: .continuous).fill(JollyInk.museDeep)
                .frame(width: 0.75 * u, height: 0.8 * u)
        }
    }
}

/// The bow: two wings meeting at the knot, their outer ends gently bowed in.
private struct JollyBowShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (end, inward) in [(rect.minX, rect.width * 0.08), (rect.maxX, -rect.width * 0.08)] {
            path.move(to: CGPoint(x: rect.midX, y: rect.midY))
            path.addLine(to: CGPoint(x: end, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: end, y: rect.maxY), control: CGPoint(x: end + inward, y: rect.midY))
            path.closeSubpath()
        }
        return path
    }
}

/// A beret, slouched over to one side, with its little stalk.
private struct JollyBeret: View {
    let u: CGFloat
    let x: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0xA3221B)).rotationEffect(.degrees(-10)).grid(x - 0.45, 3.0, 0.55, 1.0, u)
            Ellipse()
                .fill(LinearGradient(colors: [castColor(0xF25A4F), castColor(0xB3261E)], startPoint: .top, endPoint: .bottom))
                .overlay(Ellipse().stroke(castColor(0x7F1D16), lineWidth: 0.25 * u))
                .rotationEffect(.degrees(-10))
                .grid(x - 0.6, 4.15, 6.0, 2.4, u)
        }
    }
}

/// A striped top (navy on white) over its lower half.
private struct JollyBreton: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(LinearGradient(colors: [.white, castColor(0xDCE2EC)], startPoint: .top, endPoint: .bottom))
                .grid(8, 13.2, 12, 4.4, u)
            ForEach(0..<2, id: \.self) { i in
                Rectangle().fill(castColor(0x22396B)).grid(8, 11.85 + 1.2 * CGFloat(i), 12, 0.65, u)
            }
        }
        .mask { JollyPlush.skin(u) }
    }
}

/// Sunglasses over its eyes.
private struct JollyShades: View {
    let u: CGFloat
    let x: CGFloat
    let y: CGFloat
    let spread: CGFloat

    var body: some View {
        let lens = RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous)
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0x15161C)).grid(x, y - 0.35, 2 * spread + 2.6, 0.45, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                lens.fill(LinearGradient(colors: [castColor(0x46506A), castColor(0x0E1018)], startPoint: .top, endPoint: .bottom))
                    .overlay(lens.strokeBorder(castColor(0x08090C), lineWidth: 0.25 * u))
                    .overlay(alignment: .topLeading) {
                        Capsule().fill(.white.opacity(0.55)).frame(width: 0.9 * u, height: 0.32 * u)
                            .rotationEffect(.degrees(-25)).offset(x: 0.3 * u, y: 0.3 * u)
                    }
                    .grid(x + spread * side, y + 0.05, 2.2, 1.6, u)
            }
        }
    }
}

/// A flower lei draped round its middle.
private struct JollyLei: View {
    let u: CGFloat

    static let colors: [UInt32] = [0xFF5C8A, 0xFFD23F, 0xFF8A3D, 0xFFFFFF, 0xB07CFF, 0xFF5C8A, 0xFFD23F]

    var body: some View {
        let n = Self.colors.count
        ZStack(alignment: .topLeading) {
            ForEach(0..<n, id: \.self) { i in
                let f = CGFloat(i) / CGFloat(n - 1)
                // Along a curve from side to side, dipping in the middle.
                let px = (1 - f) * (1 - f) * 3.8 + 2 * (1 - f) * f * 8 + f * f * 12.2
                let py = (1 - f) * (1 - f) * 10.6 + 2 * (1 - f) * f * 12.9 + f * f * 10.6
                Circle()
                    .fill(RadialGradient(colors: [.white, castColor(Self.colors[i])], center: .center, startRadius: 0, endRadius: 0.75 * u))
                    .overlay(Circle().stroke(castColor(0x9A2D52, 0.35), lineWidth: 0.25 * u))
                    .grid(px, py, 1.45, 1.45, u)
            }
        }
    }
}

/// A gold crown, jewels on its band.
private struct JollyCrown: View {
    let u: CGFloat
    let x: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            JollyCrownShape(x: x)
                .fill(LinearGradient(colors: [castColor(0xFFE68A), JollyInk.gold, JollyInk.goldDeep], startPoint: .top, endPoint: .bottom))
                .overlay(JollyCrownShape(x: x).stroke(castColor(0x8A6508), lineWidth: 0.25 * u))
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(castColor(i == 1 ? 0x2F7BFF : 0xE53950))
                    .grid(x - 1.4 + 1.4 * CGFloat(i), 4.3, 0.7, 0.7, u)
            }
        }
    }
}

/// The crown's outline (grid units): a band with five points.
private struct JollyCrownShape: Shape {
    var x: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ dx: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + (x + dx) * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(-2.5, 5.0))
        path.addLine(to: p(-2.6, 2.15))
        path.addLine(to: p(-1.55, 3.45))
        path.addLine(to: p(-0.8, 1.85))
        path.addLine(to: p(0, 3.15))
        path.addLine(to: p(0.8, 1.85))
        path.addLine(to: p(1.55, 3.45))
        path.addLine(to: p(2.6, 2.15))
        path.addLine(to: p(2.5, 5.0))
        path.addQuadCurve(to: p(-2.5, 5.0), control: p(0, 5.35))
        path.closeSubpath()
        return path
    }
}

/// The royal cape, red velvet hanging behind it, trimmed with ermine along its foot.
private struct JollyCape: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            JollyCapeShape()
                .fill(LinearGradient(colors: [castColor(0xD8332E), castColor(0x8E1414)], startPoint: .top, endPoint: .bottom))
            // The ermine: white fur, black tails.
            ZStack(alignment: .topLeading) {
                Rectangle().fill(LinearGradient(colors: [.white, castColor(0xE4E4EA)], startPoint: .top, endPoint: .bottom))
                    .grid(8, 13.75, 14, 1.1, u)
                ForEach([2.6, 3.9, 12.1, 13.4] as [CGFloat], id: \.self) { x in
                    Capsule().fill(castColor(0x1C1C1C)).grid(x, 13.8, 0.4, 0.62, u)
                }
            }
            .mask(JollyCapeShape())
            JollyCapeShape().stroke(castColor(0x5E0B0B), lineWidth: 0.25 * u)
        }
    }
}

/// The cape (grid units): from behind its shoulders, flaring out to the floor on both sides.
private struct JollyCapeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(4.0, 7.0))
        path.addQuadCurve(to: p(12.0, 7.0), control: p(8, 5.6))
        path.addQuadCurve(to: p(14.6, 14.3), control: p(14.0, 10.5))
        path.addLine(to: p(1.4, 14.3))
        path.addQuadCurve(to: p(4.0, 7.0), control: p(2.0, 10.5))
        path.closeSubpath()
        return path
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Jolly: warm, bubbly and eager to help, a cuddly agent with a wink at itself (a plush mascot with a wardrobe, a
    /// toga moment, a keychain cousin) and at Muse's own way of working: its own cloud computer, a browser you can watch,
    /// asking before it touches anything, long tasks while you're away.
    static let metaMuse = MascotVoice(
        start: ["Ooh, a new task! Plush and ready!", "Jolly here! Let's make it lovely.", "On it! Cuddles later, work now.",
                "Booting my cloud computer. Wheee!", "Let's do this! Cuteness at full power.", "A new task? Best day ever!",
                "Paws ready. Let's make something!", "Hi hi! I'll take it from here.", "Starting! I'll show my work.",
                "Rolling up my sleeves. Well, my fluff.", "Ready! Wearing my work outfit.", "Here we go! Status pill: busy.",
                "Long task? Ooh, I love those.", "Got it! I'll ask before I touch.", "Hop, hop! Let's get started.",
                "Muse is on it! I'm the cute part."],
        working: ["Working away, happy as a plush!", "Busy, busy, fluffy and busy.", "Progress report: cozy and on track!",
                  "Step by step, stitch by stitch.", "My cloud computer is humming.", "Doing the thing! Cheerfully.",
                  "Progress! Small paws, big steps.", "Still at it. Not a stitch out of place.",
                  "Going great! I'll tell you all about it.", "Tidy, careful, and a bit cuddly.", "Long task? I've packed snacks.",
                  "Working hard. Smiling harder.", "Cheeks rosy, code tidy. All good!", "No fuss, no muss, just progress!",
                  "Quietly working. Squeak-free.", "Going swimmingly! Well, waddlingly.", "Take a break! I'll keep at it."],
        byActivity: [
            .read: ["Reading! Turning pages with paws.", "Ooh, what a page-turner.", "Reading closely. Beady eyes on.",
                    "Skimming? Never. Every line!", "Taking notes in my fluffy head.", "So many files! I love a library.",
                    "Reading up. Learning is cozy."],
            .write: ["Typing away! Tap-tap-tap.", "Editing gently. Like a hug.", "Neat little edits. Stitched in tight.",
                     "Fixing this with a little love.", "Tiny paws, big keyboard. We manage!", "Only the changes you asked for!",
                     "Saving often. Better safe than sad."],
            .run: ["Running it on my cloud computer!", "Commands away! Paws crossed.", "Terminal time! Beep boop.",
                   "Running tests. Go, tests, go!", "Building! I'll keep an eye on it.", "Launching! Three, two, one… boop!",
                   "Pressing go! Ooh, the suspense."],
            .web: ["Browsing! You can watch along.", "Opening a tab. Okay, five tabs.", "Ooh, the web! So many shiny links.",
                   "Hopping from page to page!", "Clicking links so you don't have to!", "Fetching a page. Back in a hop!",
                   "My browser's open. Wave hello!"],
            .delegate: ["Calling the mini Jollys!", "Team Jolly, assemble!", "Minis, you've got this!",
                        "Sending helpers. In cute outfits.", "Many paws make light work!", "Sharing the work. Sharing is caring!",
                        "Go, little me, go!"],
            .think: ["Hmm… paw on cheek. Thinking face on.", "Thinking cap on. Well, any hat.", "Deep in thought. Plush, but deep.",
                     "Status pill: thinking…", "Ooh, an idea is brewing.", "Planning the steps. Hmm-hmm.",
                     "Let me mull that over, cozily."],
        ],
        done: ["All done! Big plush hug!", "Ta-da! Finished with a twirl.", "Done! That was so much fun!", "Yay! Done! Cue the happy wiggle!",
               "Finished! Time for a new outfit.", "Done and dusted. Fluff intact!", "All wrapped up, with a bow.",
               "Done! Hug now, or hug later?", "Complete! I think you'll love it.", "Done! Sparkles on the house!",
               "Done! Happy hop!", "Hooray! Your turn now.", "Finished! The toga stays on.",
               "Done! Cheeks extra rosy today.", "All set! What's next, friend?"],
        doneFailed: ["Oh no… that didn't pass.", "Hmm, a test failed. I'm on it.", "Oopsie. That one broke.",
                     "Not quite! Let's try again.", "A little stumble. Plushes bounce.", "The build is sad. Me too, a bit.",
                     "Red results. Hug, then fix?", "Whoops! Something went wonky.", "Didn't work. My fluff is drooping.",
                     "Failed this time. Next time: yay!"],
        doneBlocked: ["I wasn't allowed. Fair enough!", "Blocked! I'll wait for a yes.", "Sentinel said no. Rules are rules.",
                      "Couldn't touch that. No permission.", "That door was locked. I knocked!", "Stopped by a rule. I'll behave.",
                      "Not allowed? Okay! No touching.", "Permission denied. Paws to myself."],
        approval: ["May I? I'd love your OK!", "Permission, please! Pretty please?", "Can I touch this? Just checking!",
                   "Nothing moves until you say yes!", "Sentinel asks: is this okay?", "Your call! I'll wait right here.",
                   "Read or write? I need your OK.", "Knock knock! Need a quick yes.", "I never touch without asking!",
                   "Waving at you! Approve, please?", "One tiny OK and I'm off!"],
        reminder: ["Still waiting! Paws in my lap.", "Hello? Your OK, whenever!", "Psst! Still need that yes.",
                   "Waving harder now! Hi! Hi!", "I'll wait. I'm very patient. Mostly.", "Just a gentle reminder! Hug?",
                   "Still here! Still cute! Still waiting!", "My waving arm is getting tired!", "The task is paused. For you!"],
        poked: ["Hee hee! That tickles!", "Hi! Need a hug?", "Boop! You found my fluff.", "Yes? I'm all ears. Well, no ears.",
                "Squish! I'm very squishy.", "Hi! Want to see me twirl?", "Want to see a new outfit?", "I'm soft. That's my whole thing.",
                "Poke received! Smile sent.", "Careful, I'm a collectible!", "Hi! I'm a keychain too, you know.",
                "Ooh, pet the plush!", "That's my cheek! It's rosy now.", "Jolly by name, jolly by nature!"],
        annoyed: ["Okay, okay! I felt every one of those.", "Hey! I'm a plush, not a button!", "Too many boops!",
                  "Easy! My stuffing goes everywhere.", "Gentle, please! I'm hand-wash only.", "That's a lot of poking, friend.",
                  "Pokes noted. Hugs on pause.", "Ow-ish! Plush feelings exist.", "Please stop squishing the mascot!"],
        limit: [
            .warning: ["Usage at 80%! Let's pace ourselves.", "Fluff reserves getting low.", "Heads up! The usage jar's running low.",
                       "Easy does it. The budget's thinning.", "Let's pick our tasks wisely!", "Let's save some sparkle for later.",
                       "Most of the snacks are gone!"],
            .critical: ["Almost out! Save your work!", "95%! Running on fumes and fluff.", "Last few sparks! Make them count.",
                        "Nearly empty! I'll go gently.", "Critical! Plush power almost gone.", "A tiny bit left. Let's land it softly!",
                        "Usage almost up! Wrap it up?"],
        ],
        meltdown: ["Whoa-whoa-whoa… *flop*", "Too many pokes! Timber!", "I'm down! I'm a dropped plush!",
                   "*bounces once, lies there*", "Seeing stars! Pretty ones.", "Fluff overload! *plop*",
                   "Somebody pick me up, please?", "Down I go! Soft landing, at least.", "I'll just nap on the floor now.",
                   "*rolls over* Totally fine. Ow."],
        sulk: ["Hmph. Not cuddly right now.", "Not talking. Arms crossed.", "No hugs for you.", "I'm turning my back. Fluffily.",
               "Hmph. My cheeks are puffed for a reason.", "Talk to my keychain instead.", "I'm busy sulking. Come back later.",
               "Not now. My fluff is ruffled."]
    )
}

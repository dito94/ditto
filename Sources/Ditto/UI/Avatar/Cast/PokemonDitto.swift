import SwiftUI

// Ditto (Pokémon #132): drawing and voice — a homage drawn from scratch for this personal build (not the games' or the
// anime's art). A lavender-pink blob of goo, wider at the base, a soft lumpy top, two tiny nub arms, two dot eyes set
// wide and a thin little smile, with a glossy sheen. It jiggles while anything goes on (a squishy breath, its top
// swaying a beat behind) and forms its tools out of its own goo: a book to read, a laptop to write on, a terminal to run
// things, a globe for the web, a "?" sprouting from its head while it thinks (a nub on its chin); for sub-agents two
// little Dittos split off and bounce beside it. Needs you: it stretches up into a goo pillar, a nub waving. Done: a
// bouncy grin, nubs up. Done, but…: it sags flatter, smile upside down, a bead of sweat; its facepalm is a nub thrown up
// and over, the paw slapped on one eye, the other screwed shut. Walked along the pill it inches like a slime, the leading
// edge reaching ahead and the rest catching up. Asleep it settles low, eyes shut. Meltdown: it melts into a puddle with
// its two dots floating on it, then pulls itself back together. Sulking, it slumps away from you, dots to one side,
// mouth flat.
// Signature: Transform — it turns into another cast member (`MascotPose.form`) but keeps its own face, the famous
// "Ditto face": the goo squashes, shoots up and sinks back as the target rises out of it, pink at first and its own
// colours by the end, with two dots and a little smile where its eyes were (`DittoDisguise`: where each one's face is,
// what covers its own eyes).

struct PokemonDittoFigure: View {
    let s: MascotScene

    /// Who it can turn into (`MascotPose.form` n → forms[n − 1]): every other cast member.
    static let forms: [AvatarCharacter] = AvatarCharacter.allCases.filter { $0 != .pokemonDitto }

    var body: some View {
        let k = DittoKnobs(s)
        let u = s.unit
        // Transforming: a wavy front of goo rises from the floor, the target below it, what's left of the blob above
        // (no mask before it has left the floor, nor once it has passed the top).
        let front = dittoKeys(k.morph, [(0.22, 15.2), (0.86, -0.8)])
        ZStack(alignment: .topLeading) {
            if let target = k.target, front < 15.2 {
                if front <= -0.8 {
                    DittoTransform(s: s, k: k, target: target)
                } else {
                    if front > 0 {
                        DittoGoo(s: s, k: k).mask { DittoFront(level: front, below: false, phase: k.morph, unit: u) }
                    }
                    if front < 15 {
                        DittoTransform(s: s, k: k, target: target).mask { DittoFront(level: front, below: true, phase: k.morph, unit: u) }
                    }
                }
            } else {
                DittoGoo(s: s, k: k)
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// The goo front of the transformation: everything below a wavy line at `level` (figure units), or above it.
private struct DittoFront: Shape {
    var level: CGFloat
    var below: Bool
    var phase: CGFloat
    var unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        var wave: [CGPoint] = []
        for i in 0...24 {
            let x = -1 + CGFloat(i) * 0.75
            wave.append(CGPoint(x: x * u, y: (level + 0.4 * CGFloat(sin(Double(x) * 1.35 + Double(phase) * 9))) * u))
        }
        var path = Path()
        let edge: CGFloat = below ? 21 * u : -5 * u
        path.move(to: CGPoint(x: -1 * u, y: edge))
        for point in wave { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: 17 * u, y: edge))
        path.closeSubpath()
        return path
    }
}

// MARK: - Pose

/// `x` mapped through keyframes (position, value), eased between them (clamped at both ends).
private func dittoKeys(_ x: CGFloat, _ keys: [(CGFloat, CGFloat)]) -> CGFloat {
    guard let first = keys.first, let last = keys.last else { return 0 }
    if x <= first.0 { return first.1 }
    if x >= last.0 { return last.1 }
    for i in 1..<keys.count where x <= keys[i].0 {
        let a = keys[i - 1], b = keys[i]
        let f = (x - a.0) / max(b.0 - a.0, 0.0001)
        return a.1 + (b.1 - a.1) * f * f * (3 - 2 * f)
    }
    return last.1
}

private func dittoMix(_ a: CGFloat, _ b: CGFloat, _ w: CGFloat) -> CGFloat { a + (b - a) * castClamp(w) }

private func dittoMix(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) -> CGPoint {
    CGPoint(x: dittoMix(a.x, b.x, w), y: dittoMix(a.y, b.y, w))
}

/// Everything the drawing derives from the pose, worked out once per frame.
private struct DittoKnobs {
    /// The clock for its own motion (frozen at 0 when nothing goes on).
    var t: Double
    var live: Bool
    var melt: CGFloat
    var asleep: CGFloat
    /// Sitting low: asleep, or nodding off.
    var low: CGFloat
    var worry: CGFloat
    var sulk: CGFloat
    var yawn: CGFloat
    var alert: CGFloat
    var joy: CGFloat
    var smile: CGFloat
    var palm: CGFloat
    var morph: CGFloat
    var open: CGFloat
    var lookX: CGFloat
    var lookY: CGFloat
    var walking: Bool
    /// Where it heads while walked: −1 left, 1 right.
    var dir: CGFloat
    /// The tool it has formed out of its goo (none in a meltdown), and how much of it shows (it goes back into the goo
    /// as it transforms).
    var prop: AvatarActivity?
    var propIn: CGFloat
    var target: AvatarCharacter?

    init(_ s: MascotScene) {
        let p = s.pose
        live = s.working || s.attention || s.walking || p.happy > 0.5
        t = live ? s.time : 0
        melt = castClamp(p.collapse)
        asleep = castClamp((p.sleepy - 0.55) / 0.4)
        // Sulking = lids heavy (`sleepy` ~0.3) while turned well away; done-but-worried = lids heavy while looking
        // down; drowsy = heavy lids looking ahead (the lead-in to sleep).
        sulk = castClamp(p.sleepy / 0.3) * castClamp((-p.look.width - 0.4) / 0.35) * (1 - asleep)
        worry = castClamp((p.sleepy - 0.2) / 0.25) * castClamp((p.look.height - 0.15) / 0.3) * (1 - sulk) * (1 - asleep)
        let drowse = castClamp((p.sleepy - 0.3) / 0.6) * (1 - worry) * (1 - sulk)
        low = max(asleep, 0.5 * drowse)
        // Late at night a big yawn (`sleepy` ~0.35, eyes shut): not to be mistaken for worry.
        yawn = castClamp((p.sleepy - 0.2) / 0.1) * (1 - castClamp((p.sleepy - 0.4) / 0.05)) * castClamp((0.35 - p.eyeOpen) / 0.2) * (1 - sulk)
        alert = castClamp(p.alert) * (1 - melt)
        joy = castClamp((p.happy - 0.45) / 0.45) * (1 - melt)
        smile = castClamp(p.happy)
        palm = castClamp(p.facepalm) * (1 - melt)
        morph = castClamp(p.special)
        open = castClamp(p.eyeOpen)
        lookX = castClamp(p.look.width, -1, 1)
        lookY = castClamp(p.look.height, -1, 1)
        walking = s.walking
        dir = p.look.width < 0 ? -1 : 1
        let forms = PokemonDittoFigure.forms
        target = morph > 0.001 && p.form >= 1 && p.form <= forms.count ? forms[p.form - 1] : nil
        prop = s.working && melt < 0.01 ? s.activity : nil
        propIn = 1 - castClamp(morph / 0.22)
    }
}

// MARK: - The goo

private enum DittoInk {
    static let hi = castColor(0xF8EBFC)
    static let light = castColor(0xE6C9F1)
    static let goo = castColor(0xD0A4E0)
    static let shade = castColor(0xB385CC)
    static let deep = castColor(0x8C5DAA)
    static let rim = castColor(0x6E4290)
    static let ink = castColor(0x22102C)
    static let mouth = castColor(0x4C1E4A)
    static let tongue = castColor(0xFF8FB4)
    /// The goo's gradient, lit from the upper left of `box` (figure units): the same for every part, so a nub and the body
    /// it comes out of fuse into one.
    static func fill(_ box: CGRect, _ u: CGFloat) -> RadialGradient {
        RadialGradient(stops: [.init(color: hi, location: 0), .init(color: light, location: 0.16), .init(color: goo, location: 0.45),
                               .init(color: shade, location: 0.78), .init(color: deep, location: 1)],
                       center: UnitPoint(x: (box.minX + 0.36 * box.width) / 16, y: (box.minY + 0.26 * box.height) / 16),
                       startRadius: 0, endRadius: max(box.width, box.height) * 0.92 * u)
    }
}

/// Where the body's outline and anchors are this frame: the rest shape (in −1…1 across, 0…1 up from the floor), stretched,
/// leaned, sagged, jiggled and melted.
private struct DittoRig {
    var cx: CGFloat = 8
    var floor: CGFloat = 14.45
    var halfW: CGFloat = 5.5
    var height: CGFloat = 9.5
    var sx: CGFloat = 1
    var sy: CGFloat = 1
    /// How far the top leans (units, at the very top).
    var lean: CGFloat = 0
    /// The top drooping (worry, sleep): the lumps flatten.
    var sag: CGFloat = 0
    var melt: CGFloat = 0
    /// Its own jiggle (units) and the clock it runs on.
    var jiggle: CGFloat = 0
    var t: Double = 0
    /// Walked: stretching ahead (the front reaching out) or bunching up (the back catching up), and which way.
    var stretch: CGFloat = 0
    var bunch: CGFloat = 0
    var dir: CGFloat = 1

    /// The rest shape: wider at the base (its widest just above the floor), a soft lumpy top a little to the left.
    static let outline: [(CGFloat, CGFloat)] = [
        (0, -0.004), (0.55, 0), (0.93, 0.012), (1.0, 0.1), (0.96, 0.26), (0.88, 0.44), (0.79, 0.62), (0.66, 0.78),
        (0.48, 0.895), (0.26, 0.945), (0.05, 0.93), (-0.16, 0.99), (-0.37, 0.975), (-0.57, 0.86), (-0.74, 0.67),
        (-0.86, 0.47), (-0.95, 0.27), (-1.0, 0.1), (-0.93, 0.012), (-0.55, 0),
    ]

    /// A point of the body, from its rest coordinates (`nx` −1…1 across, `ny` 0…1 up), through every deformation.
    func at(_ nx: CGFloat, _ ny: CGFloat, index: Int = -1) -> CGPoint {
        var x = nx, y = ny
        // The top sags (worry, sleep): the upper half comes down more than the rest, the sides bulge a little.
        y -= sag * 0.16 * y * y
        x *= 1 + sag * 0.06 * (1 - y)
        // Melting: it slumps into a puddle, spreading at the base, a lumpy surface.
        if melt > 0.001 {
            let m = melt
            y *= 1 - 0.82 * m
            x *= 1 + 0.4 * m * (1 - 0.4 * ny)
            if index >= 0, ny > 0.05 { y += 0.035 * m * CGFloat(sin(Double(index) * 2.3)) }
        }
        var px = cx + x * halfW * sx
        var py = floor - y * height * sy
        // Lean: the top goes further than the middle.
        px += lean * y * y
        // Walked: stretching from the back edge, bunching up towards the front one; the leading edge reaches ahead.
        if stretch > 0.001 || bunch > 0.001 {
            let back = cx - dir * halfW * sx, front = cx + dir * halfW * sx
            px = back + (px - back) * (1 + 0.16 * stretch)
            px = front + (px - front) * (1 - 0.12 * bunch)
            py = floor - (floor - py) * (1 - 0.1 * stretch + 0.12 * bunch)
            if nx * dir > 0 { px += dir * 0.55 * stretch * (1 - ny) }
        }
        // The jiggle: every point of the upper body wanders a little on its own phase (the base stays put).
        if jiggle > 0.001, index >= 0 {
            let phase = t * 2 * .pi / 1.0 + Double(index) * 0.9
            px += jiggle * CGFloat(sin(phase)) * y
            py += jiggle * 0.6 * CGFloat(cos(phase)) * y
        }
        return CGPoint(x: px, y: py)
    }

    var points: [CGPoint] { Self.outline.enumerated().map { at($1.0, $1.1, index: $0) } }

    /// The body's bounding box (figure units).
    var box: CGRect {
        let top = at(-0.16, 0.99).y, left = at(-1, 0.1).x, right = at(1, 0.1).x
        return CGRect(x: min(left, right), y: top, width: abs(right - left), height: floor - top)
    }
}

/// A smooth closed curve through `points` (figure units): Catmull-Rom, as cubic Béziers.
private func dittoBlobPath(_ points: [CGPoint], _ u: CGFloat) -> Path {
    var path = Path()
    let n = points.count
    guard n > 2 else { return path }
    func p(_ i: Int) -> CGPoint {
        let q = points[(i % n + n) % n]
        return CGPoint(x: q.x * u, y: q.y * u)
    }
    path.move(to: p(0))
    for i in 0..<n {
        let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
        path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                      control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    path.closeSubpath()
    return path
}

/// A nub arm: a tube of goo from its root on the body to its tip, bending through `bend` (figure units). `pad` flattens
/// the tip into a paw (the facepalm, over its eyes).
private struct DittoArm {
    var root: CGPoint
    var tip: CGPoint
    var bend: CGPoint
    var width: CGFloat = 1.45
    /// In front of the body (holding something, over its eyes): outlined all round, its root melting into the body.
    var front = false
    var pad = CGSize.zero
    var padAngle: Double = 0

    func tube(_ u: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: root.x * u, y: root.y * u))
        path.addQuadCurve(to: CGPoint(x: tip.x * u, y: tip.y * u), control: CGPoint(x: bend.x * u, y: bend.y * u))
        return path
    }

    /// The paw, `grow` units bigger all round (for its outline).
    func paw(_ u: CGFloat, grow: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: (-pad.width / 2 - grow) * u, y: (-pad.height / 2 - grow) * u,
                               width: (pad.width + 2 * grow) * u, height: (pad.height + 2 * grow) * u))
            .applying(CGAffineTransform(rotationAngle: CGFloat(padAngle * .pi / 180)).concatenating(CGAffineTransform(translationX: tip.x * u, y: tip.y * u)))
    }
}

/// The blob itself: body, nubs, sheen, face and whatever it has formed out of its goo.
private struct DittoGoo: View {
    let s: MascotScene
    let k: DittoKnobs

    var body: some View {
        let u = s.unit
        let rig = rig()
        let fill = DittoInk.fill(rig.box, u)
        let shape = dittoBlobPath(rig.points, u)
        let arms = arms(rig)
        let back = arms.filter { !$0.front }, ahead = arms.filter { $0.front }
        let rim = DittoInk.rim
        let splats = splats(u)
        ZStack(alignment: .topLeading) {
            if k.prop == .think { question(u, rig) }
            // The outline is an underlay (body and side nubs stroked fat, then filled on top): one silhouette, no seam
            // where a nub comes out of the body.
            shape.stroke(rim, lineWidth: 1.0 * u)
            ForEach(splats.indices, id: \.self) { i in splats[i].stroke(rim, lineWidth: 0.7 * u) }
            ForEach(back.indices, id: \.self) { i in
                back[i].tube(u).stroke(rim, style: StrokeStyle(lineWidth: (back[i].width + 1.0) * u, lineCap: .round))
            }
            shape.fill(fill)
            ForEach(splats.indices, id: \.self) { i in splats[i].fill(fill) }
            ForEach(back.indices, id: \.self) { i in
                back[i].tube(u).stroke(fill, style: StrokeStyle(lineWidth: back[i].width * u, lineCap: .round))
            }
            sheen(u, rig, shape)
            // Transforming, its face leaves the goo just before the front gets there: the target comes up wearing it
            // (never two faces at once).
            let faceShown = k.target == nil ? 1 : 1 - castClamp((k.morph - 0.42) / 0.08)
            if faceShown > 0.99 {
                face(u, rig)
            } else if faceShown > 0.01 {
                face(u, rig).opacity(Double(faceShown))
            }
            if k.prop != nil, k.prop != .think, k.prop != .delegate { props(u, rig) }
            // Nubs in front (holding a tool, over its eyes): outlined all round, the root melting back into the body
            // (before the paw goes on, which keeps its rim).
            ForEach(ahead.indices, id: \.self) { i in
                let a = ahead[i]
                if a.pad != .zero {
                    SoftEllipse(color: DittoInk.deep, opacity: 0.55).grid(a.tip.x, a.tip.y + 1.0, a.pad.width * 1.1, 1.6, u)
                }
                a.tube(u).stroke(rim, style: StrokeStyle(lineWidth: (a.width + 1.0) * u, lineCap: .round))
                Path(ellipseIn: CGRect(x: (a.root.x - a.width / 2 - 0.6) * u, y: (a.root.y - a.width / 2 - 0.6) * u,
                                       width: (a.width + 1.2) * u, height: (a.width + 1.2) * u))
                    .fill(fill)
                    .clipShape(shape)
                if a.pad != .zero { a.paw(u, grow: 0.5).fill(rim) }
                a.tube(u).stroke(fill, style: StrokeStyle(lineWidth: a.width * u, lineCap: .round))
                if a.pad != .zero {
                    // The paw: lit from above (it's in front), a glossy streak along it.
                    a.paw(u, grow: 0).fill(LinearGradient(colors: [DittoInk.light, DittoInk.goo, DittoInk.shade],
                                                          startPoint: UnitPoint(x: 0.5, y: (a.tip.y - a.pad.height / 2) / 16),
                                                          endPoint: UnitPoint(x: 0.5, y: (a.tip.y + a.pad.height / 2) / 16)))
                    Capsule().fill(DittoInk.hi.opacity(0.8))
                        .frame(width: 0.45 * a.pad.width * u, height: 0.24 * a.pad.height * u)
                        .rotationEffect(.degrees(a.padAngle))
                        .position(x: (a.tip.x - 0.12 * a.pad.width) * u, y: (a.tip.y - 0.25 * a.pad.height - 0.15) * u)
                }
            }
            if k.prop == .delegate { minis(u) }
            if k.worry > 0.3, k.palm < 0.5 { sweat(u, rig) }
        }
    }

    /// Melted right down: drops of goo splashed up on the puddle.
    private func splats(_ u: CGFloat) -> [Path] {
        let splat = castClamp((k.melt - 0.55) / 0.35)
        guard splat > 0.01 else { return [] }
        let drops: [(CGPoint, CGFloat)] = [(CGPoint(x: 3.4, y: 12.55), 0.7), (CGPoint(x: 12.9, y: 12.4), 0.6)]
        return drops.map { c, size in
            let d = size * splat
            return Path(ellipseIn: CGRect(x: (c.x - d / 2) * u, y: (c.y - d / 2) * u, width: d * u, height: d * 0.85 * u))
        }
    }

    // MARK: Rig

    private func rig() -> DittoRig {
        var r = DittoRig()
        let t = k.t
        r.t = t
        r.melt = k.melt
        // Breathing: a slow squish while anything goes on; joy: a bouncy one.
        let breath = k.live ? CGFloat(sin(t * 2 * .pi / 1.1)) : 0
        let bounce = k.joy > 0.01 && k.live ? CGFloat(sin(t * 2 * .pi / 0.55)) : 0
        var sx: CGFloat = 1 + 0.03 * breath - 0.06 * k.joy * bounce
        var sy: CGFloat = 1 - 0.03 * breath + 0.05 * k.joy + 0.07 * k.joy * bounce
        // Needs you: a goo pillar.
        sy += 0.28 * k.alert
        sx -= 0.2 * k.alert
        // Asleep: settled low and wide; done, but…: sagging flatter.
        sy -= 0.19 * k.low + 0.09 * k.worry
        sx += 0.1 * k.low + 0.06 * k.worry
        // Holding a tool up, a little taller; thinking, a little shorter (the "?" above); with two little ones split
        // off, smaller.
        switch k.prop {
        case .read?, .write?, .run?: sy += 0.07 * k.propIn
        case .web?: sy -= 0.06 * k.propIn
        case .think?: sy -= 0.05 * k.propIn
        case .delegate?: sx -= 0.2 * k.propIn; sy -= 0.06 * k.propIn
        case nil: break
        }
        // Transform: it gathers itself (squashed), shoots up, and sinks back down as the target rises out of it (gone
        // under the front before its top could show above the target's: `PokemonDittoFigure`); no target: a squish and
        // back.
        if k.morph > 0.001 {
            if k.target != nil {
                sy *= dittoKeys(k.morph, [(0, 1), (0.13, 0.8), (0.4, 1.24), (0.66, 0.95)])
                sx *= dittoKeys(k.morph, [(0, 1), (0.13, 1.16), (0.4, 0.84), (0.66, 1)])
            } else {
                sy *= dittoKeys(k.morph, [(0, 1), (0.3, 0.8), (0.7, 1.16), (1, 1)])
                sx *= dittoKeys(k.morph, [(0, 1), (0.3, 1.16), (0.7, 0.88), (1, 1)])
            }
        }
        r.sx = sx
        r.sy = sy
        r.sag = max(0.75 * k.worry * (1 - 0.6 * k.palm), 0.7 * k.low)
        // Leaning: away from you when sulking, a little towards where it looks, swaying while it jiggles.
        r.lean = 0.5 * k.sulk + 0.35 * k.lookX * (1 - k.sulk) + (k.live ? 0.35 * CGFloat(sin(t * 2 * .pi / 1.4 - 0.8)) : 0)
        r.jiggle = k.live ? 0.16 * (1 - k.melt) : 0
        if k.walking {
            let phase = sin(t * 2 * .pi / 0.6)
            r.dir = k.dir
            r.stretch = CGFloat(max(0, phase))
            r.bunch = CGFloat(max(0, -phase))
            r.lean += k.dir * (0.6 * r.stretch - 0.2 * r.bunch)
        }
        return r
    }

    // MARK: Arms

    private func arms(_ r: DittoRig) -> [DittoArm] {
        let t = k.t
        // Melting: the nubs sink back into the goo.
        let shrink = 1 - castClamp(k.melt / 0.35)
        guard shrink > 0.01 else { return [] }
        var list: [DittoArm] = []
        for side in [-1, 1] as [CGFloat] {
            let root = r.at(side * 0.86, 0.45)
            // Rest: two little nubs, the left one perked up a bit.
            var tip = CGPoint(x: root.x + side * 1.3, y: root.y + (side < 0 ? -0.65 : 0.05))
            // Done: both up, waving in turn.
            let wave = k.live ? CGFloat(sin(t * 2 * .pi / 0.5 + (side < 0 ? 0 : .pi))) : 0
            tip = dittoMix(tip, CGPoint(x: root.x + side * (1.1 + 0.35 * wave), y: root.y - 2.7), k.joy)
            // Needs you: the right nub up high, waving at you; the left one on its hip.
            if side > 0 {
                let hail = k.live ? CGFloat(sin(t * 2 * .pi / 0.45)) : 0.4
                tip = dittoMix(tip, CGPoint(x: root.x + 1.4 + 0.75 * hail, y: root.y - 3.7), k.alert)
            } else {
                tip = dittoMix(tip, CGPoint(x: root.x - 0.9, y: root.y + 0.7), k.alert)
            }
            // Droopy (worry, asleep, sulking): hanging down.
            tip = dittoMix(tip, CGPoint(x: root.x + side * 0.8, y: root.y + 1.0), max(k.worry, k.low, k.sulk))
            // Walked: swinging with the stride.
            if k.walking { tip.y += 0.35 * CGFloat(sin(t * 2 * .pi / 0.6 + (side < 0 ? 0 : .pi))) }
            var arm = DittoArm(root: root, tip: tip, bend: CGPoint(x: (root.x + tip.x) / 2, y: (root.y + tip.y) / 2 - 0.2))
            // Using its tool: round the sides to hold it in front, tapping at the laptop's deck or the terminal, out
            // wide balancing the globe, a nub curled up under its chin while it thinks, presenting the little ones.
            if let grip = grip(side, t, r), k.palm < 0.01 {
                arm.tip = dittoMix(tip, grip, k.propIn)
                let bend = k.prop == .think ? CGPoint(x: root.x + 1.1, y: grip.y + 0.9)
                    : CGPoint(x: root.x + side * 0.7, y: (root.y + arm.tip.y) / 2 + 0.3)
                arm.bend = dittoMix(arm.bend, bend, k.propIn)
                arm.front = k.propIn > 0.5 && k.prop != .web && k.prop != .delegate
                arm.width = 1.3
            }
            // Facepalm: the right nub goes up from its shoulder and over, elbow out past its side, and slaps a paw over
            // its right eye (the other one screwed shut: `DittoFace.squeeze`).
            if side > 0, k.palm > 0.01 {
                let c = faceCenter(r), shoulder = r.at(0.8, 0.6)
                arm.root = dittoMix(root, shoulder, k.palm)
                arm.tip = dittoMix(tip, CGPoint(x: c.x + 1.38, y: c.y - 0.1), k.palm)
                arm.bend = dittoMix(arm.bend, CGPoint(x: shoulder.x + 1.6, y: shoulder.y - 3.4), k.palm)
                arm.pad = CGSize(width: dittoMix(1.4, 2.75, k.palm), height: dittoMix(1.4, 2.25, k.palm))
                arm.padAngle = -28 * Double(k.palm)
                arm.front = true
            }
            if shrink < 1 {
                arm.tip = dittoMix(arm.root, arm.tip, shrink)
                arm.bend = dittoMix(arm.root, arm.bend, shrink)
                arm.width *= 0.5 + 0.5 * shrink
                arm.pad = CGSize(width: arm.pad.width * shrink, height: arm.pad.height * shrink)
            }
            list.append(arm)
        }
        return list
    }

    /// Where a nub holds the tool it's using (nil: it's free).
    private func grip(_ side: CGFloat, _ t: Double, _ r: DittoRig) -> CGPoint? {
        guard let prop = k.prop else { return nil }
        let tap = k.live ? CGFloat(max(0, sin(t * 2 * .pi / 0.36 + (side < 0 ? 0 : .pi)))) : 0
        switch prop {
        case .read: return CGPoint(x: 8 + side * 3.5, y: 12.9)
        case .write: return CGPoint(x: 8 + side * 3.85, y: 13.2 - 0.45 * tap)
        case .run: return CGPoint(x: 8 + side * 3.95, y: 12.9 - 0.4 * tap)
        case .web: return CGPoint(x: 8 + side * 6.0, y: 8.4 + 0.5 * side * CGFloat(sin(t * 2 * .pi / 1.0))) // balancing, see-saw
        case .think:
            guard side < 0 else { return nil }
            let c = faceCenter(r)
            return CGPoint(x: c.x - 1.05, y: c.y + 2.45)
        case .delegate: return CGPoint(x: 8 + side * 4.4, y: 10.4)
        }
    }

    // MARK: Face

    /// Between its eyes.
    private func faceCenter(_ r: DittoRig) -> CGPoint {
        var c = r.at(0, 0.6)
        // Looking: the face slides round the goo; turned away (sulking) to its left; down at what it holds.
        c.x += 1.15 * k.lookX - 1.3 * k.sulk
        c.y += 0.7 * k.lookY
        if let prop = k.prop, k.palm < 0.01 {
            switch prop {
            case .read, .write, .run: c.y += 0.3 * k.propIn
            case .web: c.y -= 0.4 * k.propIn
            default: break
            }
        }
        if k.melt > 0.001 {
            // Floating on the puddle: down to its surface.
            c = dittoMix(c, CGPoint(x: 8 - 0.4 * k.melt, y: 13.2), castClamp((k.melt - 0.1) / 0.8))
        }
        return c
    }

    private func face(_ u: CGFloat, _ r: DittoRig) -> some View {
        let c = faceCenter(r)
        let m = k.melt
        let thinking: CGFloat = k.prop == .think ? k.propIn : 0
        // Eyes: wide set, closer as it turns away; further apart as they float on the puddle.
        let spread: CGFloat = 3.7 * (1 - 0.3 * k.sulk) * (1 + 0.15 * m)
        // The mouth: a gentle smile at rest, open wide with joy, a frown when it went badly (pushed aside, out from under
        // the paw, in a facepalm), flat when sulking, a little "o" when it calls you or yawns, pursed to one side in
        // thought, wobbly as it melts.
        var curve: CGFloat = 0.5 + 0.3 * k.smile
        curve = dittoMix(curve, -0.75, max(k.worry, k.palm))
        curve = dittoMix(curve, 0.05, k.sulk)
        curve = dittoMix(curve, 0.1, thinking)
        curve = dittoMix(curve, -0.2, m)
        let width: CGFloat = 2.5 * (1 - 0.35 * k.sulk) * (1 - 0.3 * m) * (1 - 0.3 * thinking)
        let closed = max(k.asleep, k.yawn, 1 - castClamp((k.open - 0.12) / 0.25))
        let drowsy = 0.6 * castClamp((k.low - 0.2) / 0.5) * (1 - k.asleep)
        let size = (1 + 0.15 * k.alert) * (1 - 0.15 * m)
        let gap = (1.45 - 0.5 * m + 0.15 * k.palm) * (1 - 0.15 * m)
        return DittoFace(u: u, eyes: c, spread: spread, dot: CGSize(width: 0.98 * size, height: 1.12 * size * (1 - 0.3 * m)),
                         mouth: CGPoint(x: c.x + 0.75 * thinking - 0.85 * k.palm, y: c.y + gap), width: width, line: 0.52 * (1 - 0.15 * m),
                         closed: closed, lid: max(k.sulk, drowsy, 0.9 * (1 - k.open)), happy: k.joy, squeeze: k.palm, curve: curve,
                         gape: k.joy, round: max(0.85 * k.alert, k.yawn))
    }

    // MARK: Sheen

    private func sheen(_ u: CGFloat, _ r: DittoRig, _ shape: Path) -> some View {
        let box = r.box
        let glint = r.at(-0.5, 0.78)
        let dot = r.at(-0.27, 0.885)
        let fade = 1 - 0.45 * k.melt
        return ZStack(alignment: .topLeading) {
            // Shade along the bottom, where the goo is thickest.
            Rectangle()
                .fill(LinearGradient(colors: [DittoInk.deep.opacity(0), DittoInk.deep.opacity(0.4)],
                                     startPoint: UnitPoint(x: 0.5, y: (box.midY + 1) / 16), endPoint: UnitPoint(x: 0.5, y: r.floor / 16)))
                .clipShape(shape)
            // A soft sheen on the upper left, and a crisp glossy streak with a dot of light: wet goo.
            SoftEllipse(color: .white, opacity: 0.32 * Double(fade))
                .grid(box.minX + 0.36 * box.width, box.minY + 0.3 * box.height, 0.42 * box.width, 0.3 * box.height, u)
            Ellipse().fill(DittoInk.hi.opacity(0.85 * Double(fade)))
                .rotationEffect(.degrees(-38))
                .grid(glint.x, glint.y, 2.3 * (1 - 0.3 * k.melt), 0.95 * (1 - 0.4 * k.melt), u)
            Circle().fill(DittoInk.hi.opacity(0.85 * Double(fade))).grid(dot.x, dot.y, 0.62, 0.62, u)
        }
    }

    /// A bead of sweat by its top (done, but…).
    private func sweat(_ u: CGFloat, _ r: DittoRig) -> some View {
        let at = r.at(0.62, 0.86)
        return DittoDrop()
            .fill(LinearGradient(colors: [castColor(0xD7F1FF), castColor(0x5AB4EE)], startPoint: .top, endPoint: .bottom))
            .overlay(DittoDrop().stroke(castColor(0x2F78B8, 0.6), lineWidth: 0.4 * u))
            .grid(at.x + 0.9, at.y - 0.2, 1.1, 1.6, u)
            .opacity(Double(castClamp((k.worry - 0.3) / 0.4)))
    }

    // MARK: Tools

    @ViewBuilder
    private func props(_ u: CGFloat, _ r: DittoRig) -> some View {
        let t = k.t
        Group {
            switch k.prop {
            case .read?: DittoBook(u: u, t: t, live: k.live)
            case .write?: DittoLaptop(u: u)
            case .run?: DittoTerminal(u: u, t: t, live: k.live)
            case .web?:
                // Sitting on its head, a little right of the top: it rides the breath and the sway.
                let seat = r.at(0.06, 0.94)
                DittoGlobe(u: u, t: t, center: CGPoint(x: seat.x + 0.25, y: seat.y - DittoGlobe.size / 2 - 0.15))
            default: EmptyView()
            }
        }
        .opacity(Double(k.propIn))
    }

    /// Thinking: a "?" of goo floating up off its head, swaying.
    private func question(_ u: CGFloat, _ r: DittoRig) -> some View {
        let dot = CGPoint(x: 12.3, y: r.at(0.6, 0.8).y - 0.7)
        let sway = k.live ? 8 * sin(k.t * 2 * .pi / 1.6) : 0
        let fill = DittoInk.fill(r.box, u)
        let mark = DittoQuestion(dot: dot, unit: u)
        let ball = Path(ellipseIn: CGRect(x: (dot.x - 0.62) * u, y: (dot.y - 0.62) * u, width: 1.24 * u, height: 1.24 * u))
        return ZStack(alignment: .topLeading) {
            mark.stroke(DittoInk.rim, style: StrokeStyle(lineWidth: 1.95 * u, lineCap: .round, lineJoin: .round))
            ball.stroke(DittoInk.rim, lineWidth: 1.0 * u)
            mark.stroke(fill, style: StrokeStyle(lineWidth: 0.95 * u, lineCap: .round, lineJoin: .round))
            ball.fill(fill)
        }
        .rotationEffect(.degrees(sway), anchor: UnitPoint(x: dot.x / 16, y: dot.y / 16))
        .scaleEffect(k.propIn, anchor: UnitPoint(x: dot.x / 16, y: dot.y / 16))
    }

    /// Sub-agents: two little Dittos split off, bouncing in turn either side of it.
    private func minis(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                let phase = k.t * 2 * .pi / 0.7 + (side < 0 ? 0 : .pi)
                let hop = k.live ? CGFloat(max(0, sin(phase))) : 0
                DittoMini(u: u, x: 8 + side * 5.55, hop: 1.1 * hop, squash: k.live ? 0.12 * CGFloat(min(0, sin(phase))) : 0, look: -side * 0.35)
            }
        }
        .opacity(Double(k.propIn))
    }
}

// MARK: - Face

/// Ditto's face: two dot eyes set wide and a thin smile — the same on the blob and on whatever it turns into. All in
/// figure units: between the eyes, eye to eye, a dot's size, the mouth's middle and width, the line it's drawn with.
private struct DittoFace: View {
    let u: CGFloat
    let eyes: CGPoint
    let spread: CGFloat
    let dot: CGSize
    let mouth: CGPoint
    let width: CGFloat
    let line: CGFloat
    /// Shut (asleep, yawning, a blink): the dots become little arcs.
    var closed: CGFloat = 0
    /// Heavy lids: the dots lose their tops.
    var lid: CGFloat = 0
    /// Joy: happy arcs for eyes (and `gape`, a wide open grin).
    var happy: CGFloat = 0
    /// Screwed shut ("> <"): the facepalm.
    var squeeze: CGFloat = 0
    /// The thin mouth: 1 a smile, 0 flat, −1 a frown.
    var curve: CGFloat = 0.6
    var gape: CGFloat = 0
    /// A little round "o" (calling you, a yawn).
    var round: CGFloat = 0
    var ink = DittoInk.ink
    var mouthInk = DittoInk.ink
    /// A rim round every mark, where the face sits on busy ground; a glow behind it, where the face is lit.
    var halo: Color? = nil
    var glow: Color? = nil

    var body: some View {
        // The face's own scale (1 on the blob): sizes the grin and the "o".
        let k = dot.width / 0.98
        ZStack(alignment: .topLeading) {
            if let glow {
                ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                    SoftEllipse(color: glow, opacity: 0.75).grid(eyes.x + side * spread / 2, eyes.y, dot.width * 3, dot.height * 2.6, u)
                }
                SoftEllipse(color: glow, opacity: 0.6).grid(mouth.x, mouth.y, width + 1.4 * k, 1.8 * k, u)
            }
            if let halo { marks(k, halo, grow: 0.24 * k) }
            marks(k, nil, grow: 0)
        }
    }

    /// The eyes and the mouth, in `paint` and bigger by `grow` all round (the halo), else in their own inks.
    private func marks(_ k: CGFloat, _ paint: Color?, grow: CGFloat) -> some View {
        let eyeInk = paint ?? ink, lipInk = paint ?? mouthInk
        let w = dot.width + 2 * grow, h = dot.height + 2 * grow
        return ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                let x = eyes.x + side * spread / 2
                if squeeze > 0.5 {
                    DittoChevron().stroke(eyeInk, style: StrokeStyle(lineWidth: (line + 2 * grow) * u, lineCap: .round, lineJoin: .round))
                        .scaleEffect(x: -side, y: 1)
                        .grid(x, eyes.y, 0.8 * k, 1.0 * k, u)
                } else if happy > 0.55 && closed < 0.5 {
                    DittoArc(up: true).stroke(eyeInk, style: StrokeStyle(lineWidth: (line * 1.05 + 2 * grow) * u, lineCap: .round))
                        .grid(x, eyes.y, 1.38 * k, 0.8 * k, u)
                } else if closed > 0.5 {
                    DittoArc(up: false).stroke(eyeInk, style: StrokeStyle(lineWidth: (line + 2 * grow) * u, lineCap: .round))
                        .grid(x, eyes.y + 0.15 * k, 1.3 * k, 0.6 * k, u)
                } else {
                    let shown = max(0.15, 1 - 0.5 * lid)
                    Ellipse().fill(eyeInk)
                        .frame(width: w * u, height: h * u)
                        .mask(alignment: .bottom) { Rectangle().frame(width: w * u, height: (h * shown + grow) * u) }
                        .frame(width: w * u, height: h * u)
                        .position(x: x * u, y: eyes.y * u)
                }
            }
            if gape > 0.3 {
                // Joy: a wide open grin, a little tongue.
                if paint != nil {
                    DittoGrin().fill(lipInk).grid(mouth.x, mouth.y + 0.45 * k * gape, width + 0.3 * k + 2 * grow, 1.5 * k * gape + 2 * grow, u)
                } else {
                    DittoGrin()
                        .fill(DittoInk.mouth)
                        .overlay(alignment: .bottom) {
                            Ellipse().fill(DittoInk.tongue).frame(width: 1.2 * k * u, height: 0.7 * k * u).offset(y: 0.12 * k * u)
                        }
                        .clipShape(DittoGrin())
                        .overlay(DittoGrin().stroke(lipInk, lineWidth: 0.35 * k * u))
                        .grid(mouth.x, mouth.y + 0.45 * k * gape, width + 0.3 * k, 1.5 * k * gape, u)
                }
            } else if round > 0.3 {
                Ellipse().fill(paint ?? DittoInk.mouth)
                    .overlay(Ellipse().stroke(lipInk, lineWidth: 0.3 * k * u))
                    .grid(mouth.x, mouth.y + 0.2 * k, (0.75 + 0.4 * round) * k + 2 * grow, (0.8 + 0.6 * round) * k + 2 * grow, u)
            } else {
                DittoMouthLine(curve: curve).stroke(lipInk, style: StrokeStyle(lineWidth: (line + 2 * grow) * u, lineCap: .round))
                    .grid(mouth.x, mouth.y, width, 0.9 * k, u)
            }
        }
    }
}

/// An arc across its frame: bulging up (a happy eye), or down (a shut one).
private struct DittoArc: Shape {
    var up: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y0 = up ? rect.maxY : rect.minY, y1 = up ? rect.minY - rect.height * 0.9 : rect.maxY + rect.height * 0.9
        path.move(to: CGPoint(x: rect.minX, y: y0))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: y0), control: CGPoint(x: rect.midX, y: y1))
        return path
    }
}

/// The thin mouth: `curve` 1 a smile, 0 flat, −1 a frown (ends curling a little the other way, like the original).
private struct DittoMouthLine: Shape {
    var curve: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midY, dip = rect.height * 0.55 * curve
        path.move(to: CGPoint(x: rect.minX, y: mid - dip * 0.35))
        path.addCurve(to: CGPoint(x: rect.maxX, y: mid - dip * 0.35),
                      control1: CGPoint(x: rect.minX + rect.width * 0.3, y: mid + dip),
                      control2: CGPoint(x: rect.maxX - rect.width * 0.3, y: mid + dip))
        return path
    }
}

/// The open grin: flat-ish on top, round below.
private struct DittoGrin: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.25))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY), control1: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 1.05),
                      control2: CGPoint(x: rect.minX, y: rect.minY + rect.height * 1.05))
        path.closeSubpath()
        return path
    }
}

/// A drop, point up.
private struct DittoDrop: Shape {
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

/// A "?" above its `dot` (figure units): the stem, and the hook curling over the top.
private struct DittoQuestion: Shape {
    var dot: CGPoint
    var unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (dot.x + x) * u, y: (dot.y + y) * u) }
        var path = Path()
        path.move(to: p(-1.0, -3.3))
        path.addCurve(to: p(0.95, -3.45), control1: p(-0.85, -4.55), control2: p(0.85, -4.6))
        path.addCurve(to: p(0, -1.85), control1: p(1.05, -2.55), control2: p(0, -2.6))
        path.addLine(to: p(0, -1.55))
        return path
    }
}

// MARK: - Tools out of goo

/// An open book of goo: a violet cover, pale pages with lines of text, a page turning now and then.
private struct DittoBook: View {
    let u: CGFloat
    let t: Double
    let live: Bool

    var body: some View {
        let flip = live ? CGFloat((t / 1.6).truncatingRemainder(dividingBy: 1)) : 0
        let turning = castClamp((flip - 0.55) / 0.35)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xB27ACB), castColor(0x7A4A9A)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous).strokeBorder(DittoInk.rim, lineWidth: 0.5 * u))
                .grid(8, 12.65, 7.2, 3.7, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                DittoPage(u: u, side: side).grid(8 + side * 1.6, 12.5, 3.1, 3.2, u)
            }
            if turning > 0.001, turning < 0.999 {
                DittoPage(u: u, side: 1)
                    .frame(width: 3.1 * u, height: 3.2 * u)
                    .scaleEffect(x: 1 - 2 * turning, y: 1, anchor: .leading)
                    .position(x: 9.6 * u, y: 12.5 * u)
            }
            Capsule().fill(castColor(0x6A4282, 0.55)).grid(8, 12.5, 0.45, 3.0, u)
        }
    }
}

private struct DittoPage: View {
    let u: CGFloat
    let side: CGFloat

    var body: some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: side < 0 ? 0.5 * u : 0.1 * u, bottomLeadingRadius: side < 0 ? 0.3 * u : 0.1 * u,
                                   bottomTrailingRadius: side > 0 ? 0.3 * u : 0.1 * u, topTrailingRadius: side > 0 ? 0.5 * u : 0.1 * u,
                                   style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xFFF7FF), castColor(0xEAD6F2)], startPoint: side < 0 ? .leading : .trailing, endPoint: side < 0 ? .trailing : .leading))
            VStack(alignment: .leading, spacing: 0.32 * u) {
                ForEach(0..<3, id: \.self) { line in
                    Capsule().fill(castColor(0x6A4A80, 0.85)).frame(width: (line < 2 ? 1.9 : 1.3) * u, height: 0.45 * u)
                }
            }
            .frame(width: 1.9 * u, alignment: .leading)
        }
    }
}

/// A laptop of goo, its lid's back towards us (a glossy blob for a logo), on a dark deck.
private struct DittoLaptop: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x5A3E6E), castColor(0x2A1D36)], startPoint: .top, endPoint: .bottom))
                .grid(8, 13.85, 8.0, 0.9, u)
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xE8CDF2), castColor(0xB487CC)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous).strokeBorder(DittoInk.rim, lineWidth: 0.5 * u))
                .grid(8, 12.0, 6.6, 3.1, u)
            Circle().fill(RadialGradient(colors: [.white, castColor(0xF4E2FA)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.8 * u))
                .grid(8, 11.9, 1.3, 1.3, u)
        }
    }
}

/// A terminal window: a frame of goo (three dots on its bar), a dark screen, a prompt and lines scrolling up.
private struct DittoTerminal: View {
    let u: CGFloat
    let t: Double
    let live: Bool

    var body: some View {
        let tick = live ? Int(t * 3.5) : 2
        let widths: [CGFloat] = [3.6, 2.2, 4.4, 1.6, 3.0, 2.6]
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xE2C2EE), castColor(0xB384CB)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous).strokeBorder(DittoInk.rim, lineWidth: 0.5 * u))
                .grid(8, 12.6, 7.4, 3.7, u)
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(castColor(0x7A4A9A)).grid(5.2 + CGFloat(i) * 0.75, 11.3, 0.5, 0.5, u)
            }
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x24182E), castColor(0x140C1C)], startPoint: .top, endPoint: .bottom))
                .grid(8, 13.05, 6.5, 2.4, u)
            ForEach(0..<2, id: \.self) { row in
                let w = widths[(tick + row) % widths.count]
                Capsule().fill(castColor(0xF2CCFF, 0.9)).grid(5.4 + w / 2, 12.35 + CGFloat(row) * 0.7, w, 0.45, u)
            }
            // The prompt and its blinking cursor.
            DittoChevron().stroke(castColor(0x8EF0B8), style: StrokeStyle(lineWidth: 0.48 * u, lineCap: .round, lineJoin: .round))
                .grid(5.5, 13.75, 0.55, 0.7, u)
            if !live || Int(t * 4) % 2 == 0 {
                RoundedRectangle(cornerRadius: 0.1 * u).fill(castColor(0x8EF0B8)).grid(6.6, 13.8, 0.75, 0.45, u)
            }
        }
    }
}

private struct DittoChevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

/// A globe of goo balanced on its head, spinning: pale seas, violet land drifting round, a meridian turning.
private struct DittoGlobe: View {
    let u: CGFloat
    let t: Double
    let center: CGPoint

    static let size: CGFloat = 4.4

    var body: some View {
        let spin = CGFloat((t / 2.0).truncatingRemainder(dividingBy: 1))
        let cx = center.x, cy = center.y, d = Self.size
        ZStack(alignment: .topLeading) {
            Circle().fill(DittoInk.rim).grid(cx, cy, d + 0.9, d + 0.9, u)
            ZStack(alignment: .topLeading) {
                Circle().fill(RadialGradient(colors: [castColor(0xFBF1FD), castColor(0xE2C4EE), castColor(0xB78ACF)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.62 * u))
                    .grid(cx, cy, d, d, u)
                // Land, drifting round: three continents a third of a turn apart, wrapping round the back (squeezed
                // as they near the edge).
                ForEach(0..<3, id: \.self) { i in
                    let phase = (spin + 0.3 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                    let x = cx - d * 0.62 + d * 1.24 * phase
                    let edge = 1 - 0.55 * abs(2 * phase - 1)
                    DittoLand(tall: i != 1)
                        .fill(LinearGradient(colors: [castColor(0x9C64BE), castColor(0x6A3A8A)], startPoint: .top, endPoint: .bottom))
                        .grid(x, cy + [-0.55, 0.85, -0.1][i], [1.8, 1.5, 1.3][i] * edge, [2.4, 1.5, 2.0][i], u)
                }
                // A meridian turning.
                Ellipse().stroke(castColor(0x6E4290, 0.5), lineWidth: 0.5 * u)
                    .grid(cx, cy, d * (0.25 + 0.65 * abs(cos(.pi * spin))), d, u)
            }
            .mask(Circle().grid(cx, cy, d, d, u))
            Ellipse().fill(.white.opacity(0.85)).rotationEffect(.degrees(-35)).grid(cx - 1.0, cy - 1.15, 1.3, 0.6, u)
        }
    }
}

/// A blob of land on the globe.
private struct DittoLand: Shape {
    var tall: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.move(to: pt(0.3, 0))
        path.addCurve(to: pt(1, 0.35), control1: pt(0.65, -0.05), control2: pt(1.05, 0.1))
        path.addCurve(to: pt(tall ? 0.45 : 0.6, 1), control1: pt(0.95, 0.65), control2: pt(tall ? 0.7 : 0.9, 0.95))
        path.addCurve(to: pt(0.05, 0.45), control1: pt(0.2, 1.02), control2: pt(-0.05, 0.75))
        path.addCurve(to: pt(0.3, 0), control1: pt(0.1, 0.2), control2: pt(0.1, 0.02))
        path.closeSubpath()
        return path
    }
}

/// A little Ditto (sub-agents): the same goo, dots and smile, a third of the size, bouncing.
private struct DittoMini: View {
    let u: CGFloat
    let x: CGFloat
    let hop: CGFloat
    let squash: CGFloat
    let look: CGFloat

    var body: some View {
        var r = DittoRig()
        r.cx = x
        r.halfW = 2.1 * (1 - squash)
        r.height = 3.5 * (1 + squash)
        r.floor = 14.45 - hop
        let shape = dittoBlobPath(r.points, u)
        let box = r.box
        return ZStack(alignment: .topLeading) {
            shape.stroke(DittoInk.rim, lineWidth: 0.8 * u)
            shape.fill(DittoInk.fill(box, u))
            Ellipse().fill(DittoInk.hi.opacity(0.85)).rotationEffect(.degrees(-38)).grid(box.minX + 0.3 * box.width, box.minY + 0.32 * box.height, 1.0, 0.5, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                Ellipse().fill(DittoInk.ink).grid(x + look + side * 0.75, r.floor - 0.6 * r.height, 0.55, 0.62, u)
            }
            DittoMouthLine(curve: 0.6).stroke(DittoInk.ink, style: StrokeStyle(lineWidth: 0.46 * u, lineCap: .round))
                .grid(x + look, r.floor - 0.38 * r.height, 1.0, 0.45, u)
        }
    }
}

// MARK: - Transform

/// What the goo turns into: `target`, pink at first and its own colours by the end, settling with a little jelly
/// bounce (still bouncing as long as it's overjoyed: a transform in the celebration), and wearing Ditto's face all along.
private struct DittoTransform: View {
    let s: MascotScene
    let k: DittoKnobs
    let target: AvatarCharacter

    var body: some View {
        let u = s.unit, sp = k.morph
        let pink = 1 - dittoKeys(sp, [(0.45, 0), (0.97, 1)])
        let bounce = k.live && k.joy > 0.01 ? CGFloat(sin(k.t * 2 * .pi / 0.55)) : 0
        let jelly = dittoKeys(sp, [(0.3, -0.08), (0.75, 0.05), (1, 0)]) + 0.04 * k.joy * bounce
        let look = DittoDisguise.of(target)
        let figure = ZStack(alignment: .topLeading) {
            CastFigure(character: target, scene: MascotScene.still(look.pose, unit: u))
            ForEach(look.patches.indices, id: \.self) { i in look.patches[i].view(u) }
            ForEach(look.faces.indices, id: \.self) { i in look.faces[i].view(u, k) }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
        Group {
            if pink > 0.001 {
                figure.colorMultiply(Color(red: dittoMix(1, 0.9, pink), green: dittoMix(1, 0.62, pink), blue: dittoMix(1, 0.94, pink)))
            } else {
                figure
            }
        }
        .scaleEffect(x: 1 - 0.6 * jelly, y: 1 + jelly, anchor: UnitPoint(x: 0.5, y: 14.5 / 16))
    }
}

/// How Ditto wears another cast member: the pose to draw it in, patches over its eyes (and mouth) in its own surface
/// colours, and where Ditto's face goes. Clawd and Clippy are drawn as they stand (their views take no pose).
private struct DittoDisguise {
    var pose = MascotPose()
    var patches: [DittoPatch] = []
    var faces: [DittoFaceSpot] = []

    static func of(_ character: AvatarCharacter) -> DittoDisguise {
        var d = DittoDisguise()
        switch character {
        case .clawd:
            // His tall eyes, covered in his coral (the gradient of his body).
            let coral = DittoPaint.linear([0xF6A98A, 0xD97757, 0xC36144], from: (8, 3.7), to: (8, 12.9))
            d.patches = [.box(6.15, 8.0, 1.9, 3.1, corner: 0.8, coral), .box(9.85, 8.0, 1.9, 3.1, corner: 0.8, coral)]
            d.faces = [DittoFaceSpot(8, 8.1, spread: 3.7, dot: 1.0, mouth: 9.7, width: 2.4)]
        case .clippy:
            // The googly eyes keep their whites, Ditto's dots for pupils; the smile under them, rimmed (it crosses his
            // wire).
            d.patches = [.oval(6.7, 5.1, 2.1, 2.6, .flat(0xFFFFFF)), .oval(9.6, 5.1, 2.1, 2.6, .flat(0xFFFFFF))]
            d.faces = [DittoFaceSpot(8.15, 5.15, spread: 2.9, dot: 0.78, mouth: 7.25, width: 1.8, halo: 0xD5DAE0)]
        case .hal:
            // Powered down (no iris), Ditto's face glowing in his red-amber light instead.
            d.pose.collapse = 1
            d.patches = [.glow(8, 8, 10.4, 10.4, 0xFF2A12, 0.45)]
            d.faces = [DittoFaceSpot(8, 7.5, spread: 3.6, dot: 1.15, mouth: 9.3, width: 2.6, ink: 0xFFC24A, glow: 0xFF3A12)]
        case .wallE:
            // His lenses shut to slits (covered): a dot in each binocular, the smile under them.
            d.pose.eyeOpen = 0.06
            let steel = DittoPaint.linear([0xB9BEC4, 0x6E747B], from: (8, 2.55), to: (8, 5.25))
            d.patches = [.oval(6.15, 3.9, 2.3, 0.8, steel), .oval(9.85, 3.9, 2.3, 0.8, steel)]
            d.faces = [DittoFaceSpot(8, 3.8, spread: 3.7, dot: 0.95, mouth: 5.0, width: 1.9, halo: 0x8A9096)]
        case .r2d2:
            // His eye and the panel under it, covered in dome silver.
            let dome = DittoPaint.linear([0xF2F4F7, 0xB7BEC7, 0x7F8893], from: (4.2, 2.75), to: (11.8, 6.65))
            d.patches = [.oval(8, 4.0, 1.8, 1.8, dome), .box(8, 4.9, 1.6, 1.25, corner: 0.25, dome)]
            d.faces = [DittoFaceSpot(8, 4.15, spread: 2.5, dot: 0.75, mouth: 5.2, width: 1.6)]
        case .pacMan:
            // His eye covered; Ditto's face on his front, his mouth still open.
            d.patches = [.oval(8.4, 5.9, 1.5, 1.5, .radial([0xFFF27A, 0xFFD21F, 0xE0A800], center: (6.88, 5.29), radius: 6))]
            d.faces = [DittoFaceSpot(7.4, 6.6, spread: 2.7, dot: 1.0, mouth: 7.95, width: 1.9)]
        case .marvin:
            // His heavy-lidded eyes, covered in the grey of his head (lit from the upper left, like it).
            let head = DittoPaint.radial([0xFFFFFF, 0xD3D7DD, 0x8E959E], center: (6.74, 4.32), radius: 4.6)
            d.patches = [.oval(6.65, 6.9, 2.8, 2.1, head, angle: -16), .oval(9.35, 6.9, 2.8, 2.1, head, angle: 16)]
            d.faces = [DittoFaceSpot(8, 6.95, spread: 2.7, dot: 0.85, mouth: 8.2, width: 2.0)]
        case .soot:
            // Every sprite in the huddle wears the face, in white.
            for (x, y, size) in [(8.4, 10.2, 6.4), (4.2, 11.4, 5.4), (12.3, 11.6, 5.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let ey = y - 0.04 * size
                d.patches += [.oval(x - 0.2 * size, ey, 0.34 * size, 0.34 * size, .flat(0x141414)),
                              .oval(x + 0.2 * size, ey, 0.34 * size, 0.34 * size, .flat(0x141414))]
                d.faces.append(DittoFaceSpot(x, ey, spread: 0.4 * size, dot: 0.11 * size, mouth: ey + 0.16 * size, width: 0.27 * size,
                                             ink: 0xF4F4F4))
            }
        case .bender:
            // The whites of his eyes go visor-dark (Ditto's dots, white, in the visor); the teeth go metal (the smile,
            // cigar and all).
            let visor = DittoPaint.linear([0x313840, 0x0C0F12], from: (8, 4.44), to: (8, 6.32))
            let metal = DittoPaint.stops([(0x8696A5, 0), (0xC6D1DB, 0.22), (0xE8EEF3, 0.38), (0xA4B2BF, 0.7), (0x5F6D7B, 1)], from: (5.9, 6), to: (10.1, 6))
            d.patches = [.box(6.95, 5.38, 2.05, 1.55, corner: 0.5, visor), .box(9.05, 5.38, 2.05, 1.55, corner: 0.5, visor),
                         .box(8, 7.2, 3.3, 1.1, corner: 0.35, metal)]
            d.faces = [DittoFaceSpot(8, 5.38, spread: 2.1, dot: 0.68, mouth: 7.15, width: 1.9, ink: 0xFCF9EE, mouthInk: 0x272C32)]
        case .c3po:
            // His mask, eyes and mouth slot plated over in gold; Ditto's face in dark bronze.
            d.patches = [.box(8, 4.05, 2.95, 2.5, corner: 0.7, .linear([0xFFE9A8, 0xF2C24E, 0xC48A22, 0x8E5E14], from: (6.1, 1.2), to: (9.9, 5.3)))]
            d.faces = [DittoFaceSpot(8, 3.75, spread: 1.75, dot: 0.58, mouth: 4.75, width: 1.25, ink: 0x3A2607)]
        case .johnny5:
            // The lenses covered in housing metal: a dot in each housing, the smile under them.
            d.patches = [.oval(6.15, 3.3, 2.3, 2.3, .linear([0xE3EAF0, 0xA5B2BF, 0x6A7683], from: (4.625, 1.775), to: (7.675, 4.825))),
                         .oval(9.85, 3.3, 2.3, 2.3, .linear([0xE3EAF0, 0xA5B2BF, 0x6A7683], from: (8.325, 1.775), to: (11.375, 4.825)))]
            d.faces = [DittoFaceSpot(8, 3.35, spread: 3.7, dot: 0.95, mouth: 4.65, width: 2.0, halo: 0x8E9BA8)]
        case .claptrap:
            // The big blue eye and the jaw grille, painted over in his yellow (lit across, darker towards the bottom).
            let yellow = DittoPaint.stops([(0xD9A11E, 0), (0xF7C531, 0.2), (0xFFE27A, 0.38), (0xF7C531, 0.62), (0xA9740F, 1)], from: (4.4, 6), to: (11.6, 6))
            let shade = DittoPaint.fade(from: (8, 3.0), to: (8, 10.6))
            d.patches = [.oval(8, 5.65, 4.95, 4.95, yellow), .oval(8, 5.65, 4.95, 4.95, shade),
                         .box(8, 9.05, 4.3, 1.75, corner: 0.4, yellow), .box(8, 9.05, 4.3, 1.75, corner: 0.4, shade)]
            d.faces = [DittoFaceSpot(8, 5.9, spread: 3.3, dot: 1.0, mouth: 7.7, width: 2.5)]
        case .mrHandy:
            // His three eyes on stalks become chrome bulbs; Ditto's face on his sphere.
            d.patches = [(4.75, 2.8), (8, 2.2), (11.25, 2.8)].map { (x: CGFloat, y: CGFloat) in
                .oval(x, y, 2.5, 2.5, .radial([0xF4F6F9, 0xA9AFB7, 0x5C626A], center: (x - 0.4, y - 0.5), radius: 1.55))
            }
            d.faces = [DittoFaceSpot(8, 6.1, spread: 2.9, dot: 0.9, mouth: 7.25, width: 2.0)]
        case .glados:
            // The optic gone dark; Ditto's face glowing in her yellow on the black faceplate.
            d.patches = [.oval(8.25, 10.95, 3.6, 3.6, .linear([0x2A2E33, 0x16191C], from: (8, 9.15), to: (8, 12.75)))]
            d.faces = [DittoFaceSpot(8.2, 10.7, spread: 2.3, dot: 0.72, mouth: 11.65, width: 1.6, ink: 0xFFD84A, glow: 0xFFC21A)]
        case .turret:
            // The red lens and the light it spills covered in white shell, the seam and the sheen drawn back over it.
            d.patches = [.oval(8, 6.0, 4.6, 4.6, .linear([0xFFFFFF, 0xEDEFF1, 0xC9CDD2, 0x9EA4AB], from: (5.9, 2.63), to: (11.15, 11.68))),
                         .box(8, 6.0, 0.32, 4.7, corner: 0.1, .linear([0x34383D, 0x141518], from: (8, 1.8), to: (8, 12.2))),
                         .box(5.85, 4.4, 0.85, 2.8, corner: 0.42, .flat(0xFFFFFF), angle: 14, opacity: 0.85)]
            d.faces = [DittoFaceSpot(8, 5.9, spread: 2.8, dot: 0.85, mouth: 7.1, width: 1.8)]
        case .tars:
            // His readout shows Ditto's face.
            d.patches = [.box(8, 4.4, 2.62, 1.82, corner: 0.24, .linear([0x111817, 0x040606], from: (8, 3.5), to: (8, 5.3)))]
            d.faces = [DittoFaceSpot(8, 4.05, spread: 1.35, dot: 0.5, mouth: 4.85, width: 1.05, ink: 0xE6F7F0)]
        case .maxHeadroom:
            // He keeps his shades (Ditto's dots in white on them); the grin goes, skin over it, for Ditto's smile.
            d.patches = [.box(7.9, 9.08, 5.1, 1.8, corner: 0.8,
                              .stops([(0xF9E6DC, 0), (0xF3D8CA, 0.36), (0xCB9C88, 0.47), (0xD2A48F, 0.75), (0xC6937F, 1)], from: (5.35, 9), to: (10.45, 9)))]
            d.faces = [DittoFaceSpot(8, 6.55, spread: 3.2, dot: 0.92, mouth: 9.2, width: 1.9, ink: 0xFFFFFF, mouthInk: 0x2A1814)]
        case .dalek:
            // Dome turned so the eye-stalk points off to the side, its lens dark; Ditto's face on the dome.
            d.pose.look.width = 1
            d.pose.eyeOpen = 0.06
            d.faces = [DittoFaceSpot(7.4, 3.5, spread: 2.0, dot: 0.62, mouth: 4.35, width: 1.3)]
        case .k9:
            // His red sensor covered in head grey; Ditto's face on the side of his head.
            d.patches = [.box(12.65, 6.95, 2.9, 1.5, corner: 0.5, .linear([0xADB4BC, 0xA5ACB4], from: (8, 6.2), to: (8, 7.7)))]
            d.faces = [DittoFaceSpot(11.7, 7.0, spread: 1.9, dot: 0.62, mouth: 8.0, width: 1.35)]
        case .happyMac:
            // The Happy Mac's own face wiped off the screen; Ditto's on it.
            d.patches = [.box(8.1, 5.75, 5.8, 4.6, corner: 0.5, .radial([0xFFFFFF, 0xEDF1F1, 0xC6CFD1], center: (7.44, 4.94), radius: 4.6))]
            d.faces = [DittoFaceSpot(8, 5.0, spread: 2.6, dot: 0.85, mouth: 6.4, width: 2.1)]
        case .clarus:
            // Its eye covered in white; Ditto's face on the head in profile, the smile on the muzzle.
            d.patches = [.oval(12.55, 5.75, 1.4, 1.75, .flat(0xFFFFFF))]
            d.faces = [DittoFaceSpot(13.0, 5.95, spread: 1.9, dot: 0.75, mouth: 7.6, width: 1.4, mouthX: 13.5)]
        case .grok:
            // The capsule eyes covered in the white of its head (lit from the upper left, like it), the sheen drawn back
            // over the left one: two dots and a smile on the ball, where it has no mouth of its own.
            let head = DittoPaint.radialStops([(0xFFFFFF, 0), (0xF3F5F8, 0.38), (0xD9DDE4, 0.74), (0xAEB5C0, 1)],
                                              center: (5.94, 6.83), radius: 8.86)
            d.patches = [.box(6.2, 8.85, 2.3, 3.9, corner: 1.15, head), .box(9.8, 8.85, 2.3, 3.9, corner: 1.15, head),
                         .oval(5.73, 6.93, 2.37, 1.24, .flat(0xFFFFFF), angle: -35, opacity: 0.9)]
            d.faces = [DittoFaceSpot(8, 8.75, spread: 3.6, dot: 1.1, mouth: 10.45, width: 2.4)]
        case .metaMuse:
            // Jolly's beady eyes and its smile covered in plush ivory (lit from the upper left, like it); it keeps its
            // rosy cheeks, as Ditto keeps Pikachu's: the dots set wider, just inside them.
            let plush = DittoPaint.radialStops([(0xFFFCF5, 0), (0xFAF0DC, 0.42), (0xEBDBBD, 0.78), (0xD5BD95, 1)],
                                               center: (6.85, 6.79), radius: 7.3)
            d.patches = [.oval(6.5, 8.5, 1.5, 1.75, plush), .oval(9.5, 8.5, 1.5, 1.75, plush),
                         .box(8, 10.05, 2.5, 1.25, corner: 0.55, plush)]
            d.faces = [DittoFaceSpot(8, 8.6, spread: 3.4, dot: 0.95, mouth: 9.95, width: 2.0)]
        case .rocky:
            // Faceless (he hears the world): the face goes high on the front of his shell, clear of its crack.
            d.faces = [DittoFaceSpot(8.1, 7.2, spread: 2.5, dot: 0.85, mouth: 8.35, width: 1.7)]
        case .quiver:
            // His big eyes and nose covered in coat and cream: two dots either side of the blaze, the smile on the muzzle.
            d.patches = [.oval(6.6, 4.4, 2.4, 3.3, .flat(0x8CA3C2)), .oval(9.4, 4.4, 2.4, 3.3, .flat(0x8CA3C2)),
                         .oval(8, 6.9, 2.6, 2.0, .flat(0xF7ECD9))]
            d.faces = [DittoFaceSpot(8, 4.75, spread: 2.8, dot: 0.9, mouth: 6.7, width: 1.6)]
        case .pokemonDitto:
            break
        }
        return d
    }
}

/// Where Ditto's face goes on a disguise (figure units): between the eyes, eye to eye, a dot's width, the mouth (its
/// middle and width), the inks, and a rim (busy ground) or a glow (a lit face).
private struct DittoFaceSpot {
    var eyes: CGPoint
    var spread: CGFloat
    var dot: CGFloat
    var mouth: CGPoint
    var width: CGFloat
    var ink: UInt32
    var mouthInk: UInt32
    var halo: UInt32?
    var glow: UInt32?

    init(_ x: CGFloat, _ y: CGFloat, spread: CGFloat, dot: CGFloat, mouth: CGFloat, width: CGFloat, mouthX: CGFloat? = nil,
         ink: UInt32 = 0x22102C, mouthInk: UInt32? = nil, halo: UInt32? = nil, glow: UInt32? = nil) {
        eyes = CGPoint(x: x, y: y)
        self.spread = spread
        self.dot = dot
        self.mouth = CGPoint(x: mouthX ?? x, y: mouth)
        self.width = width
        self.ink = ink
        self.mouthInk = mouthInk ?? ink
        self.halo = halo
        self.glow = glow
    }

    /// The face, with Ditto's expression of the moment (a blink, joy, the "o" when it calls you).
    func view(_ u: CGFloat, _ k: DittoKnobs) -> some View {
        DittoFace(u: u, eyes: eyes, spread: spread, dot: CGSize(width: dot, height: 1.14 * dot), mouth: mouth, width: width,
                  line: max(0.45, 0.52 * dot / 0.98), closed: 1 - castClamp((k.open - 0.12) / 0.25), happy: k.joy,
                  curve: 0.6 + 0.3 * k.smile, gape: k.joy, round: 0.85 * k.alert, ink: castColor(ink), mouthInk: castColor(mouthInk),
                  halo: halo.map { castColor($0) }, glow: glow.map { castColor($0) })
    }
}

/// How a patch is painted, in figure units (so it matches the target's own gradient exactly where it lies): flat, a
/// linear gradient between two points (evenly spaced colours, or stops), a radial one (the same two ways), or a shading
/// overlay (light at the top, dark at the bottom).
private enum DittoPaint {
    case flat(UInt32)
    case linear([UInt32], from: (CGFloat, CGFloat), to: (CGFloat, CGFloat))
    case stops([(UInt32, CGFloat)], from: (CGFloat, CGFloat), to: (CGFloat, CGFloat))
    case radial([UInt32], center: (CGFloat, CGFloat), radius: CGFloat)
    case radialStops([(UInt32, CGFloat)], center: (CGFloat, CGFloat), radius: CGFloat)
    case fade(from: (CGFloat, CGFloat), to: (CGFloat, CGFloat))

    func style(_ u: CGFloat) -> AnyShapeStyle {
        func at(_ p: (CGFloat, CGFloat)) -> UnitPoint { UnitPoint(x: p.0 / 16, y: p.1 / 16) }
        switch self {
        case .flat(let c):
            return AnyShapeStyle(castColor(c))
        case .linear(let colors, let from, let to):
            return AnyShapeStyle(LinearGradient(colors: colors.map { castColor($0) }, startPoint: at(from), endPoint: at(to)))
        case .stops(let stops, let from, let to):
            return AnyShapeStyle(LinearGradient(stops: stops.map { .init(color: castColor($0.0), location: $0.1) }, startPoint: at(from), endPoint: at(to)))
        case .radial(let colors, let center, let radius):
            return AnyShapeStyle(RadialGradient(colors: colors.map { castColor($0) }, center: at(center), startRadius: 0, endRadius: radius * u))
        case .radialStops(let stops, let center, let radius):
            return AnyShapeStyle(RadialGradient(stops: stops.map { .init(color: castColor($0.0), location: $0.1) }, center: at(center),
                                                startRadius: 0, endRadius: radius * u))
        case .fade(let from, let to):
            return AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.25)], startPoint: at(from), endPoint: at(to)))
        }
    }
}

/// A patch over a target's own eyes (or mouth), drawn in figure units: an oval (turned by `angle`), a rounded box, or a
/// soft glow.
private struct DittoPatch {
    enum Kind { case ellipse, rounded(CGFloat), glow }

    var shape: Kind
    var center: CGPoint
    var size: CGSize
    var paint: DittoPaint
    var angle: Double = 0
    var opacity: Double = 1

    static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ paint: DittoPaint, angle: Double = 0,
                     opacity: Double = 1) -> DittoPatch {
        DittoPatch(shape: .ellipse, center: CGPoint(x: x, y: y), size: CGSize(width: w, height: h), paint: paint, angle: angle, opacity: opacity)
    }

    static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, corner: CGFloat, _ paint: DittoPaint, angle: Double = 0,
                    opacity: Double = 1) -> DittoPatch {
        DittoPatch(shape: .rounded(corner), center: CGPoint(x: x, y: y), size: CGSize(width: w, height: h), paint: paint, angle: angle, opacity: opacity)
    }

    static func glow(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UInt32, _ opacity: Double) -> DittoPatch {
        DittoPatch(shape: .glow, center: CGPoint(x: x, y: y), size: CGSize(width: w, height: h), paint: .flat(color), opacity: opacity)
    }

    /// The outline, in points (figure frame).
    func path(_ u: CGFloat) -> Path {
        let rect = CGRect(x: -size.width / 2 * u, y: -size.height / 2 * u, width: size.width * u, height: size.height * u)
        let base: Path = switch shape {
        case .rounded(let r): Path(roundedRect: rect, cornerRadius: r * u, style: .continuous)
        default: Path(ellipseIn: rect)
        }
        let turn = CGAffineTransform(rotationAngle: CGFloat(angle * .pi / 180)).concatenating(CGAffineTransform(translationX: center.x * u, y: center.y * u))
        return base.applying(turn)
    }

    @ViewBuilder
    func view(_ u: CGFloat) -> some View {
        if case .glow = shape, case .flat(let c) = paint {
            SoftEllipse(color: castColor(c), opacity: opacity).grid(center.x, center.y, size.width, size.height, u)
        } else {
            path(u).fill(paint.style(u)).opacity(opacity)
        }
    }
}

extension MascotVoice {
    /// Ditto speaks in its own name, as Pokémon do: "Ditto!", "Dit-to?", "Dittooo…", the tone and the *stage directions*
    /// doing the talking (what it squishes into, what it copies). Battle text from the games for the big moments ("A wild
    /// Ditto appeared!", "It's super effective!", "Ditto fainted!"), real moves named in "Ditto used …!", and a running
    /// pun on ditto itself: the same again, ditto marks (〃), copying — and the app that shares its name.
    static let pokemonDitto = MascotVoice(
        start: ["A wild Ditto appeared!", "Ditto! *wobbles awake*", "Dit-to! *jiggles into shape*",
                "*squishes in* Ditto, ditto!", "Ditto! *pulls itself together*", "*stretches up tall* Dittooo!",
                "Go, Ditto! I choose you!", "Ditto! *copies your enthusiasm*", "*a pink blob rolls in* Ditto!",
                "Ditto? Ditto! *all set*", "Ditto! (What you said. Ditto.)", "*wobble wobble* Dit-to!",
                "Ditto! (Whatever you do: ditto.)", "Ditto app, Ditto blob. Ditto!"],
        working: ["Dit-to… dit-to… dit-to…", "*jiggles thoughtfully*", "*reshapes itself to fit* Ditto.", "*quiet goo noises*",
                  "Dittooo… *concentrates*", "*copies the pattern* Ditto.", "Ditto, ditto, ditto. 〃 〃 〃",
                  "*wobbles in rhythm*", "Ditto used Work Up!", "Dit… to… *holding its shape*",
                  "*squish* Ditto. *squish*", "Ditto! (Same as before, but better.)", "*bubbles a little* Ditto.",
                  "Ditto keeps its shape. Mostly.", "Ditto! *sticks to the task*", "*glossy and focused* Ditto."],
        byActivity: [
            .read: ["*a goo book* Ditto, ditto…", "Ditto used Mind Reader!", "*turns a goo page* Dit-to.",
                    "*reads it, copies it* Ditto!", "Ditto? *squints at the code*", "*memorises its shape*",
                    "Ditto! (Same file. Again.)"],
            .write: ["*types with both nubs* Ditto!", "Ditto! Ditto! *tap tap tap*", "*squishes a bug flat* Ditto!",
                     "Ditto used Sketch!", "*goo laptop* Dit-to-to-to.", "Ditto! (Cmd+C. Cmd+V. Ditto.)",
                     "*edits, then wobbles proudly*"],
            .run: ["*hits enter with a nub* Ditto!", "Ditto used Quick Attack!", "*goo terminal* Ditto! >_",
                   "Dit-to! *watches it run*", "*jiggles while it compiles*", "Ditto! *crosses its nubs*",
                   "Ditto! Ditto! (It's running!)"],
            .web: ["*spins a goo globe* Ditto!", "Ditto used Teleport!", "*balances the internet* Dit-to!",
                   "Ditto? *looks far away*", "*fetches a page, copies it*", "Ditto! (The web: also gooey.)",
                   "*the globe wobbles* Dittooo…"],
            .delegate: ["*splits in two* Ditto! Ditto!", "Ditto! Ditto! Ditto! (3 of us.)", "Ditto used Double Team!",
                        "*little Dittos hop off* Dit!", "Ditto! (Ditto. Ditto.)", "*waves at its copies* Ditto!",
                        "One Ditto, two Ditto. 〃 〃"],
            .think: ["*a goo ? pops up* Ditto?", "Dit…to? *nub on its chin*", "Ditto used Calm Mind!",
                     "*wobbles slowly* Dittooo…?", "Ditto? Ditto. Ditto!", "*thinks in blob*", "*tries an idea on* Ditto?"],
        ],
        done: ["Ditto! Ditto! *bounces*", "It's super effective!", "Ditto! *happy jiggle*", "*beams* Dit-tooo!",
               "Ditto gained EXP. Points!", "Ditto grew to Lv. 100!", "*victory wobble* Ditto!",
               "Ditto! (Done. Same as planned.)", "Ditto used Celebrate!", "Ditto! *both nubs up*",
               "A perfect copy! Ditto!", "Ditto! Ditto! Ditto! (Yay.)", "*sparkles* Ditto is pleased.",
               "Ditto! (Your turn. Ditto.)"],
        doneFailed: ["It's not very effective…", "Ditto? *sags a little*", "*droops* Dittooo…", "The attack missed!",
                     "But nothing happened! Ditto…", "Dit…to. *sweats*", "*wobbles nervously* Ditto?",
                     "Ditto's copy came out wrong.", "But it failed! Dit-to…", "*puddles slightly* Ditto…"],
        doneBlocked: ["Ditto can't use that move!", "Ditto? *bumps into a wall*", "*squishes against the gate*",
                      "It protected itself! Ditto…", "Ditto was blocked! Dit-to?", "*can't copy that* Ditto…",
                      "Ditto? (Not allowed. Okay.)", "*oozes back* Ditto."],
        approval: ["Ditto? *stretches up tall*", "Ditto! Ditto! *waves a nub*", "Dit-to? (Yes? No?)",
                   "*goo pillar* Ditto!", "Ditto wants to know! Ditto?", "Trainer! Ditto needs you!",
                   "*taps the screen* Ditto?", "Ditto? (Say yes. Ditto.)", "*waves both nubs* DITTO!",
                   "What will Ditto do? You pick!"],
        reminder: ["Ditto…? *still waiting*", "DITTO! *waves harder*", "*taps a nub* Ditto?", "Ditto? Ditto? Ditto?",
                   "*stretches even taller* Ditto!", "Dittooo… (Hello?)", "*a sad little wobble* Ditto?",
                   "Ditto is waiting! Ditto!", "Ditto! (Same question. Ditto.)"],
        poked: ["Ditto! *jiggles*", "*boing* Dit-to!", "A wild poke appeared! Ditto!", "*squish* Ditto!", "Ditto! (That tickles.)",
                "*copies your poke* Ditto!", "Dit-to! *happy squish*", "Ditto used Transform!",
                "Ditto? *looks at you*", "*ripples* Dittooo!", "Ditto! (Hi! Ditto!)", "*pokes back with a nub*"],
        annoyed: ["Ditto! Ditto! (Stop!)", "*grumpy wobble* DITTO.", "Ditto used Harden!", "*squishes away* Ditto!",
                  "DIT-TO! *ripples angrily*", "Ditto's Defense rose!", "*copies your frown* Ditto.",
                  "Ditto! (Not a stress ball.)", "Ditto used Protect!"],
        limit: [
            .warning: ["Ditto's PP is running low!", "Ditto? *goo running thin*", "*checks its PP* Dit-to…",
                       "Ditto! (Save some for later.)", "Ditto is getting tired…", "*wobbles slower* Ditto.",
                       "Ditto! (Only a few moves left.)"],
            .critical: ["No PP left for this move!", "Ditto's HP is in the red!", "*blinks red* Ditto! Ditto!",
                        "Dittooo… *nearly a puddle*", "Ditto needs a Potion!", "Ditto! (Last move. Use it well.)",
                        "*squishes very thin* Dit…to…"],
        ],
        meltdown: ["Ditto fainted!", "*melts into a puddle*", "Dittooooo… *splat*", "*a puddle with two dots*",
                   "Ditto is confused! *melts*", "Dit… to… *drip*", "*splorp* …ditto.", "Ditto used Acid Armor!"],
        sulk: ["Ditto won't obey!", "*wobbles away from you*", "…Ditto.", "Hmph. Dit-to.", "*flat mouth* Ditto.",
               "Ditto won't copy you.", "Ditto pretended not to notice!", "Ditto! (No.)"]
    )
}

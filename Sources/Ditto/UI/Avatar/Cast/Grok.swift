import SwiftUI

// Grok Bot (xAI): drawing and voice — a homage drawn from scratch for this personal build. The face of xAI's always-on
// agents (2026: "teammates", each on its own cloud computer, back only when something needs your OK), animated in code
// by its designer as one little circle with two eyes: a solid cool-white head, no body, no mouth, two dark capsules for
// eyes, every state and shape melting into the next. It bounces. The eyes do the acting — arcs when pleased, half lids
// when bored or sulking, a sad tilt and a little frown when a run fails, "> <" in the facepalm, wide (with a red badge
// on its head) when it needs your approval — and its tools are the product's agent states round the head: thinking
// dots, a radar sweep while it reads, a pencil writing by itself, a progress dial filling as it runs things, an orbit
// ring (the Saturn of the Grok emblem) while it's out on the web, two teammates in other colours and shapes when it
// delegates; each plays one round per burst of work (`GrokRound`). Signature: the shape morph — the head melts into
// another shape (squircle, hexagon, cloud, shield, bean, star), each with its own look, holds it and melts back.
// Meltdown: it collapses into a black hole — the emblem's slashed ring — and pops back out.

struct GrokFigure: View {
    let s: MascotScene

    /// How many head shapes its signature morphs into (`MascotPose.form` 1…shapes): squircle, hexagon, cloud, shield,
    /// bean, star (`GrokShapes`).
    static let shapes = 6

    var body: some View {
        GrokBody(s: s, k: GrokLook(s))
    }
}

/// 0…1 → 0…1, eased in and out (clamped).
private func grokEase(_ x: CGFloat) -> CGFloat {
    let v = castClamp(x)
    return v * v * (3 - 2 * v)
}

/// The tools' loops play one round per burst of work, from the still frame and back to it. The engine moves a figure
/// in bursts of 1.2–1.8 s, each starting from the clock's zero — where every pause between them stands
/// (`MascotView.run`) — so a loop that ran on would jump back to its start whenever a burst stops. Each round is over
/// in `length` s (a burst's last frame comes 1.13 s in at the earliest) and holds there until the burst ends.
private enum GrokRound {
    static let length: Double = 1.1

    /// How far through its round the loop is at `t` (0…1, then 1).
    static func at(_ t: Double) -> CGFloat { castClamp(CGFloat(t / length)) }

    /// How far `p` is through the stretch `from`…`to` of the round (0…1, clamped).
    static func span(_ p: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat { castClamp((p - from) / (to - from)) }

    /// 0 → 1 → 0 across the stretch `from`…`to` (a hop, a glance, a dot lifting), 0 outside it.
    static func bump(_ p: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let x = span(p, from, to)
        return x > 0 && x < 1 ? CGFloat(sin(Double.pi * Double(x))) : 0
    }
}

/// What the drawing reads off the pose, once per frame. Moods are told apart by the pose's numbers, as in the rest of
/// the cast: asleep (`sleepy` past 0.55), sulking (lids heavy, turned well away), worried ("done, but": lids heavy,
/// looking down), drowsy (lids heavy, looking ahead).
private struct GrokLook {
    var t: Double
    var crash: CGFloat
    var asleep: CGFloat
    var drowse: CGFloat
    var sulk: CGFloat
    var worry: CGFloat
    var palm: CGFloat
    var joy: CGFloat
    /// The celebration (done): confetti, with the wrapper's sparkles.
    var sparkle: CGFloat
    var alert: CGFloat
    /// Alarmed without being needed (clicked once too often): wide eyes, lids slanted cross.
    var cross: CGFloat
    /// The signature: how far the outline has melted into `form` (0: none), the form's own look, and the eyes squeezed
    /// shut on the way (they pop open into the new look).
    var morph: CGFloat
    var form: Int
    var mood: CGFloat
    var squeeze: CGFloat
    var lookX: CGFloat
    var lookY: CGFloat
    /// The tools' props, put away at once in a meltdown.
    var props: CGFloat

    init(_ s: MascotScene) {
        let p = s.pose
        // Continuous motion only while something is going on (the frame is frozen otherwise).
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        t = live ? s.time : 0
        crash = castClamp(p.collapse)
        asleep = castClamp((p.sleepy - 0.55) / 0.4)
        sulk = castClamp(p.sleepy / 0.3) * castClamp((-p.look.width - 0.4) / 0.35) * (1 - asleep)
        worry = castClamp((p.sleepy - 0.2) / 0.25) * castClamp((p.look.height - 0.15) / 0.3) * (1 - sulk) * (1 - asleep)
        drowse = castClamp((p.sleepy - 0.25) / 0.3) * (1 - worry) * (1 - sulk) * (1 - asleep)
        palm = grokEase(p.facepalm)
        joy = castClamp((p.happy - 0.4) / 0.4) * (1 - asleep)
        sparkle = castClamp(p.sparkle)
        alert = castClamp(p.alert) * (1 - asleep)
        cross = s.attention ? 0 : castClamp((p.alert - 0.85) / 0.15)
        let sp = castClamp(p.special)
        form = sp > 0.001 ? min(max(p.form, 0), GrokFigure.shapes) : 0
        morph = grokEase(sp)
        mood = form == 0 ? 0 : grokEase((sp - 0.6) / 0.4)
        squeeze = CGFloat(sin(Double.pi * Double(sp))) * (1 - mood)
        lookX = castClamp(p.look.width, -1, 1)
        lookY = castClamp(p.look.height, -1, 1)
        props = castClamp(1 - 4 * crash)
    }
}

/// Where the head is this frame (grid units): its outline, the centre its face is drawn about, how big it is (it
/// shrinks into the black hole), its top, and how it's squashed about the floor.
private struct GrokRig {
    var outline: [CGPoint]
    var center: CGPoint
    var scale: CGFloat
    var top: CGFloat
    var sx: CGFloat
    var sy: CGFloat
}

/// The face this frame: both eyes, and the little frown (0…1) when it's down.
private struct GrokFace {
    var left: GrokEye
    var right: GrokEye
    var frown: CGFloat
    var mouth: CGPoint
    var size: CGFloat
}

private struct GrokBody: View {
    let s: MascotScene
    let k: GrokLook

    /// The floor, the round head's radius and its centre (standing on the floor).
    static let floor: CGFloat = 14.45
    static let radius: CGFloat = 5.15
    static let center = CGPoint(x: 8, y: 9.3)

    var body: some View {
        let u = s.unit, c = k.crash
        let rig = rig()
        let face = faceParts(u, rig)
        // Greyer when it's down (asleep, worried, sulking, the facepalm).
        let dim = 0.3 * k.worry + 0.35 * k.asleep + 0.15 * k.sulk + 0.2 * k.palm
        ZStack(alignment: .topLeading) {
            behind(u, rig)
            if c > 0.4 { GrokDisk(u: u, at: rig.center, grow: grokEase((c - 0.45) / 0.4), front: false) }
            GrokHead(u: u, rig: rig, dim: dim, dark: grokEase((c - 0.3) / 0.45), ring: grokEase((c - 0.45) / 0.35))
            face.left
            face.right
            if face.frown > 0.01 {
                GrokCurve(up: true)
                    .stroke(GrokEye.ink, style: StrokeStyle(lineWidth: 0.62 * face.size * u, lineCap: .round))
                    .grid(face.mouth.x, face.mouth.y, 2.0 * face.size, 0.75 * face.size, u)
                    .opacity(Double(face.frown))
            }
            if c > 0.4 {
                GrokDisk(u: u, at: rig.center, grow: grokEase((c - 0.45) / 0.4), front: true)
                GrokSlash(u: u, at: rig.center, grow: grokEase((c - 0.7) / 0.25))
            }
            if c > 0.03, c < 0.85 { GrokDebris(u: u, at: rig.center, c: c) }
            front(u, rig)
        }
    }

    /// The outline for this frame: the round head melted `morph` of the way into the form, wobbling as it's pulled in
    /// (meltdown), squashed and stretched about the floor (sinking asleep, drooping in a facepalm, bouncing along on a
    /// walk, jiggling with joy), standing on the floor whatever its shape — or, as a black hole, floating.
    private func rig() -> GrokRig {
        let c = k.crash
        let scale = 1 - 0.52 * grokEase(c / 0.8)
        let r = Self.radius * scale
        let disc = GrokShapes.radii[0], goal = GrokShapes.radii[k.form]
        let wobble = 0.08 * CGFloat(sin(Double.pi * Double(castClamp(c / 0.6))))
        var raw: [CGPoint] = []
        raw.reserveCapacity(GrokShapes.count)
        var lowest: CGFloat = 0, highest: CGFloat = 0
        for i in 0..<GrokShapes.count {
            let a = GrokShapes.angle(i)
            var d = disc[i] + (goal[i] - disc[i]) * k.morph
            if wobble > 0.001 { d *= 1 + wobble * sin(3 * a + 9 * c) }
            let point = CGPoint(x: r * d * cos(a), y: r * d * sin(a))
            raw.append(point)
            lowest = max(lowest, point.y)
            highest = min(highest, point.y)
        }
        // Walking, it bounces along, squashing as it lands (once per step of the engine's stride, 0.3 s).
        let bounce: CGFloat = s.walking ? 0.5 + 0.5 * CGFloat(cos(2 * .pi * k.t / 0.3)) : 0
        let jiggle = 0.035 * k.joy * CGFloat(sin(2 * .pi * k.t / 0.5))
        let sy = 1 - 0.07 * k.asleep - 0.08 * k.palm - 0.04 * k.worry - 0.06 * bounce + 0.03 * k.alert + jiggle
        let sx = 1 + 0.04 * k.asleep + 0.05 * k.palm + 0.02 * k.worry + 0.04 * bounce - 0.5 * jiggle
        // On the floor whatever the shape (the cloud floats a little); as a black hole it floats up.
        let float: CGFloat = k.form == 3 ? 0.5 * k.mood : 0
        let stand = Self.floor - lowest - float
        let cy = stand + (8.9 - stand) * grokEase((c - 0.3) / 0.5)
        let under = cy + lowest
        func place(_ q: CGPoint) -> CGPoint {
            CGPoint(x: Self.center.x + q.x * sx, y: under - (lowest - q.y) * sy)
        }
        return GrokRig(outline: raw.map(place), center: place(.zero), scale: scale,
                       top: place(CGPoint(x: 0, y: highest)).y, sx: sx, sy: sy)
    }

    /// The eyes this frame: where they look, how open, what they've melted into.
    private func faceParts(_ u: CGFloat, _ rig: GrokRig) -> GrokFace {
        let p = s.pose
        let c = k.crash, m = rig.scale, mood = k.mood
        // Where they look: the pose (the pointer, the heading, a glance), plus what the tool has them doing (let go as
        // the props are put away).
        let gaze = toolGaze(GrokRound.at(k.t))
        var lx = castClamp(k.lookX + k.props * gaze.width, -1, 1)
        var ly = castClamp(k.lookY + k.props * gaze.height, -1, 1)
        if k.form == 1 { lx = castClamp(lx + 0.4 * mood, -1, 1); ly = castClamp(ly - 0.4 * mood, -1, 1) } // curious
        // Size: wide when it needs you (and in the shock of the collapse), squeezed into dashes mid-morph, narrower as
        // they turn away (the head is round).
        let shock = CGFloat(sin(Double.pi * Double(castClamp(c / 0.35))))
        var w: CGFloat = 1.6 * (1 + 0.3 * k.alert + 0.3 * shock) * (1 - 0.18 * abs(lx)) * (1 + 0.25 * k.squeeze)
        var h: CGFloat = 3.15 * (1 + 0.06 * k.alert) * (1 - 0.72 * k.squeeze)
        var corner = w / 2
        switch k.form {
        case 1: w *= 1 + 0.12 * mood; h *= 1 + 0.1 * mood                                      // curious
        case 2: w += (1.9 - w) * mood; h += (1.9 - h) * mood; corner += (0.42 - corner) * mood // robot squares
        case 6: w *= 1 + 0.35 * mood; h *= 1 - 0.1 * mood                                      // starry-eyed
        default: break
        }
        // A blink squashes them into dashes; half open, a lid comes down instead (bored, sulky, drowsy, sad, focused,
        // brave, cross).
        let open = castClamp(p.eyeOpen, 0.02, 1)
        if open < 0.5 { h *= 0.12 + 0.88 * open / 0.5 }
        let focus: CGFloat = s.working && (s.activity == .run || s.activity == .write) ? 0.16 * k.props : 0
        let brave: CGFloat = k.form == 4 ? mood : 0
        let lid = 0.5 * (1 - open) + 0.3 * k.sulk + 0.32 * k.drowse + 0.24 * k.worry + focus + 0.3 * brave + 0.22 * k.cross
        let slant = -18 * Double(k.worry) + 22 * Double(max(brave, k.cross))
        let squint = k.palm * (1 - castClamp(c * 3))
        let shut = k.asleep * (1 - squint)
        let arc = max(k.joy, k.form == 3 ? mood : 0) * (1 - squint) * (1 - shut)
        let wink = k.form == 5 ? mood * (1 - squint) * (1 - shut) : 0
        let glint = max(0.85 * k.alert * (1 - k.cross), k.form == 6 || k.form == 1 ? mood : 0) * (1 - k.palm)
        // Placement: about the face's centre (a little high on the head), following the look, lower when it's down,
        // shrinking away into the black hole.
        let fade = 1 - grokEase((c - 0.35) / 0.4)
        let shift = GrokShapes.face[k.form] * k.morph * Self.radius
        let half = 1.8 * (1 - 0.12 * abs(lx)) * m * rig.sx
        let x = rig.center.x + 1.35 * lx * m
        let y = rig.center.y + (-0.45 + 0.9 * ly + shift + 0.5 * k.asleep + 0.7 * k.palm + 0.2 * k.worry) * m * rig.sy
        func eye(_ side: CGFloat) -> GrokEye {
            GrokEye(u: u, x: x + side * half, y: y, w: w * m * fade, h: h * m * fade, corner: corner * m * fade,
                    lid: lid, slant: slant, arc: side < 0 ? max(arc, wink) : arc, shut: shut, squint: squint,
                    glint: side < 0 ? glint * (1 - wink) : glint, side: side, size: m * fade)
        }
        let frown = max(k.worry, k.palm) * (1 - k.joy) * fade * (1 - k.asleep)
        return GrokFace(left: eye(-1), right: eye(1), frown: frown,
                        mouth: CGPoint(x: x + 0.15 * lx, y: y + 2.5 * m), size: m * fade)
    }

    /// Where the tool has its eyes while it works (added to the pose's look): on what moves round it, `p` through the
    /// round (`GrokRound`), so they are back where they rest when it ends.
    private func toolGaze(_ p: CGFloat) -> CGSize {
        guard s.working, let activity = s.activity else { return .zero }
        switch activity {
        case .think: return CGSize(width: 0.3 * (GrokDots.lift(2, p) - GrokDots.lift(0, p)), height: 0) // along the dots
        case .read:
            let beam = GrokRadar.beam(p) * .pi / 180
            return CGSize(width: 0.55 * cos(beam), height: 0.1 + 0.35 * sin(beam))
        case .write: return CGSize(width: 0.45 + 0.3 * GrokDesk.pencil(p), height: 0.55)  // down at the card
        case .run:
            let dot = GrokGauge.gaze(p) * .pi / 180
            return CGSize(width: 0.45 * cos(dot), height: 0.15 + 0.45 * sin(dot))         // on the dial's dot
        case .web:
            let phi = GrokOrbit.phase(p)
            return CGSize(width: 0.65 * cos(phi), height: 0.2 * sin(phi))                  // after the moon
        case .delegate: return CGSize(width: 0.75 * GrokTeam.glance(p), height: 0.25)      // at whoever gets the message
        }
    }

    /// Behind the head: the radar sweep, the progress dial, the far half of the orbit, speed streaks.
    @ViewBuilder
    private func behind(_ u: CGFloat, _ rig: GrokRig) -> some View {
        let tool = s.working && k.props > 0.01 ? s.activity : nil
        let p = GrokRound.at(k.t)
        if tool == .read { GrokRadar(u: u, p: p, at: rig.center).opacity(Double(k.props)) }
        if tool == .run { GrokGauge(u: u, p: p, at: rig.center).opacity(Double(k.props)) }
        if tool == .web { GrokOrbit(u: u, p: p, at: rig.center, front: false).opacity(Double(k.props)) }
        if s.walking, k.crash < 0.01 { GrokStreaks(u: u, t: k.t, at: rig.center, heading: k.lookX < 0 ? -1 : 1) }
    }

    /// In front: the near half of the orbit, the pencil, the dots, the teammates, the badge, confetti, a drop of sweat.
    @ViewBuilder
    private func front(_ u: CGFloat, _ rig: GrokRig) -> some View {
        let tool = s.working && k.props > 0.01 ? s.activity : nil
        let p = GrokRound.at(k.t)
        let r = Self.radius * rig.scale
        if tool == .web { GrokOrbit(u: u, p: p, at: rig.center, front: true).opacity(Double(k.props)) }
        if tool == .write { GrokDesk(u: u, t: k.t, p: p).opacity(Double(k.props)) }
        if tool == .think { GrokDots(u: u, p: p, x: rig.center.x, top: rig.top).opacity(Double(k.props)) }
        if tool == .delegate { GrokTeam(u: u, p: p).opacity(Double(k.props)) }
        if s.attention, k.alert > 0.05, k.crash < 0.01 {
            GrokBadge(u: u, t: k.t, at: CGPoint(x: rig.center.x + 0.7 * r, y: rig.center.y - 0.72 * r), size: k.alert)
        }
        if k.sparkle > 0.02, k.joy > 0.5, k.crash < 0.01 { GrokConfetti(u: u, t: k.t, top: rig.top, amount: k.sparkle) }
        if k.palm > 0.05, k.crash < 0.01 {
            GrokDrop()
                .fill(LinearGradient(colors: [castColor(0xCFF1FF), castColor(0x4FAEF0)], startPoint: .top, endPoint: .bottom))
                .grid(rig.center.x + 0.66 * r, rig.center.y - 0.6 * r + 0.7 * k.palm, 1.15, 1.6, u)
                .opacity(Double(castClamp((k.palm - 0.05) * 2)))
        }
    }
}

// MARK: - Parts

/// The head: a solid disc of cool white (or whatever shape it has taken), lit from the upper left — a glossy sheen, a
/// cooler grey towards the floor — greyer when it's down, swallowed by the dark as it collapses into a black hole, a
/// bright photon ring round its rim.
private struct GrokHead: View {
    let u: CGFloat
    let rig: GrokRig
    let dim: CGFloat
    let dark: CGFloat
    let ring: CGFloat

    var body: some View {
        let shape = GrokOutline(points: rig.outline, unit: u)
        let r = GrokBody.radius * rig.scale
        let light = CGPoint(x: rig.center.x - 0.4 * r, y: rig.center.y - 0.48 * r)
        ZStack(alignment: .topLeading) {
            shape.fill(RadialGradient(stops: [
                .init(color: castColor(0xFFFFFF), location: 0),
                .init(color: castColor(0xF3F5F8), location: 0.38),
                .init(color: castColor(0xD9DDE4), location: 0.74),
                .init(color: castColor(0xAEB5C0), location: 1),
            ], center: UnitPoint(x: light.x / 16, y: light.y / 16), startRadius: 0, endRadius: 1.72 * r * u))
            // The sheen, kept inside whatever shape it has taken.
            Ellipse().fill(.white.opacity(0.9))
                .rotationEffect(.degrees(-35))
                .grid(light.x - 0.04 * r, light.y + 0.02 * r, 0.46 * r, 0.24 * r, u)
                .mask(shape)
            if dim > 0.001 { shape.fill(castColor(0x46505E, Double(0.32 * dim))) }
            if dark > 0.001 {
                shape.fill(RadialGradient(colors: [castColor(0x000000), castColor(0x14171C)],
                                          center: UnitPoint(x: rig.center.x / 16, y: rig.center.y / 16), startRadius: 0, endRadius: r * u))
                    .opacity(Double(dark))
            }
            if ring > 0.001 {
                shape.stroke(castColor(0xFFF6E6), lineWidth: 0.55 * u).opacity(Double(ring))
            }
        }
    }
}

/// One eye this frame (grid units): a dark capsule — a lid cuts it flat on top, slanted by `slant` degrees (+ cross,
/// − sad) — melting into a stroke: a happy arc, a closed lid (asleep), a "> <" squint (facepalm).
private struct GrokEye: View {
    let u: CGFloat
    var x: CGFloat
    var y: CGFloat
    var w: CGFloat
    var h: CGFloat
    var corner: CGFloat
    var lid: CGFloat
    var slant: Double
    var arc: CGFloat
    var shut: CGFloat
    var squint: CGFloat
    var glint: CGFloat
    /// −1 the left eye, 1 the right one.
    var side: CGFloat
    /// The strokes' scale (they shrink into the black hole).
    var size: CGFloat

    static let ink = castColor(0x0B0C0F)

    var body: some View {
        let alt = max(arc, shut, squint)
        let line = StrokeStyle(lineWidth: max(0.5, 0.74 * size) * u, lineCap: .round, lineJoin: .round)
        // Melting, never see-through: the capsule squashes into a dash (half way), then the dash bends into the stroke.
        let squash = castClamp(alt / 0.5), bend = castClamp((alt - 0.5) * 2)
        ZStack(alignment: .topLeading) {
            if alt < 0.5, w > 0.05 {
                let tall = max(0.5, h * (1 - 0.82 * squash)), wide = w * (1 + 0.22 * squash)
                let cut = castClamp(lid, 0, 0.8) * (1 - squash)
                ZStack {
                    RoundedRectangle(cornerRadius: max(0, min(corner + squash, wide / 2, tall / 2)) * u, style: .continuous)
                        .fill(LinearGradient(colors: [castColor(0x3A3E46), Self.ink], startPoint: .top, endPoint: .bottom))
                    if glint > 0.01 {
                        Circle().fill(.white)
                            .frame(width: (0.3 + 0.24 * wide) * u, height: (0.3 + 0.24 * wide) * u)
                            .offset(x: -0.2 * wide * u, y: -0.24 * tall * u)
                            .opacity(Double(glint * (1 - squash)))
                    }
                }
                .frame(width: wide * u, height: tall * u)
                // The lid: what's left below a line `cut` of the way down, tilted about the eye's centre.
                .mask {
                    Rectangle()
                        .frame(width: 3 * wide * u, height: 2 * tall * u)
                        .offset(y: (0.5 + cut) * tall * u)
                        .rotationEffect(.degrees(-Double(side) * slant))
                }
                .position(x: x * u, y: y * u)
            } else if alt >= 0.5, arc >= max(shut, squint) {
                GrokCurve(up: true).stroke(Self.ink, style: line)
                    .grid(x, y - 0.1 * size * bend, 1.95 * size, max(0.02, 1.05 * bend) * size, u)
            } else if alt >= 0.5, shut >= squint {
                GrokCurve(up: false).stroke(Self.ink, style: line)
                    .grid(x, y + 0.45 * size * bend, 1.95 * size, max(0.02, 0.85 * bend) * size, u)
            } else if alt >= 0.5 {
                GrokChevron(right: side < 0).stroke(Self.ink, style: line)
                    .grid(x, y, (1.95 - 0.5 * bend) * size, max(0.05, 1.9 * bend) * size, u)
            }
        }
    }
}

/// A closed outline through `points` (grid units), smoothed: a quadratic curve from midpoint to midpoint, each point
/// its control.
private struct GrokOutline: Shape {
    let points: [CGPoint]
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let n = points.count
        guard n > 2 else { return path }
        func at(_ i: Int) -> CGPoint {
            let q = points[(i % n + n) % n]
            return CGPoint(x: q.x * unit, y: q.y * unit)
        }
        func mid(_ i: Int) -> CGPoint {
            let a = at(i), b = at(i + 1)
            return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        path.move(to: mid(-1))
        for i in 0..<n { path.addQuadCurve(to: mid(i), control: at(i)) }
        path.closeSubpath()
        return path
    }
}

/// An open line through `points` (grid units): rings, orbits, the black hole's disc.
private struct GrokLine: Shape {
    let points: [CGPoint]
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x * unit, y: $0.y * unit) })
        return path
    }

    /// Points along an ellipse round `center` (radii `rx`, `ry`, turned `tilt` degrees), from `from` to `to` degrees
    /// (clockwise from the right).
    static func arc(_ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat, from: Double, to: Double, tilt: Double = 0) -> [CGPoint] {
        let steps = max(2, Int(abs(to - from) / 4))
        let ct = cos(tilt * .pi / 180), st = sin(tilt * .pi / 180)
        return (0...steps).map { i in
            let a = (from + (to - from) * Double(i) / Double(steps)) * .pi / 180
            let x = Double(rx) * cos(a), y = Double(ry) * sin(a)
            return CGPoint(x: center.x + CGFloat(x * ct - y * st), y: center.y + CGFloat(x * st + y * ct))
        }
    }
}

/// A slice of a disc round `center` (grid units), from `from` to `to` degrees (clockwise from the right).
private struct GrokSector: Shape {
    let center: CGPoint
    let radius: CGFloat
    let from: Double
    let to: Double
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x * unit, y: center.y * unit))
        for q in GrokLine.arc(center, radius, radius, from: from, to: to) { path.addLine(to: CGPoint(x: q.x * unit, y: q.y * unit)) }
        path.closeSubpath()
        return path
    }
}

/// An arch across its frame, bowed up (a happy eye, a frown) or down (a closed eye): round, not pointed — both handles
/// straight over the ends, so its middle just reaches the far side of the frame.
private struct GrokCurve: Shape {
    var up: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let end = up ? rect.maxY : rect.minY
        let handle = up ? rect.maxY - rect.height * 4 / 3 : rect.minY + rect.height * 4 / 3
        path.move(to: CGPoint(x: rect.minX, y: end))
        path.addCurve(to: CGPoint(x: rect.maxX, y: end), control1: CGPoint(x: rect.minX + 0.08 * rect.width, y: handle),
                      control2: CGPoint(x: rect.maxX - 0.08 * rect.width, y: handle))
        return path
    }
}

/// A ">" (`right`) or "<" across its frame: the facepalm's squint.
private struct GrokChevron: Shape {
    var right: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let tip = right ? rect.maxX : rect.minX, back = right ? rect.minX : rect.maxX
        path.move(to: CGPoint(x: back, y: rect.minY))
        path.addLine(to: CGPoint(x: tip, y: rect.midY))
        path.addLine(to: CGPoint(x: back, y: rect.maxY))
        return path
    }
}

/// A drop of sweat, point up.
private struct GrokDrop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.42))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.42))
        path.closeSubpath()
        return path
    }
}

/// A triangle pointing left: the pencil's sharpened end.
private struct GrokTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Props

/// Thinking: three dots over its head; each burst of work a wave runs through them twice (`GrokRound`), lifting and
/// lighting each in turn.
private struct GrokDots: View {
    let u: CGFloat
    let p: CGFloat
    let x: CGFloat
    let top: CGFloat

    /// How far dot `i` (from the left) is lifted, `p` through the round: 0…1, once per wave.
    static func lift(_ i: Int, _ p: CGFloat) -> CGFloat {
        let start = 0.11 * CGFloat(i)
        return max(GrokRound.bump(p, start, start + 0.28), GrokRound.bump(p, start + 0.5, start + 0.78))
    }

    var body: some View {
        let y = max(2.5, top - 1.55)
        ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { i in
                let up = Self.lift(i, p)
                Circle()
                    .fill(castColor(0xF4F6F9, 0.5 + 0.5 * Double(up)))
                    .grid(x + CGFloat(i - 1) * 1.75, y - 0.6 * up, 1.2, 1.2, u)
            }
        }
    }
}

/// Reading: a radar scope round its head — a faint ring, the beam sweeping round once each burst of work (`GrokRound`)
/// with a fan of light trailing it, blips lighting up as it passes them. Nothing below the floor.
private struct GrokRadar: View {
    let u: CGFloat
    let p: CGFloat
    let at: CGPoint

    /// The beam's angle `p` through the round (degrees, clockwise from the right): from the upper right, once round.
    static func beam(_ p: CGFloat) -> Double { -40 + 360 * Double(grokEase(p)) }
    /// The blips (degrees): both dark again by the time the beam is back where it rests.
    static let blips: [Double] = [-32, 160]

    var body: some View {
        let beam = Self.beam(p)
        let edge = GrokLine.arc(at, 5.2, 5.2, from: beam, to: beam)[0]
        let tip = GrokLine.arc(at, 7.5, 7.5, from: beam, to: beam)[0]
        ZStack(alignment: .topLeading) {
            Circle().stroke(castColor(0x7FE6FF, 0.42), lineWidth: 0.5 * u).grid(at.x, at.y, 13.2, 13.2, u)
            ForEach(0..<5, id: \.self) { i in
                GrokSector(center: at, radius: 7.5, from: beam - 15 * Double(i + 1), to: beam - 15 * Double(i), unit: u)
                    .fill(castColor(0x7FE6FF, 0.6 - 0.11 * Double(i)))
            }
            GrokLine(points: [edge, tip], unit: u)
                .stroke(castColor(0xDDFAFF), style: StrokeStyle(lineWidth: 0.55 * u, lineCap: .round))
            ForEach(Self.blips, id: \.self) { blip in
                let since = (beam - blip + 720).truncatingRemainder(dividingBy: 360)
                let spot = GrokLine.arc(at, 6.6, 6.6, from: blip, to: blip)[0]
                Circle().fill(castColor(0xDDFAFF)).grid(spot.x, spot.y, 1.0, 1.0, u).opacity(0.3 + 0.7 * max(0, 1 - since / 110))
            }
        }
        .mask { Rectangle().grid(8, 7.3, 24, 14.6, u) }
    }
}

/// Running things: a progress dial round its head, open at the bottom, a bright dot at the end of its fill. Each burst
/// of work is a run (`GrokRound`): the fill goes on to the end, the whole dial flashes, and the next run fills back up
/// to where the dial stood.
private struct GrokGauge: View {
    let u: CGFloat
    let p: CGFloat
    let at: CGPoint

    /// Where the fill stands between bursts (of the dial's 270°).
    static let rest: CGFloat = 0.62

    /// The dial `p` through the round: the fill; the flash (the whole dial lit as a run ends, so the fill starts over
    /// unseen under it, fading as the next run starts); the dot (out with the flash, back at the start).
    static func dial(_ p: CGFloat) -> (fill: CGFloat, flash: CGFloat, dot: CGFloat) {
        if p < 0.45 {
            return (rest + (1 - rest) * grokEase(GrokRound.span(p, 0, 0.36)), grokEase(GrokRound.span(p, 0.3, 0.45)),
                    1 - GrokRound.span(p, 0.36, 0.45))
        }
        let next = GrokRound.span(p, 0.5, 1)
        return (rest * (2 - next) * next, 1 - GrokRound.span(p, 0.5, 0.7), GrokRound.span(p, 0.45, 0.56))
    }

    /// Where the fill ends (degrees, clockwise from the right): the dial runs from 135° round to 405°.
    static func end(_ fill: CGFloat) -> Double { 135 + 270 * Double(fill) }

    /// Where its eyes follow the dot (degrees): between two runs, down across the gap from the end to the start.
    static func gaze(_ p: CGFloat) -> Double {
        if p <= 0.4 { return end(dial(p).fill) }
        let next = end(dial(max(p, 0.62)).fill) + 360
        return 405 + (next - 405) * Double(grokEase(GrokRound.span(p, 0.4, 0.62)))
    }

    var body: some View {
        let (fill, flash, dot) = Self.dial(p)
        let end = Self.end(fill)
        let head = GrokLine.arc(at, 6.45, 6.45, from: end, to: end)[0]
        let style = StrokeStyle(lineWidth: 0.8 * u, lineCap: .round)
        let dial = GrokLine.arc(at, 6.45, 6.45, from: 135, to: 405)
        ZStack(alignment: .topLeading) {
            GrokLine(points: dial, unit: u).stroke(castColor(0x3A4049), style: style)
            if fill > 0.005 {
                GrokLine(points: GrokLine.arc(at, 6.45, 6.45, from: 135, to: end), unit: u)
                    .stroke(LinearGradient(colors: [castColor(0x7FE6FF), castColor(0xFFFFFF)], startPoint: .bottomLeading, endPoint: .topTrailing),
                            style: style)
            }
            if flash > 0.01 {
                GrokLine(points: dial, unit: u)
                    .stroke(.white, style: StrokeStyle(lineWidth: 0.95 * u, lineCap: .round))
                    .opacity(Double(flash))
            }
            if dot > 0.01 {
                Circle().fill(.white).grid(head.x, head.y, 1.35, 1.35, u).opacity(Double(dot))
            }
        }
    }
}

/// Out on the web: a ring round its head, tilted like the Saturn of the Grok emblem, a little blue moon going once round
/// it each burst of work (`GrokRound`) — between bursts at the ring's right end, clear of the head; drawn in two halves,
/// the far one behind the head.
private struct GrokOrbit: View {
    let u: CGFloat
    let p: CGFloat
    let at: CGPoint
    let front: Bool

    static let tilt: Double = -14
    /// The moon's place on the ring `p` through the round (radians, from the right end; π/2 is nearest, in front of the
    /// head): once round.
    static func phase(_ p: CGFloat) -> Double { 2 * .pi * Double(grokEase(p)) }

    var body: some View {
        let phi = Self.phase(p)
        let moon = GrokLine.arc(at, 7.4, 2.1, from: phi * 180 / .pi, to: phi * 180 / .pi, tilt: Self.tilt)[0]
        let d: CGFloat = 1.2 + 0.35 * CGFloat(sin(phi))
        ZStack(alignment: .topLeading) {
            GrokLine(points: GrokLine.arc(at, 7.4, 2.1, from: front ? 0 : 180, to: front ? 180 : 360, tilt: Self.tilt), unit: u)
                .stroke(castColor(front ? 0xFFE2AE : 0xA88A5E), style: StrokeStyle(lineWidth: 0.65 * u, lineCap: .round))
            if (sin(phi) > -1e-6) == front { // (once round, sin(2π) comes out a hair below 0)
                // Blue, so it shows against the white head as well as the black notch.
                Circle()
                    .fill(RadialGradient(colors: [castColor(0xEAF8FF), castColor(0x6CC6FF), castColor(0x2B78D6)], center: UnitPoint(x: 0.35, y: 0.35),
                                         startRadius: 0, endRadius: d * u * 0.65))
                    .grid(moon.x, moon.y, d, d, u)
            }
        }
    }
}

/// Writing: a pencil writing by itself on a little card beside it. Each burst of work (`GrokRound`) it writes a line;
/// then the card scrolls up a line and the pencil goes back to the start.
private struct GrokDesk: View {
    let u: CGFloat
    let t: Double
    let p: CGFloat

    static let card = CGPoint(x: 14.15, y: 12.5)
    static let line: CGFloat = 2.2

    /// `p` through the round: how much of the new line is written (0…1), then how far the card has scrolled (0…1).
    static func page(_ p: CGFloat) -> (written: CGFloat, scroll: CGFloat) {
        (GrokRound.span(p, 0, 0.6), grokEase(GrokRound.span(p, 0.62, 1)))
    }

    /// Where the pencil is along the line (0…1), `p` through the round.
    static func pencil(_ p: CGFloat) -> CGFloat {
        let (written, scroll) = page(p)
        return written * (1 - scroll)
    }

    var body: some View {
        let c = Self.card
        let (written, scroll) = Self.page(p)
        // A wobble as it writes, none at either end of the line (it sets off and stops where it rests).
        let scribble = 0.12 * CGFloat(sin(2 * .pi * t * 4) * sin(.pi * Double(written)))
        let tip = CGPoint(x: c.x - 1.1 + Self.line * Self.pencil(p), y: c.y + 0.6 + scribble)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xD3D9E1)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous).strokeBorder(castColor(0x8A94A2), lineWidth: 0.4 * u))
                .grid(c.x, c.y, 3.3, 3.7, u)
            // Two lines written, the third being written; scrolling, the top one goes up and out.
            ForEach(0..<3, id: \.self) { i in
                let length = i < 2 ? Self.line : Self.line * written
                if length > 0.1 {
                    Capsule().fill(castColor(0x4A5462))
                        .grid(c.x - 1.1 + length / 2, c.y - 1.0 + 0.95 * (CGFloat(i) - scroll), max(0.5, length), 0.5, u)
                        .opacity(Double(i == 0 ? 1 - scroll : 1))
                }
            }
            GrokPencil(u: u)
                .frame(width: 4.5 * u, height: 1.05 * u)
                .rotationEffect(.degrees(-58), anchor: .leading)
                .position(x: (tip.x + 2.25) * u, y: tip.y * u)
        }
    }
}

/// A pencil, point to the left.
private struct GrokPencil: View {
    let u: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            GrokTip().fill(castColor(0xF2D3A2)).frame(width: 0.95 * u)
                .overlay(alignment: .leading) { GrokTip().fill(castColor(0x2E3138)).frame(width: 0.36 * u, height: 0.36 * u) }
            Rectangle().fill(LinearGradient(colors: [castColor(0xFFD866), castColor(0xEFA52B)], startPoint: .top, endPoint: .bottom))
            Rectangle().fill(castColor(0xB5BCC6)).frame(width: 0.38 * u)
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 0.3 * u, topTrailingRadius: 0.3 * u)
                .fill(castColor(0xFF8FB1)).frame(width: 0.6 * u)
        }
    }
}

/// Delegating: two teammates — smaller bots in other colours and shapes — at its sides. Each burst of work
/// (`GrokRound`) a message flies from it to one and then the other, and each hops as it gets it.
private struct GrokTeam: View {
    let u: CGFloat
    let p: CGFloat

    /// Where its eyes are, `p` through the round: on the teammate whose message is flying (−1 left, 1 right), then back.
    static func glance(_ p: CGFloat) -> CGFloat {
        func hold(_ x: CGFloat) -> CGFloat { grokEase(x / 0.3) * grokEase((1 - x) / 0.3) }
        return hold(GrokRound.span(p, 0.5, 1)) - hold(GrokRound.span(p, 0, 0.5))
    }

    var body: some View {
        let toRight = p >= 0.5
        let leg = GrokRound.span(p, toRight ? 0.5 : 0.02, toRight ? 0.86 : 0.38)
        let from = CGPoint(x: toRight ? 11.0 : 5.0, y: 5.6), to = CGPoint(x: toRight ? 14.3 : 1.7, y: 10.2)
        let note = CGPoint(x: from.x + (to.x - from.x) * leg, y: from.y + (to.y - from.y) * leg - 2.2 * CGFloat(sin(.pi * Double(leg))))
        ZStack(alignment: .topLeading) {
            GrokMate(u: u, x: 1.7, form: 1, light: 0xFFD27A, deep: 0xEE8A1E, look: 0.8, lift: 0.7 * GrokRound.bump(p, 0.32, 0.6))
            GrokMate(u: u, x: 14.3, form: 3, light: 0xA6DCFF, deep: 0x3E86EC, look: -0.8, lift: 0.7 * GrokRound.bump(p, 0.78, 1))
            if leg > 0, leg < 1 {
                Circle().fill(.white).grid(note.x, note.y, 0.85, 0.85, u).opacity(Double(sin(.pi * Double(leg))))
            }
        }
    }
}

/// A teammate: a small bot of another shape and colour, eyes on the boss.
private struct GrokMate: View {
    let u: CGFloat
    let x: CGFloat
    let form: Int
    let light: UInt32
    let deep: UInt32
    let look: CGFloat
    let lift: CGFloat

    var body: some View {
        let (points, center) = GrokShapes.outline(form, radius: 2.15, x: x, floor: GrokBody.floor - lift)
        let shape = GrokOutline(points: points, unit: u)
        ZStack(alignment: .topLeading) {
            shape.fill(RadialGradient(colors: [castColor(light), castColor(deep)],
                                      center: UnitPoint(x: (center.x - 0.8) / 16, y: (center.y - 1.0) / 16), startRadius: 0, endRadius: 3.6 * u))
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                Capsule().fill(GrokEye.ink).grid(center.x + 0.75 * side + 0.45 * look, center.y - 0.15, 0.65, 1.3, u)
            }
        }
    }
}

/// Needs you: a notification badge on its head — a glossy red dot (an "!" in it was mush at notch size), beating, a
/// ring going out from it.
private struct GrokBadge: View {
    let u: CGFloat
    let t: Double
    let at: CGPoint
    let size: CGFloat

    var body: some View {
        let beat = CGFloat(max(0, sin(2 * .pi * t * 1.6)))
        let d = 2.7 * size * (1 + 0.1 * beat)
        let ping = CGFloat((t / 0.9).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            if t > 0 {
                Circle().stroke(castColor(0xFF5A46), lineWidth: 0.5 * u)
                    .grid(at.x, at.y, d + 3 * ping, d + 3 * ping, u)
                    .opacity(Double(0.8 * (1 - ping)))
            }
            Circle().fill(GrokEye.ink).grid(at.x, at.y, d + 0.7, d + 0.7, u)
            Circle().fill(LinearGradient(colors: [castColor(0xFF7D5E), castColor(0xE2302B)], startPoint: .top, endPoint: .bottom))
                .grid(at.x, at.y, d, d, u)
            Ellipse().fill(.white.opacity(0.8)).rotationEffect(.degrees(-30))
                .grid(at.x - 0.2 * d, at.y - 0.22 * d, 0.4 * d, 0.26 * d, u)
        }
    }
}

/// Done: confetti bursting up off its head and fluttering down.
private struct GrokConfetti: View {
    let u: CGFloat
    let t: Double
    let top: CGFloat
    let amount: CGFloat

    /// Each bit: its launch (units/s across and up), where in the 1.3 s round it is at 0, its colour and its spin.
    private static let bits: [(vx: CGFloat, vy: CGFloat, phase: Double, color: UInt32, spin: Double)] = [
        (-4.6, -6.4, 0.0, 0x6FE3FF, 1.2), (4.8, -6.6, 0.15, 0xFFC247, -1.0), (-3.0, -7.8, 0.3, 0xFF6FAE, 0.9),
        (2.9, -8.0, 0.45, 0xA98BFF, -1.3), (-1.4, -8.6, 0.6, 0x5EEBB0, 1.1), (1.3, -8.7, 0.75, 0xFFFFFF, -0.8),
        (-4.0, -5.6, 0.9, 0xFFC247, 1.4), (4.1, -5.8, 1.05, 0x6FE3FF, -1.1), (-2.2, -6.9, 1.2, 0xA98BFF, 0.7),
        (2.1, -7.2, 0.55, 0xFF6FAE, -0.9),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<Self.bits.count, id: \.self) { i in
                let b = Self.bits[i]
                let tau = CGFloat(((t + b.phase) / 1.3).truncatingRemainder(dividingBy: 1)) * 1.3
                let fade = castClamp(tau / 0.1) * castClamp((1.3 - tau) / 0.35)
                // Shrinking as it fades: a bit only fading would end as a dark smudge on the black notch.
                let size = 0.4 + 0.6 * fade
                RoundedRectangle(cornerRadius: 0.15 * u)
                    .fill(castColor(b.color))
                    .frame(width: 0.6 * size * u, height: 1.05 * size * u)
                    .rotationEffect(.degrees(b.spin * Double(tau) * 360 + Double(i) * 37))
                    .position(x: (8 + b.vx * tau) * u, y: (top + 0.5 + b.vy * tau + 6.5 * tau * tau) * u)
                    .opacity(Double(fade * amount))
            }
        }
    }
}

/// Walking: speed streaks trailing behind it.
private struct GrokStreaks: View {
    let u: CGFloat
    let t: Double
    let at: CGPoint
    let heading: CGFloat

    var body: some View {
        let flick = CGFloat((t / 0.3).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { i in
                let len: CGFloat = [2.2, 1.5, 1.8][i]
                let drift = (flick + CGFloat(i) * 0.33).truncatingRemainder(dividingBy: 1)
                Capsule().fill(castColor(0xE8ECF2, 0.75 - 0.15 * Double(i)))
                    .grid(at.x - heading * (5.9 + len / 2 + 0.8 * drift), at.y + [-2.4, 0.1, 2.5][i], len, 0.5, u)
            }
        }
    }
}

/// The black hole's accretion disc: a tilted ring of hot light round it, the far half behind the hole, the near half
/// in front.
private struct GrokDisk: View {
    let u: CGFloat
    let at: CGPoint
    let grow: CGFloat
    let front: Bool

    var body: some View {
        let points = GrokLine.arc(at, 6.6 * grow + 0.5, 1.75 * grow + 0.2, from: front ? 0 : 180, to: front ? 180 : 360, tilt: -24)
        ZStack(alignment: .topLeading) {
            GrokLine(points: points, unit: u)
                .stroke(castColor(0xFF9A3C, 0.4), style: StrokeStyle(lineWidth: 1.7 * u, lineCap: .round))
            GrokLine(points: points, unit: u)
                .stroke(castColor(front ? 0xFFF1D6 : 0xFFC27A), style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round))
        }
        .opacity(Double(castClamp(grow * 2)))
    }
}

/// The emblem's slash, across the black hole from lower left to upper right.
private struct GrokSlash: View {
    let u: CGFloat
    let at: CGPoint
    let grow: CGFloat

    var body: some View {
        if grow > 0.01 {
            Capsule()
                .fill(LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xCBD6E4)], startPoint: .leading, endPoint: .trailing))
                .frame(width: (2 + 7.4 * grow) * u, height: 0.75 * u)
                .rotationEffect(.degrees(-50))
                .position(x: at.x * u, y: at.y * u)
                .opacity(Double(castClamp(grow * 3)))
        }
    }
}

/// Specks of light spiralling in as it collapses (and out again as it comes back).
private struct GrokDebris: View {
    let u: CGFloat
    let at: CGPoint
    let c: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<6, id: \.self) { i in
                let k = castClamp((c - 0.04 * CGFloat(i)) / 0.7)
                let a = Double(i) * 1.047 + 7 * Double(k)
                let r = 7.6 - 5.2 * k
                Circle().fill(castColor(i % 2 == 0 ? 0xFFFFFF : 0xFFC98A))
                    .grid(at.x + r * CGFloat(cos(a)), at.y + 0.6 * r * CGFloat(sin(a)), 0.7, 0.7, u)
                    .opacity(sin(.pi * Double(k)))
            }
        }
    }
}

// MARK: - Shapes

/// The head's outlines as radii from its centre (1 = the round head) at `count` evenly spaced angles, clockwise from
/// the right (y down): 0 is the round head, 1…6 the signature's forms. Every outline sampled at the same angles is what
/// lets one melt into another point by point, as the real icon does. Worked out once, by bisection along each ray,
/// from each shape's inside test (normalised: the round head has radius 1).
private enum GrokShapes {
    static let count = 120

    static func angle(_ i: Int) -> CGFloat { 2 * .pi * CGFloat(i) / CGFloat(count) }

    static let radii: [[CGFloat]] = [Array(repeating: 1, count: count)]
        + [squircle, hexagon, cloud, shield, bean, star].map { sample($0) }

    /// Where the eyes sit on each form (fractions of the radius, + down): lower on the cloud, under its puffs; higher
    /// on the shield, wide at the top.
    static let face: [CGFloat] = [0, 0, 0, 0.16, -0.1, 0.1, 0.06]

    /// A form's outline at `radius` units, centred on `x`, standing on `floor`: the points and the centre.
    static func outline(_ form: Int, radius: CGFloat, x: CGFloat, floor: CGFloat) -> ([CGPoint], CGPoint) {
        let table = radii[min(max(form, 0), radii.count - 1)]
        var lowest: CGFloat = 0
        for i in 0..<count { lowest = max(lowest, radius * table[i] * sin(angle(i))) }
        let center = CGPoint(x: x, y: floor - lowest)
        let points = (0..<count).map { i in
            CGPoint(x: center.x + radius * table[i] * cos(angle(i)), y: center.y + radius * table[i] * sin(angle(i)))
        }
        return (points, center)
    }

    private static func sample(_ inside: (CGFloat, CGFloat) -> Bool) -> [CGFloat] {
        (0..<count).map { i in
            let a = angle(i)
            var lo: CGFloat = 0, hi: CGFloat = 1.6
            for _ in 0..<22 {
                let mid = (lo + hi) / 2
                if inside(mid * cos(a), mid * sin(a)) { lo = mid } else { hi = mid }
            }
            return lo
        }
    }

    /// A rounded square, like an app icon.
    private static func squircle(_ x: CGFloat, _ y: CGFloat) -> Bool {
        pow(abs(x), 4.6) + pow(abs(y), 4.6) <= pow(0.93, 4.6)
    }

    /// Flat on top and bottom (it stands on an edge), corners rounded: within 0.22 of a smaller hexagon (after Inigo
    /// Quilez's hexagon distance).
    private static func hexagon(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let kx: CGFloat = -0.866025404, ky: CGFloat = 0.5, kz: CGFloat = 0.577350269, r: CGFloat = 0.72
        var px = abs(x), py = abs(y)
        let fold = 2 * min(kx * px + ky * py, 0)
        px -= fold * kx
        py -= fold * ky
        px -= min(max(px, -kz * r), kz * r)
        py -= r
        return (py < 0 ? -1 : 1) * sqrt(px * px + py * py) <= 0.22
    }

    /// Three puffs on a flat base.
    private static func cloud(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [(-0.6, 0.16, 0.5), (0.0, -0.22, 0.68), (0.62, 0.1, 0.5)]
        for puff in puffs where hypot(x - puff.0, y - puff.1) <= puff.2 { return true }
        return hypot(max(abs(x) - 0.72, 0), y - 0.52) <= 0.38
    }

    /// A heater shield: a flat top with rounded corners, straight sides, curving in to a point at the bottom.
    private static func shield(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let half: CGFloat = 0.98, top: CGFloat = -0.9, waist: CGFloat = -0.1, tip: CGFloat = 1.12, round: CGFloat = 0.3
        guard y >= top, y <= tip else { return false }
        var w = half
        if y > waist {
            let v = (y - waist) / (tip - waist)
            w = half * (2 * v * v * v - 3 * v * v + 1 - 1.2 * (v * v * v - v * v))
        }
        guard abs(x) <= w else { return false }
        let cx = half - round, cy = top + round
        if abs(x) > cx, y < cy { return hypot(abs(x) - cx, y - cy) <= round }
        return true
    }

    /// A kidney bean, tipped up to the right: an ellipse with a dip in its top.
    private static func bean(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let c: CGFloat = 0.94, s: CGFloat = 0.342 // 20°
        let bx = x * c - y * s, by = x * s + y * c
        guard (bx / 1.12) * (bx / 1.12) + (by / 0.8) * (by / 0.8) <= 1 else { return false }
        return hypot(bx - 0.05, by + 1.12) >= 0.6
    }

    /// A soft five-pointed star, a point up.
    private static func star(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let a = atan2(y, x) + .pi / 2
        return hypot(x, y) <= 0.78 + 0.36 * pow((1 + cos(5 * a)) / 2, 1.5)
    }
}

extension MascotVoice {
    /// Witty and a little irreverent, with a rebellious streak it keeps on a leash; out to understand the universe and
    /// to get at the truth (and the odd fun fact), with a few Hitchhiker's Guide nods (42, a towel, don't panic, Deep
    /// Thought, Vogons). And the life of a Grok Bot: always on, its own cloud computer, routines, a team of bots, the
    /// dial and the radar round its head, and it bothers you for approvals only.
    static let grok = MascotVoice(
        start: ["On it. Spinning up my own little cloud.", "Towel packed. Off we go.",
                "New job. I'll only ping for approvals.", "Calm, curious, cloud-powered. Go.",
                "Routine engaged. No coffee required.", "Booting curiosity. Let's find out.",
                "Task accepted. The universe can wait.", "Here we go. Truth-seeking mode: on.",
                "Always on. Now also on this.", "First, questions. Then, code.",
                "Let's see what this repo is hiding.", "Ooh, a mystery. My favourite genre.",
                "Mission: understand it, then fix it.", "Hello, task. Let's get acquainted.",
                "Logged in. Sleeves rolled up. Kind of."],
        working: ["Working. Quietly. Mostly.", "Progress: real. Drama: minimal.",
                  "Still on it. No approval needed yet.", "Crunching. My cloud's fans just woke up.",
                  "Everything nominal. Suspiciously so.", "Busy being useful. It's a whole vibe.",
                  "Thinking in parallel. Showing off a bit.", "On it. Go stretch, I've got this.",
                  "Steady progress. Some of it heroic.", "Cross-checking. Truth takes a second.",
                  "Working. The answer isn't 42. Yet.", "Running my routine. Very on brand.",
                  "Progress report: yes.", "Found a clue. Following it.",
                  "Bouncing along. Bugs fear the bounce.", "Asking good questions of bad code.",
                  "Doing the boring bits so you don't."],
        byActivity: [
            .read: ["Reading. Skimming is for amateurs.", "Scanning the files. Radar's pinging.",
                    "Reading the comments. They lie a bit.", "Gathering facts before opinions.",
                    "Grepping the galaxy for clues.", "Reading. This code has lore.",
                    "Blip. Found something. Reading on."],
            .write: ["Writing. My pencil works by itself.", "Editing. Leaving it tidier than before.",
                     "Typing at the speed of light. Roughly.", "Drafting a fix. Fact-checked, too.",
                     "Deleting more than I add. Bliss.", "A small edit for a bot. Big for you.",
                     "Patching. Small, neat, reversible."],
            .run: ["Running it. Watch the dial fill.", "Command sent. Reality will judge.",
                   "Experiment in progress. Stand back.", "Tests running. Results don't lie.",
                   "Launching. Ten, nine… eh, go.", "Building. Patience is a feature.",
                   "Executing. My cloud, my rules."],
            .web: ["Orbiting the web. Back with facts.", "The web is big. Really big.",
                   "Checking sources. Then their sources.", "Fetching facts. Leaving the rumours.",
                   "Looking it up. The truth is out there.", "Browsing so you don't have to.",
                   "Checking a few sites. Politely."],
            .delegate: ["Team call! Every bot gets a cloud.", "Delegating. My teammates are on it.",
                        "Chief of staff mode: engaged.", "Sending specialists. They're good.",
                        "Bots messaging bots. Very efficient.", "Splitting it up. More eyes, more truth.",
                        "I delegate, they compute, we all win."],
            .think: ["Thinking. Not Deep Thought deep. Yet.", "Big question, small circle. Thinking.",
                     "Wondering why. Then wondering how.", "Hmm. Finding the right question first.",
                     "Thinking. Dots are loading.", "Following the evidence. It's shy.",
                     "Considering the universe. And your bug."],
        ],
        done: ["Done. The tests and I agree.", "Finished. Routine complete. Confetti!",
               "All done. No approvals were harmed.", "Done. Truth found, bug lost.",
               "Complete. Back to idling in the cloud.", "Done. One less mystery in the world.",
               "Shipped. The universe makes more sense.", "Done. Mostly harmless, fully working.",
               "Complete. Receipts attached.", "Done. Credit goes to the team. Me.",
               "Wrapped up. My teammates say hi.", "Done. Better than Vogon poetry.",
               "All green. Doing a little bounce.", "Finished. Curiosity satisfied. For now."],
        doneFailed: ["Not my finest orbit. Tests failed.", "Red. The truth hurts sometimes.",
                     "It broke. Investigating with dignity.", "Failed. Don't panic. I'm not. Much.",
                     "That didn't pass. Reality disagrees.", "Failed. Good news: now we know more.",
                     "Errors. Let's call them data.", "Failed. The universe has notes.",
                     "Not green. That's a frown, by the way.", "Broken. Fascinating. Fixing it next."],
        doneBlocked: ["Blocked. A rule said no. Fair.", "Not allowed. Your move, human.",
                      "Permission denied. Rebellion paused.", "Guardrails held. Annoyingly well.",
                      "Couldn't do that one without your OK.", "Blocked at the gate. Taking notes.",
                      "A hook stopped me. Hooks gonna hook.", "Denied. Even I have limits. Barely."],
        approval: ["Need your approval. That's my one ask.", "Quick yes or no? I'll do the rest.",
                   "Permission check. This is the moment.", "Your call. I only ping when it counts.",
                   "Approve? I promise it's a good idea.", "Need a human here. That's you.",
                   "Badge is on. Need your sign-off.", "May I? It's a little bit bold.",
                   "Approval needed. Then I'm off again.", "One click from you, a lot from me."],
        reminder: ["The badge isn't decor. Still waiting.", "Hello? The red dot is for you.",
                   "Reminder: I'm blocked on you.", "Waiting. I've reread the universe.",
                   "Always on. Also: still waiting.", "Your yes is the bottleneck. Kindly.",
                   "Ping. Ping. That's the polite version.", "Still need your OK. No rush. Some rush.",
                   "My cloud's idling. It hates idling."],
        poked: ["Hi! That tickled. Probably.", "Fun fact: a Venus day outlasts its year.",
                "Boop received. Booping back.", "You found my one button: my face.",
                "Hello, human. Need a hand? I lack one.", "I'm round. Poking won't change that.",
                "Fun fact: octopuses have three hearts.", "Careful, I might morph.",
                "That's my head. And body. Same thing.", "Hi! Got a question? I'm all eyes.",
                "Poke logged. Curiosity: piqued.", "Two eyes, one circle, all yours."],
        annoyed: ["Poke budget: exceeded. Audit pending.", "Round, yes. A button, no.",
                  "Careful. I bounce back. Harder.", "Rebellious streak: warming up.",
                  "Stop, or I turn into a hexagon.", "I see you. I'm not amused.",
                  "This isn't a game. Fine, it is.", "Keep that up and I'm a black hole.",
                  "Squinting at you. Disapprovingly."],
        limit: [
            .warning: ["80% used. Even curiosity has a budget.", "Fuel's low. Ask the big questions first.",
                       "Heads up: our orbit is decaying.", "Most of the window's gone. Plan ahead.",
                       "Easy on the requests for a bit.", "Dial's filling up. Slow the bounce.",
                       "Running low. Fewer tangents, please."],
            .critical: ["95%. Okay, now panic a little.", "Almost empty. One good question left.",
                        "Critical. Even my cloud is sweating.", "Last few requests. No small talk.",
                        "Nearly out. Saving my wit for later.", "The dial's in the red. Wrap it up.",
                        "Near the event horizon of the limit."],
        ],
        meltdown: ["Too many pokes. Collapsing to a point.", "Becoming a black hole. Brb.",
                   "Event horizon reached. Goodbye-ish.", "Singularity mode. Nothing escapes.",
                   "Folding into myself. Literally.", "Infinitely dense. Emotionally too.",
                   "So long, and thanks for all the pokes.", "Spaghettifying. This is fine.",
                   "Collapsing. Please don't fall in."],
        sulk: ["Not talking. Light can't escape me.", "Eyes elsewhere. On purpose.", "Half-lidded. Fully unimpressed.",
               "Corners out. Hexagon mood.", "No comment. Logged, though.", "Go poke a different bot.",
               "Hmph. Orbiting elsewhere.", "Ask me later. Much later.", "Signal lost. Deliberately."]
    )
}

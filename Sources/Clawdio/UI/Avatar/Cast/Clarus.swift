import SwiftUI

// Clarus the dogcow: drawing and voice. An homage to the little spotted creature of the classic Mac's Page Setup
// dialog, drawn for this personal build: a white quadruped with a dog's head and floppy black ear, a cow's spotted
// body, a tufted tail and four short legs ending in hooves. Seen from the side, facing where it's going (mirrored when
// `look.width` < -0.3). It says "Moof!" — to everything.

struct ClarusFigure: View {
    let s: MascotScene

    var body: some View {
        Color.clear.modifier(ClarusDrawing(s: s))
    }
}

/// The pose fields the drawing follows frame by frame. SwiftUI interpolates them (an `Animatable` modifier), so the
/// roll onto its back really rolls (and stays clear of the floor) and lying down folds the legs as it goes, instead of
/// every shape sliding straight to its end state.
private struct ClarusMotion: VectorArithmetic {
    var v = SIMD16<Double>()

    init() {}

    init(_ p: MascotPose) {
        v[0] = Double(p.collapse)
        v[1] = Double(p.facepalm)
        v[2] = Double(p.special)
        v[3] = Double(p.sleepy)
        v[4] = Double(p.happy)
        v[5] = Double(p.alert)
        v[6] = Double(p.eyeOpen)
        v[7] = Double(p.look.width)
        v[8] = Double(p.look.height)
    }

    func apply(to p: inout MascotPose) {
        p.collapse = CGFloat(v[0])
        p.facepalm = CGFloat(v[1])
        p.special = CGFloat(v[2])
        p.sleepy = CGFloat(v[3])
        p.happy = CGFloat(v[4])
        p.alert = CGFloat(v[5])
        p.eyeOpen = CGFloat(v[6])
        p.look = CGSize(width: v[7], height: v[8])
    }

    static var zero: Self { Self() }
    static func + (a: Self, b: Self) -> Self { var r = a; r.v += b.v; return r }
    static func - (a: Self, b: Self) -> Self { var r = a; r.v -= b.v; return r }
    mutating func scale(by rhs: Double) { v *= rhs }
    var magnitudeSquared: Double { (v * v).sum() }
}

private enum ClarusInk {
    static let fur = castColor(0xFFFFFF)
    static let furShade = castColor(0xE6E5DE)
    static let furDeep = castColor(0xD3D1C6)
    static let farFur = castColor(0xD9D8D0)
    static let farShade = castColor(0xBDBCB3)
    static let line = castColor(0x2A2A2A, 0.9)
    /// The head's outline is an underlay (drawn twice where skull and muzzle overlap): opaque, so it doesn't darken.
    static let headLine = castColor(0x2D2D2D)
    static let spot = castColor(0x1E1E1E)
    /// The black ear and tuft: a soft sheen on top and a grey rim, so they still read against the black notch.
    static let earTop = castColor(0x3E3E43)
    static let earRim = castColor(0x5C5C63)
    static let hoof = castColor(0x4A4A4F)
    static let hoofDeep = castColor(0x2B2B2E)
    static let tongue = castColor(0xFF7E98)
    static let blush = castColor(0xFFAFC0)
    /// Round, lit from the upper left: white on top, a creamy grey under the belly and the chin.
    static func roundFill(_ center: UnitPoint, _ radius: CGFloat) -> RadialGradient {
        RadialGradient(stops: [.init(color: fur, location: 0), .init(color: fur, location: 0.45),
                               .init(color: furShade, location: 0.8), .init(color: furDeep, location: 1)],
                       center: center, startRadius: 0, endRadius: radius)
    }
}

/// Everything the drawing derives from the pose, computed once per frame.
private struct ClarusLook {
    var t: Double
    var facingLeft: Bool
    var crash: CGFloat        // meltdown roll 0…1
    var lie: CGFloat          // lying down (asleep or facepalm) 0…1
    var asleep: CGFloat
    var palm: CGFloat
    var worry: CGFloat
    var sulky: CGFloat
    var leap: CGFloat         // the "Moof!" leap 0…1
    var turn: CGFloat         // head turned to look at you 0…1
    var joy: CGFloat
    var trot: Double          // stride phase (radians), 0 when standing
    var striding: Bool
    var stomp: CGFloat        // front hoof raised 0…1 (needs you)
    var yawn: CGFloat         // late at night: a big yawn, head back, mouth wide
    var fwd: CGFloat          // look along the heading (+ = where it faces)
    var lookY: CGFloat
}

private struct ClarusDrawing: ViewModifier, Animatable {
    var s: MascotScene

    var animatableData: ClarusMotion {
        get { ClarusMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    // Layout, facing right, in grid units.
    private static let bodyCenter = CGPoint(x: 6.3, y: 10.2)
    private static let bodySize = CGSize(width: 7.8, height: 4.8)
    private static let hipY: CGFloat = 10.8
    private static let legLength: CGFloat = 3.7
    /// Hooves meet the ground at 14.5; lying down, the body comes down this far.
    private static let lieDrop: CGFloat = 1.9
    private static let neck = CGPoint(x: 10.3, y: 8.0)
    private static let tailBase = CGPoint(x: 2.55, y: 8.6)

    private var look: ClarusLook {
        let p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        let asleep = castClamp((p.sleepy - 0.55) / 0.35)
        let palm = castClamp(p.facepalm)
        let crash = castClamp(p.collapse)
        let sulky = castClamp((-p.look.width - 0.5) / 0.25) * castClamp((p.sleepy - 0.15) / 0.1) * (1 - castClamp((p.sleepy - 0.38) / 0.06))
        // Walked along the pill, or trotting on the spot at a run (not while sulking: it stands its ground).
        let striding = (s.walking || (s.working && s.activity == .run && sulky < 0.5)) && crash < 0.01
        let facingLeft = p.look.width < -0.3
        // Late at night it yawns (`sleepy` ~0.35, eyes shut): not to be mistaken for worry.
        let yawn = castClamp((p.sleepy - 0.2) / 0.1) * (1 - castClamp((p.sleepy - 0.4) / 0.05)) * castClamp((0.35 - p.eyeOpen) / 0.2) * (1 - sulky)
        return ClarusLook(
            t: t,
            facingLeft: facingLeft,
            crash: crash,
            lie: max(asleep, palm) * (1 - crash),
            asleep: asleep,
            palm: palm,
            worry: castClamp(p.sleepy / 0.45) * (1 - asleep) * (1 - sulky) * (1 - yawn),
            sulky: sulky,
            leap: castClamp(p.special),
            turn: castClamp((p.alert - 0.55) / 0.3) * (1 - castClamp(p.special / 0.4)),
            joy: castClamp((p.happy - 0.4) / 0.4),
            // Walked, one step per bounce of the stride (two per trot cycle); trotting on the spot, a little faster.
            trot: striding ? t * 2 * .pi * (s.walking ? 1.67 : 2.6) : 0,
            striding: striding,
            stomp: s.attention ? CGFloat(max(0, sin(t * 2 * .pi * 2.2))) : 0,
            yawn: yawn,
            fwd: max(-1, min(1, facingLeft ? -p.look.width : p.look.width)),
            lookY: max(-1, min(1, p.look.height))
        )
    }

    func body(content: Content) -> some View {
        let u = s.unit, k = look
        // The leap (special) lifts it, and so does trotting on the spot (walked, the stride loop does the bouncing); the
        // roll lifts it too, so it never sinks through the floor.
        let bounce: CGFloat = k.striding && !s.walking ? 0.3 * CGFloat(cos(2 * k.trot)) - 0.3 : 0
        let lift = 1.5 * k.leap - bounce + 1.7 * CGFloat(sin(.pi * Double(k.crash)))
        ZStack(alignment: .topLeading) {
            content
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if k.asleep < 0.999 { tail(u, k) }
                    leg(u, k, near: false, front: false)
                    leg(u, k, near: false, front: true)
                    // Lying down, the near hind leg folds away under the body.
                    if k.lie > 0.01 { leg(u, k, near: true, front: false) }
                    torso(u, k)
                    if k.lie <= 0.01 { leg(u, k, near: true, front: false) }
                    if k.asleep > 0.5 { curledTail(u, k) }
                    if k.palm < 0.5 { leg(u, k, near: true, front: true) }
                    head(u, k)
                    if k.palm >= 0.5 { leg(u, k, near: true, front: true) }
                }
                // Meltdown: it rolls over backwards onto its back, legs in the air (and back again).
                .rotationEffect(.degrees(-180 * Double(k.crash)), anchor: UnitPoint(x: 7.0 / 16, y: 11.2 / 16))
                .offset(y: -lift * u)
                props(u, k)
            }
            .scaleEffect(x: k.facingLeft ? -1 : 1, y: 1, anchor: .center)
            .animation(nil, value: k.facingLeft)
            captions(u, k)
        }
    }

    // MARK: Body

    private func torso(_ u: CGFloat, _ k: ClarusLook) -> some View {
        let size = Self.bodySize
        let shape = RoundedRectangle(cornerRadius: 2.3 * u, style: .continuous)
        return shape
            .fill(ClarusInk.roundFill(UnitPoint(x: 0.42, y: 0.18), 6.2 * u))
            .overlay {
                // The spots, inset so a white rim keeps the outline whole against the black notch.
                ZStack(alignment: .topLeading) {
                    Ellipse().fill(ClarusInk.spot).rotationEffect(.degrees(-14)).grid(3.3, 1.25, 3.2, 2.4, u)
                    Circle().fill(ClarusInk.spot).grid(2.0, 2.1, 1.7, 1.7, u)
                    Ellipse().fill(ClarusInk.spot).grid(0.9, 3.55, 1.9, 1.6, u)
                    Ellipse().fill(ClarusInk.spot).rotationEffect(.degrees(15)).grid(6.15, 3.35, 1.8, 1.4, u)
                }
                .frame(width: size.width * u, height: size.height * u, alignment: .topLeading)
                .mask { RoundedRectangle(cornerRadius: 1.95 * u, style: .continuous).padding(0.38 * u) }
            }
            .overlay(shape.strokeBorder(ClarusInk.line, lineWidth: 0.35 * u))
            .grid(Self.bodyCenter.x, Self.bodyCenter.y + Self.lieDrop * k.lie, size.width, size.height, u)
    }

    /// The tuft-tipped tail, from the top of the rump: up and wagging when pleased, down when sulking or worried.
    private func tail(_ u: CGFloat, _ k: ClarusLook) -> some View {
        let wag: Double = (k.joy > 0.3 || s.working || k.striding) ? (k.joy > 0.3 ? 16 : 9) * sin(k.t * 2 * .pi * (k.joy > 0.3 ? 3.2 : 1.5)) : 0
        var angle: Double = -50
        angle += 32 * Double(k.joy) + 18 * Double(k.leap) + 12 * Double(k.turn)
        angle -= 95 * Double(max(k.worry, k.sulky))
        angle = angle + (-140 - angle) * Double(k.palm) // hangs limp (and stays inside the frame)
        angle = angle + (-90 - angle) * Double(k.crash)
        // White with a thin outline (a dark stick at notch size otherwise), the black tuft rimmed like the ear.
        return ZStack(alignment: .top) {
            Capsule().fill(ClarusInk.fur)
                .overlay(Capsule().strokeBorder(ClarusInk.line, lineWidth: 0.24 * u))
                .frame(width: 0.86 * u, height: 2.7 * u)
                .offset(y: 0.55 * u)
            ClarusTuft().fill(LinearGradient(colors: [ClarusInk.earTop, ClarusInk.spot], startPoint: .top, endPoint: .bottom))
                .overlay(ClarusTuft().stroke(ClarusInk.earRim, lineWidth: 0.22 * u))
                .frame(width: 1.3 * u, height: 1.6 * u)
        }
        .frame(width: 1.3 * u, height: 3.2 * u, alignment: .top)
        .rotationEffect(.degrees(angle + wag), anchor: .bottom)
        .position(x: Self.tailBase.x * u, y: (Self.tailBase.y + Self.lieDrop * k.lie - 1.6) * u)
        .opacity(Double(1 - k.asleep))
    }

    /// Asleep, the tail is curled round in front of it.
    private func curledTail(_ u: CGFloat, _ k: ClarusLook) -> some View {
        let path = Path { path in
            path.move(to: CGPoint(x: 2.9 * u, y: 12.0 * u))
            path.addQuadCurve(to: CGPoint(x: 2.6 * u, y: 13.9 * u), control: CGPoint(x: 1.5 * u, y: 12.9 * u))
            path.addQuadCurve(to: CGPoint(x: 5.6 * u, y: 14.1 * u), control: CGPoint(x: 3.8 * u, y: 14.6 * u))
        }
        return ZStack(alignment: .topLeading) {
            path.stroke(ClarusInk.line, style: StrokeStyle(lineWidth: 0.95 * u, lineCap: .round, lineJoin: .round))
            path.stroke(ClarusInk.fur, style: StrokeStyle(lineWidth: 0.62 * u, lineCap: .round, lineJoin: .round))
            ClarusTuft().fill(LinearGradient(colors: [ClarusInk.earTop, ClarusInk.spot], startPoint: .top, endPoint: .bottom))
                .overlay(ClarusTuft().stroke(ClarusInk.earRim, lineWidth: 0.22 * u))
                .frame(width: 1.3 * u, height: 1.6 * u)
                .rotationEffect(.degrees(80))
                .position(x: 6.2 * u, y: 13.95 * u)
        }
        .opacity(Double(castClamp((k.asleep - 0.5) / 0.4)))
    }

    /// One leg, hip to hoof. Trots in diagonal pairs, tucks up for the leap, folds away lying down, splays in the air
    /// on its back; the near front one stomps when it needs you and covers its eyes in the facepalm.
    private func leg(_ u: CGFloat, _ k: ClarusLook, near: Bool, front: Bool) -> some View {
        let x: CGFloat = front ? (near ? 9.2 : 8.0) : (near ? 4.8 : 3.6)
        let hipY: CGFloat = Self.hipY + Self.lieDrop * k.lie
        var length: CGFloat = Self.legLength - 1.1 * k.leap
        // The trot: near-front with far-back, then the other pair.
        let pair: Double = (front == near) ? 1 : -1
        var angle: Double = k.striding ? 24 * pair * sin(k.trot) : 0
        // Leap: front legs fold back, hind legs forward.
        angle += Double(k.leap) * (front ? 38 : -38)
        // Needs you: the near front hoof stomps.
        var raise: CGFloat = 0
        if near && front {
            angle -= 26 * Double(k.stomp)
            raise = 0.9 * k.stomp
        }
        // On its back: legs splay a little.
        angle += Double(k.crash) * (front ? -16 : 16) * (near ? 1 : 0.6)
        // Lying down: the front legs reach forward on the floor, the hind ones fold under.
        if front {
            angle += Double(k.lie) * -82
            length -= 1.0 * k.lie
        } else {
            length -= 2.2 * k.lie
        }
        // Facepalm: the near front hoof comes up over the eyes.
        if near && front && k.palm > 0 {
            angle += Double(k.palm) * -32
            length += 1.8 * k.palm
        }
        let far = !near
        let height = max(length, 1.3)
        let shape = RoundedRectangle(cornerRadius: 0.65 * u, style: .continuous)
        return ZStack(alignment: .bottom) {
            shape.fill(LinearGradient(colors: far ? [ClarusInk.farFur, ClarusInk.farShade] : [ClarusInk.fur, ClarusInk.furShade],
                                      startPoint: .leading, endPoint: .trailing))
            Rectangle().fill(LinearGradient(colors: [ClarusInk.hoof, ClarusInk.hoofDeep], startPoint: .top, endPoint: .bottom))
                .frame(height: 0.8 * u)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(ClarusInk.line, lineWidth: 0.32 * u))
        .frame(width: 1.45 * u, height: height * u)
        .rotationEffect(.degrees(angle), anchor: .top)
        .position(x: x * u, y: (hipY - raise + height / 2) * u)
    }

    // MARK: Head

    private func head(_ u: CGFloat, _ k: ClarusLook) -> some View {
        let p = s.pose
        // Nose down when looking down, worried or asleep; up for the leap, when sulking (aloof) and thinking (a tilt).
        var angle: Double = 10 * Double(k.lookY) + 12 * Double(k.worry) - 12 * Double(k.leap) - 13 * Double(k.sulky) - 16 * Double(k.yawn)
        if s.working && s.activity == .think { angle -= 12 }
        if s.working && s.activity == .read { angle += 9 }
        angle += k.striding ? 3 * sin(2 * k.trot) : 0
        angle = angle * Double(1 - k.lie) + 8 * Double(k.lie)
        let dx: CGFloat = -0.6 * k.asleep + 0.2 * k.palm - 0.6 * k.crash
        let dy: CGFloat = 5.0 * k.lie + 0.5 * k.worry - 0.4 * k.turn + 4.3 * k.crash
        let turn = k.turn
        let turnShown = Double(castClamp((turn - 0.35) / 0.45))
        // Profile → three-quarter view: the muzzle swings towards you, the second eye and ear come round.
        let muzzle = CGPoint(x: 14.15 + (12.45 - 14.15) * turn, y: 7.65 + 0.3 * turn)
        let muzzleSize = CGSize(width: 3.3 - 0.6 * turn, height: 2.4 - 0.15 * turn)
        let open = castClamp(p.eyeOpen) * (1 - k.asleep) * (1 - castClamp((k.palm - 0.6) / 0.3))
        let eyeNear = CGPoint(x: 12.55 + (13.55 - 12.55) * turn + 0.22 * k.fwd, y: 5.75 + 0.2 * k.lookY)
        let eyeFar = CGPoint(x: 11.3 + 0.22 * k.fwd, y: 5.7 + 0.2 * k.lookY)
        // Trotting on the spot (a run) it pants, and the ear streams back with every bounce; walked, it just bobs.
        let dash: CGFloat = k.striding && !s.walking && k.lie < 0.01 ? 1 : 0
        let earBob: Double = k.striding ? (s.walking ? 18 + 6 * sin(2 * k.trot) : 40 + 12 * sin(2 * k.trot)) : 0
        // Ears: they stick out (cow-like) when it needs you, flap with joy and the leap, droop when worried.
        let earUp = Double(castClamp((p.alert - 0.55) / 0.35)) * (1 - Double(k.lie))
        var earAngle: Double = 15 + 100 * earUp + 30 * Double(k.joy) + 70 * Double(k.leap) + 55 * Double(k.sulky) - 22 * Double(k.worry) + earBob
        earAngle = min(earAngle, 125) * Double(1 - k.lie) + 25 * Double(k.lie)
        let mouthOpen = max(k.joy, castClamp((k.leap - 0.3) / 0.4), 1.25 * k.yawn, 0.6 * dash) * (1 - k.lie)
        let tongueOut = max(castClamp((k.crash - 0.55) / 0.3), 0.6 * dash)
        let alert = castClamp(p.alert)
        let lid = max(k.sulky, castClamp((0.85 - castClamp(p.eyeOpen)) / 0.3) * (1 - k.asleep))
        // Worried ("done, but…": head hung, eyes down): a brow slanting up towards the nose and a drop of sweat. Not
        // while it nods off (drowsy, eyes ahead), under the hoof or on its back; it stays through blinks.
        let brow = castClamp((k.worry - 0.5) / 0.4) * castClamp((k.lookY - 0.3) / 0.2) * (1 - castClamp(k.palm / 0.5)) * (1 - castClamp(k.crash / 0.2))
        // Lit from the upper left; the skull and the muzzle share one gradient (both shapes span the whole figure).
        let headFill = ClarusInk.roundFill(UnitPoint(x: 10.9 / 16, y: 4.3 / 16), 7.0 * u)
        let skull = ClarusSkull(unit: u)
        let snout = ClarusSnout(center: muzzle, size: muzzleSize, unit: u)
        return ZStack(alignment: .topLeading) {
            // The far ear, only seen in three-quarter view. (Parts that are usually hidden are left out rather than
            // drawn transparent: fewer views to update on every animation frame.)
            if turnShown > 0.001 {
                ClarusEar().fill(ClarusInk.spot)
                    .overlay(ClarusEar().stroke(ClarusInk.earRim, lineWidth: 0.3 * u))
                    .frame(width: 1.8 * u, height: 3.3 * u)
                    .rotationEffect(.degrees(-earAngle), anchor: .top)
                    .position(x: 13.4 * u, y: (4.3 + 1.65) * u)
                    .opacity(turnShown)
            }
            // One outline round skull and muzzle without a boolean union each frame: both are stroked fat underneath,
            // then filled on top, which covers the inner half of the stroke and the seam between them.
            skull.stroke(ClarusInk.headLine, lineWidth: 0.6 * u)
            snout.stroke(ClarusInk.headLine, lineWidth: 0.6 * u)
            skull.fill(headFill)
            snout.fill(headFill)
            // Blush, nose.
            Ellipse().fill(ClarusInk.blush.opacity(0.45 + 0.4 * Double(k.joy)))
                .grid(12.75 - 0.75 * turn, 7.5, 1.2, 0.7, u)
            RoundedRectangle(cornerRadius: 0.4 * u, style: .continuous).fill(ClarusInk.spot)
                .grid(muzzle.x + (muzzleSize.width / 2 - 0.5) * (1 - turn), muzzle.y - 0.6 + 0.1 * turn, 1.05, 0.8, u)
            // Mouth: open and pink with joy (and for "Moof!"); the tongue lolls out on its back.
            if mouthOpen > 0.05 {
                Ellipse().fill(castColor(0x3A1F25))
                    .overlay(alignment: .bottom) { Ellipse().fill(ClarusInk.tongue).frame(height: 0.55 * u).padding(.horizontal, 0.15 * u) }
                    .clipShape(Ellipse())
                    .grid(muzzle.x + 0.35 * (1 - turn), muzzle.y + 0.95, 1.4, 1.0 * mouthOpen + 0.01, u)
            }
            // The tongue: lolls out on its back (askew, so it reads as a tongue and not a stick), and while it pants.
            if tongueOut > 0.01 {
                Capsule().fill(ClarusInk.tongue)
                    .overlay(Capsule().strokeBorder(castColor(0xC2506A), lineWidth: 0.25 * u))
                    .frame(width: 0.95 * u, height: (1.4 * tongueOut + 0.01) * u)
                    .rotationEffect(.degrees(-22), anchor: .top)
                    .position(x: (muzzle.x + 0.3) * u, y: (muzzle.y + 0.75 + 0.7 * tongueOut) * u)
                    .opacity(Double(castClamp(tongueOut * 3)))
            }
            // Eyes.
            ClarusEye(unit: u, open: open, alert: alert, joy: k.joy, lid: lid, dizzy: castClamp((k.crash - 0.5) / 0.2))
                .position(x: eyeNear.x * u, y: eyeNear.y * u)
            if turnShown > 0.001 {
                ClarusEye(unit: u, open: open, alert: alert, joy: k.joy, lid: lid, dizzy: 0)
                    .position(x: eyeFar.x * u, y: eyeFar.y * u)
                    .opacity(turnShown)
            }
            if brow > 0.01 {
                Capsule().fill(ClarusInk.spot)
                    .frame(width: 1.35 * u, height: 0.48 * u)
                    .rotationEffect(.degrees(-40))
                    .position(x: (eyeNear.x + 0.05) * u, y: (eyeNear.y - 1.25) * u)
                    .opacity(Double(brow))
                // …and a nervous drop of sweat by the forehead.
                ClarusDrop()
                    .fill(LinearGradient(colors: [castColor(0xBFEAFF), castColor(0x4FB3F0)], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .bottom) { Circle().fill(.white.opacity(0.85)).frame(width: 0.34 * u, height: 0.34 * u).offset(x: -0.12 * u, y: -0.3 * u) }
                    .frame(width: 1.0 * u, height: 1.45 * u)
                    .position(x: 14.0 * u, y: 3.9 * u)
                    .opacity(Double(brow))
            }
            if s.working, s.activity == .write, k.crash < 0.001, k.lie < 0.3 {
                // Writing: a pencil, held in the mouth.
                ClarusPencil(unit: u).frame(width: 3.9 * u, height: 1.0 * u)
                    .rotationEffect(.degrees(12 + 4 * sin(k.t * 2 * .pi * 2)))
                    .position(x: 14.45 * u, y: 8.95 * u)
            }
            // The near ear: black and floppy, with a sheen where it hangs from and a grey rim (seen on the black notch
            // when it sticks out).
            ClarusEar().fill(LinearGradient(colors: [ClarusInk.earTop, ClarusInk.spot], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)))
                .overlay(ClarusEar().stroke(ClarusInk.earRim, lineWidth: 0.3 * u))
                .frame(width: 1.9 * u, height: 3.4 * u)
                .rotationEffect(.degrees(earAngle), anchor: .top)
                .position(x: (10.55 - 0.7 * turn) * u, y: (4.2 + 1.7) * u)
        }
        .rotationEffect(.degrees(angle), anchor: UnitPoint(x: Self.neck.x / 16, y: Self.neck.y / 16))
        .offset(x: dx * u, y: dy * u)
    }

    // MARK: Props

    @ViewBuilder
    private func props(_ u: CGFloat, _ k: ClarusLook) -> some View {
        if s.working, let activity = s.activity, k.crash < 0.001, k.lie < 0.3 {
            switch activity {
            case .read:
                // Nose down over a page.
                ClarusPage(unit: u).frame(width: 2.6 * u, height: 3.2 * u)
                    .rotationEffect(.degrees(8))
                    .position(x: 14.2 * u, y: 12.85 * u)
            case .write:
                EmptyView() // the pencil is in its mouth (`head`)
            case .run where k.striding:
                // Trotting on the spot, kicking up dust.
                ForEach(0..<2, id: \.self) { i in
                    let phase = (k.t * 1.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                    SoftEllipse(color: castColor(0xC9C2B4), opacity: 0.9)
                        .grid(2.4 - 2.2 * CGFloat(phase), 13.9 - 0.8 * CGFloat(phase), 1.5 + 1.2 * CGFloat(phase), 1.1 + 0.8 * CGFloat(phase), u)
                        .opacity(1 - phase)
                }
            case .web:
                // A globe to chase, rolling at its front hooves.
                let spin = CGFloat(sin(k.t * 2 * .pi * 0.9))
                ZStack {
                    Circle().fill(RadialGradient(colors: [castColor(0x8FDDFF), castColor(0x2A86D8)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 1.6 * u))
                    Ellipse().stroke(.white.opacity(0.9), lineWidth: 0.5 * u).frame(width: (0.5 + 1.1 * abs(spin)) * u)
                    Capsule().fill(.white.opacity(0.9)).frame(height: 0.5 * u)
                    Circle().strokeBorder(ClarusInk.line, lineWidth: 0.3 * u)
                }
                .clipShape(Circle())
                .grid(13.3, 12.95, 3.1, 3.1, u)
            case .delegate:
                // A calf trots along.
                let step = sin(k.t * 2 * .pi * 2.6)
                ClarusCalf(unit: u * 0.42, step: step)
                    .frame(width: 16 * u * 0.42, height: 16 * u * 0.42)
                    .position(x: 13.0 * u, y: (14.5 - 8 * 0.42 + 0.05) * u)
            case .think, .run:
                EmptyView()
            }
        }
    }

    /// Text that must not be mirrored: "Moof!" on the leap, a "?" while it thinks.
    private func captions(_ u: CGFloat, _ k: ClarusLook) -> some View {
        let moof = castClamp((k.leap - 0.35) / 0.35) * (1 - k.crash)
        let pondering: CGFloat = (s.working && s.activity == .think && k.crash < 0.01) ? (1 - k.leap) * (1 - k.lie) : 0
        let mirror = { (x: CGFloat) in k.facingLeft ? 16 - x : x }
        return ZStack(alignment: .topLeading) {
            if moof > 0.001 {
                Text("Moof!")
                    .font(.system(size: 2.7 * u, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .scaleEffect(0.7 + 0.3 * moof)
                    .position(x: mirror(10.2) * u, y: (1.9 - 1.5 * k.leap) * u)
                    .opacity(Double(moof))
            }
            if pondering > 0.001 {
                Text("?")
                    .font(.system(size: 3.0 * u, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .position(x: mirror(15.0) * u, y: 2.4 * u)
                    .opacity(Double(pondering))
            }
        }
    }
}

/// The round skull, in figure coordinates (the shape spans the whole 16 × 16 frame, so a gradient on it is shared with
/// the muzzle's).
private struct ClarusSkull: Shape {
    var unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        return Path(ellipseIn: CGRect(x: (11.6 - 2.8) * u, y: (6.1 - 2.6) * u, width: 5.6 * u, height: 5.2 * u))
    }
}

/// The muzzle, in figure coordinates: it swings round from profile to three-quarter view.
private struct ClarusSnout: Shape {
    var center: CGPoint
    var size: CGSize
    var unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        return Path(roundedRect: CGRect(x: (center.x - size.width / 2) * u, y: (center.y - size.height / 2) * u,
                                        width: size.width * u, height: size.height * u),
                    cornerRadius: 1.15 * u, style: .continuous)
    }
}

/// A floppy ear, hanging from its top.
private struct ClarusEar: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        path.move(to: CGPoint(x: rect.minX + w * 0.3, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.7, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.minX + w * 0.5, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX + w * 0.15, y: rect.minY + h * 0.45),
                      control2: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX + w * 0.3, y: rect.minY),
                      control1: CGPoint(x: rect.minX, y: rect.maxY),
                      control2: CGPoint(x: rect.minX - w * 0.15, y: rect.minY + h * 0.45))
        path.closeSubpath()
        return path
    }
}

/// The black tuft at the end of the tail (a flame-like drop, pointing away from the tail).
private struct ClarusTuft: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.maxX + rect.width * 0.2, y: rect.minY + rect.height * 0.45), control2: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.maxY), control2: CGPoint(x: rect.minX - rect.width * 0.2, y: rect.minY + rect.height * 0.45))
        path.closeSubpath()
        return path
    }
}

/// A drop of sweat, point up.
private struct ClarusDrop: Shape {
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

/// An eye: a black bead with a glint. Shut it's a little arc (a happy one, upside down, with joy); `lid` cuts it flat
/// on top (sulking, drowsy); `dizzy` makes it an X (on its back after the meltdown).
private struct ClarusEye: View {
    let unit: CGFloat
    let open: CGFloat
    let alert: CGFloat
    let joy: CGFloat
    let lid: CGFloat
    let dizzy: CGFloat

    var body: some View {
        let u = unit
        let w = (0.95 + 0.2 * alert) * u, h = (1.3 + 0.25 * alert) * u
        let stroke = StrokeStyle(lineWidth: 0.5 * u, lineCap: .round, lineJoin: .round)
        ZStack {
            if dizzy > 0.5 {
                Path { path in
                    path.move(to: CGPoint(x: 0.35 * u, y: 0.4 * u))
                    path.addLine(to: CGPoint(x: 1.25 * u, y: 1.3 * u))
                    path.move(to: CGPoint(x: 1.25 * u, y: 0.4 * u))
                    path.addLine(to: CGPoint(x: 0.35 * u, y: 1.3 * u))
                }
                .stroke(ClarusInk.spot, style: stroke)
                .frame(width: 1.6 * u, height: 1.7 * u)
            } else if joy > 0.5 && open > 0.3 {
                // Happy: an upturned arc.
                Path { path in
                    path.move(to: CGPoint(x: 0.25 * u, y: 1.05 * u))
                    path.addQuadCurve(to: CGPoint(x: 1.25 * u, y: 1.05 * u), control: CGPoint(x: 0.75 * u, y: 0.05 * u))
                }
                .stroke(ClarusInk.spot, style: stroke)
                .frame(width: 1.5 * u, height: 1.4 * u)
            } else if open < 0.3 {
                // Shut: a downturned arc.
                Path { path in
                    path.move(to: CGPoint(x: 0.25 * u, y: 0.55 * u))
                    path.addQuadCurve(to: CGPoint(x: 1.25 * u, y: 0.55 * u), control: CGPoint(x: 0.75 * u, y: 1.35 * u))
                }
                .stroke(ClarusInk.spot, style: stroke)
                .frame(width: 1.5 * u, height: 1.4 * u)
            } else {
                let shown = min(1, open) * (1 - 0.45 * lid)
                ZStack {
                    Ellipse().fill(ClarusInk.spot).frame(width: w, height: h)
                    Circle().fill(.white).frame(width: 0.36 * u, height: 0.36 * u).offset(x: 0.16 * u, y: -0.24 * u)
                }
                .mask(alignment: .bottom) { Rectangle().frame(width: w, height: h * shown) }
                .frame(width: w, height: h)
                if lid > 0.05 {
                    Capsule().fill(ClarusInk.spot)
                        .frame(width: w + 0.4 * u, height: 0.42 * u)
                        .offset(y: h / 2 - h * shown)
                        .opacity(Double(castClamp(lid * 2)))
                }
            }
        }
        .frame(width: 1.7 * u, height: 1.8 * u)
    }
}

/// A page with three lines, for reading.
private struct ClarusPage: View {
    let unit: CGFloat

    var body: some View {
        let u = unit
        ZStack {
            RoundedRectangle(cornerRadius: 0.25 * u).fill(.white)
            RoundedRectangle(cornerRadius: 0.25 * u).strokeBorder(ClarusInk.line, lineWidth: 0.32 * u)
            VStack(alignment: .leading, spacing: 0.35 * u) {
                ForEach([1.5, 1.5, 0.95] as [CGFloat], id: \.self) { w in
                    Capsule().fill(castColor(0x5B6470)).frame(width: w * u, height: 0.5 * u)
                }
            }
            .frame(width: 1.5 * u, alignment: .leading)
        }
    }
}

/// A yellow pencil lying on its side, point to the right.
private struct ClarusPencil: View {
    let unit: CGFloat

    var body: some View {
        let u = unit
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 0.25 * u).fill(castColor(0xF58FAE)).frame(width: 0.55 * u)
            Rectangle().fill(castColor(0xAEB4BB)).frame(width: 0.3 * u)
            Rectangle().fill(LinearGradient(colors: [castColor(0xFFD65A), castColor(0xEDB023)], startPoint: .top, endPoint: .bottom))
            ClarusPencilTip().fill(castColor(0xF2D6A8)).frame(width: 0.85 * u)
                .overlay(alignment: .trailing) { ClarusPencilTip().fill(ClarusInk.spot).frame(width: 0.3 * u, height: 0.35 * u) }
        }
    }
}

private struct ClarusPencilTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The calf that comes along for sub-agents: Clarus in small, simplified, trotting (`step` −1…1).
private struct ClarusCalf: View {
    let unit: CGFloat
    let step: Double

    var body: some View {
        let u = unit
        ZStack(alignment: .topLeading) {
            ForEach(Array([(3.8, 1.0), (5.0, -1.0), (8.6, -1.0), (9.8, 1.0)].enumerated()), id: \.offset) { _, legSpec in
                RoundedRectangle(cornerRadius: 0.7 * u, style: .continuous).fill(ClarusInk.fur)
                    .overlay(alignment: .bottom) { Rectangle().fill(ClarusInk.hoof).frame(height: 0.9 * u) }
                    .clipShape(RoundedRectangle(cornerRadius: 0.7 * u, style: .continuous))
                    .frame(width: 1.5 * u, height: 4.0 * u)
                    .rotationEffect(.degrees(22 * legSpec.1 * step), anchor: .top)
                    .position(x: legSpec.0 * u, y: 12.5 * u)
            }
            RoundedRectangle(cornerRadius: 2.2 * u, style: .continuous).fill(ClarusInk.fur)
                .overlay {
                    Circle().fill(ClarusInk.spot).grid(3.2, 1.6, 2.4, 2.4, u)
                        .frame(width: 8.4 * u, height: 4.6 * u, alignment: .topLeading)
                        .mask { RoundedRectangle(cornerRadius: 1.8 * u, style: .continuous).padding(0.5 * u) }
                }
                .grid(6.8, 10.2, 8.4, 4.6, u)
            Circle().fill(ClarusInk.fur).grid(12.2, 7.0, 5.2, 5.2, u)
            RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous).fill(ClarusInk.fur).grid(14.4, 8.3, 3.0, 2.3, u)
            RoundedRectangle(cornerRadius: 0.4 * u).fill(ClarusInk.spot).grid(15.4, 7.7, 1.1, 0.9, u)
            Ellipse().fill(ClarusInk.spot).grid(13.1, 6.6, 1.1, 1.4, u)
            ClarusEar().fill(ClarusInk.spot).frame(width: 1.9 * u, height: 3.2 * u)
                .rotationEffect(.degrees(20), anchor: .top)
                .position(x: 11.2 * u, y: 6.6 * u)
        }
    }
}

extension MascotVoice {
    /// "Moof!" — for everything, which is the joke: tone, punctuation and *stage directions* do the talking, a bracketed
    /// translation now and then lands the punchline, and the old Page Setup dialog (portrait, landscape, flip, invert,
    /// reduce or enlarge, the printable area) supplies the gags. Loudness is a print scale: "moof (at 25%)".
    static let clarus = MascotVoice(
        start: ["Moof!", "*trots in, tail up* Moof!", "Moof? *sniffs the new task*", "MOOF! *bounces on all fours*",
                "*stretches, front hooves first* Moof.", "Moof. (Page Setup: OK.)", "*checks orientation* Portrait. Moof.",
                "Moof moof! *paws the ground*", "*one ear flops up* Moof?", "Moo— Woo— Moof! (Warming up.)",
                "Moof. (US Letter, 100%. Ready.)", "*shakes off the dust* Moof!", "*clip-clops into frame* Moof.",
                "Moof! (Dog enthusiasm, cow patience.)", "*taps a hoof twice* Moof!", "Moof. *lines up with the margins*"],
        working: ["Moof… moof… moof…", "*busy moofing*", "*chews cud thoughtfully* Moof.", "Mmmmoof.",
                  "*trots a small circle* Moof.", "*tail swish* …moof.", "Moof? Moof. Moof!", "*quiet, working moof*",
                  "Moof. (Don't rush a dogcow.)", "*hums* moof-moof-moof", "*turns landscape for a better view*",
                  "Moof. (Halfway. Roughly.)", "moof (at 25%, so as not to disturb)", "*one ear up, one ear working*",
                  "*grazes on the problem* Moof.", "Moof. *precision bitmap alignment*", "*nose down, tail up* Moof.",
                  "*steady clip-clop* moof… moof…"],
        byActivity: [
            .read: ["*sniffs the page* Moof.", "*reads with one ear up* Moof.", "*nose to the paper* Mooof…",
                    "*turns the page with a hoof*", "Moof. (Reading at 400%.)", "*chews the corner of the page* moof.",
                    "Moof? (So many words. None are moof.)", "*mouths along* moof… moof… moof…"],
            .write: ["*pencil in mouth* Mmf-moof.", "Mmf! (Can't moof. Holding a pencil.)", "*writes 'moof' in the margin*",
                     "*hoofprints all over the page*", "*chews the pencil a little* Moof.", "*neat handwriting, for a hoof*",
                     "Moof. (Within the printable area.)", "*erases a moof, writes a better one*"],
            .run: ["*trots off* Moof-moof-moof!", "*gallops on the spot* Moof!", "*hooves clatter* MOOF!",
                   "*kicks up dust* Moof!", "Moofmoofmoofmoof! (Fast moofs.)", "*runs it, ears flapping* Moof!",
                   "Moof! (Herding the processes.)", "*a stampede of one* MOOF!"],
            .web: ["*chases the globe* Moof!", "*noses the world along* Moof.", "Moof? (Is the internet a big field?)",
                   "*rolls the globe with a hoof*", "Moof! (Fetching!) *wags*", "*sniffs out a link* Moof.",
                   "*grazes the web* moof… moof…", "*downloads unlimited fonts* Moof."],
            .delegate: ["Moof! *calls the calf over*", "*a tiny moof answers* moof!", "Moof moof. (Teamwork, little one.)",
                        "*big proud moof, tiny moof back*", "*the herd gathers* Moof!", "Moof! (Many moofs, light work.)",
                        "*sends the pup-calf to fetch* Moof.", "Moof. (The calf: me, at 50%.)"],
            .think: ["*head tilt* Moof?", "*ponders, one ear up* Hmm-moof.", "*stares at nothing* …moof?",
                     "Moof? (Dog logic or cow logic?)", "*tilts head the other way* Moof.", "*chews cud, deeply* …moof.",
                     "Moof… moof? …Moof! (Got it.)", "Moof. (Portrait or landscape? Hmm.)"],
        ],
        done: ["MOOF! *happy hop*", "*proud moof*", "Moof moof! (Ta-da!)", "*prances* Moof!", "Moof! (Printed perfectly.)",
               "*victory lap* Moof-moof!", "*satisfied tail swish* Moof.", "*takes a bow* Moof.", "Moof! (No smudges. No jams.)",
               "Mooooof! (That means great job.)", "*happy hoof stamps* Moof!", "Moof! (Your turn, human.)",
               "MOOF! (At 400%, for the occasion.)", "*tail up like a flagpole* Moof!", "Moof. (Fits the page exactly.)",
               "*wags like a dog, moos like a cow*"],
        doneFailed: ["moof… (That didn't pass.)", "*sad, small moof*", "Moof? *looks at the red* …moof.", "*hides behind a hoof* moof.",
                     "*droopy ear* mooof…", "moof. (It printed upside down.)", "*tail down* Moof… sorry.",
                     "Moof?! (That wasn't the plan.)", "moof (at 25%, out of shame)", "Moof. (Page 2 of 1. Something's off.)",
                     "*sniffs the error, sneezes* moof.", "moof… (Paper jam in tray 1.)"],
        doneBlocked: ["Moof! *bumps into a gate*", "*nose against the fence* moof.", "Moof? (Not allowed in that field.)",
                      "*the gate stays shut* …moof.", "Moof. (They said no.)", "*paws at the locked door* Moof?",
                      "*indignant moof*", "Moof. (Outside the printable area.)", "*sits at the gate, waiting* moof.",
                      "MOOF? (Since when is there a fence?)"],
        approval: ["Moof? (May I?)", "*stomps a hoof* Moof!", "*looks right at you* Moof?", "*ears up, waiting* Moof.",
                   "Moof? (Print or Cancel?)", "*nudges your hand* Moof.", "MOOF? (It's important.)",
                   "*sits politely* Moof? (Please?)", "*holds out a hoof* Moof? (Deal?)", "*brings you the leash* Moof?",
                   "*points like a bird dog* Moof!", "Moof? *one hoof hovering over OK*"],
        reminder: ["Moof? …Moof?? (Still waiting.)", "*stomps again, louder* MOOF.", "*stares harder* Moof.",
                   "*taps a hoof* moof moof moof", "Moof! (Don't forget me!)", "*a long, sighing moof*",
                   "MOOOOF. (That's a reminder moof.)", "*still sitting politely* …moof?", "MOOF. (Same moof, now at 200%.)",
                   "*brings the leash again* Moof.", "*lies down by the door* …moof."],
        poked: ["Moof. (Yes?)", "Moof? *tilts head*", "*happy moof*", "Moof moof! *wiggles*", "*sniffs your cursor* Moof.",
                "*rolls over for a belly rub*", "*licks the screen* Moof.", "Moof? (Is that a treat?)", "*tail goes wiggle-wiggle*",
                "Moof! (Again! Again!)", "*boop* Moof.", "*chases the pointer* Moof!", "*leans into the scritches* Moof.",
                "Woof? Moo? …Moof."],
        annoyed: ["MOOF! (Stop that.)", "*grumpy moof*", "Moof! Moof! (Hey!)", "*stomps* MOOF.", "Moof. (Not a button. A dogcow.)",
                  "*huffs through the nose* moof.", "MOOF!! (Too many pokes.)", "*backs away* Moof?!",
                  "*ears back, hooves planted* Moof.", "*cow kick* MOOF.", "*growls, then moos* Moof."],
        limit: [
            .warning: ["Moof… (The hay is running low.)", "*checks the hay* Moof?", "Moof. (Toner low.)",
                       "Moof. (Paper tray getting empty.)", "Moof? (Should we slow down?)", "*counts the hay bales* moof.",
                       "Moof! (Pace yourself, human.)", "*rations the cud* moof.", "moof (at 75%, to save paper)"],
            .critical: ["MOOF! (Almost out!)", "*last mouthful of hay* moof…", "Moof!! (Toner critical!)",
                        "Moof. (Last page in the tray.)", "*panicked moofing*", "Moof… (The field's nearly bare.)",
                        "MOOF. (Save your work!)", "*licks the empty trough* moof?", "moof (at 10%, conserving)"],
        ],
        meltdown: ["MOOF! *flops over*", "*rolls onto its back, hooves up*", "Moof… *plays dead*", "*four hooves in the air* …moof.",
                   "Mooooof… *thud*", "fooM! (Flip Horizontal.)", "ɟooW! (Flip Vertical.)", "*page setup: inverted* MOOF.",
                   "Moof?! *topples over*", "*landscape orientation, involuntary*"],
        sulk: ["Hmph. Moof.", "*turns away* …moof.", "*tail down* No moof for you.", "Moof. (Not talking.)", "*pointedly chews grass*",
               "*sulky moof*", "*flips horizontal, away from you*", "Moof. (Still upset.)", "moof (at 10%)",
               "*grazes with its back to you*"]
    )
}

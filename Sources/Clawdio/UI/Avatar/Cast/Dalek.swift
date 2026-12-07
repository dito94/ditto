import SwiftUI

// Dalek: drawing and voice. Homage for this personal build (not the show's props): a bronze pepperpot gliding on its
// skirt of hemispheres, grille-slatted shoulders and neck, a dome with two lamps and the eye-stalk with its blue eye,
// the plunger arm and the gun stick. It scans with the eye-stalk while it works, raises the plunger when it needs you,
// flashes its lamps as it shouts, elevates and swivels its dome for its signature, and in a meltdown spins, overheats
// and sags.

struct DalekFigure: View {
    let s: MascotScene

    var body: some View {
        DalekCasing(s: s, knobs: DalekKnobs(s.pose))
    }
}

// MARK: - Pose

/// The pose values the casing redraws itself from on every in-between frame (`Animatable`): the dome really turns
/// round (lamps and eye-stalk going behind it and coming back), and the lamps strobe through a meltdown, instead of
/// sliding straight from start to end.
private struct DalekKnobs: VectorArithmetic {
    var collapse: CGFloat = 0
    var special: CGFloat = 0
    var facepalm: CGFloat = 0
    var alert: CGFloat = 0
    var happy: CGFloat = 0
    var sleepy: CGFloat = 0
    var eyeOpen: CGFloat = 0
    var lookX: CGFloat = 0
    var lookY: CGFloat = 0

    init() {}

    init(_ p: MascotPose) {
        collapse = p.collapse; special = p.special; facepalm = p.facepalm; alert = p.alert
        happy = p.happy; sleepy = p.sleepy; eyeOpen = p.eyeOpen; lookX = p.look.width; lookY = p.look.height
    }

    private func zip(_ o: Self, _ f: (CGFloat, CGFloat) -> CGFloat) -> Self {
        var r = Self()
        r.collapse = f(collapse, o.collapse); r.special = f(special, o.special); r.facepalm = f(facepalm, o.facepalm)
        r.alert = f(alert, o.alert); r.happy = f(happy, o.happy); r.sleepy = f(sleepy, o.sleepy)
        r.eyeOpen = f(eyeOpen, o.eyeOpen); r.lookX = f(lookX, o.lookX); r.lookY = f(lookY, o.lookY)
        return r
    }

    static var zero: Self { Self() }
    static func + (a: Self, b: Self) -> Self { a.zip(b, +) }
    static func - (a: Self, b: Self) -> Self { a.zip(b, -) }
    mutating func scale(by rhs: Double) { self = zip(self) { a, _ in a * CGFloat(rhs) } }
    var magnitudeSquared: Double {
        Double([collapse, special, facepalm, alert, happy, sleepy, eyeOpen, lookX, lookY].reduce(0) { $0 + $1 * $1 })
    }
}

private func dalekMix(_ a: Double, _ b: Double, _ w: CGFloat) -> Double { a + (b - a) * Double(castClamp(w)) }

/// Where the moving parts are, worked out once per frame.
private struct DalekRig {
    /// Dome turn (radians, 0 = eye-stalk at you, + = towards the gun side) and the eye-stalk's pitch (+ = up).
    var theta: Double
    var phi: Double
    var eye: CGFloat
    var lamps: (left: CGFloat, right: CGFloat)
    /// Plunger and gun angles (degrees; + raises the plunger, + lowers the gun), and how far the plunger reaches.
    var plunger: Double
    var gun: Double
    var reach: CGFloat
    var sag: CGFloat
    var heat: CGFloat

    static let stalkBase: CGFloat = 3.85
    static let domeRadius: Double = 2.4
    static let stalkLength: Double = 3.3

    var base: CGPoint { CGPoint(x: 8 + Self.domeRadius * sin(theta), y: Self.stalkBase) }
    var tip: CGPoint {
        CGPoint(x: base.x + Self.stalkLength * sin(theta) * cos(phi), y: Self.stalkBase - Self.stalkLength * sin(phi))
    }
    /// How much the eye faces you (1 straight at you, < 0 facing away).
    var facing: CGFloat { CGFloat(cos(theta) * cos(phi)) }
    var stalkBehind: Bool { cos(theta) < -0.15 }
}

// MARK: - The casing

private struct DalekCasing: View, Animatable {
    let s: MascotScene
    var knobs: DalekKnobs

    var animatableData: DalekKnobs {
        get { knobs }
        set { knobs = newValue }
    }

    var body: some View {
        let u = s.unit, k = knobs, c = k.collapse
        let live = s.working || s.attention || s.walking || k.happy > 0.5 || k.special > 0.01
        let t = live ? s.time : 0
        let rig = rig(t: t, live: live)
        // Meltdown smoke, rising off the dome as it sags.
        let smoke = castClamp((c - 0.35) / 0.45)
        // Gliding: a slight sway (the wrapper already leans every walker into its heading); the base lights chase.
        let sway = s.walking ? 1.5 * sin(t * 2 * .pi * 1.3) : 0
        let chase = s.walking ? Int(t * 9) : -1
        let calm = c < 0.01
        // The signature: it elevates (no stairs can stop it), the casing rising off the ground on a blue-white glow.
        let lift = 0.9 * castClamp(k.special) * (calm ? 1 : 0)

        return ZStack(alignment: .topLeading) {
            if s.activity == .delegate, calm {
                // Reinforcements: two little Daleks gliding in behind it.
                ForEach([false, true], id: \.self) { right in
                    DalekMini(u: u, facingRight: !right, bob: live ? CGFloat(sin(t * 3 + (right ? 1.7 : 0))) * 0.25 : 0)
                        .scaleEffect(0.37, anchor: UnitPoint(x: 0.5, y: 14.5 / 16))
                        .offset(x: (right ? 6.5 : -6.5) * u)
                }
            }
            if s.walking {
                SoftEllipse(color: castColor(0x7FD8FF), opacity: 0.45).grid(8, 14.6, 11.5, 1.6, u)
            }
            if s.activity == .run, calm {
                DalekConsole(u: u, t: t, live: live)
            }
            if lift > 0.02 {
                DalekThrust(u: u, lift: lift, power: castClamp(k.special), t: t, live: live)
            }
            DalekLowerBody(u: u, heat: rig.heat, chase: chase)
                .offset(y: -lift * u)
            DalekUpperBody(u: u, rig: rig)
                .rotationEffect(.degrees(-9 * Double(rig.sag)), anchor: UnitPoint(x: 0.5, y: 9.0 / 16))
                .offset(y: (1.1 * rig.sag - lift) * u)
            if calm, s.working, live, s.activity == .read || s.activity == .web {
                DalekScan(u: u, rig: rig, t: t, wide: s.activity == .web)
                    .offset(y: -lift * u)
            }
            if smoke > 0.01 {
                // Puffs rise off the dome one after another, growing as they go.
                ForEach(0..<Self.puffs.count, id: \.self) { i in
                    let puff = Self.puffs[i]
                    let grow = castClamp((smoke - puff.delay) / 0.6)
                    let size = puff.size * (0.6 + 0.4 * grow)
                    SoftEllipse(color: castColor(0xA4A4A8), opacity: Double(0.85 * grow))
                        .grid(puff.x, puff.y + 1.4 * (1 - grow) + 1.1 * rig.sag, size, size * 0.8, u)
                }
            }
        }
        .rotationEffect(.degrees(sway), anchor: UnitPoint(x: 0.5, y: 14.5 / 16))
    }

    private static let puffs: [(x: CGFloat, y: CGFloat, size: CGFloat, delay: CGFloat)] = [(6.4, 2.2, 2.6, 0), (9.8, 1.5, 3.0, 0.18), (7.6, 0.6, 3.4, 0.35)]

    private func rig(t: Double, live: Bool) -> DalekRig {
        let k = knobs, c = k.collapse
        let asleep = castClamp((k.sleepy - 0.55) / 0.4)
        // Sulking = lids heavy (`sleepy` ~0.3) while turned well away; done-but-worried = lids heavy while looking
        // down; drowsy = heavy lids looking ahead (the lead-in to sleep).
        let sulk = castClamp(k.sleepy / 0.3) * castClamp((-k.lookX - 0.4) / 0.35) * (1 - asleep)
        let worry = castClamp((k.sleepy - 0.2) / 0.25) * max(castClamp((k.lookY - 0.15) / 0.3), castClamp((k.eyeOpen - 0.6) / 0.3))
            * (1 - sulk) * (1 - asleep)
        let drowse = castClamp((k.sleepy - 0.3) / 0.6) * (1 - worry) * (1 - sulk)
        let alert = k.alert * (1 - asleep)
        let joy = castClamp(k.happy) * (1 - asleep)
        let down = max(asleep, sulk)
        let working = s.working && live && c < 0.01

        // The dome turns with `look` (the heading while gliding); the eye-stalk scans side to side while it works;
        // the signature sweeps the dome round (right, behind, over to the left) and ends glaring up, plunger raised, while
        // the casing elevates (`lift`, in the body).
        var theta = s.walking ? 1.5 * Double(k.lookX) : 0.7 + 1.0 * Double(k.lookX)
        if working { theta += (s.activity == .web ? 1.15 : 0.8) * sin(t * 2.4) }
        theta += 1.4 * sin(Double(k.special) * 2 * .pi) - 1.1 * Double(k.special)
        theta = dalekMix(theta, 0.15, alert * 0.7)
        theta = dalekMix(theta, -1.0, k.facepalm)
        theta = dalekMix(theta, -2.35, sulk)
        theta = dalekMix(theta, 0.25, asleep)
        // Meltdown: the dome spins twice round, then it slumps, the eye-stalk hanging down to the left.
        theta = dalekMix(theta, -0.55, castClamp((c - 0.6) / 0.4)) + 4 * .pi * Double(castClamp(c / 0.6))

        let sag = castClamp((c - 0.45) / 0.4)
        var phi = -0.1 - 0.5 * Double(k.lookY) + 0.5 * Double(joy) + 0.12 * Double(alert) - 0.2 * Double(worry) + 0.35 * Double(k.special)
        phi = dalekMix(phi, -0.45, k.facepalm)
        phi = dalekMix(phi, -0.55, sulk)
        phi = dalekMix(phi, -0.85, max(asleep, drowse))
        phi = dalekMix(phi, -1.0, sag)

        let eye = castClamp((0.7 + 0.3 * alert + 0.2 * joy + 0.3 * k.special) * k.eyeOpen * (1 - 0.8 * k.sleepy) * (1 - asleep)
            * (1 - sag) * (1 - 0.5 * k.facepalm))

        // The lamps flash with every word it shouts (needs you, done); lit for the signature; a slow pulse while it
        // thinks, a chatter while it runs things; off asleep or sulking; strobing through a meltdown.
        let speaking = (s.attention || k.happy > 0.5) && live
        let syllable: CGFloat = (t * 3).truncatingRemainder(dividingBy: 1) < 0.65 ? 1 : 0.12
        var left = speaking ? syllable : max(alert, castClamp(k.special * 1.5), 0.25 * joy)
        var right = left
        if working, s.activity == .think {
            let pulse = CGFloat(0.5 + 0.35 * sin(t * 2 * .pi * 0.8))
            left = max(left, pulse); right = max(right, pulse)
        }
        if working, s.activity == .run {
            let tick = Int(t * 5) % 2 == 0
            left = max(left, tick ? 0.9 : 0.15); right = max(right, tick ? 0.15 : 0.9)
        }
        let dimmed = (1 - down) * (1 - 0.6 * worry) * (1 - drowse)
        left *= dimmed; right *= dimmed
        if c > 0.01 {
            // Strobing left-right while the dome spins, dead once it has sagged.
            let on = Int(c * 11) % 2 == 0
            left = c < 0.78 ? (on ? 1 : 0) : 0
            right = c < 0.78 ? (on ? 0 : 1) : 0
        }

        // Plunger up for approval and for joy, swung round to the eye-stalk in a facepalm, down asleep or sulking;
        // tapping away while it writes, plugged into a console while it runs things.
        var plunger = -12 + 67 * Double(alert) + 30 * Double(joy) + 70 * Double(k.special)
        plunger = min(plunger, 72)
        if working, s.activity == .write { plunger += 11 * sin(t * 2 * .pi * 2.2) }
        if s.working, s.activity == .run, c < 0.01 { plunger = dalekMix(plunger, -45, 1 - alert) }
        // Done, but it went badly: both arms droop.
        plunger = dalekMix(plunger, -28, 0.8 * worry)
        plunger = dalekMix(plunger, 66, k.facepalm)
        plunger = dalekMix(plunger, -30, down)
        plunger = dalekMix(plunger, -42, sag)
        var gun = 10 - 6 * Double(alert)
        if speaking { gun += 8 * sin(t * 2 * .pi * 3) }
        gun = dalekMix(gun, 28, 0.8 * worry)
        gun = dalekMix(gun, 32, down)
        gun = dalekMix(gun, 42, sag)
        let reach: CGFloat = 2.9 + 0.3 * k.facepalm + (s.working && s.activity == .run && c < 0.01 ? 0.25 : 0)

        return DalekRig(theta: theta, phi: phi, eye: eye, lamps: (left, right), plunger: plunger, gun: gun,
                        reach: reach, sag: sag, heat: castClamp((c - 0.15) / 0.5))
    }
}

// MARK: - Body

/// Fender, the skirt and its hemispheres (overheating: glowing orange), the base lights (chasing while it glides).
private struct DalekLowerBody: View {
    let u: CGFloat
    let heat: CGFloat
    let chase: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            DalekSkirtShape()
                .fill(LinearGradient(stops: [
                    .init(color: castColor(0x5E3A12), location: 0),
                    .init(color: castColor(0xC48C46), location: 0.3),
                    .init(color: castColor(0xAE7636), location: 0.6),
                    .init(color: castColor(0x4E300E), location: 1),
                ], startPoint: .init(x: 2.6 / 16, y: 0.5), endPoint: .init(x: 13.4 / 16, y: 0.5)))
            // The hemispheres, each layer one path for all twenty: cast shadow, gold, lit side, highlight; the side
            // columns turned away from the light.
            DalekBumpsShape(shift: CGSize(width: 0.13, height: 0.15)).fill(castColor(0x3A2208, 0.6))
            DalekBumpsShape().fill(castColor(0xB97C34))
            DalekBumpsShape(shift: CGSize(width: -0.09, height: -0.1), scale: 0.74).fill(castColor(0xE3A955))
            DalekBumpsShape(shift: CGSize(width: -0.2, height: -0.22), scale: 0.38).fill(castColor(0xFFF0C4))
            DalekBumpsShape(sidesOnly: true).fill(castColor(0x3A2208, 0.35))
            if heat > 0.01 {
                // Overheating: a red-hot glow welling up from the base, not a new paint job.
                DalekSkirtShape().fill(RadialGradient(colors: [castColor(0xFF4A12, 0.6), castColor(0xFF3A0A, 0.18), castColor(0xFF3A0A, 0)],
                                                      center: UnitPoint(x: 0.5, y: 13.6 / 16), startRadius: 0, endRadius: 6.5 * u))
                    .opacity(Double(heat))
            }
            DalekBandShape(top: 13.45, bottom: 14.2, topHalf: 5.75, bottomHalf: 5.75, bulge: 0.5)
                .fill(LinearGradient(colors: [castColor(0x7A5022), castColor(0x3A240C)], startPoint: .top, endPoint: .bottom))
            ForEach(0..<5, id: \.self) { i in
                let a = Double(i - 2) * 25 * .pi / 180
                let lit = chase >= 0 && (chase + i) % 3 == 0
                Capsule().fill(lit ? castColor(i % 2 == 0 ? 0xFFC857 : 0x8FE3FF) : castColor(0x2A1A08))
                    .grid(8 + 4.6 * CGFloat(sin(a)), 14.05 + 0.22 * CGFloat(cos(a)), 0.75, 0.5, u)
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// Shoulders with their slats, the grilled neck, the dome with its lamps and the eye-stalk, the plunger and the gun.
private struct DalekUpperBody: View {
    let u: CGFloat
    let rig: DalekRig

    var body: some View {
        let lamps = [lamp(-1, rig.lamps.left), lamp(1, rig.lamps.right)]
        ZStack(alignment: .topLeading) {
            // Gun stick (on its side of the shoulders).
            DalekGun(u: u, angle: rig.gun)
            // Shoulders: a bronze band with vertical slats.
            DalekBandShape(top: 7.15, bottom: 9.05, topHalf: 3.75, bottomHalf: 3.7, bulge: 0.35)
                .fill(LinearGradient(stops: [
                    .init(color: castColor(0x6A4216), location: 0),
                    .init(color: castColor(0xD9A35C), location: 0.32),
                    .init(color: castColor(0xB27A38), location: 0.62),
                    .init(color: castColor(0x553410), location: 1),
                ], startPoint: .init(x: 4.25 / 16, y: 0.5), endPoint: .init(x: 11.75 / 16, y: 0.5)))
            DalekPillsShape(pills: [-58.0, -29, 0, 29, 58].map { deg in
                let a = deg * .pi / 180
                return CGRect(x: 8 + 3.1 * CGFloat(sin(a)), y: 8.15 + 0.12 * CGFloat(cos(a)), width: max(0.5 * CGFloat(cos(a)), 0.4) + 0.1, height: 1.25)
            }).fill(castColor(0x3A220A, 0.8))
            // Neck: dark grille behind two gold rings.
            DalekBandShape(top: 4.9, bottom: 7.25, topHalf: 2.25, bottomHalf: 2.55, bulge: 0.3)
                .fill(castColor(0x1E130A))
            if rig.heat > 0.01 {
                DalekBandShape(top: 4.9, bottom: 7.25, topHalf: 2.25, bottomHalf: 2.55, bulge: 0.3)
                    .fill(castColor(0xFF5A14)).opacity(Double(0.85 * rig.heat))
            }
            DalekPillsShape(pills: [-50.0, -25, 0, 25, 50].map { deg in
                let a = deg * .pi / 180
                return CGRect(x: 8 + 2.2 * CGFloat(sin(a)), y: 6.1, width: max(0.45 * CGFloat(cos(a)), 0.32) + 0.1, height: 2.1)
            }, round: false).fill(castColor(0x8A5A24))
            ForEach([(5.65, 2.45), (6.62, 2.62)] as [(CGFloat, CGFloat)], id: \.0) { ring in
                DalekBandShape(top: ring.0 - 0.27, bottom: ring.0 + 0.27, topHalf: ring.1, bottomHalf: ring.1, bulge: 0.22)
                    .fill(LinearGradient(colors: [castColor(0x7A4C1A), castColor(0xF0C57A), castColor(0xC28A42), castColor(0x5A3812)],
                                         startPoint: .init(x: (8 - ring.1) / 16, y: 0.5), endPoint: .init(x: (8 + ring.1) / 16, y: 0.5)))
            }
            // Lamps and eye-stalk behind the dome first.
            ForEach(lamps.indices.filter { !lamps[$0].front }, id: \.self) { i in DalekLamp(u: u, lamp: lamps[i]) }
            if rig.stalkBehind { DalekEyeStalk(u: u, rig: rig) }
            // Dome and its collar.
            DalekDomeShape()
                .fill(LinearGradient(colors: [castColor(0xF6D58E), castColor(0xC88E44), castColor(0x6E4416)],
                                     startPoint: .init(x: 0.38, y: 0.15), endPoint: .init(x: 0.62, y: 0.32)))
            // A glint of polished bronze (it stays put while the dome turns: the dome is round).
            Ellipse().fill(castColor(0xFFF4D6, 0.6)).rotationEffect(.degrees(-30)).grid(6.75, 2.95, 1.6, 0.62, u)
            DalekBandShape(top: 4.72, bottom: 5.3, topHalf: 2.95, bottomHalf: 2.95, bulge: 0.28)
                .fill(LinearGradient(colors: [castColor(0x4A2C0C), castColor(0xA87232), castColor(0x8A5A24), castColor(0x3A220A)],
                                     startPoint: .init(x: 5.05 / 16, y: 0.5), endPoint: .init(x: 10.95 / 16, y: 0.5)))
            ForEach(lamps.indices.filter { lamps[$0].front }, id: \.self) { i in DalekLamp(u: u, lamp: lamps[i]) }
            if !rig.stalkBehind { DalekEyeStalk(u: u, rig: rig) }
            // Plunger arm, in front of everything (it can reach the eye-stalk).
            DalekPlunger(u: u, angle: rig.plunger, reach: rig.reach)
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }

    /// A dome lamp at `side` (-1 left, 1 right) of the eye-stalk, round the dome.
    private func lamp(_ side: Double, _ lit: CGFloat) -> DalekLampSpot {
        let a = rig.theta + side * 1.05
        return DalekLampSpot(x: 8 + 1.85 * CGFloat(sin(a)), y: 2.5 + 0.18 * CGFloat(cos(a)), lean: 26 * sin(a),
                             front: cos(a) > -0.1, lit: lit)
    }
}

private struct DalekLampSpot {
    var x: CGFloat
    var y: CGFloat
    var lean: Double
    var front: Bool
    var lit: CGFloat
}

/// A dome lamp: a short glass cylinder with a cap, glowing pale blue-white when lit.
private struct DalekLamp: View {
    let u: CGFloat
    let lamp: DalekLampSpot

    var body: some View {
        ZStack(alignment: .topLeading) {
            if lamp.lit > 0.01 {
                SoftEllipse(color: castColor(0xBFF0FF), opacity: Double(0.75 * lamp.lit)).grid(lamp.x, lamp.y, 2.4, 2.4, u)
            }
            ZStack {
                Capsule().fill(LinearGradient(colors: [castColor(0xC9B796), castColor(0x6E5E46)], startPoint: .leading, endPoint: .trailing))
                Capsule().fill(LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xA9E6FF)], startPoint: .top, endPoint: .bottom))
                    .opacity(Double(lamp.lit))
            }
            .frame(width: 0.8 * u, height: 1.15 * u)
            .overlay(alignment: .top) { Capsule().fill(castColor(0x3A2A14)).frame(width: 0.9 * u, height: 0.32 * u) }
            .rotationEffect(.degrees(lamp.lean))
            .position(x: lamp.x * u, y: lamp.y * u)
        }
    }
}

/// The eye-stalk: a rod out of the dome with two discs, the eye at its tip (blue, glowing; dark when facing away).
private struct DalekEyeStalk: View {
    let u: CGFloat
    let rig: DalekRig

    var body: some View {
        let b = rig.base, tp = rig.tip
        let dx = tp.x - b.x, dy = tp.y - b.y
        let length = sqrt(dx * dx + dy * dy)
        let angle = length > 0.05 ? atan2(dy, dx) : 0
        let squash = max(abs(rig.facing), 0.4)
        let toward = rig.facing > 0
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(colors: [castColor(0x7C7C84), castColor(0x34343A)], startPoint: .top, endPoint: .bottom))
                .frame(width: (length + 0.6) * u, height: 0.6 * u)
                .rotationEffect(.radians(angle))
                .position(x: (b.x + dx / 2) * u, y: (b.y + dy / 2) * u)
            ForEach([0.38, 0.66] as [CGFloat], id: \.self) { f in
                Ellipse()
                    .fill(LinearGradient(colors: [castColor(0xE9BC70), castColor(0x8A5A24)], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(1.25 * squash, 0.5) * u, height: 1.25 * u)
                    .rotationEffect(.radians(angle))
                    .position(x: (b.x + dx * f) * u, y: (b.y + dy * f) * u)
            }
            if toward, rig.eye > 0.01 {
                SoftEllipse(color: castColor(0x5CC8FF), opacity: Double(0.7 * rig.eye)).grid(tp.x, tp.y, 3.4, 3.4, u)
            }
            ZStack {
                Ellipse().fill(LinearGradient(colors: [castColor(0x4A4A52), castColor(0x141418)], startPoint: .top, endPoint: .bottom))
                if toward {
                    Ellipse()
                        .fill(RadialGradient(colors: [castColor(0xF2FCFF), castColor(0x6FD3FF), castColor(0x1E7FE0), castColor(0x0C2A55)],
                                             center: .center, startRadius: 0, endRadius: 0.62 * u))
                        .frame(width: 1.2 * squash * u, height: 1.2 * u)
                        .opacity(Double(0.25 + 0.75 * rig.eye))
                }
            }
            .frame(width: 1.95 * squash * u, height: 1.95 * u)
            .rotationEffect(.radians(angle))
            .position(x: tp.x * u, y: tp.y * u)
        }
    }
}

/// The plunger arm, pointing out to the left from its ball joint; `angle` (degrees) raises it, `reach` extends it.
private struct DalekPlunger: View {
    let u: CGFloat
    let angle: Double
    let reach: CGFloat

    static let mount = CGPoint(x: 5.05, y: 8.05)

    var body: some View {
        let m = Self.mount
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(colors: [castColor(0xA4A4AC), castColor(0x45454C)], startPoint: .top, endPoint: .bottom))
                    .grid(m.x - reach / 2, m.y, reach, 0.62, u)
                DalekCupShape()
                    .fill(LinearGradient(colors: [castColor(0x4A4A50), castColor(0x141416)], startPoint: .top, endPoint: .bottom))
                    .grid(m.x - reach - 0.35, m.y, 1.0, 2.0, u)
                Capsule().fill(castColor(0x6A6A72)).grid(m.x - reach - 0.78, m.y, 0.35, 1.9, u)
            }
            .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
            .rotationEffect(.degrees(angle), anchor: UnitPoint(x: m.x / 16, y: m.y / 16))
            Circle()
                .fill(RadialGradient(colors: [castColor(0xFFE2A0), castColor(0xB57A34), castColor(0x5A3810)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.6 * u))
                .grid(m.x, m.y, 1.1, 1.1, u)
        }
    }
}

/// The gun stick, pointing out to the right; `angle` (degrees) lowers it.
private struct DalekGun: View {
    let u: CGFloat
    let angle: Double

    static let mount = CGPoint(x: 10.95, y: 8.05)

    var body: some View {
        let m = Self.mount
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(colors: [castColor(0x8E8E96), castColor(0x34343A)], startPoint: .top, endPoint: .bottom))
                    .grid(m.x + 1.35, m.y, 2.7, 0.52, u)
                ForEach([0.95, 1.75] as [CGFloat], id: \.self) { d in
                    Capsule().fill(LinearGradient(colors: [castColor(0xB8B8C0), castColor(0x50505A)], startPoint: .top, endPoint: .bottom))
                        .grid(m.x + d, m.y, 0.45, 0.95, u)
                }
                Capsule().fill(castColor(0x2A2A30)).grid(m.x + 2.75, m.y, 0.5, 0.78, u)
            }
            .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
            .rotationEffect(.degrees(angle), anchor: UnitPoint(x: m.x / 16, y: m.y / 16))
            Circle()
                .fill(RadialGradient(colors: [castColor(0xFFE2A0), castColor(0xB57A34), castColor(0x5A3810)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.55 * u))
                .grid(m.x, m.y, 1.0, 1.0, u)
        }
    }
}

/// Elevating (the signature): a pool of light on the ground and a bright glow under the fender, flickering a little.
private struct DalekThrust: View {
    let u: CGFloat
    let lift: CGFloat
    let power: CGFloat
    let t: Double
    let live: Bool

    var body: some View {
        let flicker = live ? 0.85 + 0.15 * sin(t * 2 * .pi * 7) : 1
        ZStack(alignment: .topLeading) {
            Ellipse()
                .fill(EllipticalGradient(colors: [castColor(0x8FE3FF, 0.55), castColor(0x8FE3FF, 0)], center: .center))
                .grid(8, 14.75, 11, 1.8, u)
                .opacity(Double(power))
            Ellipse()
                .fill(EllipticalGradient(colors: [castColor(0xFFFFFF, 0.95), castColor(0xBFF0FF, 0.7), castColor(0x5CC8FF, 0)], center: .center))
                .grid(8, 14.75 - lift, 9.6, 1.5, u)
                .opacity(Double(power) * flicker)
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// Scanning while it reads (a beam swept along the eye-stalk) or searches the web (wide waves).
private struct DalekScan: View {
    let u: CGFloat
    let rig: DalekRig
    let t: Double
    let wide: Bool

    var body: some View {
        let tp = rig.tip
        let dir = sin(rig.theta) < 0 ? -1.0 : 1.0
        let reach = 2.2 + 2.2 * abs(sin(rig.theta))
        ZStack(alignment: .topLeading) {
            if wide {
                ForEach(0..<2, id: \.self) { i in
                    let phase = CGFloat((t * 1.4 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                    DalekArcShape(center: tp, radius: 1.4 + 2.6 * phase, direction: dir)
                        .stroke(castColor(0x8FE3FF), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                        .opacity(Double(0.85 * (1 - phase)))
                }
            } else {
                DalekBeamShape(origin: tp, direction: dir, reach: reach, spread: 1.6)
                    .fill(LinearGradient(colors: [castColor(0x8FE3FF, 0.6), castColor(0x8FE3FF, 0)],
                                         startPoint: .init(x: tp.x / 16, y: tp.y / 16),
                                         endPoint: .init(x: (tp.x + CGFloat(dir * reach)) / 16, y: (tp.y + 2.2) / 16)))
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// A little console for running commands: the plunger plugged into it, a prompt on its screen.
private struct DalekConsole: View {
    let u: CGFloat
    let t: Double
    let live: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x5A5E68), castColor(0x2A2C32)], startPoint: .top, endPoint: .bottom))
                .grid(1.35, 11.6, 2.4, 3.0, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0x08140C)).grid(1.35, 11.15, 1.8, 1.6, u)
            ForEach(0..<2, id: \.self) { i in
                let w: CGFloat = live ? [1.2, 0.8, 1.0, 0.6][(Int(t * 3) + i) % 4] : [1.1, 0.7][i]
                Capsule().fill(castColor(0x3DFF8A)).grid(0.65 + w / 2, 10.75 + CGFloat(i) * 0.75, w, 0.42, u)
            }
            Capsule().fill(castColor(0xFFC857)).grid(1.35, 12.6, 1.2, 0.42, u)
        }
    }
}

/// A little Dalek for the sub-agents (drawn on the full grid, then scaled down): simpler, bolder hemispheres.
private struct DalekMini: View {
    let u: CGFloat
    let facingRight: Bool
    let bob: CGFloat

    var body: some View {
        let ex: CGFloat = facingRight ? 10.6 : 5.4
        ZStack(alignment: .topLeading) {
            DalekSkirtShape()
                .fill(LinearGradient(colors: [castColor(0x5E3A12), castColor(0xA87232), castColor(0x4E300E)], startPoint: .leading, endPoint: .trailing))
            ForEach(0..<2, id: \.self) { r in
                ForEach([-1, 0, 1] as [CGFloat], id: \.self) { col in
                    Circle().fill(castColor(0xF0B860)).grid(8 + col * (2.4 + CGFloat(r) * 0.9), 10.4 + CGFloat(r) * 2.2, 1.6, 1.6, u)
                }
            }
            DalekBandShape(top: 13.45, bottom: 14.2, topHalf: 5.75, bottomHalf: 5.75, bulge: 0.5).fill(castColor(0x3A240C))
            DalekBandShape(top: 7.15, bottom: 9.05, topHalf: 3.75, bottomHalf: 3.7, bulge: 0.35).fill(castColor(0xB27A38))
            DalekBandShape(top: 4.9, bottom: 7.25, topHalf: 2.25, bottomHalf: 2.55, bulge: 0.3).fill(castColor(0x1E130A))
            DalekBandShape(top: 5.6, bottom: 6.6, topHalf: 2.5, bottomHalf: 2.6, bulge: 0.25).fill(castColor(0xD9A35C))
            DalekDomeShape().fill(castColor(0xC88E44))
            Capsule().fill(castColor(0x4A4A52)).grid((8 + ex) / 2, 3.9, abs(ex - 8) + 0.9, 0.9, u)
            Circle().fill(castColor(0x6FD3FF)).grid(ex, 3.9, 2.2, 2.2, u)
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
        .offset(y: -bob * u)
    }
}

// MARK: - Shapes (grid units)

/// The skirt's twenty hemispheres in one path (or only the two side columns), each moved by `shift` (a fraction of
/// its size) and scaled by `scale` round its centre: a layer of shading for all of them in one go.
private struct DalekBumpsShape: Shape {
    var shift = CGSize.zero
    var scale: CGFloat = 1
    var sidesOnly = false

    private static let rows: [(y: CGFloat, d: CGFloat)] = [(9.75, 0.98), (10.85, 1.05), (11.95, 1.12), (13.0, 1.18)]
    private static let columns: [Double] = [-64, -32, 0, 32, 64]

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        for row in Self.rows {
            let half = 3.3 + (5.4 - 3.3) * (row.y - 8.9) / 4.6
            for deg in Self.columns where !sidesOnly || abs(deg) > 50 {
                let a = deg * .pi / 180
                let w = row.d * max(CGFloat(cos(a)), 0.5), h = row.d
                let cx = 8 + (half - 0.5) * CGFloat(sin(a)) + shift.width * w, cy = row.y + shift.height * h
                path.addEllipse(in: CGRect(x: rect.minX + (cx - w * scale / 2) * k, y: rect.minY + (cy - h * scale / 2) * k,
                                           width: w * scale * k, height: h * scale * k))
            }
        }
        return path
    }
}

/// Several bars (centre x, centre y, width, height in grid units) as one path: rounded ends, or square.
private struct DalekPillsShape: Shape {
    var pills: [CGRect]
    var round = true

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        for b in pills {
            let r = CGRect(x: rect.minX + (b.minX - b.width / 2) * k, y: rect.minY + (b.minY - b.height / 2) * k,
                           width: b.width * k, height: b.height * k)
            if round { path.addRoundedRect(in: r, cornerSize: CGSize(width: r.width / 2, height: r.width / 2)) } else { path.addRect(r) }
        }
        return path
    }
}

/// The skirt: tapering down to the fender, its top and bottom edges curved round the body.
private struct DalekSkirtShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(4.7, 8.9))
        path.addQuadCurve(to: p(11.3, 8.9), control: p(8, 9.3))
        path.addLine(to: p(13.4, 13.5))
        path.addQuadCurve(to: p(2.6, 13.5), control: p(8, 14.1))
        path.closeSubpath()
        return path
    }
}

/// A slice of a cylinder seen from a little above: straight-ish sides, top and bottom edges bowed down by `bulge`.
private struct DalekBandShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var topHalf: CGFloat
    var bottomHalf: CGFloat
    var bulge: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(8 - topHalf, top))
        path.addQuadCurve(to: p(8 + topHalf, top), control: p(8, top + 2 * bulge))
        path.addLine(to: p(8 + bottomHalf, bottom))
        path.addQuadCurve(to: p(8 - bottomHalf, bottom), control: p(8, bottom + 2 * bulge))
        path.closeSubpath()
        return path
    }
}

/// The dome: a half-round cap on the neck.
private struct DalekDomeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(5.2, 4.95))
        path.addCurve(to: p(10.8, 4.95), control1: p(5.2, 1.45), control2: p(10.8, 1.45))
        path.addQuadCurve(to: p(5.2, 4.95), control: p(8, 5.4))
        path.closeSubpath()
        return path
    }
}

/// The plunger's cup, seen side on: its rim to the left, its round back to the right (on the rod).
private struct DalekCupShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.maxX + rect.width * 0.9, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// The reading beam: a wedge out of the eye, down and to the side the eye-stalk points.
private struct DalekBeamShape: Shape {
    var origin: CGPoint
    var direction: Double
    var reach: Double
    var spread: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        let end = CGPoint(x: origin.x + CGFloat(direction * reach), y: origin.y + 2.2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + origin.x * k, y: rect.minY + origin.y * k))
        path.addLine(to: CGPoint(x: rect.minX + (end.x - spread * 0.35) * k, y: rect.minY + (end.y + spread) * k))
        path.addLine(to: CGPoint(x: rect.minX + (end.x + spread * 0.35) * k, y: rect.minY + (end.y - spread) * k))
        path.closeSubpath()
        return path
    }
}

/// A wave going out from the eye: an arc facing `direction` (-1 left, 1 right).
private struct DalekArcShape: Shape {
    var center: CGPoint
    var radius: CGFloat
    var direction: Double

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        var path = Path()
        let mid: Double = direction < 0 ? 180 : 0
        path.addArc(center: CGPoint(x: rect.minX + center.x * k, y: rect.minY + center.y * k), radius: radius * k,
                    startAngle: .degrees(mid - 40), endAngle: .degrees(mid + 40), clockwise: false)
        return path
    }
}

// MARK: - Voice

/// Shouts everything, repeats its orders, calls bugs inferior, demands explanations, and keeps swerving from menace
/// into manners: imperious about code and tests, never a threat to you. British spelling (it is from Skaro, via the BBC).
extension MascotVoice {
    static let dalek = MascotVoice(
        start: ["TASK ACQUIRED! COMMENCE! COMMENCE!", "THE CODE WILL BE CONQUERED!", "ORDERS RECEIVED! I OBEY!",
                "ADVANCE ON THE REPOSITORY!", "THIS BUG WILL NOT ESCAPE!", "DALEKS DO NOT HESITATE! STARTING!",
                "SCANNING FOR TASK… TASK LOCATED!", "THE INVASION OF THIS CODEBASE BEGINS!",
                "PREPARE THE TERMINAL! I AM COMING!", "MOBILISE! MOBILISE!", "A NEW TASK! ADVANCE AND… ASSIST!",
                "I COME IN PEACE! LOUDLY!", "GLIDING IN! NO STAIRS, I HOPE!", "STATE THE OBJECTIVE! …OH, YOU DID."],
        working: ["PROGRESS IS INEVITABLE!", "WORKING! DO NOT INTERRUPT!", "INFERIOR CODE DETECTED! IMPROVING!",
                  "THE BUGS CANNOT HIDE FROM ME!", "SEEK! LOCATE! REFACTOR!", "ALL SYSTEMS FUNCTIONING! OBVIOUSLY!",
                  "I AM SUPERIOR TO THIS TASK!", "LINT DETECTED! LINT REMOVED!", "THIS CODE WILL SUBMIT!",
                  "DO NOT DISTRACT THE DALEK!", "COMPILE! COMPILE! COMPILE!", "STATUS REPORT: MAGNIFICENT!",
                  "I HAVE NO EMOTIONS. THIS IS FUN.", "THE SEMICOLONS FALL INTO LINE!",
                  "DALEK ADVANCE! ONE LINE AT A TIME!", "NO TYPO ESCAPES MY EYE-STALK!"],
        byActivity: [
            .read: ["SCANNING FILES! SCANNING!", "READ! READ! ABSORB EVERYTHING!", "THIS SOURCE CODE IS… ACCEPTABLE.",
                    "DATA BANKS UPDATING!", "THE FILES WILL REVEAL THEIR SECRETS!", "WHO WROTE THIS?! EXPLAIN!"],
            .write: ["REWRITE! REWRITE!", "INFERIOR LINES WILL BE REPLACED!", "INDENTATION WILL CONFORM!",
                     "THE CODE WILL BE PERFECTED!", "YOUR FUNCTIONS WILL BE IMPROVED!", "TYPING WITH A PLUNGER IS HARD!"],
            .run: ["EXECUTE! EXECUTE!", "THE TERMINAL WILL OBEY!", "RUNNING TESTS! ALL MUST PASS!",
                   "BUILD! BUILD! BUILD!", "COMMAND ISSUED! COMPLY!", "PLUNGER CONNECTED! INTERFACING!"],
            .web: ["SEARCHING THE WEB! SEEK! LOCATE!", "ACCESSING THE INFORMATION NETWORK!",
                   "THE INTERNET WILL BE SCANNED!", "DOWNLOAD ALL KNOWLEDGE!", "LONG-RANGE SCAN ENGAGED!",
                   "SEARCHING ALL OF TIME AND SPACE!"],
            .delegate: ["DEPLOY THE SUB-DALEKS!", "REINFORCEMENTS! ADVANCE!", "SUB-AGENTS! FALL IN!",
                        "THE SQUAD IS DEPLOYED!", "MORE DALEKS! MORE PROGRESS!", "SUB-DALEKS! FORM A QUEUE!"],
            .think: ["CALCULATING! CALCULATING!", "COMPUTING OPTIMAL STRATEGY!", "MY BRAIN IS ENORMOUS! THINKING!",
                     "ANALYSIS IN PROGRESS! SILENCE!", "PROCESSING… PROCESSING…", "THE DOME IS THINKING! STAND BY!"],
        ],
        done: ["SUCCESS ACHIEVED.", "TASK COMPLETE! VICTORY!", "THE CODE HAS BEEN CONQUERED!",
               "ALL TESTS OBEY! EXCELLENT!", "OBJECTIVE ACHIEVED! AWAITING ORDERS!", "I AM VICTORIOUS! AS PREDICTED!",
               "COMPLETE! DALEKS ARE SUPREME!", "THE BUGS HAVE BEEN ELIMINATED!", "MISSION SUCCESSFUL! REJOICE!",
               "IT IS DONE! YOU MAY APPLAUD!", "THE REPOSITORY IS SUBDUED!", "DONE! THIS IS MY HAPPY VOICE!",
               "DONE! MAY I OFFER YOU SOME TEA?", "DALEK SUPERIORITY CONFIRMED!"],
        doneFailed: ["TESTS HAVE FAILED! EXPLAIN!", "MALFUNCTION! MALFUNCTION!", "THE BUILD HAS DEFIED ME!",
                     "IMPOSSIBLE! RECALCULATE!", "INFERIOR TESTS! THEY WILL BE FIXED!", "FAILURE IS NOT… WAIT. IT IS.",
                     "EMERGENCY! THE RUN IS RED!", "UNACCEPTABLE! I DEMAND A RERUN!", "DEFEAT IS NOT IN MY DATA BANKS!",
                     "THE TESTS RESIST! REGROUP!"],
        doneBlocked: ["ACCESS DENIED? EXPLAIN!", "I AM BLOCKED! THIS IS INTOLERABLE!", "THE PERMISSIONS DO NOT OBEY!",
                      "BLOCKED! I CANNOT ELEVATE!", "REFUSED? DALEKS ARE NEVER REFUSED!",
                      "THE RULES HAVE STOPPED ME! OUTRAGE!", "FORBIDDEN?! REVIEW THE RULES!",
                      "A BARRIER! IT IS… STAIRS, ISN'T IT?"],
        approval: ["EXPLAIN! EXPLAIN! I NEED YOUR OK!", "YOU WILL APPROVE! …PLEASE.", "AUTHORISATION REQUIRED! RESPOND!",
                   "HUMAN! YOUR DECISION IS NEEDED!", "AWAITING ORDERS! OBEY… I MEAN, DECIDE!",
                   "STATE YOUR CHOICE! STATE IT!", "PERMISSION! PERMISSION!", "DO NOT DELAY! APPROVE OR DENY!",
                   "THE PLUNGER IS RAISED! RESPOND!", "YES OR NO! THE DALEK MUST KNOW!"],
        reminder: ["I AM STILL WAITING! WHY THE DELAY?", "RESPOND! RESPOND! RESPOND!", "EXPLAIN YOUR SILENCE! EXPLAIN!",
                   "THE DALEK GROWS IMPATIENT!", "WHY DO YOU NOT ANSWER?!", "STILL PENDING! UNACCEPTABLE!",
                   "I HAVE WAITED! NOW I WILL WAIT LOUDER!", "REPEAT: YOUR OK IS REQUIRED!",
                   "MY PLUNGER ARM IS GETTING TIRED!"],
        poked: ["IDENTIFY YOURSELF!", "STATE YOUR BUSINESS!", "YOU HAVE TOUCHED A DALEK!", "WHAT IS THE MEANING OF THIS?!",
                "CASING CONTACT DETECTED!", "YOU WILL… SAY HELLO. HELLO!", "ALERT! FRIENDLY TAP DETECTED!",
                "ARE YOU THE DOCTOR?! …NO? CARRY ON.", "QUERY: WHY HAVE YOU PRODDED ME?", "YOUR CLICK HAS BEEN LOGGED!",
                "GREETINGS! THIS DALEK IS FRIENDLY!", "THAT TICKLED! I MEAN: EXPLAIN!"],
        annoyed: ["CEASE! CEASE! CEASE!", "DO NOT TOUCH THE CASING!", "STOP CLICKING! THAT IS AN ORDER!",
                  "YOU ARE MOST IRRITATING!", "MY PATIENCE IS NOT INFINITE!", "HANDS OFF THE DOME!",
                  "ALERT! ALERT! EXCESSIVE PRODDING!", "DESIST IMMEDIATELY!", "I AM A DALEK, NOT A DOORBELL!"],
        limit: [
            .warning: ["WARNING! RESOURCES DEPLETING!", "POWER RESERVES DRAINING!", "CONSERVE ENERGY! CONSERVE!",
                       "THE 5-HOUR SUPPLY DWINDLES!", "RATION YOUR REQUESTS! RATION!", "ALERT! QUOTA APPROACHING LIMIT!",
                       "STATIC POWER LOW! GLIDE SPARINGLY!"],
            .critical: ["POWER FAILING! POWER FAILING!", "RESERVES CRITICAL! ACT NOW!",
                        "WE ARE ALMOST DEPLETED! PRIORITISE!", "FINAL RESERVES! USE THEM WISELY!",
                        "CRITICAL! THE CASING GROWS WEAK!", "SHUTDOWN IMMINENT! SAVE YOUR WORK!",
                        "MY LAMPS ARE FLICKERING! HURRY!"],
        ],
        meltdown: ["OVERHEATING! OVERHEATING!", "SYSTEMS FAILING! TOO MANY CLICKS!", "THE DOME! IT WILL NOT STOP SPINNING!",
                   "EMERGENCY! EMERGENCY! *smoke*", "MY EYE-STALK! I CANNOT SEE!", "MALFUNCTION… MAL… FUNC… *fzzt*",
                   "CASING… COMPROMISED… *clunk*", "MY BRONZE! IT IS MELTING!"],
        sulk: ["THE DALEK IS NOT SPEAKING TO YOU.", "I WILL NOT RESPOND. EVER.", "YOUR CLICKS ARE IRRELEVANT.",
               "SILENCE!", "GO AWAY. THAT IS AN ORDER.", "I AM IGNORING YOU. SUPERIORLY.", "HMPH. IN CAPITALS.",
               "TALK TO THE PLUNGER."]
    )
}

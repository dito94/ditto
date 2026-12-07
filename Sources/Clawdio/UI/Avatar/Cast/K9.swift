import SwiftUI

// K-9: drawing and voice. The Doctor's faithful robot dog (Doctor Who) — an homage drawn for this personal build.

// MARK: - Figure

/// The boxy grey robot dog in profile, facing right: a long body on low wheels, a big head (a size up, so his face reads
/// at notch size) with a sloping face, a red visor for an eye, a nose blaster, two dish ears that turn, and an antenna
/// for a tail. While he works his ears turn (a red scan beam when reading, ticker tape out of his mouth when writing,
/// lights racing and the blaster glowing when commands run, radio waves for the web, a puppy unit for the sub-agents, one
/// ear cocked when he thinks); ears up, tail up and visor bright when he needs you; head up and tail wagging when it's
/// done; for his signature his ears whirr, his lights flash and his tail wags. A bad finish drops his head and ears; in a
/// meltdown he runs down: lights out, visor dark, antenna retracting, nose on the floor.
/// He turns round (in one frame, like a sprite) to face left when he looks or walks that way, or sulks.
struct K9Figure: View, Animatable {
    var s: MascotScene

    var animatableData: K9Motion {
        get { K9Motion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let u = s.unit
        let r = K9Rig(s)
        ZStack(alignment: .topLeading) {
            if r.puppy > 0.01 { K9Puppy(u: u, time: r.t).opacity(Double(r.puppy)) }
            K9Wheels(u: u, spin: r.spin)
            ZStack(alignment: .topLeading) {
                if r.beam > 0.01 { K9Beam(u: u, time: r.t, from: r.onHead(14.5, 7.9)).opacity(Double(r.beam)) }
                K9Tail(u: u, angle: r.tail, reach: r.tailReach, wag: r.wag)
                K9Body(u: u, lights: r.lights, flash: r.flash)
                K9Head(u: u, visor: r.visor, open: r.open, scan: r.scan, ears: r.ears, blaster: r.blaster)
                    .scaleEffect(K9Geo.headScale, anchor: K9Geo.anchor(K9Geo.joint))
                    .offset(x: (K9Geo.neck.x - K9Geo.joint.x) * u, y: (K9Geo.neck.y - K9Geo.joint.y) * u)
                    .rotationEffect(.degrees(r.pitch), anchor: K9Geo.anchor(K9Geo.neck))
                    .offset(y: r.drop * u)
                if r.tape > 0.01 { K9Tape(u: u, time: r.t, mouth: r.onHead(14.4, 9.75)).opacity(Double(r.tape)) }
                if r.waves > 0.01 { K9Waves(u: u, time: r.t, center: r.onHead(11.75, 5.6)).opacity(Double(r.waves)) }
            }
            .offset(y: (r.sink + r.bob) * u)
        }
        .scaleEffect(x: r.facingLeft ? -1 : 1, y: 1, anchor: .center)
        // He turns round in one frame, like a sprite: animated, the flip squeezes him through a vertical line.
        .animation(nil, value: r.facingLeft)
    }
}

/// The pose fields this figure reads, interpolated by SwiftUI frame by frame: the body sees every in-between pose, so
/// the head droops through its positions, the meltdown plays its stages, and nothing just slides between two end states.
struct K9Motion: VectorArithmetic {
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

    static var zero: K9Motion { K9Motion() }
    static func + (a: K9Motion, b: K9Motion) -> K9Motion { var m = a; m.v += b.v; return m }
    static func - (a: K9Motion, b: K9Motion) -> K9Motion { var m = a; m.v -= b.v; return m }
    mutating func scale(by rhs: Double) { v *= rhs }
    var magnitudeSquared: Double { (v * v).sum() }
}

/// Where things sit. The head is drawn on its own grid (`K9Head`, neck joint at `joint`) and shown a size up with that
/// joint on the neck: a big head is what makes a robot dog read as a dog at 28 pt.
private enum K9Geo {
    static let joint = CGPoint(x: 11, y: 9.5)
    static let neck = CGPoint(x: 9.85, y: 9.25)
    static let headScale: CGFloat = 1.1
    /// The antenna's foot, on the back of the lid.
    static let tailBase = CGPoint(x: 2.05, y: 9.25)
    /// The antenna's length to the middle of its ball, fully out.
    static let tailReach: CGFloat = 2.95

    static func anchor(_ p: CGPoint) -> UnitPoint { UnitPoint(x: p.x / 16, y: p.y / 16) }
}

/// Everything the drawing needs, worked out from the pose once per frame.
private struct K9Rig {
    var t: Double = 0
    var facingLeft = false
    var pitch: Double = 0
    var drop: CGFloat = 0
    var sink: CGFloat = 0
    var bob: CGFloat = 0
    var ears = K9Ears()
    var tail: Double = -24
    var tailReach = K9Geo.tailReach
    /// Wag marks beside the antenna's ball (done, signature): the wag reads in a still frame too.
    var wag: CGFloat = 0
    var visor: CGFloat = 0.8
    var open: CGFloat = 1
    var scan: CGFloat = 0.5
    var spin: Double = 0
    /// The three status lights (red, amber, green), 0 dark … 1 lit.
    var lights: [Double] = [1, 1, 1]
    /// The signature's flash: every light lit and glowing.
    var flash: CGFloat = 0
    var puppy: CGFloat = 0
    var beam: CGFloat = 0
    var tape: CGFloat = 0
    var waves: CGFloat = 0
    var blaster: CGFloat = 0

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
        let busy = s.working ? (1 - alert) * (1 - facepalm) * (1 - sulk) * (1 - castClamp(collapse * 6)) : 0

        facingLeft = p.look.width < -0.3
        var look = p.look
        var spinRate = 0.0
        var chase = -1
        var quizzical = 0.0

        if busy > 0, let activity = s.activity {
            switch activity {
            case .read:
                beam = busy
                look.height = max(look.height, 0.45)
                spinRate = 0.5
            case .write:
                tape = busy
                spinRate = 0.4
            case .run:
                chase = Int(t * 9) % 3
                spinRate = 1.6
                blaster = busy * CGFloat(0.65 + 0.35 * sin(t * 2 * .pi * 3))
            case .web:
                waves = busy
                spinRate = 1.1
                look.height = min(look.height, -0.4)
            case .delegate:
                puppy = busy * (1 - castClamp(collapse * 4))
                spinRate = 0.6
                look.height = max(look.height, 0.35)
            case .think:
                // One ear cocked, nose up a little: a curious dog.
                spinRate = 0.25
                quizzical = 1.05 * Double(busy)
                look.height = min(look.height, -0.6)
            }
        }
        // Head: pitch about the neck (nose down +), dropping on its neck; run down, his nose rests on the floor.
        var pitch = 10 * Double(look.height)
        pitch += -8 * Double(alert) - 8 * Double(happy) - 10 * Double(special) + 14 * Double(asleep) + 4 * Double(worried)
        pitch += 20 * Double(facepalm) + 34 * Double(collapse) - 14 * Double(sulk)
        self.pitch = pitch
        drop = 0.3 * asleep + 0.45 * facepalm + 1.35 * collapse + 0.15 * worried
        sink = 0.85 * collapse

        // Ears: turning (working, signature), up (needs you, pleased), flat (asleep, worried, bad finish, down, sulking).
        let earSpin: Double
        if special > 0.01 {
            earSpin = t * 2 * .pi * 2.6 * Double(special)
        } else if s.attention {
            // Perked and pointing at you, twitching.
            earSpin = 0.45 * sin(t * 2 * .pi * 2.2)
        } else if busy > 0 {
            earSpin = t * 2 * .pi * spinRate
        } else {
            earSpin = 0
        }
        let flat = max(asleep, 0.65 * worried, 0.9 * facepalm, collapse, 0.85 * sulk)
        ears = K9Ears(spin: earSpin, perk: 0.45 * alert + 0.35 * happy + 0.3 * special, flat: flat, cock: quizzical,
                      whirl: special)

        // Tail: up when he needs you or it's done, wagging when it's done (and for his signature, and walking),
        // drooping and drawn in a little when he's low; run down, it retracts and flops back.
        var tail = -24 + 24 * Double(alert) + 26 * Double(happy) + 20 * Double(special)
        if happy > 0.5 { tail += 20 * sin(t * 2 * .pi * 3.4) }
        if special > 0.01 { tail += 24 * Double(special) * sin(t * 2 * .pi * 4.2) }
        if s.walking { tail += 12 * sin(t * 2 * .pi * 2.4) }
        tail -= 22 * Double(max(asleep, 0.75 * worried, 0.8 * facepalm, 0.8 * sulk))
        tail += (-62 - tail) * Double(collapse)
        self.tail = tail
        tailReach = K9Geo.tailReach * (1 - 0.25 * asleep - 0.1 * worried - 0.2 * facepalm - 0.15 * sulk - 0.55 * collapse)
        wag = max(castClamp((happy - 0.5) * 2), special) * (1 - collapse)

        // The visor: brighter when he needs you or it's done, dim when worried, dark asleep or down.
        var glow = (0.8 + 0.25 * alert + 0.15 * happy + 0.2 * special) * (1 - 0.9 * asleep) * (1 - 0.35 * worried)
        glow *= (1 - 0.82 * collapse) * (1 - 0.45 * facepalm)
        if s.attention { glow *= CGFloat(0.82 + 0.18 * sin(t * 2 * .pi * 2.5)) }
        visor = glow
        open = p.eyeOpen * (1 - 0.5 * asleep)
        let forward = facingLeft ? -look.width : look.width
        scan = castClamp(0.55 + 0.4 * forward + (busy > 0 ? 0.3 * CGFloat(sin(t * 2 * .pi * 1.1)) : 0))

        // Status lights: racing while commands run, all flashing for the signature, only the green one on standby
        // while he sleeps, going out one by one as he runs down.
        flash = special
        var lit: [Double] = (0..<3).map { chase < 0 || chase == $0 ? 1 : 0.2 }
        lit = lit.map { $0 + (1 - $0) * Double(special) }
        lit[0] *= 1 - 0.8 * Double(asleep)
        lit[1] *= 1 - 0.8 * Double(asleep)
        let down = Double(collapse)
        lights = [lit[0] * k9Clamp(1 - down * 2.4), lit[1] * k9Clamp(1.6 - down * 2.4), lit[2] * k9Clamp(2.2 - down * 2.4)]

        if s.walking {
            spin = t * 3.2
            bob = -0.1 * CGFloat(abs(sin(t * 2 * .pi * 2.4)))
        }
    }

    /// A point of the head's own drawing (`K9Head`), where it shows now: scaled up onto the neck, pitched and dropped.
    func onHead(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let dx = K9Geo.headScale * (x - K9Geo.joint.x), dy = K9Geo.headScale * (y - K9Geo.joint.y)
        let a = pitch * .pi / 180
        let c = CGFloat(cos(a)), s = CGFloat(sin(a))
        return CGPoint(x: K9Geo.neck.x + dx * c - dy * s, y: K9Geo.neck.y + dx * s + dy * c + drop)
    }
}

private func k9Clamp(_ x: Double) -> Double { min(max(x, 0), 1) }

/// The ears: how far they've turned (radians about their stalk), raised, or laid flat.
private struct K9Ears {
    var spin: Double = 0
    var perk: CGFloat = 0
    var flat: CGFloat = 0
    /// The near ear turned this much further (radians): one ear cocked, quizzical.
    var cock: Double = 0
    /// Whirring (signature): a spin ring round each dish, 0…1.
    var whirl: CGFloat = 0
}

private enum K9Ink {
    static func hull() -> LinearGradient {
        LinearGradient(colors: [castColor(0xD8DDE2), castColor(0xA9B0B8), castColor(0x737B84)], startPoint: .top, endPoint: .bottom)
    }
    static func side() -> LinearGradient {
        LinearGradient(colors: [castColor(0x9AA2AB), castColor(0x7E8790)], startPoint: .top, endPoint: .bottom)
    }
    static let dark = castColor(0x2C3137)
    static func visor() -> LinearGradient {
        LinearGradient(colors: [castColor(0xFF6A4A), castColor(0xE81E10), castColor(0x9A0A04)], startPoint: .top, endPoint: .bottom)
    }
    static let lamps: [UInt32] = [0xFF4A3A, 0xFFC23A, 0x5ADF7A]
}

/// Three low wheels peeping under the skirt, hubs turning while he rolls.
private struct K9Wheels: View {
    let u: CGFloat
    let spin: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([2.5, 5.8, 9.1] as [CGFloat], id: \.self) { x in
                ZStack {
                    Circle().fill(castColor(0x1E2226))
                    Circle().fill(castColor(0x5D656E)).padding(0.22 * u)
                    Capsule().fill(castColor(0x2C3137)).frame(width: 0.2 * u, height: 0.75 * u).rotationEffect(.radians(spin * 2.2))
                    Capsule().fill(castColor(0x2C3137)).frame(width: 0.2 * u, height: 0.75 * u).rotationEffect(.radians(spin * 2.2 + .pi / 2))
                }
                .frame(width: 1.15 * u, height: 1.15 * u)
                .position(x: x * u, y: 13.92 * u)
            }
        }
    }
}

/// The body: a long box with a lighter lid, a skirt, a bevelled side panel with status lights and a grille.
private struct K9Body: View {
    let u: CGFloat
    let lights: [Double]
    let flash: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.85 * u, style: .continuous).fill(K9Ink.hull()).grid(5.8, 11.3, 9.4, 4.4, u)
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xEEF1F4), castColor(0xC2C8CF)], startPoint: .top, endPoint: .bottom))
                .grid(5.7, 9.55, 8.8, 0.8, u)
            RoundedRectangle(cornerRadius: 0.3 * u).fill(K9Ink.dark).grid(5.8, 13.2, 9.2, 0.62, u)
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous).fill(K9Ink.side()).grid(5.4, 11.42, 7.0, 2.3, u)
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                .strokeBorder(LinearGradient(colors: [castColor(0x5E666F), castColor(0xD0D5DA)], startPoint: .top, endPoint: .bottom), lineWidth: 0.25 * u)
                .grid(5.4, 11.42, 7.0, 2.3, u)
            ForEach(0..<3, id: \.self) { i in
                let x = 2.9 + CGFloat(i) * 0.9
                // An unlit bulb stays a dark socket, not a hole.
                Circle().fill(castColor(0x3A4046)).grid(x, 11.42, 0.72, 0.72, u)
                Circle().fill(castColor(K9Ink.lamps[i])).grid(x, 11.42, 0.72, 0.72, u).opacity(lights[i])
                if flash > 0.01 {
                    SoftEllipse(color: castColor(K9Ink.lamps[i]), opacity: 0.7 * Double(flash)).grid(x, 11.42, 1.7, 1.7, u)
                }
            }
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(castColor(0x50585F)).grid(7.25, 10.82 + CGFloat(i) * 0.6, 2.4, 0.36, u)
            }
            // The neck: a dark bellows into the head.
            RoundedRectangle(cornerRadius: 0.35 * u).fill(K9Ink.dark).grid(10.0, 9.7, 1.5, 1.6, u)
        }
    }
}

/// The antenna tail, from the back of his lid; `angle` in degrees from straight up (negative leans back), `reach` how
/// far it's out (to the middle of its ball), `wag` the wag marks beside the ball.
private struct K9Tail: View {
    let u: CGFloat
    let angle: Double
    let reach: CGFloat
    let wag: CGFloat

    var body: some View {
        let base = K9Geo.tailBase
        ZStack(alignment: .topLeading) {
            Capsule().fill(LinearGradient(colors: [castColor(0x8C949C), castColor(0x4E555C)], startPoint: .leading, endPoint: .trailing))
                .grid(base.x, base.y - (reach - 0.1) / 2, 0.5, reach + 0.1, u)
            Circle().fill(RadialGradient(colors: [castColor(0xF1F3F5), castColor(0x8C949C)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.45 * u))
                .grid(base.x, base.y - reach, 0.8, 0.8, u)
            if wag > 0.01 {
                ForEach([0.0, 180.0], id: \.self) { side in
                    Circle().trim(from: 0.42, to: 0.58)
                        .stroke(castColor(0xE8ECF0, 0.85), style: StrokeStyle(lineWidth: 0.42 * u, lineCap: .round))
                        .rotationEffect(.degrees(side))
                        .grid(base.x, base.y - reach, 2.3, 2.3, u)
                }
                .opacity(Double(wag))
            }
        }
        .rotationEffect(.degrees(angle), anchor: K9Geo.anchor(base))
    }
}

/// The head (neck joint at (11, 9.5) on its own grid, see `K9Geo`): far ear, the head with its sloping forehead and
/// snout, the red visor band, the nose blaster, near ear.
private struct K9Head: View {
    let u: CGFloat
    let visor: CGFloat
    let open: CGFloat
    let scan: CGFloat
    let ears: K9Ears
    /// The nose blaster's glow (commands running), 0…1.
    let blaster: CGFloat

    var body: some View {
        let lit = Double(castClamp(visor))
        let flare = Double(castClamp((visor - 0.9) / 0.3))
        let band = 0.3 + 0.7 * castClamp(open)
        // The scanner's bright spot runs along the band, from the side round to the face.
        let spot = CGPoint(x: 12.9 + 1.7 * scan, y: 7.5)
        ZStack(alignment: .topLeading) {
            K9Ear(u: u, center: CGPoint(x: 12.15, y: 5.75), ears: ears, far: true)
            K9HeadShape().fill(K9Ink.hull())
            K9HeadShape().fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center))
            // The face plane, a shade darker: the visor's band ends on it.
            K9FaceShape().fill(LinearGradient(colors: [castColor(0xB4BBC2), castColor(0x7C848D)], startPoint: .top, endPoint: .bottom))
            ZStack(alignment: .topLeading) {
                K9VisorShape(band: band).fill(castColor(0x3A0A06))
                K9VisorShape(band: band).fill(K9Ink.visor()).opacity(0.12 + 0.88 * lit)
                Circle().fill(RadialGradient(colors: [castColor(0xFFF0C8), castColor(0xFF9A6A, 0.6), .clear], center: .center, startRadius: 0, endRadius: 0.5 * u))
                    .grid(spot.x, spot.y, 1.0, 1.0 * band, u)
                    .opacity(0.15 + 0.85 * lit)
            }
            if flare > 0.01 {
                SoftEllipse(color: castColor(0xFF3B20), opacity: 0.55 * flare).grid(14.2, 7.6, 4.2, 3.0, u)
            }
            // Mouth slot (the ticker tape comes out of it) and the nose blaster.
            Capsule().fill(K9Ink.dark).grid(14.0, 9.62, 1.7, 0.34, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(LinearGradient(colors: [castColor(0x6A727B), castColor(0x30363C)], startPoint: .top, endPoint: .bottom))
                .grid(15.5, 9.0, 0.95, 0.6, u)
            Circle().fill(castColor(0xB9C0C7)).overlay(Circle().fill(K9Ink.dark).padding(0.13 * u)).grid(15.95, 9.0, 0.58, 0.58, u)
            if blaster > 0.01 {
                SoftEllipse(color: castColor(0xFF4A2A), opacity: 0.8 * Double(blaster)).grid(15.95, 9.0, 1.9, 1.9, u)
                Circle().fill(castColor(0xFFD2B0)).grid(15.95, 9.0, 0.42, 0.42, u).opacity(Double(blaster))
            }
            K9Ear(u: u, center: CGPoint(x: 11.35, y: 5.95),
                  ears: K9Ears(spin: ears.spin + ears.cock, perk: ears.perk, flat: ears.flat, whirl: ears.whirl), far: false)
        }
    }
}

/// K-9's head in profile: flat top, the forehead sloping down to a short snout, a flat jaw.
private struct K9HeadShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        var p = Path()
        p.move(to: pt(10.15, 7.0))
        p.addQuadCurve(to: pt(10.85, 6.3), control: pt(10.15, 6.3))
        p.addLine(to: pt(13.3, 6.3))
        p.addQuadCurve(to: pt(13.85, 6.6), control: pt(13.65, 6.3))
        p.addLine(to: pt(14.85, 8.3))
        p.addQuadCurve(to: pt(15.15, 8.6), control: pt(14.95, 8.55))
        p.addLine(to: pt(15.2, 9.55))
        p.addQuadCurve(to: pt(14.8, 9.95), control: pt(15.2, 9.95))
        p.addLine(to: pt(10.85, 10.0))
        p.addQuadCurve(to: pt(10.15, 9.4), control: pt(10.15, 10.0))
        p.closeSubpath()
        return p
    }
}

/// The front of the head (forehead slope and snout), facing forward a little.
private struct K9FaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        var p = Path()
        p.move(to: pt(13.45, 6.42))
        p.addQuadCurve(to: pt(13.85, 6.6), control: pt(13.7, 6.42))
        p.addLine(to: pt(14.85, 8.3))
        p.addQuadCurve(to: pt(15.15, 8.6), control: pt(14.95, 8.55))
        p.addLine(to: pt(15.2, 9.55))
        p.addQuadCurve(to: pt(14.8, 9.95), control: pt(15.2, 9.95))
        p.addLine(to: pt(14.35, 9.95))
        p.addLine(to: pt(14.3, 8.75))
        p.closeSubpath()
        return p
    }
}

/// The visor: a band along the side of the head ending on the sloping face; `band` 0…1 its height (it narrows to blink).
private struct K9VisorShape: Shape {
    let band: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        let mid: CGFloat = 7.5, half = 0.52 * band
        let top = mid - half, bottom = mid + half
        // The face slope: x = 13.85 + (y - 6.6) * 0.59.
        let frontTop = 13.85 + (top - 6.6) * 0.59 - 0.05, frontBottom = 13.85 + (bottom - 6.6) * 0.59 - 0.05
        var p = Path()
        p.move(to: pt(12.7, top))
        p.addLine(to: pt(frontTop, top))
        p.addLine(to: pt(frontBottom, bottom))
        p.addLine(to: pt(12.7, bottom))
        p.addQuadCurve(to: pt(12.7, top), control: pt(12.7 - 0.7 * half, mid))
        p.closeSubpath()
        return p
    }
}

/// One dish ear on its stalk; turning about the stalk shows as the dish narrowing to its edge and back. Whirring, a spin
/// ring circles it (its back half behind the dish).
private struct K9Ear: View {
    let u: CGFloat
    let center: CGPoint
    let ears: K9Ears
    let far: Bool

    var body: some View {
        let c = cos(ears.spin)
        let width = CGFloat(max(abs(c), 0.3))
        let lift = ears.perk - 0.55 * ears.flat
        let y = center.y - lift
        let ring = castColor(0xEEF2F5, 0.9)
        ZStack(alignment: .topLeading) {
            Capsule().fill(K9Ink.dark).grid(center.x, (y + 6.5) / 2 + 0.1, 0.5, max(6.5 - y, 0.4) + 0.2, u)
            if ears.whirl > 0.01 {
                Ellipse().trim(from: 0.5, to: 1).stroke(ring, style: StrokeStyle(lineWidth: 0.4 * u, lineCap: .round))
                    .grid(center.x, y, 3.0, 1.1, u).opacity(Double(ears.whirl))
            }
            ZStack {
                Circle().fill(RadialGradient(colors: c >= 0 ? [castColor(0xEEF1F4), castColor(0xA4ACB4), castColor(0x6A727B)]
                                                           : [castColor(0x9AA2AB), castColor(0x5E666F)],
                                             center: UnitPoint(x: 0.42, y: 0.38), startRadius: 0, endRadius: 0.85 * u))
                if c >= 0 {
                    Circle().fill(castColor(0x5E666F)).padding(0.45 * u)
                    Circle().fill(castColor(0xD5DADF)).padding(0.74 * u)
                }
            }
            .frame(width: 1.95 * u, height: 1.95 * u)
            .scaleEffect(x: width, y: 1 - 0.5 * ears.flat)
            .rotationEffect(.degrees(-28 * Double(ears.flat)))
            .position(x: (center.x - 0.45 * ears.flat) * u, y: (y + 0.15 * ears.flat) * u)
            if ears.whirl > 0.01 {
                Ellipse().trim(from: 0, to: 0.5).stroke(ring, style: StrokeStyle(lineWidth: 0.4 * u, lineCap: .round))
                    .grid(center.x, y, 3.0, 1.1, u).opacity(Double(ears.whirl))
            }
        }
        .opacity(far ? 0.75 : 1)
        .brightness(far ? -0.18 : 0)
    }
}

/// Reading: a red scan beam fanning down from the visor (`from`), sweeping the floor ahead.
private struct K9Beam: View {
    let u: CGFloat
    let time: Double
    let from: CGPoint

    var body: some View {
        let sweep = CGFloat(sin(time * 2 * .pi * 0.9)) * 0.7
        Path { path in
            path.move(to: CGPoint(x: from.x * u, y: from.y * u))
            path.addLine(to: CGPoint(x: (from.x - 1.9 + sweep) * u, y: 14.45 * u))
            path.addLine(to: CGPoint(x: (from.x + 1.2 + sweep) * u, y: 14.45 * u))
            path.closeSubpath()
        }
        .fill(LinearGradient(colors: [castColor(0xFF3B20, 0.55), castColor(0xFF3B20, 0.12)], startPoint: .top, endPoint: .bottom))
        .overlay {
            Capsule().fill(castColor(0xFF6A4A, 0.85)).grid(from.x - 0.35 + sweep, 14.35, 3.0, 0.3, u)
        }
    }
}

/// Writing: ticker tape running out of his mouth (`mouth`) and piling onto the floor, punched with dots.
private struct K9Tape: View {
    let u: CGFloat
    let time: Double
    let mouth: CGPoint

    var body: some View {
        let grow = CGFloat(0.3 + 0.7 * (time * 0.4).truncatingRemainder(dividingBy: 1))
        let m = mouth
        let tape = Path { path in
            path.move(to: CGPoint(x: m.x * u, y: m.y * u))
            path.addCurve(to: CGPoint(x: (m.x + 0.5) * u, y: 14.2 * u),
                          control1: CGPoint(x: (m.x + 1.0) * u, y: (m.y + 0.85) * u), control2: CGPoint(x: (m.x + 1.2) * u, y: 13.6 * u))
            path.addQuadCurve(to: CGPoint(x: (m.x - 2.4) * u, y: 14.25 * u), control: CGPoint(x: (m.x - 0.8) * u, y: 14.5 * u))
        }
        ZStack {
            tape.trimmedPath(from: 0, to: grow).stroke(castColor(0xF2EAD2), style: StrokeStyle(lineWidth: 0.72 * u, lineCap: .butt))
            tape.trimmedPath(from: 0, to: grow).stroke(castColor(0x6A6252), style: StrokeStyle(lineWidth: 0.3 * u, lineCap: .round, dash: [0.01, 0.55 * u]))
        }
    }
}

/// The web: radio waves rising off his ears (`center`).
private struct K9Waves: View {
    let u: CGFloat
    let time: Double
    let center: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { i in
                let k = CGFloat((time * 1.2 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                let radius = 1.3 + 1.8 * k
                Circle().trim(from: 0.62, to: 0.88)
                    .stroke(castColor(0xFF6A4A), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                    .grid(center.x, center.y, 2 * radius, 2 * radius, u)
                    .opacity(Double(1 - k))
            }
        }
    }
}

/// The sub-agents: a little puppy unit trotting under his nose.
private struct K9Puppy: View {
    let u: CGFloat
    let time: Double

    var body: some View {
        let wag = sin(time * 2 * .pi * 3.6) * 25
        let hop = CGFloat(abs(sin(time * 2 * .pi * 1.8))) * 0.15
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0x6A727B)).rotationEffect(.degrees(-35 + wag), anchor: .bottom).grid(12.35, 11.95, 0.4, 1.3, u)
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).fill(K9Ink.hull()).grid(13.4, 13.25, 2.6, 1.6, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(K9Ink.dark).grid(13.4, 14.1, 2.4, 0.4, u)
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous).fill(K9Ink.hull()).grid(14.95, 12.4, 1.6, 1.25, u)
            Capsule().fill(K9Ink.visor()).grid(15.3, 12.2, 0.9, 0.42, u)
            Circle().fill(castColor(0xB9C0C7)).grid(14.55, 11.65, 0.75, 0.75, u)
        }
        .offset(y: -hop * u)
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Precise, clipped, pedantic and loyal: a robot dog's reports to his master — "Affirmative", "Negative", "Query?",
    /// probabilities to one decimal place, a weakness for chess, a horror of stairs, sand and flat batteries.
    static let k9 = MascotVoice(
        start: ["Affirmative, Master. Commencing.", "Task received. Initiating.", "K-9 operational. Ready, Master.",
                "All systems functional. Beginning.", "Instruction logged. Proceeding.", "Affirmative. I shall assist.",
                "Probability of success: high.", "Query: may I begin? Assuming affirmative.",
                "Mission parameters received, Master.", "No stairs detected. Proceeding.",
                "Commencing. Please do not throw sticks.", "Batteries charged. Logic engaged.",
                "Task accepted. Ears to maximum.", "Analysis begins now, Master.", "Ready. I was ready before you asked."],
        working: ["Processing, Master.", "Analysis proceeding. Please stand by.", "Progress: satisfactory.",
                  "Estimate: task partially complete.", "All circuits engaged, Master.",
                  "Probability of success: improving.", "Insufficient data. Acquiring more.",
                  "Working, Master. No assistance required.", "Computation continues. Patience advised.",
                  "Rotating ears for optimum reception.", "Progress: 61.8 percent. Roughly.",
                  "Do not disturb. Logic circuits busy.", "Situation under control, Master.",
                  "Data inadequate. Compensating.", "Correction: progress is excellent.", "Monitoring all variables.",
                  "Accuracy maintained. As always.", "Proceeding. Wheels steady, Master."],
        byActivity: [
            .read: ["Scanning files, Master.", "Reading. Data absorbed.", "Visual sensors on the source code.",
                    "Archive accessed. Most informative.", "Reading at maximum speed, Master.",
                    "Cross-referencing. Fascinating.", "Comment found. Accuracy: dubious.",
                    "Memory banks filling. Continuing."],
            .write: ["Printing modifications, Master.", "Writing changes. Precision assured.",
                     "Amending code. Ticker tape follows.", "Correction applied. Error count reduced.",
                     "Edit applied. Logic improved.", "Rewriting function. Original illogical.",
                     "Indentation corrected. You are welcome.", "Output: lengthy. Ticker tape: longer."],
            .run: ["Executing command, Master.", "Running tests. Stand clear.", "Terminal engaged. Awaiting output.",
                   "Command issued. Monitoring results.", "Process running. Stand by, Master.",
                   "Blaster on stun. Running tests.", "Compiling. Nose blaster on standby.",
                   "Shell command accepted. Obeying."],
            .web: ["Ears tuned to the network, Master.", "Searching external data banks.",
                   "Receiving transmissions. Filtering.", "Long-range scan of the network.",
                   "External data located, Master.", "Internet data: unreliable. Verifying.",
                   "Signal acquired. Much noise, Master."],
            .delegate: ["Deploying auxiliary units.", "Sub-units dispatched, Master.",
                        "Assistance assigned. Efficiency doubled.", "Puppy units deployed. Supervising.",
                        "Auxiliary units report for duty.", "Mark II dispatched. Mark III on standby.",
                        "Delegating. Sub-units are lesser models."],
            .think: ["Calculating optimal approach.", "Query under consideration.", "Analysing. Do not disturb.",
                     "Weighing probabilities, Master.", "Query noted. Formulating answer.",
                     "Options considered: 14,072. Continuing.", "Hypothesis forming. Stand by.",
                     "Pondering. One ear cocked."],
        ],
        done: ["Task complete, Master.", "Affirmative. All objectives met.", "Done. Efficiency: excellent.",
               "Mission accomplished. Tail wagging.", "Complete. Praise acknowledged in advance.",
               "Finished, Master. Shall I fetch more?", "All tests passed. As predicted.",
               "Done. Good dog? Affirmative.", "Completed. No errors detected.", "Objective achieved. Awaiting praise.",
               "Task complete. Tail antenna oscillating.", "Affirmative. Done.", "Checkmate, Master. In eleven moves.",
               "Complete. Margin of error: zero.", "Done. I was correct, naturally."],
        doneFailed: ["Negative. Tests have failed, Master.", "Error detected. Apologies, Master.",
                     "Build unsuccessful. Analysing cause.", "Failure registered. Most regrettable.",
                     "Negative outcome. Recalibration advised.", "Fault located in the final step.",
                     "Result: unsatisfactory. Ears lowered.", "Malfunction detected in the tests.",
                     "Negative result. Shall I try again?", "Correction: task not complete.",
                     "Fault is not mine, Master. Probably.", "Error. Suspect sand in the circuits."],
        doneBlocked: ["Access denied, Master.", "Negative. Action not permitted.", "Barrier encountered. Cannot proceed.",
                      "Instruction blocked by higher authority.", "Request refused. Awaiting orders.",
                      "Prohibited. I obey the rules, Master.", "Negative. Clearance insufficient.",
                      "Path blocked, Master. Advise.", "Obstacle detected. Possibly stairs.",
                      "Door locked. Shall I use the blaster?"],
        approval: ["Query? Permission required, Master.", "Awaiting your instruction.",
                   "Authorisation needed to proceed.", "Query: may I continue?", "Master, your approval is required.",
                   "Instruction ambiguous. Please confirm.", "Request pending. Ears up, Master.",
                   "Confirmation required. Affirmative?", "Master? Decision required.", "Suggestion: say yes, Master.",
                   "Sitting. Staying. Awaiting command.", "Query? Proceed or desist?"],
        reminder: ["Query? Still awaiting instruction.", "Master? Approval remains outstanding.",
                   "Repeat: permission required.", "Time elapsed: considerable. Query?",
                   "Master, are you receiving me?", "Waiting. Faithfully. As always.",
                   "Reminder: your confirmation is required.", "Query? Query? Still waiting, Master.",
                   "Instruction outstanding. Ears still up.", "Still sitting. Still staying. Master?",
                   "Battery draining while I wait, Master."],
        poked: ["Query?", "Yes, Master?", "Affirmative. I am listening.", "Contact registered.", "Greetings, Master.",
                "Tail wag initiated.", "Pat acknowledged. Pleasant.", "Awaiting command, Master.",
                "Query: game of chess?", "Sensors detect affection.", "Ear scratch: acceptable. Continue.",
                "I do not fetch, Master. Usually."],
        annoyed: ["Negative. Cease contact.", "Excessive prodding detected.", "Master, that is unnecessary.",
                  "Warning: patience circuits overloading.", "Request: stop. Immediately.",
                  "Repetitive input. Purpose unclear.", "I am not a squeaky toy, Master.", "Negative! Desist!",
                  "Unnecessary contact logged.", "Blaster set to stun. Final warning.",
                  "Query: is this a test? Irritating."],
        limit: [
            .warning: ["Warning: power reserves below optimum.", "Energy levels declining, Master.",
                       "Advise conservation of resources.", "Usage high. Recommend restraint.",
                       "Batteries depleting. Monitor closely.", "Caution: reserves diminishing rapidly.",
                       "Energy budget mostly spent, Master.", "Power low. Fewer tasks advised."],
            .critical: ["Power critical, Master!", "Reserves almost exhausted.", "Emergency. Shutdown imminent.",
                        "Energy failing. Recharge required.", "Critical. Recommend immediate pause.",
                        "Warning! Warning! Reserves critical!", "Running down, Master. Plug me in.",
                        "Batteries minimal. Voice… slowing…"],
        ],
        meltdown: ["Systems… failing… Master…", "Overload. Shutting down.", "Negative… negative… nega…",
                   "Batteries… exhausted… zzt.", "K-9… requires… rest…", "Shutting… down… Goodbye… Master…",
                   "Circuits… overloaded… lying… down.", "Af… firm… a… tive…", "Too… many… pats…"],
        sulk: ["Negative.", "I am not speaking to you.", "Insufficient goodwill. Request denied.",
               "Silence is my response, Master.", "Query denied.", "Sulking mode engaged.", "Negative. Do not pat.",
               "Ears down. Conversation terminated.", "Affirmative. I mean: negative.",
               "Communication circuits: offline. For you."]
    )
}

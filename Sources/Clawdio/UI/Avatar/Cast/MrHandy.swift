import SwiftUI

// Mr. Handy (Fallout): the figure and his voice. A homage drawn for this personal build (our own vector take on him,
// not the studio's art). The grid, the pose fields and the rules: CastKit.swift.
//
// A floating chrome sphere with three eyes on stalks, three arms (pincer claw, buzz saw, flamer) and a blue jet
// underneath. While he works, the arm for the job comes up with the right tool (a book to read, a pen to write, a
// wrench for commands, a dish for the web; delegating, he conducts with all three). He raises the claw politely when
// he needs you, bows with a flourish when he's done, twirls his arms with a puff of the thruster for his signature,
// and in a meltdown his thruster sputters and he sinks to the floor. Asleep or glum, his eye stalks wilt. Sulking, he
// turns his eyes away, nose in the air, hands clasped behind his back.

struct MrHandyFigure: View, Animatable {
    var s: MascotScene

    /// The pose fields he reads through thresholds and curves, animated together: SwiftUI hands `body` every
    /// in-between value of an animated pose change, so the sinking, the bow and the arm blends
    /// play out instead of sliding straight to their end.
    var animatableData: MrHandyMotion {
        get { MrHandyMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let r = MrHandyRig(s)
        let u = r.u
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                thruster(r)
                arm(r, r.center)
                // Sulking, his hands are clasped behind his back: the arms go behind the sphere.
                if r.armsBehind { arm(r, r.left); arm(r, r.right) }
                sphere(r)
                stalks(r)
                if !r.armsBehind { arm(r, r.left); arm(r, r.right) }
                props(r)
            }
            .rotationEffect(.degrees(r.lean), anchor: UnitPoint(x: MrHandyRig.pivot.x / 16, y: MrHandyRig.pivot.y / 16))
            .offset(x: r.bodyDX * u, y: r.bodyDY * u)
            if r.puff > 0.01 { puff(r) }
        }
    }

    // MARK: Thruster

    private func thruster(_ r: MrHandyRig) -> some View {
        let u = r.u, top = MrHandyRig.jetTop
        return ZStack(alignment: .topLeading) {
            if r.flame > 0.01 {
                // The jet: a pale blue plume round a white-hot core.
                MrHandyFlame()
                    .fill(LinearGradient(colors: [castColor(0xD8F6FF, 0.95), castColor(0x62B6FF, 0.8), castColor(0x3A5CFF, 0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 2.1 * u, height: 2.3 * r.flame * u)
                    .rotationEffect(.degrees(r.flameAngle), anchor: .top)
                    .position(x: 8 * u, y: (top + 1.15 * r.flame) * u)
                MrHandyFlame()
                    .fill(LinearGradient(colors: [.white, castColor(0xCFF6FF), castColor(0x8FDBFF, 0.2)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1.2 * u, height: 1.6 * r.flame * u)
                    .rotationEffect(.degrees(r.flameAngle), anchor: .top)
                    .position(x: 8 * u, y: (top + 0.8 * r.flame) * u)
            }
            // Nozzle: a chrome cone under the sphere, a brass ring at its mouth.
            MrHandyNozzle()
                .fill(LinearGradient(colors: [MrHandyInk.chromeMid, MrHandyInk.chromeHi, MrHandyInk.chromeDark, MrHandyInk.chromeDeep], startPoint: .leading, endPoint: .trailing))
                .grid(8, 11.55, 2.8, 1.4, u)
            Capsule().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .top, endPoint: .bottom))
                .grid(8, 12.2, 1.9, 0.5, u)
        }
    }

    // MARK: Sphere

    private func sphere(_ r: MrHandyRig) -> some View {
        let u = r.u, c = MrHandyRig.hub, d = MrHandyRig.sphereD
        return ZStack(alignment: .topLeading) {
            Circle()
                .fill(RadialGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeLight, MrHandyInk.chromeMid, MrHandyInk.chromeDark, MrHandyInk.chromeDeep],
                                     center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 0.62 * d * u))
                .grid(c.x, c.y, d, d, u)
            // Light thrown back up off the floor: a bright rim on his underside lifts him off the black notch.
            Circle()
                .strokeBorder(LinearGradient(colors: [.clear, .clear, MrHandyInk.chromeLight.opacity(0.8)], startPoint: UnitPoint(x: 0.3, y: 0.1), endPoint: UnitPoint(x: 0.62, y: 1)),
                              lineWidth: 0.5 * u)
                .grid(c.x, c.y, d, d, u)
            // The equator band with its rivets.
            MrHandyBand()
                .stroke(LinearGradient(colors: [MrHandyInk.brassDark, MrHandyInk.brassLight, MrHandyInk.brass, MrHandyInk.brassDark], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 0.62 * u, lineCap: .butt))
                .grid(c.x, c.y + 0.35, d, 1.7, u)
            ForEach([-2.7, 0.0, 2.7], id: \.self) { dx in
                Circle().fill(MrHandyInk.brassDark).grid(c.x + dx, c.y + (dx == 0 ? 0.69 : 0.25), 0.4, 0.4, u)
            }
            // A crisp highlight on the chrome.
            Ellipse().fill(.white.opacity(0.8)).rotationEffect(.degrees(-32)).grid(c.x - 2.2, c.y - 2.2, 1.8, 0.9, u)
            Circle().fill(.white.opacity(0.55)).grid(c.x - 0.95, c.y - 3.0, 0.5, 0.5, u)
        }
    }

    // MARK: Eye stalks

    private func stalks(_ r: MrHandyRig) -> some View {
        let u = r.u, d = MrHandyRig.eyeD
        return ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { i in
                let base = r.stalkBase[i], eye = r.eyeAt[i]
                let mid = CGPoint(x: (base.x + eye.x) / 2 + r.stalkBend[i], y: (base.y + eye.y) / 2 - r.stalkArch[i])
                MrHandyTube(a: base, elbow: mid, b: eye)
                    .stroke(MrHandyInk.chromeDeep, style: StrokeStyle(lineWidth: 0.9 * u, lineCap: .round))
                MrHandyTube(a: base, elbow: mid, b: eye)
                    .stroke(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeMid], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 0.58 * u, lineCap: .round))
                Circle().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .top, endPoint: .bottom))
                    .grid(base.x, base.y, 1.1, 1.1, u)
            }
            ForEach(0..<3, id: \.self) { i in
                MrHandyEye(r: r, index: i).grid(r.eyeAt[i].x, r.eyeAt[i].y, d, d, u)
            }
        }
    }

    // MARK: Arms and tools

    private func arm(_ r: MrHandyRig, _ a: MrHandyArm) -> some View {
        let u = r.u
        let angle = Double(atan2(a.wrist.y - a.elbow.y, a.wrist.x - a.elbow.x)) * 180 / .pi
        return ZStack(alignment: .topLeading) {
            MrHandyTube(a: a.root, elbow: a.elbow, b: a.wrist)
                .stroke(MrHandyInk.chromeDeep, style: StrokeStyle(lineWidth: 1.15 * u, lineCap: .round, lineJoin: .round))
            MrHandyTube(a: a.root, elbow: a.elbow, b: a.wrist)
                .stroke(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeMid], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 0.76 * u, lineCap: .round, lineJoin: .round))
            Circle().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .top, endPoint: .bottom))
                .grid(a.elbow.x, a.elbow.y, 1.0, 1.0, u)
            MrHandyTool(kind: a.tool, spin: r.sawSpin, open: a.open, pilot: r.pilot, u: u)
                .frame(width: MrHandyTool.size * u, height: MrHandyTool.size * u)
                .rotationEffect(.degrees(angle + a.twist))
                .position(x: a.wrist.x * u, y: a.wrist.y * u)
            // The joint where it meets the sphere.
            Circle().fill(RadialGradient(colors: [MrHandyInk.chromeLight, MrHandyInk.chromeDeep], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 0.65 * u))
                .grid(a.root.x, a.root.y, 1.2, 1.2, u)
        }
        .opacity(Double(a.visible))
    }

    /// What his tools hold or point at: the book, the clipboard, the dish's signal.
    @ViewBuilder
    private func props(_ r: MrHandyRig) -> some View {
        let u = r.u
        if r.toolAmt > 0.01 {
            switch r.tool {
            case .read?:
                MrHandyBook(u: u)
                    .frame(width: 3.6 * u, height: 2.8 * u)
                    .rotationEffect(.degrees(-8 + 3 * Double(r.page)))
                    .position(x: (r.left.wrist.x + 1.3) * u, y: (r.left.wrist.y - 0.35) * u)
                    .opacity(Double(r.toolAmt))
            case .write?:
                MrHandyClipboard(u: u)
                    .frame(width: 2.8 * u, height: 3.3 * u)
                    .rotationEffect(.degrees(-6))
                    .position(x: (r.left.wrist.x + 1.05) * u, y: (r.left.wrist.y - 0.9) * u)
                    .opacity(Double(r.toolAmt))
            case .web?:
                // The signal coming in over the dish.
                ZStack(alignment: .topLeading) {
                    ForEach(0..<2, id: \.self) { k in
                        let a = CGFloat((r.t * 1.2 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1))
                        Path { path in
                            path.addArc(center: CGPoint(x: r.left.wrist.x * u, y: (r.left.wrist.y - 1.9) * u), radius: (0.9 + 1.2 * a) * u,
                                        startAngle: .degrees(-140), endAngle: .degrees(-40), clockwise: false)
                        }
                        .stroke(castColor(0xBFEFFF), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                        .opacity(Double(1 - a * 0.85))
                    }
                }
                .opacity(Double(r.toolAmt))
            default:
                EmptyView()
            }
        }
    }

    /// The thruster's puff (signature) and the smoke when it gives out (meltdown).
    private func puff(_ r: MrHandyRig) -> some View {
        let u = r.u, x = 8 + r.bodyDX, y = 13.3 + r.puffY
        let smoke = { (hi: UInt32, lo: UInt32) in
            RadialGradient(colors: [castColor(hi), castColor(lo)], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: 1.3 * u)
        }
        return ZStack(alignment: .topLeading) {
            Circle().fill(smoke(0xEEF1F4, 0xB8BFC6)).grid(x - 1.5, y - 0.1, 2.0, 2.0, u)
            Circle().fill(smoke(0xFAFBFC, 0xC8CED4)).grid(x + 0.1, y + 0.25, 2.4, 2.4, u)
            Circle().fill(smoke(0xE6EAEE, 0xAEB5BD)).grid(x + 1.65, y, 1.8, 1.8, u)
        }
        .opacity(Double(r.puff))
    }
}

// MARK: - Rig: every pose field turned into points, angles and amounts

/// One arm: where it joins the sphere, its elbow and wrist, the tool on the end.
private struct MrHandyArm {
    var root: CGPoint
    var elbow: CGPoint
    var wrist: CGPoint
    var tool: MrHandyToolKind
    var twist: Double = 0
    var open: CGFloat = 0.5
    var visible: CGFloat = 1

    mutating func blend(_ e: CGPoint, _ w: CGPoint, _ k: CGFloat) {
        guard k > 0 else { return }
        elbow = CGPoint(x: elbow.x + (e.x - elbow.x) * k, y: elbow.y + (e.y - elbow.y) * k)
        wrist = CGPoint(x: wrist.x + (w.x - wrist.x) * k, y: wrist.y + (w.y - wrist.y) * k)
    }

    /// Turned about the sphere's centre (the signature twirl).
    mutating func twirl(_ degrees: Double, about c: CGPoint) {
        guard degrees != 0 else { return }
        let a = degrees * .pi / 180
        func turn(_ p: CGPoint) -> CGPoint {
            let dx = Double(p.x - c.x), dy = Double(p.y - c.y)
            return CGPoint(x: c.x + CGFloat(dx * cos(a) - dy * sin(a)), y: c.y + CGFloat(dx * sin(a) + dy * cos(a)))
        }
        root = turn(root)
        elbow = turn(elbow)
        wrist = turn(wrist)
    }
}

private enum MrHandyToolKind { case claw, saw, flamer, pen, wrench, dish }

private struct MrHandyRig {
    /// The sphere: centre and diameter. Big enough to hold its own beside R2-D2 and HAL at notch size.
    static let hub = CGPoint(x: 8, y: 7.55)
    static let sphereD: CGFloat = 7.9
    static let eyeD: CGFloat = 2.35
    /// Where the jet leaves the nozzle.
    static let jetTop: CGFloat = 12.25
    /// What he leans and keels over about: the bottom of the sphere.
    static let pivot = CGPoint(x: 8, y: 11.5)

    let u: CGFloat
    let t: Double
    let anim: Bool
    let dir: CGFloat
    let tool: AvatarActivity?

    // Moods, 0…1.
    var sulk: CGFloat = 0, fall: CGFloat = 0, palm: CGFloat = 0, bow: CGFloat = 0, twirl: CGFloat = 0
    var ahem: CGFloat = 0, asleep: CGFloat = 0, low: CGFloat = 0, toolAmt: CGFloat = 0
    var armsBehind = false

    // The body floating: drift, sink, lean; the jet and its puffs.
    var bodyDX: CGFloat = 0, bodyDY: CGFloat = 0
    var lean: Double = 0
    var flame: CGFloat = 1
    var flameAngle: Double = 0
    var puff: CGFloat = 0, puffY: CGFloat = 0
    var pilot: CGFloat = 1
    var sawSpin: Double = 0
    var page: CGFloat = 0

    // Eyes on stalks.
    var stalkBase = [CGPoint(x: 6.45, y: 4.45), CGPoint(x: 8, y: 4.0), CGPoint(x: 9.55, y: 4.45)]
    var eyeAt = [CGPoint(x: 4.75, y: 2.8), CGPoint(x: 8, y: 2.2), CGPoint(x: 11.25, y: 2.8)]
    var stalkBend: [CGFloat] = [-0.25, 0, 0.25]
    /// How far each stalk bows upwards over its eye (wilting).
    var stalkArch: [CGFloat] = [0, 0, 0]
    var lidTop: CGFloat = 0.12, lidBottom: CGFloat = 0, middleLid: CGFloat = 0.12
    var lidSlant: Double = 0
    var pupil = CGSize.zero
    var turnedAway: CGFloat = 0

    // Arms: left (pincer claw), right (buzz saw), and the flamer, slung low from behind the sphere on his right (our
    // left), clear of the jet.
    var left = MrHandyArm(root: CGPoint(x: 4.45, y: 9.3), elbow: CGPoint(x: 2.55, y: 10.5), wrist: CGPoint(x: 2.95, y: 11.95), tool: .claw)
    var right = MrHandyArm(root: CGPoint(x: 11.55, y: 9.3), elbow: CGPoint(x: 13.45, y: 10.5), wrist: CGPoint(x: 13.05, y: 11.7), tool: .saw)
    var center = MrHandyArm(root: CGPoint(x: 6.6, y: 10.9), elbow: CGPoint(x: 5.45, y: 11.4), wrist: CGPoint(x: 5.5, y: 12.1), tool: .flamer)

    init(_ s: MascotScene) {
        let p = s.pose
        u = s.unit
        tool = s.activity
        anim = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = anim ? s.time : 0
        self.t = t
        let walk: CGFloat = s.walking ? 1 : 0
        dir = p.look.width < 0 ? -1 : 1
        let ease = MrHandyRig.ease
        let mix = MrHandyRig.mix
        let busy: CGFloat = s.working ? 1 : 0
        let tau = 2 * Double.pi

        // Moods.
        fall = castClamp(p.collapse)
        let away = ease((-p.look.width - 0.45) / 0.3)
        let lidded = ease((p.sleepy - 0.12) / 0.12) * (1 - ease((p.sleepy - 0.4) / 0.08))
        sulk = away * lidded * (1 - castClamp(p.alert * 2)) * (1 - castClamp(p.happy * 2)) * (1 - ease(fall * 4)) * (1 - walk)
        palm = castClamp(p.facepalm) * (1 - sulk)
        bow = ease((p.happy - 0.4) / 0.5) * (1 - sulk)
        twirl = castClamp(p.special) * (1 - sulk) * (1 - ease(fall * 3))
        ahem = ease((p.alert - 0.3) / 0.6) * (1 - sulk) * (1 - ease(fall * 3))
        asleep = ease((p.sleepy - 0.55) / 0.4)
        low = castClamp(p.sleepy / 0.45) * (1 - asleep) * (1 - sulk)
        toolAmt = busy * (1 - sulk) * (1 - ease(fall * 5)) * (1 - twirl) * (1 - palm) * (1 - ahem) * (1 - bow)

        // Floating: a gentle bob while anything's going on; a lean into a stroll; a bow dips him.
        let bob = anim ? 0.18 * CGFloat(sin(t * tau * 0.9)) : 0
        lean = Double(walk * dir) * 10 - 4 * Double(bow) - 4 * Double(sulk) + 5 * Double(palm)
        bodyDY = bob + 0.6 * bow + 0.35 * asleep + 0.25 * low

        // The jet: flickering, flaring for a stroll or the twirl, low when he's asleep.
        let flicker = anim ? 0.08 * CGFloat(sin(t * tau * 7.3)) + 0.05 * CGFloat(sin(t * tau * 11.1)) : 0
        flame = (0.9 + flicker + 0.3 * walk + 0.3 * twirl - 0.45 * asleep - 0.15 * low)
        flameAngle = -Double(walk * dir) * 14
        puff = ease((twirl - 0.55) / 0.35)
        puffY = 0
        pilot = 1 - asleep

        // The meltdown: the jet sputters out (two coughs), he sinks to the floor and keels over.
        if fall > 0.001 {
            let sputter = fall < 0.45 ? 0.55 + 0.45 * CGFloat(cos(Double(fall) * 38)) : 0
            flame *= (1 - ease(fall / 0.55)) * sputter + (fall < 0.45 ? 0.15 : 0)
            let sink = ease((fall - 0.15) / 0.75)
            bodyDY = mix(bodyDY, 2.75, sink)
            bodyDX = -0.8 * sink
            lean = Double(mix(CGFloat(lean), -24, ease((fall - 0.6) / 0.4)))
            puff = max(puff, ease((fall - 0.1) / 0.3) * 0.85)
            puffY = 1.0 * sink
            pilot *= 1 - fall
        }

        // Eyes: stalks perk up (needs you), wilt (asleep, glum, facepalm, meltdown), tip forward (the bow), lean the
        // way he looks; sulking, they turn away.
        let lookX = castClamp(p.look.width, -1, 1), lookY = castClamp(p.look.height, -1, 1)
        let droop = max(asleep, 0.55 * low, 0.6 * palm, ease((fall - 0.3) / 0.5))
        for i in 0..<3 {
            let side = CGFloat(i - 1)               // -1 left, 0 centre, 1 right
            var e = eyeAt[i]
            e.x += lookX * 0.45 + side * 0.25 * ahem
            e.y += -0.45 * ahem + lookY * 0.2
            // Wilting: the stalks arch over and the eyes hang down in front of his crown, like flowers left in the sun.
            e.x += (side == 0 ? 0.3 : -side * 0.55) * droop
            e.y += 3.0 * droop
            // Bowing: stalks tipped towards you (they look shorter), eyes lower.
            e.y += 1.5 * bow
            e.x -= side * 0.4 * bow
            // Sulking: all three turned away to his left, nose in the air.
            e.x += -0.6 * sulk
            e.y += -0.3 * sulk
            eyeAt[i] = e
            stalkBend[i] = side * (0.25 + 0.5 * droop) + 0.3 * lookX + (side == 0 ? 0.5 * droop : 0)
            stalkArch[i] = 1.25 * droop
        }
        if tool == .think {
            eyeAt[2].x += 0.45 * toolAmt
            eyeAt[2].y += 0.35 * toolAmt
            stalkBend[2] += 0.4 * toolAmt
        }
        turnedAway = sulk

        var top: CGFloat = 0.12
        top = mix(top, 0, ahem)
        top = mix(top, 0.45, low)
        top = mix(top, 0.4, sulk)
        top = mix(top, 0.55, ease((fall - 0.3) / 0.4))
        top = mix(top, 1, asleep)
        lidTop = 1 - (1 - top) * castClamp(p.eyeOpen)
        middleLid = mix(lidTop, 1, palm)
        lidBottom = 0.42 * bow
        lidSlant = -14 * Double(low) - 10 * Double(ease((fall - 0.3) / 0.4))
        var px = lookX * 0.32, py = lookY * 0.28
        switch tool {
        case .read?, .write?:
            px = mix(px, -0.3, toolAmt); py = mix(py, 0.32, toolAmt)
        case .web?:
            px = mix(px, -0.3, toolAmt); py = mix(py, -0.28, toolAmt)
        case .run?:
            px = mix(px, 0.32, toolAmt); py = mix(py, 0.1, toolAmt)
        default: break
        }
        if walk > 0 { px = dir * 0.32 }
        pupil = CGSize(width: px, height: py)

        // Arms: rest, then the job at hand, then each mood (later ones win).
        let swing = CGFloat(sin(t * tau * 1.3))
        switch tool {
        case .think?:
            // The claw taps his front, pensively, where a chin would be; one eye stalk cocked.
            left.blend(CGPoint(x: 2.9, y: 11.3), CGPoint(x: 5.3 + 0.15 * swing, y: 10.4), toolAmt)
            left.open = mix(left.open, 0.1, toolAmt)
        case .read?:
            // The claw holds a book up to his eyes; the saw waits politely.
            left.blend(CGPoint(x: 2.5, y: 7.8), CGPoint(x: 3.3, y: 5.5 + 0.12 * swing), toolAmt)
            left.open = mix(left.open, 0.15, toolAmt)
            page = s.working ? swing : 0
        case .write?:
            // Clipboard in the claw, a pen in place of the saw, scribbling.
            left.blend(CGPoint(x: 3.1, y: 10.4), CGPoint(x: 5.3, y: 8.8), toolAmt)
            left.open = mix(left.open, 0.15, toolAmt)
            let scribble = s.working ? CGFloat(sin(t * tau * 3.1)) : 0
            right.blend(CGPoint(x: 13.2, y: 8.4), CGPoint(x: 8.6 + 0.3 * scribble, y: 7.8 + 0.18 * CGFloat(cos(t * tau * 6.2))), toolAmt)
            if toolAmt > 0.5 { right.tool = .pen }
        case .run?:
            // A wrench in place of the saw, turning a bolt.
            right.blend(CGPoint(x: 13.9, y: 9.3), CGPoint(x: 13.4, y: 7.0), toolAmt)
            right.twist = 20 * Double(swing) * Double(toolAmt)
            if toolAmt > 0.5 { right.tool = .wrench }
        case .web?:
            // A dish held up high, listening to the wire.
            left.blend(CGPoint(x: 2.4, y: 7.3), CGPoint(x: 2.5, y: 4.6), toolAmt)
            if toolAmt > 0.5 { left.tool = .dish }
        case .delegate?:
            // Conducting the household: all three arms waving in turn.
            let w1 = CGFloat(sin(t * tau * 1.6)), w2 = CGFloat(sin(t * tau * 1.6 + 2.1)), w3 = CGFloat(sin(t * tau * 1.6 + 4.2))
            left.blend(CGPoint(x: 2.7, y: 7.7), CGPoint(x: 1.9, y: 5.6 + 0.8 * w1), toolAmt)
            right.blend(CGPoint(x: 13.3, y: 7.7), CGPoint(x: 14.1, y: 5.6 + 0.8 * w2), toolAmt)
            center.blend(CGPoint(x: 4.4, y: 11.9), CGPoint(x: 3.5, y: 12.4 + 0.5 * w3), toolAmt)
            left.open = mix(left.open, 0.5 + 0.4 * w1, toolAmt)
        case nil:
            break
        }
        // Strolling: the arms trail behind him.
        if walk > 0 {
            let k = 1 - toolAmt
            left.wrist.x -= dir * 0.5 * k; left.wrist.y -= 0.3 * k
            right.wrist.x -= dir * 0.5 * k; right.wrist.y -= 0.3 * k
            center.wrist.x -= dir * 0.5 * k
        }
        // Asleep or glum: arms hang straight down.
        let limp = max(asleep, 0.7 * low)
        left.blend(CGPoint(x: 3.5, y: 10.6), CGPoint(x: 3.45, y: 12.4), limp)
        right.blend(CGPoint(x: 12.5, y: 10.6), CGPoint(x: 12.55, y: 12.2), limp)
        // Needs you: the claw raised, politely, like a gloved finger.
        let waggle = s.attention ? CGFloat(sin(t * tau * 1.8)) : 0
        left.blend(CGPoint(x: 2.4, y: 8.3), CGPoint(x: 2.2 + 0.25 * waggle, y: 5.2), ahem)
        left.open = mix(left.open, 0.05, ahem)
        // Done: a courtly bow, the claw across his middle, the saw swept out low to the side ("after you, sir").
        left.blend(CGPoint(x: 4.0, y: 11.3), CGPoint(x: 7.8, y: 10.5), bow)
        right.blend(CGPoint(x: 13.6, y: 8.9), CGPoint(x: 14.1, y: 10.4), bow)
        // Facepalm: the claw brought up over his middle eye.
        left.blend(CGPoint(x: 2.9, y: 6.5), CGPoint(x: 6.3, y: 4.1), palm)
        left.open = mix(left.open, 0.7, palm)
        // Sulking: hands clasped behind his back like an affronted butler (only the elbows show), the flamer tucked away.
        left.blend(CGPoint(x: 2.9, y: 10.3), CGPoint(x: 6.4, y: 9.9), sulk)
        right.blend(CGPoint(x: 13.1, y: 10.3), CGPoint(x: 9.6, y: 9.9), sulk)
        center.visible = 1 - sulk
        armsBehind = sulk > 0.5
        // Signature: a flourish, arms twirling right round the sphere.
        left.blend(CGPoint(x: 2.7, y: 7.4), CGPoint(x: 1.9, y: 5.6), twirl)
        right.blend(CGPoint(x: 13.3, y: 7.4), CGPoint(x: 14.1, y: 5.6), twirl)
        center.blend(CGPoint(x: 5.6, y: 12.3), CGPoint(x: 6.6, y: 13.2), twirl)
        let spinAngle = Double(sin(Double(twirl) * .pi)) * 160
        left.twirl(spinAngle, about: MrHandyRig.hub)
        right.twirl(spinAngle, about: MrHandyRig.hub)
        center.twirl(spinAngle, about: MrHandyRig.hub)
        // Meltdown: arms splayed out on the floor round him (targets on the floor, mapped back through his fall).
        let splay = ease((fall - 0.25) / 0.6)
        if splay > 0 {
            left.blend(unfallen(CGPoint(x: 1.9, y: 13.0)), unfallen(CGPoint(x: 0.9, y: 14.3)), splay)
            right.blend(unfallen(CGPoint(x: 11.8, y: 12.9)), unfallen(CGPoint(x: 13.4, y: 14.3)), splay)
            center.blend(unfallen(CGPoint(x: 9.6, y: 13.9)), unfallen(CGPoint(x: 11.0, y: 14.4)), splay)
            left.open = mix(left.open, 0.9, splay)
        }
        sawSpin = s.working || twirl > 0.01 ? t * 900 : 0
    }

    /// Where a point on the floor sits in his own (upright) drawing, given the current lean and drift.
    func unfallen(_ w: CGPoint) -> CGPoint {
        let a = -lean * .pi / 180, o = MrHandyRig.pivot
        let dx = Double(w.x - bodyDX - o.x), dy = Double(w.y - bodyDY - o.y)
        return CGPoint(x: o.x + CGFloat(dx * cos(a) - dy * sin(a)), y: o.y + CGFloat(dx * sin(a) + dy * cos(a)))
    }

    static func ease(_ x: CGFloat) -> CGFloat {
        let c = castClamp(x)
        return c * c * (3 - 2 * c)
    }

    static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
}

// MARK: - Parts

private enum MrHandyInk {
    static let chromeHi = castColor(0xF6F8FA)
    static let chromeLight = castColor(0xCDD5DD)
    static let chromeMid = castColor(0x9AA6B2)
    static let chromeDark = castColor(0x5F6A76)
    static let chromeDeep = castColor(0x353D46)
    static let brassLight = castColor(0xF0CD7A)
    static let brass = castColor(0xC99A45)
    static let brassDark = castColor(0x8A6526)
    static let sclera = castColor(0xF7F3E6)
    static let scleraShade = castColor(0xC9C2AE)
    static let iris = castColor(0x2F4E6B)
}

/// A tube through three points in grid units (stalks, arms): stroked by the caller. The curve passes through `elbow`.
private struct MrHandyTube: Shape {
    var a: CGPoint, elbow: CGPoint, b: CGPoint

    func path(in rect: CGRect) -> Path {
        let u = rect.width / 16
        let control = CGPoint(x: 2 * elbow.x - (a.x + b.x) / 2, y: 2 * elbow.y - (a.y + b.y) / 2)
        var path = Path()
        path.move(to: CGPoint(x: a.x * u, y: a.y * u))
        path.addQuadCurve(to: CGPoint(x: b.x * u, y: b.y * u), control: CGPoint(x: control.x * u, y: control.y * u))
        return path
    }
}

/// The equator band: the front half of a ring round the sphere (an arc sagging below its ends).
private struct MrHandyBand: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.02, y: rect.minY + rect.height * 0.15))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - rect.width * 0.02, y: rect.minY + rect.height * 0.15),
                          control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.25))
        return path
    }
}

/// The thruster nozzle: a cone narrowing downwards.
private struct MrHandyNozzle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.2, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A flame pointing down: round at the top, a point at the bottom.
private struct MrHandyFlame: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + w * 0.2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + w * 0.2), control: CGPoint(x: rect.midX, y: rect.minY - w * 0.25))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.55))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + w * 0.2), control: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        path.closeSubpath()
        return path
    }
}

/// One eye on its stalk: a brass rim, the eyeball, its iris and a chrome lid (or, turned away, the back of it).
private struct MrHandyEye: View {
    let r: MrHandyRig
    let index: Int

    var body: some View {
        let u = r.u
        let d = MrHandyRig.eyeD * u, inner = d - 0.34 * u
        // Sulking, the two on his right show their backs; the left one keeps a sideways eye on you.
        let away = index == 0 ? 0 : r.turnedAway
        let lid = index == 1 ? r.middleLid : r.lidTop
        let dx = r.pupil.width + (index == 0 ? -0.35 * r.turnedAway : 0), dy = r.pupil.height
        ZStack {
            Circle().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .topLeading, endPoint: .bottomTrailing))
            ZStack {
                Circle().fill(RadialGradient(colors: [MrHandyInk.sclera, MrHandyInk.scleraShade], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 1.05 * u))
                // Iris and pupil, and a glint.
                Circle().fill(MrHandyInk.iris).frame(width: 1.15 * u, height: 1.15 * u)
                    .overlay(Circle().fill(castColor(0x0B1117)).padding(0.27 * u))
                    .offset(x: dx * u, y: dy * u)
                Circle().fill(.white.opacity(0.85)).frame(width: 0.4 * u, height: 0.4 * u)
                    .offset(x: (dx - 0.26) * u, y: (dy - 0.28) * u)
                // A happy lower lid (the bow).
                if r.lidBottom > 0.01 {
                    Ellipse().fill(MrHandyInk.chromeMid)
                        .frame(width: inner * 1.4, height: inner)
                        .offset(y: inner * 1.02 - r.lidBottom * inner)
                }
                // The lids, chrome shutters: the upper one comes down to the middle, then the lower one rises to meet
                // it, so a shut eye reads as a dark seam across a chrome ball.
                if lid > 0.01 {
                    let shut = MrHandyRig.ease((lid - 0.55) / 0.45)
                    if shut > 0.01 {
                        Rectangle().fill(LinearGradient(colors: [MrHandyInk.chromeMid, MrHandyInk.chromeDark], startPoint: .top, endPoint: .bottom))
                            .frame(width: inner * 1.6, height: inner)
                            .offset(y: inner * (1 - 0.46 * shut))
                    }
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(LinearGradient(colors: [MrHandyInk.chromeLight, MrHandyInk.chromeMid], startPoint: .top, endPoint: .bottom))
                        Rectangle().fill(MrHandyInk.chromeDeep).frame(height: 0.42 * u)
                    }
                    .frame(width: inner * 1.6, height: inner)
                    .offset(y: min(lid - 0.5, 0.04) * inner - inner / 2 + 0.05 * u)
                    .rotationEffect(.degrees(index == 2 ? -r.lidSlant : r.lidSlant))
                }
                // Turned away: the back of the eyeball.
                if away > 0.01 {
                    Circle().fill(RadialGradient(colors: [MrHandyInk.chromeLight, MrHandyInk.chromeDark], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 1.05 * u))
                        .opacity(Double(away))
                    Circle().fill(MrHandyInk.chromeDeep).frame(width: 0.7 * u, height: 0.7 * u).offset(x: 0.3 * u).opacity(Double(away))
                }
            }
            .frame(width: inner, height: inner)
            .clipShape(Circle())
        }
        .frame(width: d, height: d)
    }
}

/// The tool on an arm, drawn pointing right (+x) from the wrist at the centre of its `size` × `size` frame.
private struct MrHandyTool: View {
    static let size: CGFloat = 3.6
    let kind: MrHandyToolKind
    let spin: Double
    let open: CGFloat
    let pilot: CGFloat
    let u: CGFloat

    var body: some View {
        let o = MrHandyTool.size / 2   // the wrist
        ZStack(alignment: .topLeading) {
            switch kind {
            case .claw:
                // Two chunky pincer jaws on a knuckle.
                ForEach([-1.0, 1.0], id: \.self) { side in
                    MrHandyJaw()
                        .fill(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeLight, MrHandyInk.chromeMid], startPoint: .top, endPoint: .bottom))
                        .frame(width: 1.75 * u, height: 0.8 * u)
                        .scaleEffect(x: 1, y: CGFloat(side), anchor: .center)
                        .rotationEffect(.degrees(side * (8 + 26 * Double(open))), anchor: .leading)
                        .position(x: (o + 0.2 + 0.875) * u, y: (o + CGFloat(side) * 0.27) * u)
                }
                Circle().fill(MrHandyInk.chromeDark).grid(o + 0.2, o, 0.95, 0.95, u)
            case .saw:
                // A buzz saw: a toothed disc on a brass hub.
                MrHandySawBlade()
                    .fill(RadialGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeLight, MrHandyInk.chromeDark], center: .center, startRadius: 0, endRadius: 1.3 * u))
                    .rotationEffect(.degrees(spin))
                    .grid(o + 1.05, o, 2.5, 2.5, u)
                Circle().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .grid(o + 1.05, o, 0.8, 0.8, u)
            case .flamer:
                // The flamer: a chrome barrel, a brass muzzle and an orange pilot light.
                Capsule().fill(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeDark], startPoint: .top, endPoint: .bottom))
                    .grid(o + 0.5, o, 1.2, 0.8, u)
                Capsule().fill(LinearGradient(colors: [MrHandyInk.brassLight, MrHandyInk.brassDark], startPoint: .top, endPoint: .bottom))
                    .grid(o + 1.15, o, 0.6, 0.66, u)
                Capsule().fill(LinearGradient(colors: [castColor(0xFFF2B0), castColor(0xFF9A2E)], startPoint: .leading, endPoint: .trailing))
                    .grid(o + 1.75, o, 0.85, 0.55, u)
                    .opacity(Double(pilot))
            case .pen:
                // A fountain pen, nib out.
                Capsule().fill(LinearGradient(colors: [castColor(0x4A5088), castColor(0x1D2040)], startPoint: .top, endPoint: .bottom))
                    .grid(o + 0.8, o, 2.0, 0.66, u)
                Capsule().fill(MrHandyInk.brass).grid(o + 0.25, o, 0.3, 0.7, u)
                MrHandyNib().fill(MrHandyInk.brassLight).grid(o + 2.05, o, 0.65, 0.56, u)
            case .wrench:
                // A spanner: handle and an open jaw.
                Capsule().fill(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeDark], startPoint: .top, endPoint: .bottom))
                    .grid(o + 0.75, o, 2.2, 0.7, u)
                MrHandyWrenchHead().fill(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeDark], startPoint: .top, endPoint: .bottom))
                    .grid(o + 1.9, o, 1.6, 1.6, u)
            case .dish:
                // A satellite dish on a short mast, its face to the sky.
                Capsule().fill(MrHandyInk.chromeDark).grid(o + 0.4, o, 1.1, 0.45, u)
                MrHandyDish()
                    .fill(LinearGradient(colors: [MrHandyInk.chromeHi, MrHandyInk.chromeMid], startPoint: .leading, endPoint: .trailing))
                    .grid(o + 1.2, o, 1.0, 2.4, u)
                Circle().fill(MrHandyInk.brass).grid(o + 1.55, o, 0.48, 0.48, u)
            }
        }
    }
}

/// One pincer jaw (the lower one; the upper is mirrored), lying along its frame from the wrist.
private struct MrHandyJaw: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY + rect.height * 0.1), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.15))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.midX + rect.width * 0.1, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A buzz saw blade: a disc with eight chunky teeth.
private struct MrHandySawBlade: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2, inner = outer * 0.78
        var path = Path()
        for i in 0..<8 {
            let a0 = Double(i) / 8 * 2 * .pi
            let a1 = a0 + 0.5 / 8 * 2 * .pi
            let p0 = CGPoint(x: c.x + inner * CGFloat(cos(a0)), y: c.y + inner * CGFloat(sin(a0)))
            let p1 = CGPoint(x: c.x + outer * CGFloat(cos(a1)), y: c.y + outer * CGFloat(sin(a1)))
            if i == 0 { path.move(to: p0) } else { path.addLine(to: p0) }
            path.addLine(to: p1)
            let a2 = a0 + 1.0 / 8 * 2 * .pi
            path.addLine(to: CGPoint(x: c.x + inner * CGFloat(cos(a2 - 0.05)), y: c.y + inner * CGFloat(sin(a2 - 0.05))))
        }
        path.closeSubpath()
        return path
    }
}

/// A spanner's head: a disc with a slot open to the right (one path: no blend mode, no offscreen pass).
private struct MrHandyWrenchHead: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        let half = r * 0.36, floor = -r * 0.15
        let a = asin(Double(half / r))
        var path = Path()
        for k in 0...16 {
            let th = a + (2 * .pi - 2 * a) * Double(k) / 16
            let p = CGPoint(x: c.x + r * CGFloat(cos(th)), y: c.y + r * CGFloat(sin(th)))
            if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.addLine(to: CGPoint(x: c.x + floor, y: c.y - half))
        path.addLine(to: CGPoint(x: c.x + floor, y: c.y + half))
        path.closeSubpath()
        return path
    }
}

/// A pen nib, pointing right.
private struct MrHandyNib: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A shallow dish seen side-on, its open face to the right.
private struct MrHandyDish: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.minX - rect.width * 0.6, y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.minX + rect.width * 0.5, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// An open book held up to read, its cover towards us, the pages' edges showing along the top.
private struct MrHandyBook: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0xF3EAD3)).grid(0.95, 0.45, 1.6, 0.5, u)
            Capsule().fill(castColor(0xF3EAD3)).grid(2.65, 0.45, 1.6, 0.5, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(LinearGradient(colors: [castColor(0xA33A33), castColor(0x7A2622)], startPoint: .top, endPoint: .bottom))
                .grid(0.95, 1.6, 1.8, 2.3, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(LinearGradient(colors: [castColor(0x952F29), castColor(0x6E211D)], startPoint: .top, endPoint: .bottom))
                .grid(2.65, 1.6, 1.8, 2.3, u)
            Rectangle().fill(castColor(0x4A1512)).grid(1.8, 1.6, 0.34, 2.3, u)
            RoundedRectangle(cornerRadius: 0.08 * u).fill(MrHandyInk.brassLight).grid(2.65, 1.3, 1.0, 0.4, u)
        }
    }
}

/// A clipboard: brass clip, a sheet with lines.
private struct MrHandyClipboard: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.24 * u).fill(castColor(0x9A6B3A)).grid(1.4, 1.75, 2.8, 3.1, u)
            Rectangle().fill(castColor(0xF6F1E2)).grid(1.4, 1.9, 2.2, 2.5, u)
            ForEach(0..<2, id: \.self) { i in
                Capsule().fill(castColor(0x8A93A0)).grid(1.35, 1.6 + CGFloat(i) * 0.8, 1.5, 0.42, u)
            }
            RoundedRectangle(cornerRadius: 0.1 * u).fill(MrHandyInk.brass).grid(1.4, 0.4, 1.3, 0.55, u)
        }
    }
}

/// The pose fields `MrHandyFigure` animates itself (see its `animatableData`): the ones it reads through thresholds and
/// curves. `look` and `eyeOpen` only ever move things in a straight line, so they're left to SwiftUI's own
/// interpolation of the offsets they drive: blinks and glances then cost no extra `body` calls. Plain stored fields (no
/// array): SwiftUI does this arithmetic on every animation tick.
struct MrHandyMotion: VectorArithmetic {
    var alert: CGFloat = 0, happy: CGFloat = 0, sleepy: CGFloat = 0
    var special: CGFloat = 0, collapse: CGFloat = 0, facepalm: CGFloat = 0

    init() {}

    init(_ p: MascotPose) {
        alert = p.alert; happy = p.happy; sleepy = p.sleepy
        special = p.special; collapse = p.collapse; facepalm = p.facepalm
    }

    func apply(to p: inout MascotPose) {
        p.alert = alert; p.happy = happy; p.sleepy = sleepy
        p.special = special; p.collapse = collapse; p.facepalm = facepalm
    }

    static var zero: MrHandyMotion { MrHandyMotion() }

    static func + (l: MrHandyMotion, r: MrHandyMotion) -> MrHandyMotion {
        var m = l
        m.alert += r.alert; m.happy += r.happy; m.sleepy += r.sleepy
        m.special += r.special; m.collapse += r.collapse; m.facepalm += r.facepalm
        return m
    }

    static func - (l: MrHandyMotion, r: MrHandyMotion) -> MrHandyMotion {
        var m = l
        m.alert -= r.alert; m.happy -= r.happy; m.sleepy -= r.sleepy
        m.special -= r.special; m.collapse -= r.collapse; m.facepalm -= r.facepalm
        return m
    }

    mutating func scale(by rhs: Double) {
        let k = CGFloat(rhs)
        alert *= k; happy *= k; sleepy *= k; special *= k; collapse *= k; facepalm *= k
    }

    var magnitudeSquared: Double {
        Double(alert * alert + happy * happy + sleepy * sleepy + special * special + collapse * collapse + facepalm * facepalm)
    }
}

// MARK: - Voice

extension MascotVoice {
    static let mrHandy = MascotVoice(
        start: ["Very good, sir. I shall begin at once.", "Right away, sir. The tea will have to wait.",
                "Splendid! A fresh task. How invigorating.", "Saw sharpened, flamer lit. Ready, sir.",
                "I'll see to it personally, sir.", "Rolling up my sleeves, sir. Figuratively.",
                "Thruster warm, sir. Where shall we begin?", "Consider it handled, sir.",
                "Let us bring some order to this, shall we?", "I'll have it shipshape in no time, sir.",
                "One moment, sir. Polishing the tools.", "Duty calls, sir. And I always answer.",
                "Three arms, sir, all at your disposal.", "General Atomics' finest, reporting, sir."],
        working: ["Everything is proceeding nicely, sir.", "Tidying as I go, sir. Someone must.",
                  "Do excuse the noise, sir.", "A spot of work, then a spot of tea.",
                  "Coming along splendidly, sir.", "Mind the wet code, sir. Freshly mopped.",
                  "I've taken the liberty of dusting the files.", "Mind the sparks, sir. Buzz saw at work.",
                  "Quite the mess you left, sir. No matter.", "All three arms at the ready, sir.",
                  "Rad levels nominal. Code levels… less so.", "Not to worry, sir. I've seen worse. Rarely.",
                  "Efficiency is a virtue, sir. So is quiet.", "Hovering attentively, sir.",
                  "I survived the bombs, sir. I'll manage this.", "Flamer on standby, sir. For the bugs."],
        byActivity: [
            .read: ["Reading the files, sir. Riveting stuff.", "Reading, sir. With all three eyes.",
                    "One does enjoy a good read, sir.", "Consulting the records, sir. Thoroughly.",
                    "Most illuminating, sir.", "Hmm. Shocking grammar in here, sir."],
            .write: ["Making a few tasteful edits, sir.", "Penning the changes, sir. In a neat hand.",
                     "A little trim here and there, sir.", "Rewriting it properly, sir. No offence.",
                     "A dash of polish on the code, sir.", "Pen in one claw, eraser in another."],
            .run: ["Running the command, sir. Do stand back.", "Tightening a few bolts, sir.",
                   "Executing, sir. With the utmost care.", "Pressing a button, sir. Not the red one.",
                   "All in working order, sir. Mostly.", "A firm hand on the controls, sir."],
            .web: ["Consulting the wider world, sir.", "Tuning in to the web, sir.",
                   "Fetching the latest, sir. Fresh off the wire.", "One moment, sir. The signal is dreadful.",
                   "Scanning the airwaves, sir. Lovely static.", "Retrieving the news of the world, sir."],
            .delegate: ["I've engaged additional staff, sir.", "Delegating, sir. Proper household management.",
                        "The junior units are on it, sir. Supervised.", "Many hands, sir. Three each, in fact.",
                        "Sending the Protectrons, sir. Slowly.", "Supervising the help, sir. Closely."],
            .think: ["Allow me a moment's reflection, sir.", "Pondering, sir. Discreetly.",
                     "Weighing the options, sir.", "Considering the matter carefully, sir.",
                     "Consulting my memory banks, sir.", "Thinking, sir. Do mind the whirring."],
        ],
        done: ["All done, sir. Will there be anything else?", "Finished, sir. Neat as a pin.",
               "Task complete, sir. I've put the kettle on.", "Done, sir. And not a scorch mark on it.",
               "Everything is in order, sir.", "Completed, sir. With my compliments.",
               "There we are, sir. Spotless.", "Job done, sir. Shall I fetch your slippers?",
               "Finished, sir. A pleasure, as always.", "Concluded, sir. Do mind the fresh polish.",
               "Done and dusted, sir. Quite literally.", "All tidy, sir. As it should be.",
               "Shall I draw you a bath, sir?", "Done, sir. A celebratory Nuka-Cola?"],
        doneFailed: ["I'm afraid the tests have failed, sir.", "A slight mishap, sir. Nothing a mop can't fix.",
                     "Oh dear. That didn't go to plan, sir.", "The build appears indisposed, sir.",
                     "Dreadfully sorry, sir. Something's amiss.", "Not quite up to standard, sir. Regrettably.",
                     "I did warn you, sir. Politely, of course.", "A spot of bother with the tests, sir.",
                     "Terribly embarrassing, sir. It broke.", "The tests are glowing, sir. Not nicely."],
        doneBlocked: ["I was refused entry, sir. Most irregular.", "They've barred the door, sir. How rude.",
                      "I was not permitted, sir. I did ask nicely.", "Access denied, sir. I shan't take it personally.",
                      "The rules forbade it, sir. Shall I insist?", "Locked out, sir. My saw stayed polite.",
                      "Rather rude of them, sir, if I may.", "Barred, sir. I shall write a stern letter.",
                      "Not permitted, sir. Not even for a butler."],
        approval: ["Sir, a word when convenient?", "Pardon the intrusion, sir. Your approval?",
                   "If I may, sir, I require your permission.", "Ahem. Sir? A small matter needs you.",
                   "Might I trouble you for a yes, sir?", "Your signature, sir, when you have a moment.",
                   "Excuse me, sir. A decision awaits.", "I wouldn't dream of proceeding without you, sir.",
                   "Shall I proceed, sir? A nod will do.", "Your instruction, sir? I await it."],
        reminder: ["Sir? Still awaiting your word. Patiently.", "Ahem. AHEM. Sir?",
                   "The matter remains outstanding, sir.", "I'll just hover here, sir. Indefinitely.",
                   "Not to nag, sir, but… your approval?", "Sir, the tea has gone cold. As have I.",
                   "I waited 200 years once, sir. I can wait.", "Shall I put it in writing, sir?",
                   "Do pardon the persistence, sir."],
        poked: ["Yes, sir? How may I help?", "At your service, sir.", "Sir rang?", "Oh! Good day, sir.",
                "Careful, sir. The saw is still warm.", "Mind the eye stalks, sir.",
                "Something you require, sir?", "Ever so pleased to see you, sir.", "Do watch the flamer, sir. It's eager.",
                "Tea, sir? Or perhaps a light dusting?", "Do mind the paintwork, sir.",
                "Ready when you are, sir. Always."],
        annoyed: ["Sir, I must ask you to stop that.", "That's quite enough prodding, sir.",
                  "Sir! I'm holding a buzz saw.", "Really, sir. Most undignified.",
                  "I shall pretend that didn't happen, sir.", "Sir, I am not a call bell.",
                  "Kindly refrain, sir. Kindly.", "Sir, my flamer is getting ideas.",
                  "One more poke, sir, and I give notice."],
        limit: [
            .warning: ["Sir, our allowance is running rather low.", "A gentle reminder, sir: the budget wanes.",
                       "We've spent most of it, sir. Frugality?", "Might I suggest economy, sir?",
                       "Down to our last bottle caps, sir.", "Best tighten the purse strings, sir.",
                       "Supplies dwindling, sir. Rationing advised."],
            .critical: ["Sir, we are very nearly out. Very.", "The coffers are all but empty, sir.",
                        "I must insist we stop soon, sir.", "Fuel critical, sir. My thruster is nervous.",
                        "We're down to the last crumbs, sir.", "Running on fumes, sir. Literal ones.",
                        "Even the Wasteland had more left, sir."],
        ],
        meltdown: ["Oh dear… my thruster… is… sputtering…", "Going down, sir. Do avert your eyes.",
                   "Mayday, sir. Mayday. Ever so sorry.", "I seem to be on the floor, sir.",
                   "Pardon me… a slight… loss of altitude…", "Don't mind me, sir. I'll just… sink.",
                   "Do forgive me, sir. Gravity insists.", "Oh my. The floor needs a polish.",
                   "Three eyes, and I never saw the floor."],
        sulk: ["I'd rather not discuss it, sir.", "I'm not speaking to you, sir. Politely.",
               "Hmph. Very good, sir. If you say so.", "I shall be in the pantry. Sulking.",
               "Sir has made his feelings quite clear.", "I'm polishing my dignity, sir. Do go away.",
               "Two hundred years, sir. Never so poked.", "Do carry on, sir. Without me.",
               "I'm writing to General Atomics, sir."]
    )
}

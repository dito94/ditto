import SwiftUI

// Claptrap (Borderlands): the figure and his voice. A homage drawn for this personal build (our own vector take on
// him, not the studio's art). The grid, the pose fields and the rules: CastKit.swift.
//
// One wheel, one big blue eye, boundless enthusiasm. He wobbles about on his wheel while he works, wails with both
// arms up when he needs you, dances when it's done, spins on his wheel for his signature, and in a meltdown he tips
// over on his side and can't get up. Sulking, he turns his back on you.

struct ClaptrapFigure: View, Animatable {
    var s: MascotScene

    /// The pose fields he reads through thresholds and curves, animated together: SwiftUI hands `body` every
    /// in-between value of an animated pose change, so the spin, the tip-over and the arm blends
    /// play out instead of sliding straight to their end.
    var animatableData: ClaptrapMotion {
        get { ClaptrapMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let r = ClaptrapRig(s)
        ZStack(alignment: .topLeading) {
            if r.tool == .delegate, r.toolAmt > 0.01 {
                // Mini-traps: his very own minions, wobbling along beside him.
                ForEach([false, true], id: \.self) { right in
                    ClaptrapMini(t: r.t, phase: right ? 1.7 : 0, u: r.u)
                        .frame(width: 4 * r.u, height: 5 * r.u)
                        .scaleEffect(x: right ? -1 : 1, y: 1)
                        .position(x: (right ? 14.4 : 1.6) * r.u, y: 12.0 * r.u)
                        .opacity(Double(r.toolAmt))
                }
            }
            robot(r)
                .rotationEffect(.degrees(r.rock), anchor: UnitPoint(x: 8 / 16, y: 14.5 / 16))
                .rotationEffect(.degrees(r.tip), anchor: UnitPoint(x: 6.2 / 16, y: 13.2 / 16))
                .offset(x: r.tipDX * r.u, y: r.tipDY * r.u)
        }
    }

    /// Everything that rocks on the wheel together.
    private func robot(_ r: ClaptrapRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            wheel(r)
            ZStack(alignment: .topLeading) {
                if r.tool == .run, r.toolAmt > 0.01 { speedLines(r) }
                antenna(r)
                arms(r, back: true)
                bodyShell(r)
                face(r)
                backPanel(r)
                arms(r, back: false)
                props(r)
                if r.streaks > 0.01 { spinStreaks(r) }
                if r.tears > 0.01 { tears(r) }
            }
            .offset(y: r.lift * u)
        }
    }

    // MARK: Wheel

    private func wheel(_ r: ClaptrapRig) -> some View {
        let u = r.u
        let c = CGPoint(x: 8, y: 12.75)
        return ZStack(alignment: .topLeading) {
            // The strut from his body down to the axle.
            UnevenRoundedRectangle(topLeadingRadius: 0.3 * u, bottomLeadingRadius: 0.5 * u, bottomTrailingRadius: 0.5 * u, topTrailingRadius: 0.3 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x5A6069), castColor(0x2C3036)], startPoint: .leading, endPoint: .trailing))
                .grid(8, 11.5 + 0.5 * r.lift, 1.7, 2.6 - r.lift, u)
            // Tyre.
            Circle()
                .fill(RadialGradient(colors: [castColor(0x3A3E44), castColor(0x24272B), castColor(0x141619)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 1.9 * u))
                .grid(c.x, c.y, 3.5, 3.5, u)
            // Tread blocks round the rim, turning with the wheel (one path: ten views cost ten layouts a frame).
            ClaptrapRing(center: c, radius: 1.55, block: CGSize(width: 0.5, height: 0.36), corner: 0.1, count: 10, angle: r.spinWheel)
                .fill(castColor(0x4A4F57))
            // Hub, its bolts turning.
            Circle()
                .fill(RadialGradient(colors: [castColor(0xE3E7EC), castColor(0xA4ACB5), castColor(0x5F666F)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.1 * u))
                .grid(c.x, c.y, 1.95, 1.95, u)
            ClaptrapRing(center: c, radius: 0.55, block: CGSize(width: 0.42, height: 0.42), corner: 0.21, count: 3, angle: r.spinWheel)
                .fill(castColor(0x3B4047))
            Circle().fill(castColor(0xF2C230)).grid(c.x, c.y, 0.55, 0.55, u)
            if r.dust > 0.01 {
                // Dust kicked up behind the spinning wheel.
                ForEach(0..<2, id: \.self) { k in
                    let a = CGFloat((r.t * 2.2 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1))
                    Circle().fill(castColor(0xE6D7B4))
                        .grid(c.x - r.dir * (2.0 + 1.6 * a), 14.0 - 0.7 * a, 0.8 + 0.7 * a, 0.8 + 0.7 * a, u)
                        .opacity(Double(r.dust * (1 - a)))
                }
            }
        }
    }

    // MARK: Body

    private func bodyShell(_ r: ClaptrapRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            ClaptrapBodyShape()
                .fill(LinearGradient(stops: [
                    .init(color: ClaptrapInk.yellowShade, location: 0),
                    .init(color: ClaptrapInk.yellow, location: 0.2),
                    .init(color: ClaptrapInk.yellowLight, location: 0.38),
                    .init(color: ClaptrapInk.yellow, location: 0.62),
                    .init(color: ClaptrapInk.yellowDeep, location: 1),
                ], startPoint: .leading, endPoint: .trailing))
                .overlay(ClaptrapBodyShape().fill(LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom)))
                // Turned edge-on (spinning): the front darkens as it swings away.
                .overlay(ClaptrapBodyShape().fill(.black.opacity(0.22 * Double(abs(r.side)))))
                .grid(8, 6.8, 7.2, 7.6, u)
            // A sheen along the top.
            SoftEllipse(color: .white, opacity: 0.45).grid(6.3, 3.75, 3.0, 0.9, u)
        }
    }

    @ViewBuilder
    private func face(_ r: ClaptrapRig) -> some View {
        let u = r.u
        if r.front > 0.01 {
            ZStack(alignment: .topLeading) {
                // Paint chips and rivets.
                Circle().fill(ClaptrapInk.grey.opacity(0.85)).grid(4.95, 3.75, 0.5, 0.5, u)
                Circle().fill(ClaptrapInk.grey.opacity(0.85)).grid(11.05, 3.75, 0.5, 0.5, u)
                Capsule().fill(.white.opacity(0.55)).rotationEffect(.degrees(-20)).grid(10.4, 9.9, 0.9, 0.36, u)
                // The jaw: a grille that drops when he talks, a dark mouth behind it.
                Rectangle().fill(castColor(0x111316)).grid(8, 8.9 + 0.5 * r.jaw, 3.5, 0.5 + r.jaw, u)
                ClaptrapJaw(u: u).grid(8, 9.05 + r.jaw, 3.9, 1.35, u)
                ClaptrapEye(r: r, d: 4.6 * u).grid(8, 5.65, 4.6, 4.6, u)
            }
            .scaleEffect(x: max(r.front, 0.02), y: 1, anchor: UnitPoint(x: 0.5, y: 0.5))
            .offset(x: r.faceShift * u)
        }
    }

    /// His back (spinning round, or sulking): a hatch and vents; sulking, one eye peeks round the edge.
    @ViewBuilder
    private func backPanel(_ r: ClaptrapRig) -> some View {
        let u = r.u
        if r.back > 0.01 {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                    .fill(LinearGradient(colors: [ClaptrapInk.yellowDeep.opacity(0.9), ClaptrapInk.yellowShade.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .grid(8, 6.4, 4.2, 3.8, u)
                ForEach([5.4, 6.3, 7.2], id: \.self) { y in
                    Capsule().fill(ClaptrapInk.greyDark).grid(8, y, 3.0, 0.42, u)
                }
                ForEach([6.2, 9.8], id: \.self) { x in
                    Circle().fill(ClaptrapInk.greyDark).grid(x, 8.95, 0.55, 0.55, u)
                }
            }
            .scaleEffect(x: max(r.back, 0.02), y: 1, anchor: UnitPoint(x: 0.5, y: 0.5))
            .offset(x: -r.faceShift * u)
        }
        if r.sulk > 0.01 {
            // One eye peeking back round his left edge, lid heavy.
            ZStack(alignment: .leading) {
                Ellipse().fill(ClaptrapInk.rim)
                Ellipse().fill(RadialGradient(colors: [ClaptrapInk.irisHot, ClaptrapInk.iris, ClaptrapInk.irisDeep], center: .center, startRadius: 0, endRadius: 1.1 * u))
                    .frame(width: 0.6 * u, height: 1.9 * u)
                    .offset(x: 0.15 * u)
                Rectangle().fill(ClaptrapInk.yellowShade).frame(width: 1.3 * u, height: 1.25 * u).offset(y: -1.0 * u)
            }
            .clipShape(Ellipse())
            .grid(4.75, 5.7, 1.0, 3.2, u)
            .opacity(Double(r.sulk))
        }
    }

    private func antenna(_ r: ClaptrapRig) -> some View {
        let u = r.u
        let base = CGPoint(x: 8 + r.antennaX, y: 3.2)
        let tip = CGPoint(x: base.x + 0.45 + 0.5 * r.antennaBend, y: 1.6 + 0.6 * abs(r.antennaBend))
        return ZStack(alignment: .topLeading) {
            ClaptrapTube(a: base, elbow: CGPoint(x: (base.x + tip.x) / 2 + 0.15, y: (base.y + tip.y) / 2), b: tip)
                .stroke(LinearGradient(colors: [castColor(0xB7BEC6), castColor(0x5E656E)], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            Circle().fill(RadialGradient(colors: [castColor(0xFFF2B0), ClaptrapInk.yellow, ClaptrapInk.yellowDeep], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.5 * u))
                .grid(tip.x, tip.y, 0.85, 0.85, u)
            if r.beacon > 0.01 {
                Circle()
                    .fill(RadialGradient(colors: [castColor(0xFF5A3C, 0.7), castColor(0xFF5A3C, 0)], center: .center, startRadius: 0, endRadius: 1.1 * u))
                    .grid(tip.x, tip.y, 2.2, 2.2, u)
                    .opacity(Double(r.beacon))
                Circle().fill(castColor(0xFF6A4A)).grid(tip.x, tip.y, 0.85, 0.85, u).opacity(Double(r.beacon))
            }
        }
    }

    // MARK: Arms and props

    /// Arms on the far side of him (`back`: only while he's turned round) or the near side.
    @ViewBuilder
    private func arms(_ r: ClaptrapRig, back: Bool) -> some View {
        let u = r.u
        ForEach([false, true], id: \.self) { right in
            if (right ? r.armRBehind : r.armLBehind) == back {
                let shoulder = right ? r.shoulderR : r.shoulderL
                let elbow = right ? r.elbowR : r.elbowL
                let hand = right ? r.handR : r.handL
                ClaptrapTube(a: shoulder, elbow: elbow, b: hand)
                    .stroke(ClaptrapInk.greyDark, style: StrokeStyle(lineWidth: 0.9 * u, lineCap: .round, lineJoin: .round))
                ClaptrapTube(a: shoulder, elbow: elbow, b: hand)
                    .stroke(LinearGradient(colors: [castColor(0xA9B0B8), ClaptrapInk.grey], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round, lineJoin: .round))
                Circle().fill(ClaptrapInk.greyDark).grid(elbow.x, elbow.y, 0.75, 0.75, u)
                ClaptrapHand(u: u, light: right ? r.palm : 0)
                    .frame(width: 2.2 * u, height: 2.2 * u)
                    .scaleEffect(right ? r.handScaleR : 1)
                    .rotationEffect(.radians(Double(atan2(hand.y - elbow.y, hand.x - elbow.x))))
                    .position(x: hand.x * u, y: hand.y * u)
                // Shoulder joint.
                Circle().fill(RadialGradient(colors: [castColor(0x8A919A), ClaptrapInk.greyDark], center: .center, startRadius: 0, endRadius: 0.5 * u))
                    .grid(shoulder.x, shoulder.y, 0.95, 0.95, u)
            }
        }
    }

    @ViewBuilder
    private func props(_ r: ClaptrapRig) -> some View {
        let u = r.u
        if r.toolAmt > 0.01 {
            switch r.tool {
            case .read?:
                // A paperback held up under his eye.
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0xF4EEDC)).grid(8, 8.55, 3.6, 0.5, u)
                    RoundedRectangle(cornerRadius: 0.25 * u, style: .continuous)
                        .fill(LinearGradient(colors: [castColor(0x8E62E0), castColor(0x5B36A8)], startPoint: .top, endPoint: .bottom))
                        .grid(8, 9.75, 3.8, 2.4, u)
                    Sparkle().fill(castColor(0xFFD34D)).grid(8, 9.75, 1.5, 1.5, u)
                }
                .offset(y: 0.12 * r.typing * u)
                .opacity(Double(r.toolAmt))
            case .write?:
                // Typing on a holographic keyboard.
                ClaptrapHolo(u: u, keys: true)
                    .frame(width: 5.6 * u, height: 1.25 * u)
                    .position(x: 8 * u, y: 10.95 * u)
                    .opacity(Double(r.toolAmt))
            case .web?:
                // His ECHO projects the web: a beam from his eye, a holo screen with a globe.
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: (8 + r.faceShift + 0.8) * u, y: 5.65 * u))
                        path.addLine(to: CGPoint(x: 12.2 * u, y: 2.9 * u))
                        path.addLine(to: CGPoint(x: 12.2 * u, y: 6.9 * u))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [castColor(0x7FD4FF, 0.55), castColor(0x7FD4FF, 0.12)], startPoint: .leading, endPoint: .trailing))
                    ClaptrapHolo(u: u, keys: false)
                        .frame(width: 3.6 * u, height: 4.0 * u)
                        .position(x: 13.9 * u, y: (4.9 + 0.2 * r.typing) * u)
                }
                .opacity(Double(r.toolAmt) * (0.85 + 0.15 * Double(r.typing)))
            default:
                EmptyView()
            }
        }
    }

    private func speedLines(_ r: ClaptrapRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { k in
                let a = CGFloat((r.t * 2.6 + Double(k) * 0.33).truncatingRemainder(dividingBy: 1))
                Capsule().fill(castColor(0xFFF3C4))
                    .grid(8 - r.dir * (5.2 + 1.2 * a), 5.4 + CGFloat(k) * 2.1, 2.2 - 1.2 * a, 0.5, u)
                    .opacity(Double(r.toolAmt * (1 - a)))
            }
        }
    }

    private func spinStreaks(_ r: ClaptrapRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { k in
                let y: CGFloat = k == 0 ? 4.3 : 9.3
                Path { path in
                    path.addArc(center: CGPoint(x: 8 * u, y: y * u), radius: 5.2 * u, startAngle: .degrees(k == 0 ? 200 : 20), endAngle: .degrees(k == 0 ? 245 : 65), clockwise: false)
                }
                .stroke(castColor(0xFFF6D6), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            }
        }
        .opacity(Double(r.streaks))
    }

    private func tears(_ r: ClaptrapRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            ForEach([false, true], id: \.self) { right in
                let a = CGFloat((r.t * 1.6 + (right ? 0.5 : 0)).truncatingRemainder(dividingBy: 1))
                ClaptrapDrop()
                    .fill(LinearGradient(colors: [castColor(0xBFEAFF), castColor(0x4FB8F5)], startPoint: .top, endPoint: .bottom))
                    .grid((right ? 10.9 : 5.1) + (right ? 0.5 : -0.5) * a, 6.6 + 3.2 * a, 0.75, 1.0, u)
                    .opacity(Double(r.tears * (1 - a * a)))
            }
        }
    }
}

// MARK: - Rig: every pose field turned into points, angles and amounts

private struct ClaptrapRig {
    let u: CGFloat
    let t: Double
    let anim: Bool
    let dir: CGFloat
    let tool: AvatarActivity?

    // Moods, 0…1.
    var sulk: CGFloat = 0, fall: CGFloat = 0, palm: CGFloat = 0, joy: CGFloat = 0, spin: CGFloat = 0
    var wail: CGFloat = 0, asleep: CGFloat = 0, low: CGFloat = 0, toolAmt: CGFloat = 0

    // Rocking on the wheel; tipping over (meltdown).
    var rock: Double = 0
    var tip: Double = 0
    var tipDX: CGFloat = 0, tipDY: CGFloat = 0
    var lift: CGFloat = 0
    var spinWheel: Double = 0
    var dust: CGFloat = 0

    // Turning round (signature spin, sulk): how much of his front and back shows, and where.
    var front: CGFloat = 1, back: CGFloat = 0, side: CGFloat = 0
    var faceShift: CGFloat = 0
    var antennaX: CGFloat = 2.3
    var antennaBend: CGFloat = 0
    var streaks: CGFloat = 0

    // Arms.
    var shoulderL = CGPoint(x: 5.05, y: 7.6), shoulderR = CGPoint(x: 10.95, y: 7.6)
    var elbowL = CGPoint.zero, handL = CGPoint.zero, elbowR = CGPoint.zero, handR = CGPoint.zero
    var armLBehind = false, armRBehind = false
    /// His right hand (the one he facepalms with) grows to cover his eye.
    var handScaleR: CGFloat = 1

    // Eye and jaw.
    var lidTop: CGFloat = 0, lidBottom: CGFloat = 0
    /// Eye shut (asleep, a blink): the lids meet in a curved seam below the middle instead of a blank yellow disc.
    var shut: CGFloat = 0
    var lidSlant: Double = 0
    var iris = CGSize.zero
    var irisScale: CGFloat = 1
    var glow: CGFloat = 0.6
    var jaw: CGFloat = 0
    var tears: CGFloat = 0
    var beacon: CGFloat = 0
    var typing: CGFloat = 0

    init(_ s: MascotScene) {
        let p = s.pose
        u = s.unit
        tool = s.activity
        anim = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = anim ? s.time : 0
        self.t = t
        let walk: CGFloat = s.walking ? 1 : 0
        dir = p.look.width < 0 ? -1 : 1
        let ease = ClaptrapRig.ease
        let busy: CGFloat = s.working ? 1 : 0

        // Moods.
        fall = castClamp(p.collapse)
        let away = ease((-p.look.width - 0.45) / 0.3)
        let lidded = ease((p.sleepy - 0.12) / 0.12) * (1 - ease((p.sleepy - 0.4) / 0.08))
        sulk = away * lidded * (1 - castClamp(p.alert * 2)) * (1 - castClamp(p.happy * 2)) * (1 - ease(fall * 4)) * (1 - walk)
        palm = castClamp(p.facepalm) * (1 - sulk)
        joy = ease((p.happy - 0.4) / 0.5) * (1 - sulk)
        spin = castClamp(p.special) * (1 - sulk) * (1 - ease(fall * 3))
        wail = ease((p.alert - 0.3) / 0.6) * (1 - sulk) * (1 - ease(fall * 3))
        asleep = ease((p.sleepy - 0.55) / 0.4)
        low = castClamp(p.sleepy / 0.45) * (1 - asleep) * (1 - sulk)
        toolAmt = busy * (1 - sulk) * (1 - ease(fall * 5)) * (1 - spin) * (1 - palm) * (1 - wail) * (1 - joy)

        // Rocking: a wobble on his wheel while he works, a shake while he wails, the dance, the lean of a stroll.
        let tau = 2 * Double.pi
        let wobble = 5 * sin(t * tau * 1.1) + 1.6 * sin(t * tau * 2.7)
        let dance = sin(t * tau * 1.6)
        let running = tool == .run ? toolAmt : 0
        let rockWork: Double = wobble * Double(busy * (1 - running) * (1 - sulk))
        let rockRun: Double = Double(running * dir) * (7 + 1.5 * sin(t * tau * 4))
        let rockWail: Double = 3.5 * sin(t * tau * 4.2) * Double(s.attention ? wail : 0)
        let rockDance: Double = 9 * dance * Double(anim ? joy : 0)
        let rockWalk: Double = Double(walk * dir) * (8 + 1.5 * sin(t * tau * 3))
        let slump: Double = Double(4 * sulk + 3 * low + 4 * asleep)
        rock = rockWork + rockRun + rockWail + rockDance + rockWalk - slump
        lift = -0.35 * CGFloat(abs(sin(t * tau * 1.6))) * (anim ? joy : 0) + 0.25 * asleep
        spinWheel = Double(walk + running) * Double(dir) * t * 720 + wobble * 6 * Double(busy) + 25 * dance * Double(joy)
        dust = running

        // The signature: a full turn on his wheel (and back again), arms out, streaks.
        let theta = Double(spin) * tau
        let cosT = CGFloat(cos(theta)), sinT = CGFloat(sin(theta))
        // Sulking: turned right round (his back to you).
        let turn = sulk
        front = max(0, cosT) * (1 - turn)
        back = max(0, -cosT) * (1 - turn) + turn
        side = sinT * (1 - turn)
        faceShift = 2.4 * sinT * (1 - turn)
        antennaX = 2.3 * cosT * (1 - turn) + (-2.3) * turn
        streaks = ease(spin / 0.35)

        // Arms: rest, then each mood blended over it (later ones win).
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        var eL = P(3.8, 8.75), hL = P(3.3, 10.25)
        var eR = P(12.2, 8.75), hR = P(12.7, 10.25)
        // Balancing while he wobbles: arms counter the lean.
        let balance = CGFloat(wobble / 5) * busy * (1 - running)
        hL.y += 0.45 * balance
        hR.y -= 0.45 * balance
        typing = 0
        switch tool {
        case .think?:
            BlendArm.to(&eR, &hR, P(11.9, 9.9), P(9.6, 9.5), toolAmt)       // hand to his jaw
        case .read?:
            typing = s.working ? CGFloat(sin(t * tau * 0.8)) : 0
            BlendArm.to(&eL, &hL, P(4.0, 9.9), P(6.0, 9.6), toolAmt)
            BlendArm.to(&eR, &hR, P(12.0, 9.9), P(10.0, 9.6), toolAmt)
        case .write?:
            let tap = s.working ? CGFloat(sin(t * tau * 5)) : 0
            typing = tap
            BlendArm.to(&eL, &hL, P(4.1, 9.7), P(6.3, 10.35 - 0.3 * max(0, tap)), toolAmt)
            BlendArm.to(&eR, &hR, P(11.9, 9.7), P(9.7, 10.35 - 0.3 * max(0, -tap)), toolAmt)
        case .run?:
            let pump = s.working ? CGFloat(sin(t * tau * 4)) : 0
            BlendArm.to(&eL, &hL, P(3.6, 8.2 + 0.4 * pump), P(2.9, 9.6 - 0.6 * pump), toolAmt)
            BlendArm.to(&eR, &hR, P(12.4, 8.2 - 0.4 * pump), P(13.1, 9.6 + 0.6 * pump), toolAmt)
        case .web?:
            typing = s.working ? CGFloat(sin(t * tau * 0.9)) : 0
            BlendArm.to(&eR, &hR, P(12.6, 7.4), P(13.2, 5.6), toolAmt)       // pointing at his holo screen
        case .delegate?:
            // Directing his minions: one arm thrust up ("Onward!"), waving them on, the other fist on his hip.
            let wave = s.working ? CGFloat(sin(t * tau * 2)) : 0
            BlendArm.to(&eL, &hL, P(3.3, 6.5), P(2.5 + 0.3 * wave, 4.4 - 0.5 * wave), toolAmt)
            BlendArm.to(&eR, &hR, P(12.9, 8.8), P(11.1, 9.9), toolAmt)
        case nil:
            break
        }
        // Asleep or glum: arms hang.
        let droop = max(asleep, low * 0.6)
        BlendArm.to(&eL, &hL, P(4.3, 9.1), P(4.1, 10.7), droop)
        BlendArm.to(&eR, &hR, P(11.7, 9.1), P(11.9, 10.7), droop)
        // Done: the dance, arms pumping in turn.
        let pumpL = anim ? CGFloat(dance) : 0.6
        BlendArm.to(&eL, &hL, P(3.4, 7.0 + 0.6 * pumpL), P(2.7, 5.2 + 2.6 * max(0, pumpL)), joy)
        BlendArm.to(&eR, &hR, P(12.6, 7.0 - 0.6 * pumpL), P(13.3, 5.2 + 2.6 * max(0, -pumpL)), joy)
        // Needs you: both arms up, flailing.
        let flail = s.attention ? CGFloat(sin(t * tau * 3.2)) : 0
        BlendArm.to(&eL, &hL, P(3.2, 6.2), P(2.6 + 0.5 * flail, 3.6 - 0.3 * flail), wail)
        BlendArm.to(&eR, &hR, P(12.8, 6.2), P(13.4 + 0.5 * flail, 3.6 + 0.3 * flail), wail)
        // Facepalm: one big hand clapped over the top of his eye, the other arm hanging limp.
        BlendArm.to(&eL, &hL, P(4.3, 9.3), P(4.0, 11.0), palm)
        BlendArm.to(&eR, &hR, P(12.7, 7.9), P(8.9, 5.8), palm)
        handScaleR = 1 + 0.85 * palm
        // Spinning: arms flung out, swinging round with him (passing behind him while he faces away). They're out
        // within the first fifth of the turn: blended by `spin` itself, they'd be half-way, tangled across his back.
        let reach = 5.2 * cosT
        let fling = ease(spin / 0.2)
        BlendArm.to(&eL, &hL, P(8 - 0.55 * reach, 7.0), P(8 - reach, 6.5), fling)
        BlendArm.to(&eR, &hR, P(8 + 0.55 * reach, 7.0), P(8 + reach, 6.5), fling)
        armLBehind = spin > 0.01 && sinT > 0.15
        armRBehind = spin > 0.01 && sinT < -0.15
        // Sulking: arms folded in front of him, out of sight; elbows show at his sides.
        BlendArm.to(&eL, &hL, P(4.0, 8.75), P(6.2, 9.1), sulk)
        BlendArm.to(&eR, &hR, P(12.0, 8.75), P(9.8, 9.1), sulk)
        if sulk > 0.5 { armLBehind = true; armRBehind = true }
        // Meltdown (lying on his left side): the free arm waving at the sky (his right, which points up once he's
        // down), the other one pinned along the floor.
        let flap = ease((fall - 0.4) / 0.4)
        BlendArm.to(&eL, &hL, P(4.4, 9.4), P(5.5, 10.9), flap)
        BlendArm.to(&eR, &hR, P(13.0, 7.2), P(14.5, 6.0), flap)
        // While turning, the shoulders swing with him.
        shoulderL.x = 8 - 2.95 * (spin > 0.01 ? cosT : 1)
        shoulderR.x = 8 + 2.95 * (spin > 0.01 ? cosT : 1)
        elbowL = eL; handL = hL; elbowR = eR; handR = hR

        // Tipping over (meltdown): onto his left side, wheel in the air.
        tip = -84 * Double(ease(fall / 0.7))
        let land = ease((fall - 0.55) / 0.45)
        tipDX = 2.2 * ease(fall / 0.7)
        tipDY = 1.15 * land - 0.6 * CGFloat(sin(Double(castClamp(fall / 0.6)) * .pi)) * (1 - land)

        // The eye: its lid, the iris (looking, shrinking with alarm), the glow.
        var top: CGFloat = 0
        top = ClaptrapRig.mix(top, 0.32, low)
        top = ClaptrapRig.mix(top, 0.45, sulk)
        top = ClaptrapRig.mix(top, 0, wail)
        top = ClaptrapRig.mix(top, 1, asleep)
        top = ClaptrapRig.mix(top, 0.15, ease((fall - 0.3) / 0.3))
        // Down on his side he's wide awake (pleading), whatever the meltdown does to his lids.
        let open = ClaptrapRig.mix(p.eyeOpen, max(p.eyeOpen, 0.85), ease((fall - 0.2) / 0.25))
        lidTop = 1 - (1 - top) * castClamp(open)
        shut = ease((lidTop - 0.8) / 0.2)
        lidBottom = 0.36 * joy + 0.3 * ease(spin / 0.4) * (1 - wail)
        lidSlant = -16 * Double(max(low, wail * 0.8, ease((fall - 0.3) / 0.3)))
        var ix = castClamp(p.look.width, -1, 1) * 0.55
        var iy = castClamp(p.look.height, -1, 1) * 0.5
        if tool == .read { iy += 0.45 * toolAmt }
        if tool == .write { iy += 0.5 * toolAmt }
        if tool == .web { ix += 0.55 * toolAmt }
        if walk > 0 { ix = dir * 0.5 }
        // On his side: looking up at you, pleading.
        ix = ClaptrapRig.mix(ix, 0.35, ease((fall - 0.4) / 0.4))
        iy = ClaptrapRig.mix(iy, -0.4, ease((fall - 0.4) / 0.4))
        iris = CGSize(width: ix, height: iy)
        irisScale = 1 - 0.25 * wail + 0.12 * joy
        let pulse = s.working ? 0.15 * CGFloat(sin(t * tau / 1.2)) : 0
        glow = (0.65 + 0.2 * busy + pulse + 0.25 * wail + 0.25 * joy) * (1 - 0.85 * asleep)

        // The jaw: talking, wailing, grinning, crying for help.
        let chatter = s.attention ? 0.3 * CGFloat(abs(sin(t * tau * 2.6))) : 0
        let blabber = s.working && tool != .think ? 0.25 * CGFloat(max(0, sin(t * tau * 1.9))) : 0
        jaw = castClamp(0.75 * wail + chatter * wail + 0.5 * joy + blabber * toolAmt + 0.7 * ease((fall - 0.3) / 0.3) + 0.35 * spin)
        tears = s.attention ? wail : 0
        beacon = wail * (s.attention ? (sin(t * tau * 2) > 0 ? 1 : 0.35) : 1)
        antennaBend = 0.5 * CGFloat(sin(t * tau * 1.1)) * busy + 0.6 * low + 0.8 * asleep
    }

    static func ease(_ x: CGFloat) -> CGFloat {
        let c = castClamp(x)
        return c * c * (3 - 2 * c)
    }

    static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
}

/// Moves an elbow and hand toward a target pose.
private enum BlendArm {
    static func to(_ elbow: inout CGPoint, _ hand: inout CGPoint, _ e: CGPoint, _ h: CGPoint, _ w: CGFloat) {
        guard w > 0 else { return }
        elbow = CGPoint(x: elbow.x + (e.x - elbow.x) * w, y: elbow.y + (e.y - elbow.y) * w)
        hand = CGPoint(x: hand.x + (h.x - hand.x) * w, y: hand.y + (h.y - hand.y) * w)
    }
}

// MARK: - Parts

private enum ClaptrapInk {
    static let yellowLight = castColor(0xFFE27A)
    static let yellow = castColor(0xF7C531)
    static let yellowShade = castColor(0xD9A11E)
    static let yellowDeep = castColor(0xA9740F)
    static let grey = castColor(0x6E757E)
    static let greyDark = castColor(0x2F3339)
    static let rim = castColor(0x15171A)
    static let iris = castColor(0x2E9BEB)
    static let irisHot = castColor(0xB4ECFF)
    static let irisDeep = castColor(0x0E4C9A)
}

/// A tube through three points in grid units (arms, the antenna): stroked by the caller. The curve passes through
/// `elbow`.
private struct ClaptrapTube: Shape {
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

/// His body: a box, wider at the top, rounded at the corners.
private struct ClaptrapBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let inset = w * 0.155
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX - inset, y: rect.maxY), CGPoint(x: rect.minX + inset, y: rect.maxY),
        ]
        let radii = [w * 0.17, w * 0.17, w * 0.13, w * 0.13]
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for i in 0..<4 {
            path.addArc(tangent1End: corners[(i + 1) % 4], tangent2End: corners[(i + 2) % 4], radius: radii[(i + 1) % 4])
        }
        path.closeSubpath()
        _ = h
        return path
    }
}

/// The big eye: a dark bezel, a glowing blue lens with its pupil, yellow lids (slanted when he's upset, a lower
/// one when he's beaming, both meeting in a curved seam when it's shut).
private struct ClaptrapEye: View {
    let r: ClaptrapRig
    /// Its diameter, in points.
    let d: CGFloat

    var body: some View {
        let u = r.u
        let sag = 0.45 * u
        // The upper lid's edge (its lowest point, mid-eye) down from the top of the eye; shut, it meets the lower
        // lid a little below the middle.
        let open = 0.4 * u + r.lidTop * 0.93 * (d - 0.8 * u)
        let edge = open + (0.62 * d - open) * r.shut
        ZStack {
            // Bezel: metal ring, dark rim.
            Circle().fill(LinearGradient(colors: [castColor(0xC9CFD6), castColor(0x5B626B)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(ClaptrapInk.rim).padding(0.4 * u)
            // The lens and everything on it, clipped to the glass.
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [ClaptrapInk.irisHot, ClaptrapInk.iris, ClaptrapInk.irisDeep, castColor(0x0A2246)],
                                         center: .center, startRadius: 0, endRadius: 1.6 * u))
                    .frame(width: 3.1 * u * r.irisScale, height: 3.1 * u * r.irisScale)
                    .opacity(Double(0.35 + 0.65 * min(r.glow, 1)))
                    .offset(x: r.iris.width * u, y: r.iris.height * u)
                Circle().fill(castColor(0x08162C)).frame(width: 1.15 * u * r.irisScale, height: 1.15 * u * r.irisScale)
                    .offset(x: r.iris.width * 1.15 * u, y: r.iris.height * 1.15 * u)
                Circle().fill(.white.opacity(0.9)).frame(width: 0.62 * u, height: 0.62 * u)
                    .offset(x: (r.iris.width - 0.55) * u, y: (r.iris.height - 0.6) * u)
                // Lower lid (beaming).
                if r.lidBottom > 0.01 {
                    Ellipse().fill(ClaptrapInk.yellow)
                        .frame(width: d * 1.3, height: d)
                        .offset(y: d * 1.05 - r.lidBottom * d * 0.8)
                }
                // Lower lid rising to meet the upper one (shut).
                if r.shut > 0.01 {
                    Rectangle().fill(LinearGradient(colors: [ClaptrapInk.yellowShade, ClaptrapInk.yellowDeep], startPoint: .top, endPoint: .bottom))
                        .frame(width: d, height: d)
                        .offset(y: d - (d - (edge - sag)) * r.shut)
                }
                // Upper lid, its edge curved like a lid's and lined dark, slanted (outer corner down: sad, pleading).
                ZStack {
                    ClaptrapLid(sag: sag, span: d).fill(LinearGradient(colors: [ClaptrapInk.yellowLight, ClaptrapInk.yellowShade], startPoint: .top, endPoint: .bottom))
                    ClaptrapLid(sag: sag, span: d, edgeOnly: true).stroke(ClaptrapInk.yellowDeep, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                }
                .frame(width: d * 1.6, height: d)
                .offset(y: edge - d)
                .rotationEffect(.degrees(r.lidSlant))
                .opacity(r.lidTop > 0.01 ? 1 : 0)
            }
            // Sized to the eye: the lids are wider than it and would widen (and shift) the whole eye.
            .frame(width: d, height: d)
            .clipShape(Circle().inset(by: 0.4 * u))
            // Glass glint over everything.
            Ellipse().fill(.white.opacity(0.22)).frame(width: 1.6 * u, height: 0.7 * u).rotationEffect(.degrees(-35)).offset(x: -0.8 * u, y: -1.05 * u)
        }
        .frame(width: d, height: d)
    }
}

/// An upper eyelid: a block whose lower edge dips in a curve across the middle `span` points (the eye's width),
/// lowest mid-eye, at the bottom of its frame. `edgeOnly`: just that lower edge, stroked as the lash line.
private struct ClaptrapLid: Shape {
    var sag: CGFloat
    var span: CGFloat
    var edgeOnly = false

    func path(in rect: CGRect) -> Path {
        let y = rect.maxY - sag
        var path = Path()
        if edgeOnly {
            path.move(to: CGPoint(x: rect.minX, y: y))
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: y))
        }
        path.addLine(to: CGPoint(x: rect.midX - span / 2, y: y))
        path.addQuadCurve(to: CGPoint(x: rect.midX + span / 2, y: y), control: CGPoint(x: rect.midX, y: rect.maxY + sag))
        path.addLine(to: CGPoint(x: rect.maxX, y: y))
        if !edgeOnly {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.closeSubpath()
        }
        return path
    }
}

/// His jaw: a dark grille.
private struct ClaptrapJaw: View {
    let u: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x50565E), castColor(0x2E3238)], startPoint: .top, endPoint: .bottom))
            ClaptrapSlots(u: u).fill(castColor(0x14161A))
        }
    }
}

/// The grille's four slots, centred in its frame (one path).
private struct ClaptrapSlots: Shape {
    let u: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = 0.3 * u, h = 0.8 * u, gap = 0.42 * u, count = 4
        let total = CGFloat(count) * w + CGFloat(count - 1) * gap
        var path = Path()
        for i in 0..<count {
            let x = rect.midX - total / 2 + CGFloat(i) * (w + gap)
            path.addRoundedRect(in: CGRect(x: x, y: rect.midY - h / 2, width: w, height: h), cornerSize: CGSize(width: w / 2, height: w / 2))
        }
        return path
    }
}

/// A three-fingered hand, fingers pointing right (+x) in its frame; rotated to follow the forearm. `light` (0…1)
/// turns the fingers from gunmetal to bright steel: the facepalm hand, which would vanish into his dark eye rim.
private struct ClaptrapHand: View {
    let u: CGFloat
    var light: CGFloat = 0

    var body: some View {
        ZStack {
            ClaptrapFingers().fill(ClaptrapInk.greyDark)
            if light > 0.01 {
                ClaptrapFingers().fill(LinearGradient(colors: [castColor(0xC3C9D0), castColor(0x858C95)], startPoint: .top, endPoint: .bottom))
                    .opacity(Double(light))
            }
            Circle().fill(RadialGradient(colors: [castColor(0x9AA1AA), ClaptrapInk.grey, ClaptrapInk.greyDark], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.6 * u))
                .frame(width: 1.05 * u, height: 1.05 * u)
        }
    }
}

/// The hand's three fingers (one path) in its 2.2 × 2.2-unit frame: capsules from the palm, fanned at -42°, 0°, 42°.
private struct ClaptrapFingers: Shape {
    func path(in rect: CGRect) -> Path {
        let u = rect.width / 2.2
        let finger = CGRect(x: 0.075 * u, y: -0.21 * u, width: 0.95 * u, height: 0.42 * u)
        var path = Path()
        for a in [-42.0, 0, 42] {
            let t = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: a * .pi / 180)
            path.addPath(Path(roundedRect: finger, cornerRadius: 0.21 * u), transform: t)
        }
        return path
    }
}

/// Blocks set round a circle (the tyre's tread, the hub's bolts), all in one path, in grid units on the 16 × 16
/// frame: `count` blocks of `block` size, centred `radius` out from `center`, the first at the top, turned by `angle`°.
private struct ClaptrapRing: Shape {
    var center: CGPoint
    var radius: CGFloat
    var block: CGSize
    var corner: CGFloat
    var count: Int
    var angle: Double

    func path(in rect: CGRect) -> Path {
        let u = rect.width / 16
        let box = CGRect(x: -block.width / 2 * u, y: -block.height / 2 * u, width: block.width * u, height: block.height * u)
        let shape = Path(roundedRect: box, cornerRadius: corner * u)
        var path = Path()
        for i in 0..<count {
            let a = (Double(i) * 360 / Double(count) + angle) * .pi / 180
            let t = CGAffineTransform(translationX: center.x * u, y: center.y * u).rotated(by: a).translatedBy(x: 0, y: -radius * u)
            path.addPath(shape, transform: t)
        }
        return path
    }
}

/// A tear.
private struct ClaptrapDrop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.midY - r * 0.3))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.midY - r * 0.3))
        path.closeSubpath()
        return path
    }
}

/// A holographic panel (his ECHO): a keyboard, or a screen with a globe.
private struct ClaptrapHolo: View {
    let u: CGFloat
    let keys: Bool

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).fill(castColor(0x6FD0FF, 0.32))
                RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).strokeBorder(castColor(0xA8E6FF, 0.9), lineWidth: 0.24 * u)
                if keys {
                    HStack(spacing: 0.25 * u) {
                        ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 0.08 * u).fill(castColor(0xCFF2FF, 0.85)).frame(width: 0.6 * u, height: 0.45 * u)
                        }
                    }
                } else {
                    Circle().fill(RadialGradient(colors: [castColor(0xCFF2FF), castColor(0x58BFF2)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.2 * u))
                        .frame(width: 2.1 * u, height: 2.1 * u)
                        .offset(y: -0.3 * u)
                    Ellipse().fill(castColor(0x2C8FD6, 0.8)).frame(width: 1.0 * u, height: 0.7 * u).offset(x: -0.3 * u, y: -0.55 * u)
                    Ellipse().fill(castColor(0x2C8FD6, 0.8)).frame(width: 0.8 * u, height: 0.55 * u).offset(x: 0.45 * u, y: 0.1 * u)
                    Capsule().fill(castColor(0xCFF2FF, 0.85)).frame(width: w * 0.62, height: 0.34 * u).offset(y: h / 2 - 0.65 * u)
                }
            }
        }
    }
}

/// A mini-trap: a tiny Claptrap, wobbling on his tiny wheel (facing right in his 4 × 5 frame).
private struct ClaptrapMini: View {
    let t: Double
    let phase: Double
    let u: CGFloat

    var body: some View {
        let wob = 7 * sin(t * 2 * .pi * 1.4 + phase)
        ZStack(alignment: .topLeading) {
            Circle().fill(castColor(0x24272B)).grid(2.0, 4.15, 1.6, 1.6, u)
            Circle().fill(castColor(0xA4ACB5)).grid(2.0, 4.15, 0.75, 0.75, u)
            ZStack(alignment: .topLeading) {
                Capsule().fill(castColor(0x8F969F)).grid(2.75, 0.9, 0.3, 1.1, u)
                ClaptrapBodyShape()
                    .fill(LinearGradient(colors: [ClaptrapInk.yellowLight, ClaptrapInk.yellow, ClaptrapInk.yellowShade], startPoint: .leading, endPoint: .trailing))
                    .grid(2.0, 2.15, 2.9, 2.7, u)
                Circle().fill(ClaptrapInk.rim).grid(2.15, 1.85, 1.6, 1.6, u)
                Circle().fill(RadialGradient(colors: [ClaptrapInk.irisHot, ClaptrapInk.iris], center: .center, startRadius: 0, endRadius: 0.6 * u))
                    .grid(2.3, 1.85, 1.05, 1.05, u)
                Capsule().fill(castColor(0x3A3F46)).grid(2.15, 3.05, 1.4, 0.4, u)
            }
            .rotationEffect(.degrees(wob), anchor: UnitPoint(x: 0.5, y: 4.9 / 5))
        }
    }
}

/// The pose fields `ClaptrapFigure` animates itself (see its `animatableData`): the ones it reads through thresholds and
/// curves. `look` and `eyeOpen` only ever move things in a straight line, so they're left to SwiftUI's own
/// interpolation of the offsets they drive: blinks and glances then cost no extra `body` calls.
struct ClaptrapMotion: VectorArithmetic {
    // Six plain fields, not an array: SwiftUI builds and blends these on every animation frame, and an array is a
    // heap allocation each time.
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

    private func map(_ o: ClaptrapMotion, _ f: (CGFloat, CGFloat) -> CGFloat) -> ClaptrapMotion {
        var m = ClaptrapMotion()
        m.alert = f(alert, o.alert); m.happy = f(happy, o.happy); m.sleepy = f(sleepy, o.sleepy)
        m.special = f(special, o.special); m.collapse = f(collapse, o.collapse); m.facepalm = f(facepalm, o.facepalm)
        return m
    }

    static var zero: ClaptrapMotion { ClaptrapMotion() }

    static func + (l: ClaptrapMotion, r: ClaptrapMotion) -> ClaptrapMotion { l.map(r, +) }

    static func - (l: ClaptrapMotion, r: ClaptrapMotion) -> ClaptrapMotion { l.map(r, -) }

    mutating func scale(by rhs: Double) {
        self = map(self) { a, _ in a * CGFloat(rhs) }
    }

    var magnitudeSquared: Double {
        Double(alert * alert + happy * happy + sleepy * sleepy + special * special + collapse * collapse + facepalm * facepalm)
    }
}

// MARK: - Voice

extension MascotVoice {
    static let claptrap = MascotVoice(
        start: ["Hey, minion! New mission! Let's GO!", "A task?! Pick me! Oh, I'm already picked!",
                "Booting up awesomeness… complete!", "This is gonna be the BEST task ever!",
                "Claptrap, reporting for heroic duty!", "Stand back! I'm about to be amazing!",
                "Stairs? No? Then I'm in!", "Let's do this! Wait, what are we doing?",
                "Best friends forever, starting now!", "Wheel: spinning. Spirit: enormous!",
                "Adventure! Mild adventure. Still counts!", "Ooh! Ooh! Is it my turn? It's my turn!",
                "Recompiling my work code! Done! Hi!", "You came back! I knew you would! Mostly!"],
        working: ["Look at me working! Look! LOOK!", "I'm so good at this. Am I? I am!",
                  "Wheee! Productivity!", "Balancing! Thinking! Multitasking!",
                  "Nobody works like me. Literally nobody.", "Huge progress! Some progress! Progress!",
                  "Minion, are you watching? You should be!", "Ooh, shiny code! Mine now.",
                  "Just a little further! Probably!", "I'm a coding machine! Well, a machine.",
                  "This is going great! Don't check.", "Hard at work! Hardly working! Both!",
                  "Wobbling with purpose!", "I've never been this useful! Ever!",
                  "Smooth rolling! Not a step in sight!", "Productivity: 110%! Math: questionable!"],
        byActivity: [
            .read: ["Reading! With my one gorgeous eye!", "Scanning files! So many words!",
                    "Ooh, this file has a plot twist!", "Speed-reading! Mostly skimming!",
                    "Words! Delicious, delicious words!", "Reading so hard my eye's watering!"],
            .write: ["Writing code! A bestseller, probably!", "Edit, edit, edit! I'm an artist!",
                     "Fixing it! With flair! Mostly flair!", "Typing with all six fingers!",
                     "Ka-clack, ka-clack! Genius at work!", "Writing history! Or code. Same thing!"],
            .run: ["Running it! What could go wrong?", "Executing! Fingers crossed! All three!",
                   "Here goes everything!", "Pressing ENTER with gusto!",
                   "Engage turbo wheel!", "Whoosh! Was that fast? That felt fast!"],
            .web: ["Surfing the web! Hang ten, minion!", "Searching the whole internet! For me!",
                   "The web! So many new friends!", "Downloading data! And hope!",
                   "Hello, internet! It's me! Your favorite!", "So many websites! None as cool as me!"],
            .delegate: ["Minions of my own! Finally!", "Sub-agents! Follow me to glory!",
                        "Team Claptrap, assemble!", "I'm the boss now! Am I? I'm the boss!",
                        "Go, mini-mes! Make me proud!", "Delegation! The mark of a true leader! Me!"],
            .think: ["Thinking… thinking… ow, thinking!", "Processors at 100%! Okay, 12%!",
                     "Big thoughts! Huge! Enormous-ish!", "Carry the one… wait, which one?",
                     "I'm having an idea! Almost! Nearly!", "Shh! Genius loading… please wait!"],
        ],
        done: ["WE DID IT! Mostly me, but WE!", "Victory dance! Unce, unce, unce!",
               "Done! I'm basically a hero now.", "Mission complete! Who's awesome? Me!",
               "Ta-daaa! Hold the applause! No, applaud!", "Finished! High five! Up top! Minion?",
               "Another flawless victory for Claptrap!", "Done! That deserves a parade!",
               "Nailed it! Somebody write this down!", "I'm so proud of me right now!",
               "Finished! Did you see? Tell me you saw!", "I did it! You helped! A little!",
               "Party time! Everybody dance! Just me? OK!", "Done! Cue confetti! I'll be the confetti!"],
        doneFailed: ["Oops! That's… totally part of the plan!", "Failed? Pfft. That was a practice run!",
                     "The tests are being mean to me!", "Red is a happy color, right? Right?!",
                     "That went sideways! Like me on a ramp!", "Tiny setback! Gigantic tiny setback!",
                     "Leaking oil! From my eye! Totally normal!", "Nobody's perfect! Except… nope.",
                     "Error! Not my fault! Probably!", "It works on MY machine! I am the machine!",
                     "Recompiling my dignity! Please hold!"],
        doneBlocked: ["Locked door! My one weakness! Of many!", "They won't let me in! Rude!",
                      "Blocked! Is it stairs? It's always stairs.", "Access denied?! Do they know who I am?!",
                      "The rules said no. Sad wheel noises.", "Hey! I was being helpful! Very helpful!",
                      "Rejected?! I'll just roll back here, then.", "Locked out! Story of my life!",
                      "Fine, rules! I didn't want to anyway!"],
        approval: ["Minion! I need you! Approve, approve!", "Pleeease say yes! Pretty please with bolts!",
                   "Help! Decision needed! Panic mode!", "Your OK, please! I'm wobbling with suspense!",
                   "Ooh, a choice! You choose! I'll cheer!", "Hey! Hey! Hey! Over here! Need a yes!",
                   "I can't do this without you, best friend!", "Approval required! Dramatic music!",
                   "Pick yes! Yes is the fun one!", "Need you! Need you! NEED YOU!",
                   "Quick! A yes! Before I lose my nerve!"],
        reminder: ["Helloooo? Still need you! Very lonely here!", "Did you forget me? Everybody forgets me!",
                   "Still waiting! Wobbling! Waiting!", "Minion? Minion?! MINIONNN!",
                   "I'll just wait here. Alone. Forever. Sob.", "Psst! The button! Press the button!",
                   "Is this a patience test? I'm failing it!", "Counting the seconds! I ran out of numbers!",
                   "Knock knock! It's me! Still me!", "My eye's getting dry from staring at you!"],
        poked: ["Hey, best friend!", "Attention! Finally! I deserve this!", "Hi! Hi! Hi! Hi!",
                "You poked me! We're friends now!", "Want a hug? I'll roll over!",
                "Careful! Precision instrument here!", "That tickles my circuits!",
                "Need something, minion?", "Ha! I knew you'd come back!",
                "Want to see me dance? Of course you do!", "Ooh! Again! Again!",
                "A visitor! Quick, look busy, Claptrap!"],
        annoyed: ["Ow! Okay, that's enough friendship!", "Hey! My wheel's very sensitive!",
                  "Stop! You'll knock me over!", "Too much poking! System overload!",
                  "Is this bullying? This feels like bullying!", "I'm telling! I'm telling everyone!",
                  "Personal space! I have some! Somewhere!", "Ow! My paint job!",
                  "Hey! I dent easily! Literally!", "Careful! I'm a limited edition!"],
        limit: [
            .warning: ["Uh-oh! Our 5-hour juice is running low!", "Warning! Warning! Usage is getting high!",
                       "80 percent? That's a LOT of percents!", "Let's pace ourselves! Pacing is fun!",
                       "Budget dwindling! Don't panic! I'll panic!", "Budget alert! Act casual! Whistle!",
                       "Saving tokens! Talking less! Starting… now!"],
            .critical: ["We're almost out! This is the worst!", "Red alert! Red everything! Aaah!",
                        "Power critical! Save me, minion!", "Last few drops! Spend them on me!",
                        "Nearly empty! Like my social calendar!", "Emergency! Emergency! Spend wisely!",
                        "Running on fumes! And charm! Mostly charm!"],
        ],
        meltdown: ["Help! I'm tipped! I can't get up!", "My wheel's spinning in the air! Help!",
                   "I'm down! Minion, a little help?!", "This is fine! I'm fine! I'm horizontal!",
                   "Ow! Gravity, why do you hate me?!", "Somebody right me! I'm all wobbly!",
                   "Ugh. This view is mostly floor.", "I meant to do that! Lying down! On purpose!",
                   "Note to self: one wheel, design flaw."],
        sulk: ["Hmph! I'm not talking to you!", "Fine! I have other friends! Somewhere!",
               "Not listening! La la la!", "You hurt my feelings. And my wheel.",
               "I'm sulking! Watch me sulk! Look!", "Go away! …No, wait. Yes. Go.",
               "I'm not crying! You're crying!", "Fine! See if I dance for you again!",
               "Silent treatment! Starting… now!"]
    )
}

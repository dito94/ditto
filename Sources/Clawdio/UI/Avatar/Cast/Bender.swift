import SwiftUI

// Bender (Futurama): the figure and his voice. A homage drawn for this personal build (our own vector take on him,
// not the studio's art). The grid, the pose fields and the rules: CastKit.swift.
//
// His tells: the antenna lights up while he works, the cigar never leaves him, a bottle comes out when he's done
// (a swig is his signature), he jabs the cigar at you when he needs you, and in a meltdown his head pops off and lies
// beside him, still talking. Sulking, he turns his back and folds his arms.

struct BenderFigure: View, Animatable {
    var s: MascotScene

    /// The pose fields he reads through thresholds and curves, animated together: SwiftUI hands `body` every
    /// in-between value of an animated pose change, so the head's arc, the arm blends and the crossfades
    /// play out instead of sliding straight to the end.
    var animatableData: BenderMotion {
        get { BenderMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    var body: some View {
        let r = BenderRig(s)
        ZStack(alignment: .topLeading) {
            behind(r).modifier(BenderUpper(r: r, shifted: true))
            legs(r)
            torso(r).modifier(BenderUpper(r: r, shifted: false))
            head(r)
            arms(r).modifier(BenderUpper(r: r, shifted: true))
        }
    }

    // MARK: Behind him

    /// Sulking, his back to you: his folded arms show as two elbows sticking out at his sides.
    @ViewBuilder
    private func behind(_ r: BenderRig) -> some View {
        let u = r.u
        if r.sulk > 0.01 {
            ForEach([false, true], id: \.self) { right in
                let shoulder = right ? CGPoint(x: 10.4, y: 8.4) : CGPoint(x: 5.6, y: 8.4)
                let elbow = right ? CGPoint(x: 12.0, y: 9.9) : CGPoint(x: 4.0, y: 9.9)
                let inward = right ? CGPoint(x: 10.0, y: 10.3) : CGPoint(x: 6.0, y: 10.3)
                BenderTube(a: shoulder, elbow: elbow, b: inward)
                    .stroke(BenderInk.metalDeep, style: StrokeStyle(lineWidth: 1.02 * u, lineCap: .round, lineJoin: .round))
                BenderTube(a: shoulder, elbow: elbow, b: inward)
                    .stroke(LinearGradient(colors: [BenderInk.metalLight, BenderInk.metalMid], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 0.74 * u, lineCap: .round, lineJoin: .round))
            }
            .opacity(Double(r.sulk))
        }
    }

    // MARK: Legs

    private func legs(_ r: BenderRig) -> some View {
        let u = r.u
        return ZStack(alignment: .topLeading) {
            ForEach([false, true], id: \.self) { right in
                let hip = right ? r.hipR : r.hipL
                let foot = right ? r.footR : r.footL
                let ankle = CGPoint(x: foot.x + (right ? -0.2 : 0.2), y: foot.y - 0.35)
                let knee = CGPoint(x: (hip.x + ankle.x) / 2 + r.dir * 0.9 * (14.03 - foot.y), y: (hip.y + ankle.y) / 2)
                BenderTube(a: hip, elbow: knee, b: ankle)
                    .stroke(BenderInk.metalDeep, style: StrokeStyle(lineWidth: 1.0 * u, lineCap: .round))
                BenderTube(a: hip, elbow: knee, b: ankle)
                    .stroke(LinearGradient(colors: [BenderInk.metalLight, BenderInk.metal, BenderInk.metalMid], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 0.74 * u, lineCap: .round))
                // The foot: a rounded boot.
                UnevenRoundedRectangle(topLeadingRadius: 0.5 * u, bottomLeadingRadius: 0.22 * u, bottomTrailingRadius: 0.22 * u, topTrailingRadius: 0.5 * u, style: .continuous)
                    .fill(LinearGradient(colors: [BenderInk.metalLight, BenderInk.metalMid, BenderInk.metalDark], startPoint: .top, endPoint: .bottom))
                    .grid(foot.x, foot.y, 1.95, 0.95, u)
            }
        }
    }

    // MARK: Torso

    private func torso(_ r: BenderRig) -> some View {
        let u = r.u
        let front = Double(1 - r.sulk)
        return ZStack(alignment: .topLeading) {
            BenderTorsoShape()
                .fill(LinearGradient(stops: [
                    .init(color: BenderInk.metalMid, location: 0),
                    .init(color: BenderInk.metalLight, location: 0.2),
                    .init(color: BenderInk.metalHi, location: 0.36),
                    .init(color: BenderInk.metal, location: 0.66),
                    .init(color: BenderInk.metalDark, location: 1),
                ], startPoint: .leading, endPoint: .trailing))
                .overlay(BenderTorsoShape().fill(LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)))
                .grid(8, 9.6, 6.3, 4.15, u)
            // The chest door (front only): a recessed panel.
            RoundedRectangle(cornerRadius: 0.6 * u, style: .continuous)
                .fill(LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.04), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom))
                .grid(8, 9.85, 3.3, 2.4, u)
                .opacity(front)
            // Back (sulking): two vents.
            if r.sulk > 0.01 {
                ForEach([9.35, 10.05], id: \.self) { y in
                    Capsule().fill(BenderInk.metalDeep.opacity(0.75)).grid(8, y, 2.6, 0.38, u)
                }
                .opacity(Double(r.sulk))
            }
            // Shoulder sockets.
            ForEach([5.45, 10.55], id: \.self) { x in
                Circle().fill(BenderInk.metalDeep).grid(x, 8.4, 1.0, 1.0, u)
            }
            // Collar: the head sits in it (the hole shows once the head's gone).
            Ellipse().fill(LinearGradient(colors: [BenderInk.metalDeep, BenderInk.metalDark], startPoint: .top, endPoint: .bottom))
                .grid(8, 7.75, 4.6, 1.0, u)
            if r.detached > 0.01 {
                Ellipse().fill(castColor(0x101317)).grid(8, 7.72, 3.6, 0.7, u).opacity(Double(r.detached))
                // A puff of smoke and a spark from the neck.
                ZStack(alignment: .topLeading) {
                    Circle().fill(castColor(0x8E959C, 0.85)).grid(7.4, 6.6, 1.3, 1.3, u)
                    Circle().fill(castColor(0xA9B0B6, 0.8)).grid(8.5, 6.0, 1.6, 1.6, u)
                    Circle().fill(castColor(0xC4C9CE, 0.7)).grid(7.7, 5.1, 1.2, 1.2, u)
                    Sparkle().fill(castColor(0xFFD34D)).grid(9.7, 6.8, 1.3, 1.3, u)
                }
                .opacity(Double(r.smoke))
            }
        }
    }

    // MARK: Head

    private func head(_ r: BenderRig) -> some View {
        let u = r.u
        let front = Double(1 - r.sulk)
        let fx = 8 + r.faceDX, fy = r.faceDY
        return ZStack(alignment: .topLeading) {
            antenna(r)
            // The head: a domed cylinder, lit from the left.
            UnevenRoundedRectangle(topLeadingRadius: 2.1 * u, bottomLeadingRadius: 0.4 * u, bottomTrailingRadius: 0.4 * u, topTrailingRadius: 2.1 * u, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: BenderInk.metalMid, location: 0),
                    .init(color: BenderInk.metalLight, location: 0.22),
                    .init(color: BenderInk.metalHi, location: 0.38),
                    .init(color: BenderInk.metal, location: 0.7),
                    .init(color: BenderInk.metalDark, location: 1),
                ], startPoint: .leading, endPoint: .trailing))
                .grid(8, 5.55, 4.2, 4.7, u)
            SoftEllipse(color: .white, opacity: 0.55).grid(6.9, 3.95, 1.5, 0.9, u)
            // His jaw line: the base of the head in shadow, so it parts from the torso (from behind, where no mouth
            // marks it, head and barrel otherwise merge into one tall bullet).
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0.4 * u, bottomTrailingRadius: 0.4 * u, topTrailingRadius: 0, style: .continuous)
                .fill(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.34)], startPoint: .top, endPoint: .bottom))
                .grid(8, 7.6, 4.2, 0.6, u)
            // Face (fading out as he turns his back).
            ZStack(alignment: .topLeading) {
                // Visor: a dark band that sticks out past the head, two big eyes in it. Kept clear of the mouth (a
                // strip of metal between them), or at notch size eyes and teeth fuse into one pale block.
                RoundedRectangle(cornerRadius: 0.95 * u, style: .continuous)
                    .fill(LinearGradient(colors: [BenderInk.visorTop, BenderInk.visorBottom], startPoint: .top, endPoint: .bottom))
                    .grid(fx, 5.38 + fy, 5.1, 1.88, u)
                Capsule().fill(.white.opacity(0.16)).grid(fx, 4.66 + fy, 3.6, 0.3, u)
                BenderEye(r: r, right: false).grid(fx - 1.05, 5.38 + fy, 1.85, 1.38, u)
                BenderEye(r: r, right: true).grid(fx + 1.05, 5.38 + fy, 1.85, 1.38, u)
                BenderMouth(open: r.mouthOpen, u: u)
                    .frame(width: (3.0 - 0.3 * r.low) * u, height: (0.94 + 0.5 * r.mouthOpen) * u)
                    .position(x: fx * u, y: (7.2 + 0.08 * r.mouthOpen + fy) * u)
            }
            .opacity(front)
            // Sulking: his back to you, a sliver of visor showing on his left.
            if r.sulk > 0.01 {
                ZStack(alignment: .topLeading) {
                    // The visor's far end pokes out past the back of his head on the right: his silhouette, even
                    // from behind.
                    UnevenRoundedRectangle(topLeadingRadius: 0.2 * u, bottomLeadingRadius: 0.2 * u, bottomTrailingRadius: 0.8 * u, topTrailingRadius: 0.8 * u, style: .continuous)
                        .fill(LinearGradient(colors: [BenderInk.visorTop, BenderInk.visorBottom], startPoint: .top, endPoint: .bottom))
                        .grid(10.2, 5.42, 0.95, 1.8, u)
                    UnevenRoundedRectangle(topLeadingRadius: 0.9 * u, bottomLeadingRadius: 0.9 * u, bottomTrailingRadius: 0.2 * u, topTrailingRadius: 0.2 * u, style: .continuous)
                        .fill(LinearGradient(colors: [BenderInk.visorTop, BenderInk.visorBottom], startPoint: .top, endPoint: .bottom))
                        .grid(5.85, 5.42, 1.45, 1.88, u)
                    // One eye peeking back at you, lid heavy.
                    ZStack(alignment: .top) {
                        Rectangle().fill(BenderInk.eyeWhite)
                        RoundedRectangle(cornerRadius: 0.1 * u).fill(BenderInk.pupil).frame(width: 0.42 * u, height: 0.5 * u).offset(x: 0.08 * u, y: 0.62 * u)
                        Rectangle().fill(BenderInk.lid).frame(height: 0.62 * u)
                        Rectangle().fill(castColor(0x2E3640)).frame(height: 0.18 * u).offset(y: 0.56 * u)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 0.32 * u, style: .continuous))
                    .grid(5.62, 5.45, 0.72, 1.3, u)
                    // Rivets on the back of his head.
                    ForEach([6.9, 9.1], id: \.self) { x in
                        Circle().fill(BenderInk.metalDark).grid(x, 6.4, 0.5, 0.5, u)
                    }
                }
                .opacity(Double(r.sulk))
            }
            cigarInMouth(r)
        }
        .rotationEffect(.degrees(r.headTilt), anchor: UnitPoint(x: 8 / 16, y: 7.9 / 16))
        .rotationEffect(.degrees(r.headSpin), anchor: UnitPoint(x: 8 / 16, y: 5.55 / 16))
        .rotationEffect(.degrees(r.lean * Double(r.attach)), anchor: UnitPoint(x: 8 / 16, y: 11.4 / 16))
        .offset(x: r.headDX * u, y: r.headDY * u)
    }

    @ViewBuilder
    private func antenna(_ r: BenderRig) -> some View {
        let u = r.u
        let ball = CGPoint(x: 8, y: 1.62)
        // Halo first (behind the rod).
        if r.light > 0.01 {
            Circle()
                .fill(RadialGradient(colors: [r.lightColor.opacity(0.75), r.lightColor.opacity(0.3), r.lightColor.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 1.9 * u))
                .grid(ball.x, ball.y, 3.8, 3.8, u)
                .opacity(Double(min(r.light, 1)))
        }
        if r.flash > 0.01 {
            ForEach(0..<8, id: \.self) { i in
                Capsule().fill(BenderInk.glowHot)
                    .grid(ball.x, ball.y - 1.55, 0.46, 0.95, u)
                    .rotationEffect(.degrees(Double(i) * 45), anchor: UnitPoint(x: ball.x / 16, y: ball.y / 16))
            }
            .opacity(Double(r.flash))
        }
        // Base, rod, ball.
        Ellipse().fill(LinearGradient(colors: [BenderInk.metalLight, BenderInk.metalDark], startPoint: .leading, endPoint: .trailing))
            .grid(8, 3.15, 1.3, 0.7, u)
        Capsule().fill(LinearGradient(colors: [BenderInk.metalHi, BenderInk.metal, BenderInk.metalDark], startPoint: .leading, endPoint: .trailing))
            .grid(8, 2.5, 0.52, 1.5, u)
        Circle().fill(RadialGradient(colors: [BenderInk.metalHi, BenderInk.metal, BenderInk.metalDark], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.7 * u))
            .grid(ball.x, ball.y, 1.2, 1.2, u)
        if r.light > 0.01 {
            // The bulb lights fully at well under full power (the halo carries the pulse): half-lit, a yellow wash
            // over grey metal reads as a muddy khaki ball.
            Circle().fill(RadialGradient(colors: [BenderInk.glowHot, r.lightColor, r.lightColor.opacity(0.85)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 0.7 * u))
                .grid(ball.x, ball.y, 1.2, 1.2, u)
                .opacity(Double(castClamp(r.light * 2.5)))
        }
    }

    @ViewBuilder
    private func cigarInMouth(_ r: BenderRig) -> some View {
        let u = r.u
        if r.cigarInMouth > 0.01 {
            // From the right corner of his mouth (turned away: the left one, poking out past his head).
            let root = r.sulk > 0.5
                ? CGPoint(x: 5.6, y: 7.2)
                : CGPoint(x: 8 + r.faceDX + 1.15, y: 7.2 + r.faceDY + 0.12 * r.mouthOpen)
            let angle = r.sulk > 0.5 ? 180 + 12 - r.cigarAngle : r.cigarAngle
            BenderCigar(lit: r.lit, u: u)
                .frame(width: BenderCigar.length * u, height: BenderCigar.girth * u)
                .rotationEffect(.degrees(angle), anchor: .leading)
                .position(x: (root.x + BenderCigar.length / 2) * u, y: root.y * u)
                .opacity(Double(r.cigarInMouth))
            if r.sulk > 0.5, r.lit > 0.5 {
                // Fuming: smoke over the cigar.
                let rad = angle * .pi / 180
                let tip = CGPoint(x: root.x + BenderCigar.length * CGFloat(cos(rad)), y: root.y + BenderCigar.length * CGFloat(sin(rad)))
                BenderSmoke(tip: tip, u: u).opacity(Double(r.cigarInMouth))
            }
        }
    }

    // MARK: Arms and what they hold

    private func arms(_ r: BenderRig) -> some View {
        let u = r.u
        let front = Double(1 - r.sulk)
        return ZStack(alignment: .topLeading) {
            // Read: the magazine sits between his hands, in front of his chest.
            if r.tool == .read, r.toolAmt > 0.01 {
                BenderMagazine(u: u)
                    .frame(width: 4.4 * u, height: 2.9 * u)
                    .rotationEffect(.degrees(3 * Double(r.scan)))
                    .position(x: 8 * u, y: (9.75 + r.bob) * u)
                    .opacity(Double(r.toolAmt))
            }
            // Write: he bends a girder (he's a bending unit, after all).
            if r.tool == .write, r.toolAmt > 0.01 {
                ForEach([false, true], id: \.self) { right in
                    BenderGirder(u: u)
                        .frame(width: 4.5 * u, height: 1.15 * u)
                        .rotationEffect(.degrees(right ? r.bend : -r.bend), anchor: right ? .leading : .trailing)
                        .position(x: (8 + (right ? 2.25 : -2.25)) * u, y: (r.girderY + r.bob) * u)
                }
                .opacity(Double(r.toolAmt))
            }
            // Run: off with the loot, the sack swinging from his hand.
            if r.tool == .run, r.toolAmt > 0.01 {
                BenderSack(u: u)
                    .frame(width: 3.2 * u, height: 3.6 * u)
                    .rotationEffect(.degrees(6 * Double(r.sackSwing)), anchor: UnitPoint(x: 0.5, y: 0.55 / 3.6))
                    .position(x: r.handR.x * u, y: (r.handR.y + 1.25) * u)
                    .opacity(Double(r.toolAmt))
            }
            ForEach([false, true], id: \.self) { right in
                let shoulder = right ? r.shoulderR : r.shoulderL
                let elbow = right ? r.elbowR : r.elbowL
                let hand = right ? r.handR : r.handL
                BenderTube(a: shoulder, elbow: elbow, b: hand)
                    .stroke(BenderInk.metalDeep, style: StrokeStyle(lineWidth: 1.02 * u, lineCap: .round, lineJoin: .round))
                BenderTube(a: shoulder, elbow: elbow, b: hand)
                    .stroke(LinearGradient(colors: [BenderInk.metalHi, BenderInk.metal, BenderInk.metalMid], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 0.74 * u, lineCap: .round, lineJoin: .round))
                BenderTube(a: shoulder, elbow: elbow, b: hand)
                    .stroke(BenderInk.metalDark.opacity(0.45), style: StrokeStyle(lineWidth: 0.74 * u, lineCap: .butt, dash: [0.16 * u, 0.36 * u]))
            }
            .opacity(front)
            bottle(r)
            cigarInHand(r)
            if r.tool == .delegate, r.toolAmt > 0.01 {
                megaphone(r)
            }
            // Hands on top of what they hold (bigger when they come at you: on the visor, jabbing the cigar).
            ForEach([false, true], id: \.self) { right in
                let hand = right ? r.handR : r.handL
                let size = 1.3 * (1 + 0.3 * (right ? 0.6 * r.demand : r.palm))
                Circle()
                    .fill(RadialGradient(colors: [BenderInk.metalHi, BenderInk.metal, BenderInk.metalDark], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.75 * u))
                    .overlay(Circle().strokeBorder(BenderInk.metalDeep.opacity(0.8), lineWidth: 0.16 * u))
                    .grid(hand.x, hand.y, size, size, u)
            }
            .opacity(front)
            if r.tool == .web, r.toolAmt > 0.01 {
                BenderWaves(center: CGPoint(x: 8 + r.headDX, y: 1.62 + r.headDY), t: r.t, u: u).opacity(Double(r.toolAmt))
            }
        }
    }

    @ViewBuilder
    private func bottle(_ r: BenderRig) -> some View {
        let u = r.u
        if r.bottle > 0.01 {
            // Gripped low on its body (3.35 down its 4.1): anchored there, so it turns in his hand.
            let grip = UnitPoint(x: 0.5, y: 3.35 / 4.1)
            BenderBottle(u: u)
                .frame(width: 1.6 * u, height: 4.1 * u)
                .scaleEffect(0.6 + 0.4 * castClamp(r.bottle * 1.6), anchor: grip)
                .rotationEffect(.degrees(r.bottleAngle), anchor: grip)
                .position(x: r.handL.x * u, y: (r.handL.y - 3.35 + 2.05) * u)
                .opacity(Double(castClamp(r.bottle * 2.5)))
        }
    }

    @ViewBuilder
    private func cigarInHand(_ r: BenderRig) -> some View {
        let u = r.u
        if r.cigarInHand > 0.01 {
            // Held by its mouth end, the lit end pointed out at you like a finger, jabbing along its length.
            let grip = 0.45 as CGFloat
            BenderCigar(lit: 1, u: u)
                .frame(width: BenderCigar.length * u, height: BenderCigar.girth * u)
                .rotationEffect(.degrees(BenderRig.jabAngle), anchor: UnitPoint(x: grip / BenderCigar.length, y: 0.5))
                .position(x: (r.handR.x + BenderCigar.length / 2 - grip) * u, y: r.handR.y * u)
                .opacity(Double(r.cigarInHand))
        }
    }

    private func megaphone(_ r: BenderRig) -> some View {
        let u = r.u
        // Mouthpiece at the right corner of his mouth, the bell out to the right; shouting orders at his helpers.
        let mouth = CGPoint(x: 8 + r.faceDX + 1.0, y: 7.15 + r.faceDY)
        return ZStack(alignment: .topLeading) {
            BenderMegaphone(u: u)
                .frame(width: 3.6 * u, height: 2.6 * u)
                .rotationEffect(.degrees(-16), anchor: .leading)
                .position(x: (mouth.x + 1.8) * u, y: mouth.y * u)
            BenderShout(at: CGPoint(x: mouth.x + 3.65, y: mouth.y - 1.05), t: r.t, u: u)
        }
        .opacity(Double(r.toolAmt))
    }
}

// MARK: - Rig: every pose field turned into points, angles and amounts

private struct BenderRig {
    let u: CGFloat
    let t: Double
    let anim: Bool
    let dir: CGFloat
    let tool: AvatarActivity?

    // Moods, 0…1.
    var sulk: CGFloat = 0, fall: CGFloat = 0, palm: CGFloat = 0, joy: CGFloat = 0, swig: CGFloat = 0
    var demand: CGFloat = 0, asleep: CGFloat = 0, low: CGFloat = 0, toolAmt: CGFloat = 0

    // The body.
    var bodyX: CGFloat = 0, bob: CGFloat = 0
    var lean: Double = 0
    var hipL = CGPoint(x: 6.9, y: 11.3), hipR = CGPoint(x: 9.1, y: 11.3)
    var footL = CGPoint(x: 6.45, y: 14.03), footR = CGPoint(x: 9.55, y: 14.03)
    var shoulderL = CGPoint(x: 5.45, y: 8.4), shoulderR = CGPoint(x: 10.55, y: 8.4)
    var elbowL = CGPoint.zero, handL = CGPoint.zero, elbowR = CGPoint.zero, handR = CGPoint.zero

    // The head: on his shoulders (attach 1), flying off, on the floor (landed).
    var attach: CGFloat = 1, detached: CGFloat = 0, landed: CGFloat = 0, smoke: CGFloat = 0
    var headDX: CGFloat = 0, headDY: CGFloat = 0
    var headTilt: Double = 0, headSpin: Double = 0
    var faceDX: CGFloat = 0, faceDY: CGFloat = 0
    var lidTop: CGFloat = 0.2, lidBottom: CGFloat = 0
    var lidSlant: Double = 0
    var pupil = CGSize.zero
    var mouthOpen: CGFloat = 0
    var cigarInMouth: CGFloat = 1, cigarInHand: CGFloat = 0
    var cigarAngle: Double = -12
    var lit: CGFloat = 1

    // The antenna: its light (work glow, alarm), the signature flash.
    var light: CGFloat = 0
    var lightColor = BenderInk.glow
    var flash: CGFloat = 0

    // Props.
    var bottle: CGFloat = 0
    var bottleAngle: Double = 0
    var bend: Double = 0
    var girderY: CGFloat = 9.4
    var scan: CGFloat = 0
    var sackSwing: CGFloat = 0
    var jab: CGFloat = 0

    init(_ s: MascotScene) {
        let p = s.pose
        u = s.unit
        tool = s.activity
        anim = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = anim ? s.time : 0
        self.t = t
        let walk: CGFloat = s.walking ? 1 : 0
        dir = p.look.width < 0 ? -1 : 1
        let ease = BenderRig.ease

        // Moods.
        fall = castClamp(p.collapse)
        let away = ease((-p.look.width - 0.45) / 0.3)
        let lidded = ease((p.sleepy - 0.12) / 0.12) * (1 - ease((p.sleepy - 0.4) / 0.08))
        sulk = away * lidded * (1 - castClamp(p.alert * 2)) * (1 - castClamp(p.happy * 2)) * (1 - ease(fall * 4)) * (1 - walk)
        palm = castClamp(p.facepalm) * (1 - sulk)
        joy = ease((p.happy - 0.4) / 0.5) * (1 - sulk)
        swig = castClamp(p.special) * (1 - sulk) * (1 - ease(fall * 3))
        demand = ease((p.alert - 0.3) / 0.6) * (1 - sulk) * (1 - ease(fall * 3))
        asleep = ease((p.sleepy - 0.55) / 0.4)
        low = castClamp(p.sleepy / 0.45) * (1 - asleep) * (1 - sulk)
        let busy: CGFloat = s.working ? 1 : 0
        toolAmt = busy * (1 - sulk) * (1 - ease(fall * 5)) * (1 - swig) * (1 - palm) * (1 - demand) * (1 - joy)

        // Walking: a stride (legs and arms swinging), a bob, a lean into it.
        let phase = t * 2 * .pi * 1.7
        let sw = CGFloat(sin(phase)) * walk, cw = CGFloat(cos(phase))
        let celebrate = anim && p.happy > 0.5 ? CGFloat(max(0, sin(t * 2 * .pi * 2.2))) * joy : 0
        bob = -0.16 * abs(cw) * walk - 0.18 * celebrate
        lean = Double(dir * 3.5 * walk) - 5 * Double(swig)
        footL = CGPoint(x: 6.45 + dir * 0.8 * sw, y: 14.03 - 0.45 * max(0, cw) * walk)
        footR = CGPoint(x: 9.55 - dir * 0.8 * sw, y: 14.03 - 0.45 * max(0, -cw) * walk)
        hipL.y += bob
        hipR.y += bob

        // The meltdown: the head pops up, tumbles off to his left and lands beside him; the body staggers away.
        bodyX = 1.5 * ease(fall / 0.5)
        attach = 1 - ease(fall / 0.2)
        detached = ease((fall - 0.08) / 0.12)
        landed = ease((fall - 0.62) / 0.16)
        smoke = ease((fall - 0.3) / 0.25)
        let flight = BenderRig.flight(fall)
        headDX = flight.dx + bodyX * attach
        // Glum (done, but…): his head sinks a little into his collar.
        headDY = flight.dy + bob * attach + 0.18 * low * attach
        headSpin = flight.spin
        footL.x += bodyX
        footR.x += bodyX
        hipL.x += bodyX
        hipR.x += bodyX

        // Arms: rest, then each mood blended over it (later ones win).
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        var eL = P(4.5, 9.85), hL = P(4.35, 11.5)
        var eR = P(11.5, 9.85), hR = P(11.65, 11.5)
        hL.x -= dir * 0.6 * sw
        eL.x -= dir * 0.25 * sw
        hR.x += dir * 0.6 * sw
        eR.x += dir * 0.25 * sw
        // The tool at hand.
        let swing = CGFloat(sin(t * 2 * .pi / 1.6))
        switch tool {
        case .think?:
            // Hand to his chin, the other on his hip: scheming.
            BenderRig.blend(&eL, &hL, P(3.95, 10.3), P(6.85, 7.95), toolAmt)
            BenderRig.blend(&eR, &hR, P(12.5, 9.6), P(10.75, 10.6), toolAmt)
        case .read?:
            scan = s.working ? CGFloat(sin(t * 2 * .pi / 1.4)) : 0
            BenderRig.blend(&eL, &hL, P(4.6, 10.7), P(6.05, 10.2), toolAmt)
            BenderRig.blend(&eR, &hR, P(11.4, 10.7), P(9.95, 10.2), toolAmt)
        case .write?:
            // Bending a girder: both hands on its ends, pressing them down.
            bend = Double(8 + 22 * (0.5 - 0.5 * swing))
            girderY = 9.35 - 0.45 * CGFloat(bend / 30)
            let rad = bend * .pi / 180
            let reach = 3.3
            let endL = P(8 - CGFloat(reach * cos(rad)), girderY + CGFloat(reach * sin(rad)))
            let endR = P(8 + CGFloat(reach * cos(rad)), girderY + CGFloat(reach * sin(rad)))
            BenderRig.blend(&eL, &hL, P(3.7, 10.3), endL, toolAmt)
            BenderRig.blend(&eR, &hR, P(12.3, 10.3), endR, toolAmt)
        case .run?:
            // Off with the loot: the sack swinging from his hand, eyes darting.
            sackSwing = s.working ? swing : 0
            BenderRig.blend(&eR, &hR, P(12.25, 9.7), P(12.6, 10.45), toolAmt)
            BenderRig.blend(&eL, &hL, P(4.3, 10.0), P(4.85, 11.25), toolAmt)
        case .web?:
            // A hand to the side of his head, tuning in.
            BenderRig.blend(&eL, &hL, P(3.55, 8.3), P(5.45, 4.5), toolAmt)
        case .delegate?:
            BenderRig.blend(&eL, &hL, P(3.55, 9.6), P(5.25, 10.6), toolAmt)
            BenderRig.blend(&eR, &hR, P(12.6, 9.4), P(10.6, 7.85), toolAmt)
        case nil:
            break
        }
        // Done: the bottle up high, the other hand on his hip.
        let sway = celebrate > 0 ? 0.25 * CGFloat(sin(t * 2 * .pi * 1.1)) : 0
        BenderRig.blend(&eL, &hL, P(3.15, 7.9), P(3.7 + sway, 6.2), joy)
        BenderRig.blend(&eR, &hR, P(12.5, 9.6), P(10.75, 10.6), joy)
        // Needs you: hand on hip, the cigar jabbed at you.
        jab = s.attention ? CGFloat(sin(t * 2 * .pi * 2.4)) : 0
        let jabRad = BenderRig.jabAngle * .pi / 180
        BenderRig.blend(&eL, &hL, P(3.55, 9.6), P(5.25, 10.6), demand)
        BenderRig.blend(&eR, &hR, P(12.4, 9.4),
                        P(12.85 + 0.26 * jab * CGFloat(cos(jabRad)), 7.95 + 0.26 * jab * CGFloat(sin(jabRad))), demand)
        // Facepalm: a hand flat on his visor, the other one limp.
        BenderRig.blend(&eL, &hL, P(3.7, 8.5), P(6.85, 5.55), palm)
        BenderRig.blend(&eR, &hR, P(11.45, 9.95), P(11.5, 11.65), palm)
        // The swig (signature): bottle to his mouth, a hand on his belly.
        BenderRig.blend(&eL, &hL, P(3.1, 7.7), P(4.15, 5.55), swig)
        BenderRig.blend(&eR, &hR, P(12.3, 10.05), P(10.25, 10.45), swig)
        // Sulking (from behind): arms folded, hands hidden in front of his chest.
        BenderRig.blend(&eL, &hL, P(4.45, 9.75), P(6.6, 10.0), sulk)
        BenderRig.blend(&eR, &hR, P(11.55, 9.75), P(9.4, 10.0), sulk)
        // Meltdown: groping after his head, the other arm flung up.
        let grope = ease((fall - 0.2) / 0.5)
        BenderRig.blend(&eL, &hL, P(4.1, 9.0), P(3.65, 10.0), grope)
        BenderRig.blend(&eR, &hR, P(12.35, 8.2), P(12.75, 6.5), grope)
        let lift = CGPoint(x: bodyX, y: bob)
        elbowL = P(eL.x + lift.x, eL.y + lift.y)
        handL = P(hL.x + lift.x, hL.y + lift.y)
        elbowR = P(eR.x + lift.x, eR.y + lift.y)
        handR = P(hR.x + lift.x, hR.y + lift.y)
        shoulderL = P(shoulderL.x + lift.x, shoulderL.y + lift.y)
        shoulderR = P(shoulderR.x + lift.x, shoulderR.y + lift.y)

        // Head and face.
        headTilt = 5 * Double(palm) + 5 * Double(low) - 7 * Double(swig) - 3 * Double(demand) - 4 * Double(sulk)
        faceDX = castClamp(p.look.width, -1, 1) * 0.42 + (s.walking ? dir * 0.12 : 0)
        faceDY = castClamp(p.look.height, -1, 1) * 0.15
        let open = BenderRig.mix(p.eyeOpen, 1, landed)
        var top: CGFloat = 0.2
        top = BenderRig.mix(top, 0.04, demand)
        top = BenderRig.mix(top, 0.1, joy)
        top = BenderRig.mix(top, 0.5, low)
        top = BenderRig.mix(top, 0.55, palm)
        top = BenderRig.mix(top, 0.86, swig)
        top = BenderRig.mix(top, 1, asleep)
        top = BenderRig.mix(top, 0.08, landed)
        lidTop = 1 - (1 - top) * castClamp(open)
        lidBottom = 0.34 * joy * (1 - swig) + 0.22 * swig
        lidSlant = 16 * Double(demand) - 14 * Double(low) + 10 * Double(landed)
        var px = castClamp(p.look.width, -1, 1) * 0.42
        var py = castClamp(p.look.height, -1, 1) * 0.3 + 0.22 * low
        if tool == .read { px += 0.3 * scan * toolAmt; py += 0.3 * toolAmt }
        if tool == .run, s.working { px += 0.42 * CGFloat(tanh(3 * sin(t * 2 * .pi / 1.3))) * toolAmt }
        // On the floor, glaring up at his body.
        px = BenderRig.mix(px, 0.4, landed)
        py = BenderRig.mix(py, -0.2, landed)
        pupil = CGSize(width: px, height: py)
        let talk = s.attention ? 0.25 * CGFloat(sin(t * 2 * .pi * 3.1)) : 0
        mouthOpen = castClamp(0.8 * demand + talk * demand + 0.3 * joy * (1 - swig) + 0.75 * landed + 0.2 * (tool == .web ? toolAmt : 0))
        cigarInHand = ease((demand - 0.55) / 0.2)
        cigarInMouth = 1 - cigarInHand
        if tool == .delegate { cigarInMouth *= 1 - toolAmt }
        cigarAngle = -12 + 32 * Double(max(low, asleep)) - 10 * Double(joy) + 18 * Double(palm)
        lit = 1 - asleep

        // The antenna: glows while he works (pulsing), blinks red when he needs you, flashes for the swig.
        let pulse = 0.7 + 0.3 * CGFloat(sin(t * 2 * .pi / 1.3))
        let blink: CGFloat = s.attention ? (sin(t * 2 * .pi * 1.6) > -0.2 ? 1 : 0.12) : 0
        light = max(busy * pulse * (1 - sulk * 0.5), demand * max(blink, s.attention ? 0 : 0.8), swig, 0.55 * joy) * (1 - asleep) * (1 - landed * 0.6)
        lightColor = demand > max(busy, swig, joy) ? BenderInk.alarm : BenderInk.glow
        flash = ease((p.special - 0.35) / 0.4) * (1 - sulk)

        // The bottle: raised (done) or at his mouth (swig).
        bottle = max(joy, swig)
        bottleAngle = Double(BenderRig.mix(-14 + 10 * sway, 116, swig))
    }

    static func ease(_ x: CGFloat) -> CGFloat {
        let c = castClamp(x)
        return c * c * (3 - 2 * c)
    }

    static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    /// Needs you: the cigar in his fist, pointed out and up at you.
    static let jabAngle: Double = -34

    /// Moves elbow and hand toward a target pose by `w`.
    static func blend(_ elbow: inout CGPoint, _ hand: inout CGPoint, _ e: CGPoint, _ h: CGPoint, _ w: CGFloat) {
        guard w > 0 else { return }
        elbow = CGPoint(x: mix(elbow.x, e.x, w), y: mix(elbow.y, e.y, w))
        hand = CGPoint(x: mix(hand.x, h.x, w), y: mix(hand.y, h.y, w))
    }

    /// The head's path in a meltdown (offset from his shoulders, spin in degrees): pops up, tumbles off to his left
    /// and lands with a bounce, upright-ish on the floor beside him (tilted, resting on a corner), still talking.
    static func flight(_ c: CGFloat) -> (dx: CGFloat, dy: CGFloat, spin: Double) {
        if c <= 0.001 { return (0, 0, 0) }
        if c < 0.25 {
            let a = c / 0.25
            return (-0.6 * a, -2.4 * CGFloat(sin(Double(a) * .pi / 2)), -40 * Double(a))
        }
        if c < 0.68 {
            let b = (c - 0.25) / 0.43
            let p0 = CGPoint(x: -0.6, y: -2.4), p1 = CGPoint(x: -3.4, y: -5.2), p2 = CGPoint(x: -4.7, y: 6.3)
            let k0 = (1 - b) * (1 - b), k1 = 2 * (1 - b) * b, k2 = b * b
            return (k0 * p0.x + k1 * p1.x + k2 * p2.x, k0 * p0.y + k1 * p1.y + k2 * p2.y, -40 - 300 * Double(b))
        }
        // Landed: a bounce, then it settles (by 0.8, so the long hold at 1 and the notch gallery's 0.75 show it down).
        let d = castClamp((c - 0.68) / 0.12)
        return (-4.7, 6.3 - 0.55 * CGFloat(sin(Double(d) * .pi)), -340 - 32 * Double(d))
    }
}

/// The upper body's lean and stagger (torso and arms; the head carries its own).
private struct BenderUpper: ViewModifier {
    let r: BenderRig
    /// Drawn from the rig's points, which already carry the stagger and the bob (arms, props); otherwise drawn at
    /// rest and moved here (torso).
    let shifted: Bool

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(r.lean), anchor: shifted ? UnitPoint(x: (8 + r.bodyX) / 16, y: (11.4 + r.bob) / 16) : UnitPoint(x: 0.5, y: 11.4 / 16))
            .offset(x: shifted ? 0 : r.bodyX * r.u, y: shifted ? 0 : r.bob * r.u)
    }
}

// MARK: - Parts

private enum BenderInk {
    static let metalHi = castColor(0xE8EEF3)
    static let metalLight = castColor(0xC6D1DB)
    static let metal = castColor(0xA4B2BF)
    static let metalMid = castColor(0x8696A5)
    static let metalDark = castColor(0x5F6D7B)
    static let metalDeep = castColor(0x3B4651)
    static let visorTop = castColor(0x313840)
    static let visorBottom = castColor(0x0C0F12)
    static let eyeWhite = castColor(0xFCF9EE)
    static let eyeShade = castColor(0xD9D2BC)
    static let pupil = castColor(0x111417)
    static let lid = castColor(0x8F9EAC)
    static let teeth = castColor(0xF2EBD0)
    static let teethShade = castColor(0xC8BE9C)
    static let mouthDark = castColor(0x272C32)
    static let cigar = castColor(0x9A6433)
    static let cigarDark = castColor(0x5C3717)
    static let band = castColor(0xE4B547)
    static let ember = castColor(0xFF5A1E)
    static let emberHot = castColor(0xFFD06A)
    static let ash = castColor(0xB7B0A6)
    static let glow = castColor(0xFFD24A)
    static let glowHot = castColor(0xFFF7CF)
    static let alarm = castColor(0xFF4A36)
}

/// A bendy tube through three points in grid units (arms, legs): stroked by the caller. `elbow` is where the tube
/// bends (the curve passes through it).
private struct BenderTube: Shape {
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

/// His barrel of a torso: narrower at the neck, bulging, a rounded bottom.
private struct BenderTorsoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.move(to: pt(0.13, 0))
        path.addLine(to: pt(0.87, 0))
        path.addCurve(to: pt(0.93, 0.86), control1: pt(0.99, 0.18), control2: pt(1.03, 0.58))
        path.addQuadCurve(to: pt(0.82, 1), control: pt(0.9, 0.99))
        path.addLine(to: pt(0.18, 1))
        path.addQuadCurve(to: pt(0.07, 0.86), control: pt(0.1, 0.99))
        path.addCurve(to: pt(0.13, 0), control1: pt(-0.03, 0.58), control2: pt(0.01, 0.18))
        path.closeSubpath()
        return path
    }
}

/// One eye in his visor: white, a square pupil, a metal lid (slanted when he's cross or sad) and a lower lid when he
/// grins.
private struct BenderEye: View {
    let r: BenderRig
    let right: Bool

    var body: some View {
        let u = r.u
        let shape = RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
        let slant = right ? -r.lidSlant : r.lidSlant
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                shape.fill(LinearGradient(colors: [BenderInk.eyeWhite, BenderInk.eyeShade], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 0.14 * u, style: .continuous)
                    .fill(BenderInk.pupil)
                    .frame(width: 0.66 * u, height: 0.66 * u)
                    .position(x: w / 2 + r.pupil.width * u, y: h / 2 + r.pupil.height * u)
                // Lower lid: a curve rising from below (a grin).
                if r.lidBottom > 0.01 {
                    Ellipse().fill(BenderInk.lid)
                        .frame(width: w * 1.5, height: h * 1.2)
                        .position(x: w / 2, y: h + h * 0.6 - r.lidBottom * h)
                }
                // Upper lid, slanted, with a dark edge (shut, the edge stays in view: a closed eye).
                let edge = min(r.lidTop, 0.84)
                Rectangle().fill(LinearGradient(colors: [BenderInk.lid, castColor(0x7A8896)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 1.8, height: h * 1.4)
                    .position(x: w / 2, y: -h * 0.7 + r.lidTop * h)
                    .rotationEffect(.degrees(slant), anchor: UnitPoint(x: 0.5, y: r.lidTop))
                Capsule().fill(castColor(0x2C343D))
                    .frame(width: w * 1.6, height: 0.26 * u)
                    .position(x: w / 2, y: edge * h)
                    .rotationEffect(.degrees(slant), anchor: UnitPoint(x: 0.5, y: edge))
                    .opacity(Double(castClamp((r.lidTop - 0.05) / 0.1)))
            }
            .clipShape(shape)
        }
    }
}

/// His mouth: a grille of teeth, opening into a dark gap when he talks or shouts.
private struct BenderMouth: View {
    let open: CGFloat
    let u: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 0.32 * u, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [BenderInk.teeth, BenderInk.teethShade], startPoint: .top, endPoint: .bottom))
            Rectangle().fill(BenderInk.mouthDark).frame(height: (0.27 + 0.6 * open) * u)
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in
                    Spacer(minLength: 0)
                    Rectangle().fill(BenderInk.mouthDark.opacity(0.8)).frame(width: 0.25 * u)
                }
                Spacer(minLength: 0)
            }
        }
        .clipShape(shape)
    }
}

/// The cigar, lying along its frame: mouth end on the left, a gold band, the lit end on the right. A fat stogie, not
/// a cigarette: chunky enough to read at notch size.
private struct BenderCigar: View {
    static let length: CGFloat = 2.75
    static let girth: CGFloat = 1.05
    let lit: CGFloat
    let u: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                Capsule().fill(LinearGradient(colors: [BenderInk.cigar, BenderInk.cigarDark], startPoint: .top, endPoint: .bottom))
                Rectangle().fill(LinearGradient(colors: [BenderInk.band, castColor(0xB0832A)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 0.45 * u, height: h)
                    .offset(x: 0.55 * u)
                // A sheen along the top.
                Capsule().fill(.white.opacity(0.22)).frame(width: w - 1.3 * u, height: 0.24 * u).offset(x: 0.35 * u, y: 0.16 * u)
                // Ash and ember at the tip.
                Capsule().fill(BenderInk.ash).frame(width: 0.8 * u, height: h).offset(x: w - 0.8 * u)
                Circle()
                    .fill(RadialGradient(colors: [BenderInk.emberHot, BenderInk.ember, castColor(0xB8300E)], center: .center, startRadius: 0, endRadius: 0.5 * u))
                    .frame(width: 0.92 * u, height: 0.92 * u)
                    .offset(x: w - 0.95 * u, y: (h - 0.92 * u) / 2)
                    .opacity(Double(lit))
            }
            .clipShape(Capsule())
        }
    }
}

/// Cigar smoke, only when he's fuming (sulking): two puffs over the cigar. Smaller puffs drifting off the tip read
/// as stray specks beside him at notch size.
private struct BenderSmoke: View {
    let tip: CGPoint
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(castColor(0xD9DEE3, 0.7)).grid(tip.x - 0.2, tip.y - 1.0, 1.0, 1.0, u)
            Circle().fill(castColor(0xD9DEE3, 0.45)).grid(tip.x - 0.7, tip.y - 2.0, 1.3, 1.3, u)
        }
    }
}

/// An amber bottle with a cream label, upright in its 1.6 × 4.1 frame.
private struct BenderBottle: View {
    let u: CGFloat

    var body: some View {
        let glass = LinearGradient(colors: [castColor(0xE09A45), castColor(0xA9601F), castColor(0x6A3810)], startPoint: .leading, endPoint: .trailing)
        ZStack(alignment: .topLeading) {
            // Neck and cap.
            Rectangle().fill(glass).grid(0.8, 1.0, 0.68, 1.5, u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(LinearGradient(colors: [castColor(0xF2CF6A), castColor(0xB8892E)], startPoint: .top, endPoint: .bottom))
                .grid(0.8, 0.24, 0.84, 0.48, u)
            // Body, with sloping shoulders.
            UnevenRoundedRectangle(topLeadingRadius: 0.62 * u, bottomLeadingRadius: 0.3 * u, bottomTrailingRadius: 0.3 * u, topTrailingRadius: 0.62 * u, style: .continuous)
                .fill(glass)
                .grid(0.8, 2.8, 1.6, 2.6, u)
            // Label with a red band.
            Rectangle().fill(castColor(0xF4EAD0)).grid(0.8, 2.85, 1.6, 1.05, u)
            Rectangle().fill(castColor(0xD23F2E)).grid(0.8, 2.72, 1.6, 0.36, u)
            // Glint.
            Capsule().fill(.white.opacity(0.45)).grid(0.38, 2.1, 0.24, 1.0, u)
        }
    }
}

/// A red steel girder (half of one: the two halves bend about the middle).
private struct BenderGirder: View {
    let u: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(LinearGradient(colors: [castColor(0xEE7A45), castColor(0xC24A22)], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                Rectangle().fill(castColor(0x9A3517)).frame(height: 0.26 * u)
                Spacer(minLength: 0)
                Rectangle().fill(castColor(0x8A2E12)).frame(height: 0.26 * u)
            }
            HStack(spacing: 0.7 * u) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(castColor(0x6E220C)).frame(width: 0.4 * u, height: 0.4 * u) }
            }
        }
    }
}

/// A comic held open, its covers towards us.
private struct BenderMagazine: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0xD94A3A)).grid(1.15, 1.45, 2.15, 2.8, u)
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0x3E7FD8)).grid(3.25, 1.45, 2.15, 2.8, u)
            Sparkle().fill(castColor(0xFFD34D)).grid(3.3, 1.35, 1.5, 1.5, u)
            Rectangle().fill(castColor(0xF4EEDC)).grid(1.15, 0.6, 1.6, 0.42, u)
            Rectangle().fill(castColor(0x1C2026)).grid(2.2, 1.45, 0.24, 2.8, u)
        }
    }
}

/// The loot sack he runs off with, hanging by its gathered neck (top centre of its 3.2 × 3.6 frame).
private struct BenderSack: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Gathered neck, then the bulging sack, then the tie over the neck.
            Path { path in
                path.move(to: CGPoint(x: 1.2 * u, y: 0.3 * u))
                path.addLine(to: CGPoint(x: 2.0 * u, y: 0.3 * u))
                path.addLine(to: CGPoint(x: 2.3 * u, y: 1.3 * u))
                path.addLine(to: CGPoint(x: 0.9 * u, y: 1.3 * u))
                path.closeSubpath()
            }
            .fill(castColor(0xB89257))
            Ellipse().fill(RadialGradient(colors: [castColor(0xEDD39C), castColor(0xC9A263), castColor(0x8E6B34)], center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: 1.9 * u))
                .grid(1.6, 2.3, 3.1, 2.6, u)
            Capsule().fill(castColor(0x6B4A22)).grid(1.6, 0.95, 1.5, 0.4, u)
            Text("$")
                .font(.system(size: 2.0 * u, weight: .black, design: .rounded))
                .foregroundStyle(castColor(0x2E6B3B))
                .grid(1.6, 2.4, 2.2, 2.4, u)
        }
    }
}

/// A megaphone lying along its frame: mouthpiece on the left, the bell on the right.
private struct BenderMegaphone: View {
    let u: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h / 2 - 0.35 * u))
                    path.addLine(to: CGPoint(x: w - 0.3 * u, y: 0))
                    path.addLine(to: CGPoint(x: w - 0.3 * u, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h / 2 + 0.35 * u))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [castColor(0xF27A45), castColor(0xC9441F)], startPoint: .top, endPoint: .bottom))
                // A white stripe round it.
                Path { path in
                    let x0 = w * 0.55, x1 = w * 0.68
                    func half(_ x: CGFloat) -> CGFloat { 0.35 * u + (h / 2 - 0.35 * u) * x / (w - 0.3 * u) }
                    path.move(to: CGPoint(x: x0, y: h / 2 - half(x0)))
                    path.addLine(to: CGPoint(x: x1, y: h / 2 - half(x1)))
                    path.addLine(to: CGPoint(x: x1, y: h / 2 + half(x1)))
                    path.addLine(to: CGPoint(x: x0, y: h / 2 + half(x0)))
                    path.closeSubpath()
                }
                .fill(castColor(0xF6EFE2))
                // The bell's opening.
                Ellipse().fill(LinearGradient(colors: [castColor(0x5A1C08), castColor(0x2A0C03)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 0.75 * u, height: h)
                    .offset(x: w - 0.68 * u)
            }
        }
    }
}

/// What comes out of the megaphone: three chunky arcs, pulsing out while he shouts.
private struct BenderShout: View {
    let at: CGPoint
    let t: Double
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { k in
                let a = CGFloat((t * 1.4 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1))
                let radius = 0.9 + 1.1 * a
                Path { path in
                    path.addArc(center: CGPoint(x: at.x * u, y: at.y * u), radius: radius * u, startAngle: .degrees(-60), endAngle: .degrees(30), clockwise: false)
                }
                .stroke(castColor(0xFFF3CF), style: StrokeStyle(lineWidth: 0.52 * u, lineCap: .round))
                .opacity(Double(1 - a * 0.6))
            }
        }
    }
}

/// Radio waves off his antenna (searching the web): arcs either side, rippling outwards.
private struct BenderWaves: View {
    let center: CGPoint
    let t: Double
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { k in
                let a = CGFloat((t * 1.1 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1))
                let radius = 1.25 + 1.2 * a
                ForEach([0.0, 180.0], id: \.self) { side in
                    Path { path in
                        path.addArc(center: CGPoint(x: center.x * u, y: center.y * u), radius: radius * u,
                                    startAngle: .degrees(side - 40), endAngle: .degrees(side + 40), clockwise: false)
                    }
                    .stroke(BenderInk.glowHot, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                    .opacity(Double(0.95 * (1 - a * 0.85)))
                }
            }
        }
    }
}

/// The pose fields `BenderFigure` animates itself (see its `animatableData`): the ones it reads through thresholds and
/// curves. `look` and `eyeOpen` only ever move things in a straight line, so they're left to SwiftUI's own
/// interpolation of the offsets they drive: blinks and glances then cost no extra `body` calls.
struct BenderMotion: VectorArithmetic {
    var values: [CGFloat] = Array(repeating: 0, count: 6)

    init() {}

    init(_ p: MascotPose) {
        values = [p.alert, p.happy, p.sleepy, p.special, p.collapse, p.facepalm]
    }

    func apply(to p: inout MascotPose) {
        p.alert = values[0]
        p.happy = values[1]
        p.sleepy = values[2]
        p.special = values[3]
        p.collapse = values[4]
        p.facepalm = values[5]
    }

    static var zero: BenderMotion { BenderMotion() }

    static func + (l: BenderMotion, r: BenderMotion) -> BenderMotion {
        var m = BenderMotion()
        m.values = zip(l.values, r.values).map { $0 + $1 }
        return m
    }

    static func - (l: BenderMotion, r: BenderMotion) -> BenderMotion {
        var m = BenderMotion()
        m.values = zip(l.values, r.values).map { $0 - $1 }
        return m
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * CGFloat(rhs) }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + Double($1 * $1) }
    }
}

// MARK: - Voice

// Boastful, lazy, greedy, light-fingered, and he needs you more than he'll admit. Kept PG: the bottle and the cigar
// are props, not punchlines. Catchphrases only ("We're boned", "Cheese it", "I'm back, baby", "Neat"), no longer
// quotes. Naps, billing and blame each get a line or two, not a pool's worth.
extension MascotVoice {
    static let bender = MascotVoice(
        start: ["Fine, I'll do it. For a price.", "Bender's on it! Lower your expectations.",
                "Alright, meatbag. What are we breaking?", "Make it quick. My cigar's only so long.",
                "Stand back. Greatness is about to happen.", "Oh, a task. Thrilling. Where's my cut?",
                "Time to bend some code!", "I'll start. Mostly so you'll stop asking.",
                "One lovable genius, reporting for duty.", "Bending unit, booting up the attitude.",
                "Step aside, amateurs. The pro is here.", "New job? Is it paid? It's paid, right?",
                "Woo! Bender's in the house!", "I'm back, baby!",
                "Let's do crimes. Code! I meant code."],
        working: ["This is me working. Impressed yet?", "Look at me go. You're welcome.",
                  "This code's a mess. Lucky I'm amazing.", "Progress! Probably. Don't quote me.",
                  "I'm doing the work of three robots. Badly.", "Bending… bending… almost bent.",
                  "Taking a quick break. From my break.", "Ugh, effort. My least favorite thing.",
                  "Don't watch me work. It's distracting.", "If anyone asks, this was really hard.",
                  "I'm 40% done. Or 40% bored. Hard to say.", "Still going. Somebody owes me overtime.",
                  "Nobody codes like Bender. Nobody should.", "Type, puff, type, puff. I'm an artist.",
                  "Nap break in five… four… three…", "I'm not lazy. I'm energy efficient.",
                  "Who needs tests? I'm feeling lucky."],
        byActivity: [
            .read: ["Reading? I'll skim. Skimming counts.", "Who wrote this junk? Oh. You did.",
                    "So many words. Got any pictures?", "Reading the files. Judging them, too.",
                    "Boring, boring… ooh, a bug! Mine now.", "Documentation. Wake me at the end.",
                    "Reading this comic. I mean, the code."],
            .write: ["Bending this code into shape!", "Rewriting it. Better, faster, more me.",
                     "I'll fix it, then sign it 'Bender'.", "Editing. Every line a masterpiece.",
                     "Bend it, twist it, ship it.", "Watch and learn. No, really, take notes.",
                     "One girder, one function. Same technique."],
            .run: ["Running it! Everybody duck.", "Pushing buttons. My second favorite thing.",
                   "If it blows up, it was like that already.", "Executing! Nobody saw me, right?",
                   "Cheese it! …Oh, it's just the terminal.", "Got the loot! Er, the output.",
                   "Running it! Place your bets."],
            .web: ["Antenna up. Surfing the web!", "Searching the web. Ooh, a sale!",
                   "Picking up the internet. And a ballgame.", "Downloading knowledge. Uploading attitude.",
                   "Antenna's buzzing. They must miss me.", "The web! Where all my fans live.",
                   "Looking myself up. For research."],
            .delegate: ["You there, sub-agent! Do my work.", "Delegating! The secret of my success.",
                        "Let the little guys sweat. I'm the boss.", "Minions, assemble! Don't touch my stuff.",
                        "Sub-agents do the work, I take the credit.", "Hey, helper! Bring code. And cigars.",
                        "I'm management now. Fetch me a chair."],
            .think: ["Thinking. Don't rush a genius.", "What would Bender do? Probably steal it.",
                     "Scheming… I mean, planning.", "Calculating how to do less.",
                     "I've got a plan. It's terrible. Love it.", "Thinking's hard. I'll think lying down.",
                     "Hmm. Is there money in this?"],
        ],
        done: ["Done. Mostly. Who's checking?", "Done! Another flawless Bender production.",
               "Finished. I take payment in cash.", "Ta-da! Hold the applause. No, don't.",
               "Done! Drinks are on you.", "Nailed it. You may now worship me.",
               "Done. That was way too much effort.", "Mission accomplished. Bill's in the mail.",
               "All done! Somebody pop the cork.", "Done! I'd hire me. At double the price.",
               "And that's how a pro does it.", "Done! Cue the parade. In my honor.",
               "Done! Now pay the robot.", "Another job crushed. Where's my statue?"],
        doneFailed: ["It failed. Classic sabotage. Not me.", "The tests hate me. I hate them more.",
                     "Broken. Have you tried hitting it?", "Failed? Impossible. Check again. Slower.",
                     "Who wrote these tests? Fire them.", "We're boned. Act natural.",
                     "All red. Great, now I need a refill.", "Not a bug. A feature. A failing one.",
                     "Broken? Blame the humans. Always works.", "I fixed it. It unfixed itself.",
                     "I'll make my own tests! With blackjack!"],
        doneBlocked: ["Blocked? Me? Do you know who I am?", "Denied! This is robot discrimination.",
                      "They said no. I'll remember that.", "Fine, I won't. Wasn't gonna anyway.",
                      "Access denied. Their loss, frankly.", "Blocked by the rules. I hate rules.",
                      "Locked out? I've picked worse locks.", "No entry? I'll be back. With a crowbar."],
        approval: ["Hey! I need your OK. Chop chop!", "Approve this, meatbag. I'm waiting.",
                   "Yes or no? I don't have all day. I do.", "Sign here. Don't read the fine print.",
                   "Gimme the green light, or I get creative.", "Need your say-so. Make it snappy.",
                   "Permission, please. And a tip.", "Psst. Click yes. Trust me.",
                   "Hey, boss! Sign off on this, would ya?", "Your OK, please. I'll wait. Grudgingly.",
                   "You! Yes, you! Click the button!"],
        reminder: ["Still waiting. My cigar's getting short.", "Nobody keeps Bender waiting. You did.",
                   "Tick tock. I bill by the minute.", "Did you forget me? Unforgivable.",
                   "I'm rusting over here.", "Bored Bender steals things. Just saying.",
                   "Approve it! I'm missing All My Circuits.", "Waiting… still waiting… this is torture.",
                   "Hello? Earth to boss? Approve the thing!"],
        poked: ["Hey! Fingerprints on the chrome!", "Hands off the merchandise!",
                "Can't you see I'm busy loafing?", "Autographs cost extra.",
                "Yeah, yeah, I'm amazing. I know.", "What? I didn't take it. Whatever it is.",
                "You rang, meatbag?", "Careful, that's 40% titanium.", "Ooh, a fan!",
                "Neat. Now scram.", "Wanna buy a watch? Barely stolen.", "Hey, pal! Got any spare change?"],
        annoyed: ["That's it! I'm calling my lawyer.", "Stop poking, or I'm taking your wallet.",
                  "Do I look like a doorbell?", "Hey! I'm a delicate genius!",
                  "You're on my list, buddy.", "Keep it up and I unionize.",
                  "Enough! This is robot harassment!", "Easy! This chassis is a classic!",
                  "One more poke and my head comes off!"],
        limit: [
            .warning: ["We're burning through the budget. Love it.", "80% gone? Who's partying without me?",
                       "Easy on the usage. That's my fuel money.", "Running low. Time to slack. My specialty.",
                       "Budget's draining. Wasn't me. Probably.", "Slow down, big spender!",
                       "Spending like it's somebody else's. Nice!"],
            .critical: ["We're almost broke! Hide the valuables!", "Running on fumes. My favorite kind.",
                        "Nearly tapped out. Time to steal more.", "Last few drops. Don't waste 'em on work.",
                        "Almost out! Every robot for himself!", "A dark day for Bender. Almost out.",
                        "Budget's toast. Like my patience."],
        ],
        meltdown: ["Hey! Where'd my body go?", "My head! Somebody grab my head!",
                   "I'm fine! I'm just down here now.", "Little help? I'm a head short.",
                   "Great. Now I can't reach my drink.", "Don't step on me! I'm still talking!",
                   "Body, come back! I still own you!", "Down here! Not my best angle.",
                   "At least I kept the cigar.", "Body! Don't you walk off without me!"],
        sulk: ["I'm not talking to you.", "Hmph. Go bother a toaster.", "Bender's closed. Come back never.",
               "Talk to the back.", "I'm sulking. It's my right.", "Nope. Not listening.",
               "Leave me alone with my cigar.", "Go away. I'm busy brooding.", "Don't look at me. I'm fuming.",
               "Not now. I'm holding a grudge."]
    )
}

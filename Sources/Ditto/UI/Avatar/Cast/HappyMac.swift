import SwiftUI

// Happy Mac: drawing and voice. An homage to the smiling compact Mac of the old boot screen, drawn for this personal
// build (not Apple's art): a beige all-in-one with a recessed screen, a floppy slot and a striped badge, on a foot a
// little wider than the case. The screen does the acting — the face, the busy cursor and the tool at work, the
// blinking "?" disk when it needs you, the Sad Mac on a bad finish, the bomb box when it melts down (then it slumps onto
// one corner, smoking), the brightness turned down when it sulks. It doesn't hop (`MascotStyle`); walked along the
// pill, it rocks from one corner of its foot to the other.

struct HappyMacFigure: View {
    let s: MascotScene

    var body: some View {
        Color.clear.modifier(HappyMacDrawing(s: s))
    }
}

/// The pose fields the drawing follows frame by frame. SwiftUI interpolates them (an `Animatable` modifier), so the
/// stages in between play out while a field animates — the bomb box before the slump, the screen dimming before the
/// Sad Mac shows — instead of every shape sliding straight to its end state.
private struct HappyMacMotion: VectorArithmetic {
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

/// Mixes two `0xRRGGBB` colours, `t` 0 → a, 1 → b.
private func happyMacMix(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> Color {
    func channel(_ shift: UInt32) -> Double {
        let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
        return (x + (y - x) * Double(castClamp(t))) / 255
    }
    return Color(red: channel(16), green: channel(8), blue: channel(0))
}

private struct HappyMacDrawing: ViewModifier, Animatable {
    var s: MascotScene

    var animatableData: HappyMacMotion {
        get { HappyMacMotion(s.pose) }
        set { newValue.apply(to: &s.pose) }
    }

    // The screen's glass, in grid units.
    private static let glassX: CGFloat = 8, glassY: CGFloat = 5.75, glassW: CGFloat = 7.0, glassH: CGFloat = 5.8
    private static let ink: UInt32 = 0x1D1F22
    private static let badgeStops: [Gradient.Stop] = {
        let bands: [UInt32] = [0x5EBD4A, 0xFDB92C, 0xF5832A, 0xE03C40, 0x9A44A0, 0x1E9FDB]
        return bands.enumerated().flatMap { i, band in
            [Gradient.Stop(color: castColor(band), location: CGFloat(i) / 6), Gradient.Stop(color: castColor(band), location: CGFloat(i + 1) / 6)]
        }
    }()

    func body(content: Content) -> some View {
        let u = s.unit, p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        // Walked along the pill: it rocks from one corner of its foot to the other.
        let waddle = s.walking ? 2.5 * sin(t * 2 * .pi * 2.0) : 0
        // Crashed for good, it slumps back onto one corner of its foot, smoking.
        let slump = -6 * Double(castClamp((p.collapse - 0.55) / 0.35))
        let lean = slump != 0 ? slump : waddle
        ZStack(alignment: .topLeading) {
            content
            ZStack(alignment: .topLeading) {
                machine(u)
                screen(u, t)
                if p.collapse > 0.62 { smoke(u) }
            }
            .rotationEffect(.degrees(lean), anchor: UnitPoint(x: (lean > 0 ? 13.3 : 2.7) / 16, y: 14.55 / 16))
            if p.special > 0.3, !s.attention { chime(u) }
        }
    }

    // MARK: Case

    private func machine(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // The foot, a little wider than the case.
            RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xD5CBB1), castColor(0xA69B7F)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous).strokeBorder(castColor(0x5A5140, 0.6), lineWidth: 0.25 * u))
                .grid(8, 13.95, 10.8, 1.3, u)
            // The case: beige, lit from above and from the left.
            RoundedRectangle(cornerRadius: 1.25 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xF5EFE0), castColor(0xE6DDC6), castColor(0xCDC2A5)], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 1.25 * u, style: .continuous)
                        .fill(LinearGradient(stops: [
                            .init(color: .white.opacity(0.4), location: 0), .init(color: .clear, location: 0.16),
                            .init(color: .clear, location: 0.82), .init(color: .black.opacity(0.1), location: 1),
                        ], startPoint: .leading, endPoint: .trailing))
                )
                .overlay(RoundedRectangle(cornerRadius: 1.25 * u, style: .continuous).strokeBorder(castColor(0x675D49, 0.6), lineWidth: 0.28 * u))
                .grid(8, 7.45, 10.2, 12.5, u)
            // The recess round the screen, in shadow at the top.
            RoundedRectangle(cornerRadius: 0.9 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xA2977B), castColor(0xD9D0B9)], startPoint: .top, endPoint: .bottom))
                .grid(Self.glassX, Self.glassY, 8.2, 7.0, u)
            // Floppy slot.
            Capsule().fill(LinearGradient(colors: [castColor(0x15130F), castColor(0x3A352C)], startPoint: .top, endPoint: .bottom))
                .grid(10.15, 10.85, 3.5, 0.75, u)
            // The striped badge: six hard bands in one fill.
            RoundedRectangle(cornerRadius: 0.32 * u, style: .continuous)
                .fill(LinearGradient(stops: Self.badgeStops, startPoint: .top, endPoint: .bottom))
                .grid(4.85, 12.05, 1.4, 1.4, u)
        }
    }

    // MARK: Screen

    private func screen(_ u: CGFloat, _ t: Double) -> some View {
        let p = s.pose
        let crash = castClamp(p.collapse)
        let sad = castClamp(p.facepalm)
        let asleep = castClamp((p.sleepy - 0.55) / 0.35)
        let worry = castClamp(p.sleepy / 0.45) * (1 - asleep)
        // Sulking (`MascotPose.sulk`): turned away, lids heavy, the screen turned down — the face shows even at work.
        let sulky = castClamp((-p.look.width - 0.5) / 0.25) * castClamp((p.sleepy - 0.15) / 0.1) * (1 - castClamp((p.sleepy - 0.38) / 0.06))
        let signature = castClamp(p.special)
        let floppy = s.attention ? castClamp((p.alert - 0.5) / 0.4) : 0
        let crashOut = castClamp(crash / 0.12)
        let sadIn = castClamp((sad - 0.4) / 0.35)
        let sadOut = castClamp((sad - 0.25) / 0.3)
        // At work the screen shows the tool and the busy cursor; thinking, the face with the cursor in a corner.
        let tool = s.working && s.activity != nil && s.activity != .think
        let thinking = s.working && s.activity == .think
        let atWork = (1 - sulky) * (1 - castClamp(signature / 0.35)) * (1 - floppy) * (1 - crashOut)
        let busy: CGFloat = tool ? atWork : 0
        let pondering: CGFloat = thinking ? atWork : 0
        // Sulking at work: the sulky face, the busy cursor still turning in its corner.
        let cornerCursor: CGFloat = max(pondering, s.working ? sulky * (1 - floppy) * (1 - crashOut) : 0)
        let faceShown = (1 - busy) * (1 - floppy) * (1 - crashOut) * (1 - sadOut)
        let black = max(castClamp((sad - 0.2) / 0.4), castClamp((crash - 0.3) / 0.35))
        // Dimmed: grey asleep, a shade darker worried, turned down (the face still dark on it) sulking.
        let grey = max(0.86 * asleep, 0.1 * worry * (1 - sulky), 0.42 * sulky)
        // The signature flash: a bright pulse early in the move (and again on the way back).
        let flash = max(0, 1 - abs(signature - 0.16) / 0.16) * (1 - black)
        let glass = RoundedRectangle(cornerRadius: 0.85 * u, style: .continuous)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                // The CRT: a cool white glass, dimmed to grey asleep, black for the Sad Mac and the crash.
                Rectangle()
                    .fill(RadialGradient(colors: [castColor(0xFFFFFF), castColor(0xEDF1F1), castColor(0xC6CFD1)],
                                         center: UnitPoint(x: 0.42, y: 0.36), startRadius: 0, endRadius: 4.6 * u))
                    .grid(Self.glassX, Self.glassY, Self.glassW, Self.glassH, u)
                // (Layers only while they show: each frame at work draws just what's on the glass.)
                if grey > 0.001 {
                    Rectangle()
                        .fill(RadialGradient(colors: [castColor(0x50555B), castColor(0x30343A)], center: UnitPoint(x: 0.42, y: 0.36), startRadius: 0, endRadius: 4.6 * u))
                        .grid(Self.glassX, Self.glassY, Self.glassW, Self.glassH, u)
                        .opacity(grey)
                }
                if black > 0.001 {
                    Rectangle()
                        .fill(RadialGradient(colors: [castColor(0x24282C), castColor(0x0C0E10)], center: UnitPoint(x: 0.42, y: 0.36), startRadius: 0, endRadius: 4.6 * u))
                        .grid(Self.glassX, Self.glassY, Self.glassW, Self.glassH, u)
                        .opacity(black)
                }
                if faceShown > 0.001 {
                    face(u, t, asleep: asleep, worry: worry, sulky: sulky, pondering: pondering)
                        .opacity(faceShown)
                }
                if cornerCursor > 0.01 {
                    HappyMacBusyCursor(unit: u, diameter: 1.9, turn: t * 1.1)
                        .grid(10.15, 4.5, 2.6, 2.6, u)
                        .opacity(cornerCursor)
                }
                if busy > 0.01, let activity = s.activity {
                    HappyMacToolIcon(activity: activity, unit: u, time: t)
                        .grid(6.55, 5.75, 3.4, 3.6, u)
                        .opacity(busy)
                    HappyMacBusyCursor(unit: u, diameter: 2.5, turn: t * 1.1)
                        .grid(9.95, 6.45, 3.0, 3.6, u)
                        .opacity(busy)
                }
                if sadIn > 0.01 {
                    sadMac(u).opacity(sadIn)
                }
                if floppy > 0.01 {
                    // Needs you: the disk with the blinking "?" (it bounces on the signature move).
                    let blinkOn = (t * 1.5).truncatingRemainder(dividingBy: 1) < 0.62
                    HappyMacFloppy(unit: u, ink: castColor(Self.ink), mark: blinkOn ? 1 : 0)
                        .frame(width: 4.4 * u, height: 4.4 * u)
                        .scaleEffect(1 + 0.12 * signature)
                        .position(x: Self.glassX * u, y: (Self.glassY - 0.1) * u)
                        .opacity(floppy)
                }
                if crash > 0.001 {
                    bomb(u, crash)
                }
                // The flash, and the glass's reflection.
                if flash > 0.001 {
                    Rectangle().fill(.white).grid(Self.glassX, Self.glassY, Self.glassW, Self.glassH, u).opacity(0.85 * flash)
                }
                Ellipse()
                    .fill(.white.opacity(0.26 - 0.12 * black))
                    .rotationEffect(.degrees(-30))
                    .grid(5.45, 3.4, 1.7, 0.6, u)
            }
            .clipShape(HappyMacGlass(x: Self.glassX, y: Self.glassY, w: Self.glassW, h: Self.glassH, unit: u))
            glass.strokeBorder(castColor(0x34322D, 0.8), lineWidth: 0.32 * u)
                .grid(Self.glassX, Self.glassY, Self.glassW, Self.glassH, u)
        }
    }

    /// The Happy Mac's face: bar eyes, the hooked nose, the smile — and every mood it can put on.
    private func face(_ u: CGFloat, _ t: Double, asleep: CGFloat, worry: CGFloat, sulky: CGFloat, pondering: CGFloat) -> some View {
        let p = s.pose
        // Delighted (done): the grinning face bobs on the screen.
        let bob: CGFloat = p.happy > 0.5 ? 0.18 * CGFloat(abs(sin(t * 2 * .pi * 1.6))) * castClamp((p.happy - 0.5) / 0.3) : 0
        let lookX = max(-1, min(1, p.look.width)), lookY = max(-1, min(1, p.look.height))
        let signature = castClamp(p.special)
        let startle = s.attention ? 0 : castClamp(p.alert)
        // Late at night it yawns (`sleepy` ~0.35, eyes shut): the mouth opens into a tall "O".
        let yawn = castClamp((p.sleepy - 0.2) / 0.1) * (1 - castClamp((p.sleepy - 0.4) / 0.05)) * castClamp((0.35 - p.eyeOpen) / 0.2) * (1 - sulky)
        let gasp = max(castClamp((startle - 0.6) / 0.25) * (1 - signature), yawn)
        let grin = max(castClamp((p.happy - 0.55) / 0.3), castClamp((signature - 0.35) / 0.2))
        let wink = castClamp((signature - 0.5) / 0.2)
        // Worried (`MascotPose.rest(.worried)`: heavy and looking down) frowns; drowsy or sulking, the smile goes flat.
        let frown = worry * castClamp(lookY / 0.45)
        let awake: CGFloat = 1.0 + 0.45 * castClamp(p.happy) - 1.55 * frown - 0.9 * worry * (1 - frown)
        let level: CGFloat = awake + (0 - awake) * sulky
        let curve: CGFloat = (level + (0.45 - level) * asleep) * (1 - pondering) + 0.2 * pondering
        return HappyMacFace(
            unit: u,
            ink: happyMacMix(Self.ink, 0x9AA1A7, asleep),
            x: Self.glassX + 0.6 * lookX - 1.0 * pondering,
            y: 5.85 + 0.35 * lookY - bob,
            lookX: lookX, lookY: lookY,
            open: castClamp(p.eyeOpen) * (1 - asleep),
            eyeWidth: 0.8 + 0.14 * startle,
            eyeHeight: 1.75 + 0.4 * startle - 0.2 * castClamp(p.happy),
            lid: sulky,
            wink: wink,
            curve: curve,
            mouthWidth: 1 - 0.3 * pondering,
            mouthShift: 0.45 * pondering,
            grin: grin,
            gasp: gasp,
            yawn: yawn
        )
        .opacity(1 - 0.35 * asleep)
    }

    /// The Sad Mac: X eyes and a frown on a black screen.
    private func sadMac(_ u: CGFloat) -> some View {
        let light = castColor(0xE9EDF0)
        let stroke = StrokeStyle(lineWidth: 0.6 * u, lineCap: .round, lineJoin: .round)
        let x: CGFloat = Self.glassX, y: CGFloat = 5.95
        return ZStack(alignment: .topLeading) {
            Path { path in
                for ex in [x - 1.4, x + 1.4] {
                    let ey = y - 1.05
                    path.move(to: CGPoint(x: (ex - 0.55) * u, y: (ey - 0.55) * u))
                    path.addLine(to: CGPoint(x: (ex + 0.55) * u, y: (ey + 0.55) * u))
                    path.move(to: CGPoint(x: (ex + 0.55) * u, y: (ey - 0.55) * u))
                    path.addLine(to: CGPoint(x: (ex - 0.55) * u, y: (ey + 0.55) * u))
                }
                path.move(to: CGPoint(x: (x + 0.15) * u, y: (y - 1.3) * u))
                path.addLine(to: CGPoint(x: (x + 0.15) * u, y: (y + 0.2) * u))
                path.addLine(to: CGPoint(x: (x - 0.45) * u, y: (y + 0.2) * u))
                HappyMacFace.addMouth(to: &path, x: x, y: y, halfWidth: 1.75, curve: -1.15, unit: u)
            }
            .stroke(light, style: stroke)
        }
    }

    // MARK: Meltdown

    /// The bomb box: it pops up, the screen goes dark round it, then it's knocked askew as the Mac slumps.
    private func bomb(_ u: CGFloat, _ crash: CGFloat) -> some View {
        let appear = castClamp((crash - 0.04) / 0.2)
        let askew = castClamp((crash - 0.6) / 0.4)
        let ink = castColor(Self.ink)
        return ZStack {
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous).fill(.white)
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous).strokeBorder(ink, lineWidth: 0.5 * u)
            // The bomb: a black ball with a shine, its fuse and the spark.
            Circle().fill(RadialGradient(colors: [castColor(0x5A5F66), ink], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.1 * u))
                .frame(width: 1.9 * u, height: 1.9 * u)
                .offset(x: -1.45 * u, y: 0.3 * u)
            RoundedRectangle(cornerRadius: 0.1 * u).fill(ink)
                .frame(width: 0.75 * u, height: 0.55 * u)
                .rotationEffect(.degrees(40))
                .offset(x: -0.85 * u, y: -0.6 * u)
            Path { path in
                path.move(to: CGPoint(x: 2.3 * u, y: 1.25 * u))
                path.addQuadCurve(to: CGPoint(x: 3.05 * u, y: 0.7 * u), control: CGPoint(x: 2.85 * u, y: 1.35 * u))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            .frame(width: 6.0 * u, height: 4.0 * u, alignment: .topLeading)
            Sparkle().fill(castColor(0xFFB42E)).frame(width: 1.3 * u, height: 1.3 * u).offset(x: 0.25 * u, y: -1.45 * u)
            // The message (two lines) and the Restart button.
            Capsule().fill(castColor(0x8C939A)).frame(width: 2.0 * u, height: 0.5 * u).offset(x: 1.45 * u, y: -0.75 * u)
            Capsule().fill(castColor(0x8C939A)).frame(width: 1.4 * u, height: 0.5 * u).offset(x: 1.15 * u, y: 0.1 * u)
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous).strokeBorder(ink, lineWidth: 0.45 * u)
                .frame(width: 2.0 * u, height: 0.95 * u)
                .offset(x: 1.45 * u, y: 1.1 * u)
        }
        .frame(width: 6.0 * u, height: 4.0 * u)
        .scaleEffect(0.55 + 0.45 * appear)
        .rotationEffect(.degrees(-7 * Double(askew)))
        .position(x: (Self.glassX + 0.1 * askew) * u, y: (Self.glassY + 0.35 * askew) * u)
        .opacity(appear)
    }

    /// Smoke from the top of the case once it's well and truly crashed: soft grey puffs, growing as they rise.
    private static let smokePuffs: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(11.6, 0.9, 2.0), (12.9, -0.4, 2.5), (12.0, -1.9, 2.9)]

    private func smoke(_ u: CGFloat) -> some View {
        let puff = castClamp((s.pose.collapse - 0.62) / 0.38)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(Self.smokePuffs.enumerated()), id: \.offset) { i, spec in
                let grown = castClamp(puff * 2.2 - CGFloat(i) * 0.55)
                SoftEllipse(color: castColor(0xC4C8CC), opacity: 0.85)
                    .grid(spec.x, spec.y + 1.0 * (1 - grown), spec.size * (0.4 + 0.6 * grown), spec.size * (0.4 + 0.6 * grown) * 0.85, u)
                    .opacity(grown)
            }
        }
    }

    /// The signature's startup chime: a note rising beside the screen.
    private func chime(_ u: CGFloat) -> some View {
        let signature = castClamp(s.pose.special)
        let shown = castClamp((signature - 0.3) / 0.4) * (s.attention ? 0 : 1) * (1 - castClamp(s.pose.collapse / 0.1))
        return Image(systemName: "music.note")
            .font(.system(size: 3.2 * u, weight: .heavy))
            .foregroundStyle(castColor(0xFFD866))
            .rotationEffect(.degrees(-12))
            .position(x: 14.1 * u, y: (2.9 - 1.1 * signature) * u)
            .opacity(shown)
    }
}

/// The face on the screen, drawn in `ink`. `open` 0…1 (lids), `lid` heavy lids (sulking), `wink` the left eye shut,
/// `curve` the smile (negative: a frown), `grin` the big open smile, `gasp` a small "o", `yawn` a tall one.
private struct HappyMacFace: View {
    let unit: CGFloat
    let ink: Color
    let x: CGFloat
    let y: CGFloat
    let lookX: CGFloat
    let lookY: CGFloat
    let open: CGFloat
    let eyeWidth: CGFloat
    let eyeHeight: CGFloat
    let lid: CGFloat
    let wink: CGFloat
    let curve: CGFloat
    let mouthWidth: CGFloat
    let mouthShift: CGFloat
    let grin: CGFloat
    let gasp: CGFloat
    let yawn: CGFloat

    var body: some View {
        let u = unit
        let stroke = StrokeStyle(lineWidth: 0.6 * u, lineCap: .round, lineJoin: .round)
        ZStack(alignment: .topLeading) {
            ForEach([false, true], id: \.self) { right in
                eye(right: right)
            }
            // The nose: down, and a little hook to the left.
            Path { path in
                path.move(to: CGPoint(x: (x + 0.15) * u, y: (y - 1.3) * u))
                path.addLine(to: CGPoint(x: (x + 0.15) * u, y: (y + 0.2) * u))
                path.addLine(to: CGPoint(x: (x - 0.45) * u, y: (y + 0.2) * u))
            }
            .stroke(ink, style: stroke)
            // The smile (or the frown). The other mouths only while they show.
            let smile = (1 - grin) * (1 - gasp), wide = grin * (1 - gasp), small = gasp * (1 - yawn)
            if smile > 0.001 {
                Path { path in
                    Self.addMouth(to: &path, x: x + mouthShift, y: y, halfWidth: 1.9 * mouthWidth, curve: curve, unit: u)
                }
                .stroke(ink, style: stroke)
                .opacity(Double(smile))
            }
            // The big open grin: a crescent, its top curved too, so it stays clear of the nose at notch size.
            if wide > 0.001 {
                Path { path in
                    path.move(to: CGPoint(x: (x - 2.0) * u, y: (y + 0.8) * u))
                    path.addQuadCurve(to: CGPoint(x: (x + 2.0) * u, y: (y + 0.8) * u), control: CGPoint(x: x * u, y: (y + 1.45) * u))
                    path.addQuadCurve(to: CGPoint(x: (x - 2.0) * u, y: (y + 0.8) * u), control: CGPoint(x: x * u, y: (y + 3.5) * u))
                    path.closeSubpath()
                }
                .fill(ink)
                .overlay {
                    Path { path in
                        path.move(to: CGPoint(x: (x - 2.0) * u, y: (y + 0.8) * u))
                        path.addQuadCurve(to: CGPoint(x: (x + 2.0) * u, y: (y + 0.8) * u), control: CGPoint(x: x * u, y: (y + 1.45) * u))
                    }
                    .stroke(ink, style: stroke)
                }
                .opacity(Double(wide))
            }
            // Startled: a small "o".
            if small > 0.001 {
                Ellipse().stroke(ink, lineWidth: 0.6 * u)
                    .grid(x + 0.1, y + 1.5, 1.1, 1.25, u)
                    .opacity(Double(small))
            }
            // Yawning: a tall open "O".
            if yawn > 0.001 {
                Ellipse().fill(ink)
                    .grid(x + 0.1, y + 1.55 + 0.1 * yawn, 1.3, 0.6 + 1.3 * yawn, u)
                    .opacity(Double(yawn))
            }
        }
    }

    @ViewBuilder
    private func eye(right: Bool) -> some View {
        let u = unit
        let ex = x + (right ? 1.4 : -1.4) + 0.22 * lookX
        let ey = y - 0.95 + 0.25 * lookY
        let shut = right ? open : open * (1 - wink)
        if !right && wink > 0.5 {
            // Winking: a little caret.
            Path { path in
                path.move(to: CGPoint(x: (ex - 0.6) * u, y: (ey + 0.45) * u))
                path.addLine(to: CGPoint(x: ex * u, y: (ey - 0.2) * u))
                path.addLine(to: CGPoint(x: (ex + 0.6) * u, y: (ey + 0.45) * u))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round, lineJoin: .round))
        } else if shut < 0.3 {
            Capsule().fill(ink).grid(ex, ey + 0.5, eyeWidth + 0.5, 0.6, u)
        } else {
            // Lids come down from the top: the bar is cut flat.
            let shown = eyeHeight * min(shut, 1)
            Capsule().fill(ink)
                .frame(width: eyeWidth * u, height: eyeHeight * u)
                .frame(height: shown * u, alignment: .bottom)
                .clipped()
                .position(x: ex * u, y: (ey + (eyeHeight - shown) / 2) * u)
            if shut < 0.85 || lid > 0.01 {
                // A heavy lid: the flat bar above the half-shut eye (sulking, drowsy).
                Capsule().fill(ink)
                    .grid(ex, ey + eyeHeight / 2 - shown + 0.05, eyeWidth + 0.55, 0.55, u)
                    .opacity(Double(max(castClamp((0.9 - shut) / 0.2), lid)))
            }
        }
    }

    /// A smile from one corner to the other, `curve` deep (negative: a frown), with the corners turned up (or down).
    static func addMouth(to path: inout Path, x: CGFloat, y: CGFloat, halfWidth: CGFloat, curve: CGFloat, unit u: CGFloat) {
        let endY = y + 0.95
        let tick = castClamp((abs(curve) - 0.25) / 0.5) * (curve >= 0 ? -1 : 1)
        let left = CGPoint(x: (x - halfWidth) * u, y: endY * u)
        let right = CGPoint(x: (x + halfWidth) * u, y: endY * u)
        path.move(to: CGPoint(x: (x - halfWidth - 0.28 * abs(tick)) * u, y: (endY + 0.32 * tick) * u))
        path.addLine(to: left)
        path.addQuadCurve(to: right, control: CGPoint(x: x * u, y: (endY + 1.5 * curve) * u))
        path.addLine(to: CGPoint(x: (x + halfWidth + 0.28 * abs(tick)) * u, y: (endY + 0.32 * tick) * u))
    }
}

/// The busy cursor, a wristwatch with a beach-ball dial: two straps, a dark case, rainbow wedges spinning by `turn`
/// (in turns).
private struct HappyMacBusyCursor: View {
    let unit: CGFloat
    let diameter: CGFloat
    let turn: Double

    private static let wedges: [UInt32] = [0x37C2FF, 0x58D15B, 0xFFD23F, 0xFF8B2B, 0xFF4F70, 0xA66BFF]

    var body: some View {
        let u = unit, d = diameter
        var stops: [Gradient.Stop] = []
        for (i, color) in Self.wedges.enumerated() {
            let a = CGFloat(i) / CGFloat(Self.wedges.count), b = CGFloat(i + 1) / CGFloat(Self.wedges.count)
            stops.append(.init(color: castColor(color), location: a))
            stops.append(.init(color: castColor(color), location: b))
        }
        return ZStack {
            // Straps.
            RoundedRectangle(cornerRadius: 0.2 * u).fill(castColor(0x3B3E43))
                .frame(width: d * 0.5 * u, height: d * 1.2 * u)
            Circle().fill(castColor(0x1D1F22)).frame(width: d * u, height: d * u)
            Circle()
                .fill(AngularGradient(gradient: Gradient(stops: stops), center: .center, angle: .degrees(turn * 360)))
                .frame(width: d * 0.74 * u, height: d * 0.74 * u)
            Circle().fill(.white).frame(width: d * 0.2 * u, height: d * 0.2 * u)
        }
    }
}

/// What it's doing, on its screen: a page (read), a pencil (write), a prompt (run), a globe (web), two little Macs
/// (helpers).
private struct HappyMacToolIcon: View {
    let activity: AvatarActivity
    let unit: CGFloat
    let time: Double

    var body: some View {
        let u = unit
        let ink = castColor(0x1D1F22)
        switch activity {
        case .read:
            ZStack {
                HappyMacPage().fill(.white)
                HappyMacPage().stroke(ink, style: StrokeStyle(lineWidth: 0.42 * u, lineJoin: .round))
                VStack(alignment: .leading, spacing: 0.38 * u) {
                    ForEach([1.55, 1.55, 1.0] as [CGFloat], id: \.self) { w in
                        Capsule().fill(ink).frame(width: w * u, height: 0.5 * u)
                    }
                }
                .frame(width: 1.6 * u, alignment: .leading)
                .offset(y: 0.35 * u)
            }
            .frame(width: 2.7 * u, height: 3.3 * u)
        case .write:
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0.2 * u, y: 3.1 * u))
                    path.addCurve(to: CGPoint(x: 2.2 * u, y: 3.05 * u), control1: CGPoint(x: 0.8 * u, y: 2.4 * u), control2: CGPoint(x: 1.4 * u, y: 3.7 * u))
                }
                .stroke(ink, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                HappyMacPencil(unit: u)
                    .frame(width: 0.95 * u, height: 3.4 * u)
                    .rotationEffect(.degrees(38 + 6 * sin(time * 2 * .pi * 2.2)))
                    .offset(x: 0.5 * u, y: -0.3 * u)
            }
            .frame(width: 3.2 * u, height: 3.6 * u)
        case .run:
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous).fill(castColor(0x22262B))
                Rectangle().fill(castColor(0x5D646C)).frame(height: 0.6 * u)
                Path { path in
                    path.move(to: CGPoint(x: 0.55 * u, y: 1.25 * u))
                    path.addLine(to: CGPoint(x: 1.15 * u, y: 1.7 * u))
                    path.addLine(to: CGPoint(x: 0.55 * u, y: 2.15 * u))
                }
                .stroke(castColor(0x6BF08C), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round, lineJoin: .round))
                Capsule().fill(castColor(0x6BF08C))
                    .frame(width: 0.9 * u, height: 0.5 * u)
                    .offset(x: 0.45 * u, y: 1.95 * u)
                    .opacity(sin(time * 2 * .pi * 2) > -0.3 ? 1 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous))
            .frame(width: 3.1 * u, height: 2.7 * u)
        case .web:
            let spin = CGFloat(sin(time * 2 * .pi * 0.8))
            ZStack {
                Circle().fill(RadialGradient(colors: [castColor(0x7FD8FF), castColor(0x2486DA)], center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: 1.7 * u))
                Ellipse().stroke(.white, lineWidth: 0.5 * u).frame(width: (0.6 + 1.1 * abs(spin)) * u, height: 2.9 * u)
                Capsule().fill(.white).frame(width: 2.9 * u, height: 0.5 * u)
                Circle().strokeBorder(ink, lineWidth: 0.36 * u)
            }
            .clipShape(Circle())
            .frame(width: 3.0 * u, height: 3.0 * u)
        case .delegate:
            ZStack {
                ForEach([false, true], id: \.self) { second in
                    HappyMacMini(unit: u)
                        .frame(width: 1.6 * u, height: 2.0 * u)
                        .offset(x: (second ? 0.85 : -0.85) * u, y: (second ? 0.35 : -0.25) * u + CGFloat(sin(time * 2 * .pi * 1.6 + (second ? 1.6 : 0))) * 0.2 * u)
                }
            }
            .frame(width: 3.4 * u, height: 3.0 * u)
        case .think:
            EmptyView()
        }
    }
}

/// The screen's glass, where the figure's 16-unit frame puts it (the clip for everything shown on it).
private struct HappyMacGlass: Shape {
    /// Centre and size in grid units, and the unit.
    let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        let glass = CGRect(x: rect.minX + (x - w / 2) * u, y: rect.minY + (y - h / 2) * u, width: w * u, height: h * u)
        return Path(roundedRect: glass, cornerRadius: 0.85 * u, style: .continuous)
    }
}

/// A page with its corner folded down.
private struct HappyMacPage: Shape {
    func path(in rect: CGRect) -> Path {
        let fold = rect.width * 0.32
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        path.move(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY + fold))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        return path
    }
}

/// A yellow pencil, point down.
private struct HappyMacPencil: View {
    let unit: CGFloat

    var body: some View {
        let u = unit
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 0.25 * u).fill(castColor(0xF58FAE)).frame(height: 0.6 * u)
            Rectangle().fill(castColor(0xAEB4BB)).frame(height: 0.35 * u)
            Rectangle().fill(LinearGradient(colors: [castColor(0xFFD65A), castColor(0xF0B323)], startPoint: .leading, endPoint: .trailing))
            HappyMacPencilTip().fill(castColor(0xF2D6A8)).frame(height: 0.85 * u)
                .overlay(alignment: .bottom) { HappyMacPencilTip().fill(castColor(0x1D1F22)).frame(width: 0.4 * u, height: 0.3 * u) }
        }
        .overlay(RoundedRectangle(cornerRadius: 0.2 * u).stroke(castColor(0x1D1F22, 0.6), lineWidth: 0.2 * u).padding(.bottom, 0.85 * u))
    }
}

private struct HappyMacPencilTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A tiny compact Mac (the helpers).
private struct HappyMacMini: View {
    let unit: CGFloat

    var body: some View {
        let u = unit
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xF3ECDA), castColor(0xD5CAAE)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous).strokeBorder(castColor(0x1D1F22), lineWidth: 0.28 * u)
            RoundedRectangle(cornerRadius: 0.12 * u).fill(castColor(0x1D1F22)).frame(width: 1.15 * u, height: 0.95 * u).offset(y: 0.3 * u)
            RoundedRectangle(cornerRadius: 0.08 * u).fill(castColor(0xE9F0F2)).frame(width: 0.75 * u, height: 0.55 * u).offset(y: 0.5 * u)
            Capsule().fill(castColor(0x1D1F22)).frame(width: 0.6 * u, height: 0.26 * u).offset(x: 0.25 * u, y: 1.5 * u)
        }
    }
}

/// The "insert a disk" floppy: dark body, metal shutter, white label with a "?" (`mark` 0…1, it blinks).
private struct HappyMacFloppy: View {
    let unit: CGFloat
    let ink: Color
    let mark: Double

    var body: some View {
        let u = unit
        ZStack {
            HappyMacDisk().fill(LinearGradient(colors: [castColor(0x3E454E), castColor(0x23272C)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 0.15 * u)
                .fill(LinearGradient(colors: [castColor(0xE6EAEE), castColor(0xA6AEB6)], startPoint: .top, endPoint: .bottom))
                .frame(width: 2.3 * u, height: 1.45 * u)
                .offset(x: 0.1 * u, y: -1.45 * u)
            RoundedRectangle(cornerRadius: 0.1 * u).fill(castColor(0x2A2E33))
                .frame(width: 0.6 * u, height: 0.95 * u)
                .offset(x: 0.55 * u, y: -1.45 * u)
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous).fill(.white)
                .frame(width: 3.2 * u, height: 2.1 * u)
                .offset(y: 0.95 * u)
            Text("?")
                .font(.system(size: 2.7 * u, weight: .black, design: .rounded))
                .foregroundStyle(ink)
                .offset(y: 0.95 * u)
                .opacity(mark)
        }
    }
}

/// A 3.5" disk's outline: a square with the top-right corner cut off.
private struct HappyMacDisk: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width * 0.07, cut = rect.width * 0.16
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

extension MascotVoice {
    /// In the manner of the old system's alerts and boot screens (homages in its own words, not quotes): chimes,
    /// floppies, a few kilobytes of RAM, the busy watch, OK or Cancel, and the odd bomb.
    static let happyMac = MascotVoice(
        start: ["Bong! Welcome to Macintosh.", "Disk found. Happy face engaged.", "Extensions loading… all smiling so far.",
                "Ready. 128K of pure enthusiasm.", "Task inserted. Reading… got it!", "Warming up the CRT. Hi there!",
                "System loaded. Feeling chipper.", "New task? I'll fetch my best floppy.", "Booted from floppy. Feeling lucky.",
                "Smiling since boot. What's the job?", "Welcome back! The desktop is all yours.", "Starting up. Hold on to your mouse.",
                "Desktop drawn. Trash empty. Let's go!", "Disk in, smile on. Let's begin.", "Mouse? Check. Keyboard? Check. Go!"],
        working: ["Please wait… the watch is ticking.", "Busy. The watch cursor says so.", "Working… please don't eject the disk.",
                  "Swapping disks… one moment, please.", "Whirr, click, whirr. Perfectly normal.", "Items remaining to be copied: lots.",
                  "No fan, no fuss. Just working.", "Memory is tight, but we're managing.", "The beach ball spins politely.",
                  "Processing in glorious black and white.", "Don't mind the grinding. It's the disk.", "Humming along at a cool 8 MHz.",
                  "Rebuilding the desktop. Please wait…", "Working. Please don't jiggle the mouse.", "Nearly there, says the progress bar.",
                  "Insert disk 2… no, wait. Carry on."],
        byActivity: [
            .read: ["Reading the disk… click, click.", "Double-click! Opening it up…", "Browsing folders, one window at a time.",
                    "Reading. I'll remember it until restart.", "Get Info… lots of info, actually.", "Loading it into all 128K of me."],
            .write: ["Saving changes… don't switch me off.", "Writing to disk. Very carefully.", "Editing like it's the very first day.",
                     "Cut, copy, paste. The classics.", "Saving… saving… saved. I think.", "Making changes. One undo, use it wisely."],
            .run: ["Launching… the icon zooms open!", "Running it. Stand clear of the bomb.", "Executing. Everybody hold very still.",
                   "Running a command. Wish me luck.", "It's alive! Well, it's running.", "Command-period stops it. Don't, though."],
            .web: ["Dialling out… beep, boop, screech…", "Asking the network. How modern!", "Fetching pages, one bitmap at a time.",
                   "Surfing at 2400 baud. Hold on.", "Out on the information superhighway.", "Downloading… about a fortnight left."],
            .delegate: ["Calling the other Macs on the network.", "Sending work down the wire. Teamwork!", "My little Mac friends are on it.",
                        "A row of Macs, all smiling. Bliss.", "AppleTalk zone meeting in progress.", "Delegating. One floppy each."],
            .think: ["Hmm. Let me consult my ROM.", "Computing. The watch hand goes round.", "Let me ponder that in 1-bit.",
                     "Thinking very hard. Pixels clenched.", "One moment. Rearranging my thoughts.", "Allocating a few K for a big idea."],
        ],
        done: ["Done! Happy face restored.", "Task complete. Bong!", "Finished. It is now safe to relax.", "All done. The desktop is tidy.",
               "Done! Shall I clean up the windows?", "Done! Smoother than a fresh floppy.", "Complete. No bombs were dropped.",
               "Finished! Shall I eject the disk?", "Copied 1 of 1 items. Done!", "Done in record time. For 1984.",
               "Ta-da! Fresh out of the disk drive.", "Done! Still warm from the ImageWriter.", "Finished. Everything's in its folder.",
               "Done. Have a nice day, and save often!"],
        doneFailed: ["Sorry, a test error occurred. ID = 02.", "An error of type 'red tests' occurred.", "The build has unexpectedly quit.",
                     "Red tests. I've gone a bit Sad Mac.", "Restart? Resume? The tests say neither.", "Something crashed. Not me, I hope.",
                     "The disk is fine. The tests are not.", "Done… to the chimes of death.", "It runs! Then it bombs. Not ideal.",
                     "Finished, if you ignore the red bits."],
        doneBlocked: ["Access denied. That folder is locked.", "Nope. The disk is write-protected.",
                      "Not enough access privileges. Sigh.", "That item is locked. Can't change it.", "The rules said no. I said OK.",
                      "Blocked! Someone slid the lock tab.", "Stopped. The only button was OK.", "Read-only, it said. So I only read."],
        approval: ["Please insert your OK to continue.", "Are you sure? OK or Cancel?", "Alert! Your input is required.",
                   "Your permission, please. One click.", "I need you. The ? disk is blinking.", "Please confirm. I won't do it alone.",
                   "This alert has two buttons. Pick one.", "A dialog box, just for you. Click!", "Shall I? The OK button is right there.",
                   "Modal dialog. Everything waits on you."],
        reminder: ["The question mark is still blinking.", "Reminder: a dialog is waiting for you.", "Hello? OK or Cancel, either is fine.",
                   "Still here. Still asking. Still smiling.", "Please respond. The dialog misses you.", "Your OK is overdue. No pressure.",
                   "Waiting patiently, like an empty drive.", "Still waiting. The dialog is modal.", "Beep. (That was the alert sound.)",
                   "The pointer is tapping its foot."],
        poked: ["Click! You found me.", "Hi there. Double-click for more.", "Oh! A click. How delightful.", "That tickles my mouse.",
                "Selected! I've gone all inverted.", "Smile! You're on the desktop.", "Yes? I'm all screen and ears.",
                "Hello! Drag me to the Trash? No?", "Click registered. Smile dispensed.", "Hi! I'd wave, but I'm a box.",
                "Bong! (That's my chime.)", "Hello! 72 dots per inch of joy."],
        annoyed: ["Please stop. My mouse is getting dizzy.", "Careful. That mouse has one button.", "Clicking faster won't speed me up.",
                  "This is not a double-click contest.", "Out of memory for more clicks.", "Warning: click buffer full.",
                  "My little screen can't take much more.", "Gently, please. I'm from 1984.", "Stop that, or I'll show the bomb."],
        limit: [
            .warning: ["Memory is running low.", "The disk is almost full. Pace yourself.", "Warning: resources running short.",
                       "Low on space. Close a few windows?", "Running low. Time to save your work?", "The Trash is bulging. Just saying.",
                       "This 5-hour floppy is filling up."],
            .critical: ["Almost out of memory. Save now!", "The disk is nearly full. Very nearly.", "Last few bytes. Choose wisely.",
                        "Danger zone. Save everything you love.", "Running on fumes and one floppy.", "Bomb risk: high. Tread lightly.",
                        "Not enough memory. Quit something?"],
        ],
        meltdown: ["Sorry, a bomb went off. Please restart.", "*bomb box* Well. That's a bomb.", "Fatal error: too many clicks.",
                   "System crashed. Blame the mouse.", "Error ID 10: click overload.", "The system has stopped. So have I.",
                   "*crackle* …I think I need a reboot.", "Resume? Ha. That button never worked.", "Ka-boom. Somebody find the reset switch.",
                   "Bus error. You were the bus."],
        sulk: ["Screen dimmed. Try again later.", "This Mac is not talking to you.", "Feature not available. For you.",
               "Hmph. Rebuilding my feelings…", "Do not disturb. Defragmenting.", "Screen saver on. You're not invited.", "Cancel. Cancel. Cancel.",
               "Not responding. On purpose.", "Click ignored. Try never.", "Brightness down. Just for you."]
    )
}

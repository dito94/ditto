import SwiftUI

// Quiver: drawing and voice. An original character, made for this app: a timid whippet who does the job anyway.

// MARK: - Figure

/// A skinny slate-blue whippet sitting in a mustard turtleneck a few sizes too big, a coral patch on it, always shivering
/// a little. While he works he nibbles a paw (thinking), reads a bedtime story, knits (writing), presses a big red button
/// without daring to look (commands), keeps an eye on a spider with a globe for a body (the web), and has two puppies in
/// little jumpers along (sub-agents). Ears shoot up and teeth chatter when he needs you; ears out, tongue out and tail
/// wagging when it's done. His signature: the collar goes up to his eyes and he peeks over it. A bad finish pulls it right
/// over his head; in a meltdown he sinks into the jumper altogether, until only a heap of wool and two ear tips are left.
struct QuiverFigure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit
        let r = QuiverRig(s)
        ZStack(alignment: .topLeading) {
            if r.web > 0.01 { QuiverSpider(u: u, y: r.spiderY).opacity(r.web) }
            ZStack(alignment: .topLeading) {
                // Down he goes: legs and tail are drawn in under the wool rather than fading.
                if r.down < 1 {
                    ZStack(alignment: .topLeading) {
                        QuiverTail(u: u, angle: r.tail)
                        QuiverHaunches(u: u)
                    }
                    .scaleEffect(1 - r.down, anchor: UnitPoint(x: 0.5, y: 13.2 / 16))
                }
                QuiverCollar.Back(u: u, r: r)
                QuiverHead(u: u, r: r).mask(Rectangle().grid(8, 4.7, 24, 17, u)) // nothing of him under the hem
                QuiverJumper(u: u, r: r)
                QuiverCollar(u: u, r: r)
                if r.book > 0.01 { QuiverBook(u: u).opacity(r.book) }
                if r.button > 0.01 { QuiverButton(u: u, press: r.press).opacity(r.button) }
                if r.down < 1 {
                    ZStack(alignment: .topLeading) {
                        QuiverArm(u: u, shoulder: CGPoint(x: 6.35, y: 10.5 + r.sink), hand: r.leftHand)
                        QuiverArm(u: u, shoulder: CGPoint(x: 9.65, y: 10.5 + r.sink), hand: r.rightHand)
                    }
                    .scaleEffect(1 - r.down, anchor: UnitPoint(x: 0.5, y: 13.2 / 16))
                }
                if r.knit > 0.01 { QuiverKnitting(u: u, click: r.click).opacity(r.knit) }
                if r.sweat > 0.01 { QuiverDrop().fill(castColor(0x8FDCFF)).grid(11.9 + r.headX, 2.9 + r.headY, 1.0, 1.45, u).opacity(r.sweat) }
            }
            .offset(x: r.shiver * u)
            if r.pups > 0.01 {
                ZStack(alignment: .topLeading) {
                    QuiverPup(u: u, x: 2.5, hop: r.pupHops.0, wool: 0x4FB8A8)
                    QuiverPup(u: u, x: 13.5, hop: r.pupHops.1, wool: 0xEE7F68)
                }
                .opacity(r.pups)
            }
        }
    }
}

/// Everything the drawing needs, worked out from the pose once per frame.
private struct QuiverRig {
    /// How far up the collar is: 0 round his neck, ~0.45 up to his eyes, 1 over his head.
    var hide: CGFloat = 0
    /// Sunk into the jumper (meltdown), 0…1; `down`: legs, tail and haunches gone in with him.
    var heap: CGFloat = 0
    var down: CGFloat = 0
    var sink: CGFloat = 0
    var headX: CGFloat = 0
    var headY: CGFloat = 0
    /// The face's shift on the head: a turn towards what he looks at.
    var face = CGSize.zero
    /// Ears, degrees outwards from straight up.
    var earLeft: Double = 66
    var earRight: Double = 66
    var eyeOpen: CGFloat = 1
    var wide: CGFloat = 0
    var joy: CGFloat = 0
    var closed = false
    /// Inner ends of the brows raised (degrees): his resting state is mild concern.
    var brow: Double = 16
    var chatter: CGFloat = 0
    var teethShift: CGFloat = 0
    var tail: Double = 0
    var shiver: CGFloat = 0
    var sweat: Double = 0
    var leftHand = CGPoint(x: 6.5, y: 13.85)
    var rightHand = CGPoint(x: 9.5, y: 13.85)

    var book: Double = 0
    var knit: Double = 0
    var click: CGFloat = 0
    var button: Double = 0
    var press: CGFloat = 0
    var web: Double = 0
    var spiderY: CGFloat = 5
    var pups: Double = 0
    var pupHops: (CGFloat, CGFloat) = (0, 0)

    init(_ s: MascotScene) {
        let p = s.pose
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        let t = live ? s.time : 0
        func wave(_ hz: Double, _ phase: Double = 0) -> CGFloat { CGFloat(sin((t * hz + phase) * 2 * .pi)) }

        let asleep = castClamp((p.sleepy - 0.6) / 0.4)
        let worried = castClamp(1 - abs(p.sleepy - 0.45) / 0.12) * castClamp(p.look.height / 0.45) * (1 - asleep)
        let sulk = castClamp((-p.look.width - 0.45) / 0.3) * castClamp(p.sleepy / 0.2) * castClamp((0.42 - p.sleepy) / 0.08)
            * (1 - p.alert) * (1 - p.happy)
        let alert = castClamp(p.alert), happy = castClamp(p.happy), special = castClamp(p.special)
        let facepalm = castClamp(p.facepalm), collapse = castClamp(p.collapse)
        // The tool is put away while he hides, sulks or needs you.
        let busy = s.working ? (1 - alert) * (1 - facepalm) * (1 - sulk) * (1 - castClamp(collapse * 6)) : 0

        joy = castClamp((happy - 0.5) * 2)
        wide = max(alert, 0.7 * special)
        eyeOpen = p.eyeOpen * (1 - 0.5 * worried)
        closed = asleep > 0.5
        brow = 16 + 10 * Double(alert) + 12 * Double(worried) - 12 * Double(happy) - 34 * Double(sulk)
        chatter = alert * (1 - special)
        teethShift = s.attention ? 0.1 * wave(5) : 0
        sweat = Double(max(alert, 0.9 * worried) * (1 - facepalm) * (1 - special) * (1 - castClamp(collapse * 4)))

        hide = max(0.45 * special, facepalm, 0.2 * asleep, 0.3 * sulk, castClamp(collapse * 1.6))
        heap = collapse
        down = castClamp((collapse - 0.12) / 0.3)
        sink = 2.2 * collapse

        var look = p.look
        var left = 66.0 - 50 * Double(alert) - 14 * Double(happy) + 50 * Double(max(asleep, worried)) + 34 * Double(sulk)
        var right = left
        var tail = 8 + 24 * Double(happy) + 14 * Double(alert) - 26 * Double(max(asleep, worried, sulk))
        if joy > 0.01 { tail += 20 * Double(wave(3.2)) }
        if s.walking { tail += 9 * Double(wave(2.4)) }

        if busy > 0, let activity = s.activity {
            func reach(_ hand: inout CGPoint, _ x: CGFloat, _ y: CGFloat) {
                hand = CGPoint(x: hand.x + (x - hand.x) * busy, y: hand.y + (y - hand.y) * busy)
            }
            switch activity {
            case .think:
                // Nibbling a paw, one ear up.
                reach(&rightHand, 9.55, 8.35 + 0.12 * wave(3))
                left -= 34 * Double(busy)
            case .read:
                book = Double(busy)
                reach(&leftHand, 5.15, 11.9)
                reach(&rightHand, 10.85, 11.9)
                look = CGSize(width: 0.45 * wave(0.7), height: 0.7)
            case .write:
                knit = Double(busy)
                click = wave(2.6)
                reach(&leftHand, 5.4, 12.1 + 0.25 * click)
                reach(&rightHand, 10.6, 12.1 - 0.25 * click)
                look = CGSize(width: 0, height: 0.6)
            case .run:
                // A paw on the button, his face the other way, one eye barely open.
                button = Double(busy)
                press = max(0, wave(1.3))
                reach(&rightHand, 13.0, 10.75 + 0.45 * press)
                look = CGSize(width: -0.7, height: 0.1)
                eyeOpen = min(eyeOpen, 0.45)
                brow += 8
                right += 26 * Double(busy)
            case .web:
                web = Double(busy)
                spiderY = 4.9 + 1.0 * wave(0.6)
                look = CGSize(width: 0.8, height: (spiderY - 5) * 0.4)
                wide = max(wide, 0.55 * busy)
                right -= 40 * Double(busy)
                reach(&leftHand, 6.9, 8.75)
            case .delegate:
                pups = Double(busy)
                pupHops = (0.55 * abs(wave(1.3)), 0.55 * abs(wave(1.3, 0.25)))
                look = CGSize(width: wave(0.5) >= 0 ? 0.6 : -0.6, height: 0.55)
            }
        }
        if alert > 0.01 {
            // A timid paw up: excuse me?
            rightHand.x += (11.9 - rightHand.x) * alert
            rightHand.y += (9.3 + 0.35 * wave(2.2) - rightHand.y) * alert
        }
        if s.walking {
            leftHand.y -= 0.8 * max(0, wave(2.4))
            rightHand.y -= 0.8 * max(0, -wave(2.4))
        }

        // In the collar, whatever his ears were doing, they stick out of the top.
        let tucked = Double(castClamp((hide - 0.4) * 2.5))
        earLeft = left + (24 - left) * tucked
        earRight = right + (24 - right) * tucked
        self.tail = tail

        face = CGSize(width: castClamp(look.width, -1, 1) * 0.75, height: castClamp(look.height, -1, 1) * 0.45)
        headX = castClamp(look.width, -1, 1) * 0.3
        headY = -0.55 * alert - 0.25 * happy + 1.25 * asleep + 0.45 * worried + 0.3 * hide + 6.7 * collapse
        let shake = max(s.attention ? 0.2 : 0, 0.16 * special, s.working ? 0.1 * busy : 0, s.walking ? 0.06 : 0)
        shiver = shake * wave(6.5)
    }

    /// The top of the collar (the middle of its rolled rim).
    var rim: CGFloat {
        let up = 8.25 + (2.95 - 8.25) * hide
        return up + (10.5 - up) * heap
    }
    var rimHalf: CGFloat { 2.3 + 0.85 * hide }
}

private enum QuiverInk {
    static let coat = LinearGradient(colors: [castColor(0xA3B8D3), castColor(0x7890B2), castColor(0x5A7196)], startPoint: .top, endPoint: .bottom)
    static let coatFlat = castColor(0x7E95B6)
    static let coatDark = castColor(0x566C90)
    static let cream = castColor(0xF7ECD9)
    static let ink = castColor(0x231C2E)
    static let wool = LinearGradient(colors: [castColor(0xF8CD5E), castColor(0xE3A833), castColor(0xB87D20)], startPoint: .top, endPoint: .bottom)
    static let woolLight = castColor(0xFBDB83)
    static let woolDark = castColor(0xA86F1B)
    static let woolDeep = castColor(0x6B4310)
    static let coral = castColor(0xEE7F68)
}

/// A whip of a tail, curling up beside him; `angle` lifts it (degrees).
private struct QuiverTail: View {
    let u: CGFloat
    let angle: Double

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 10.6 * u, y: 13.7 * u))
            path.addCurve(to: CGPoint(x: 14.1 * u, y: 10.9 * u), control1: CGPoint(x: 13.0 * u, y: 14.4 * u), control2: CGPoint(x: 14.3 * u, y: 13.2 * u))
        }
        .stroke(QuiverInk.coatFlat, style: StrokeStyle(lineWidth: 0.75 * u, lineCap: .round))
        .rotationEffect(.degrees(-angle), anchor: UnitPoint(x: 10.6 / 16, y: 13.7 / 16))
    }
}

/// The back legs, folded either side of him.
private struct QuiverHaunches: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                Ellipse().fill(QuiverInk.coat).grid(8 + side * 3.15, 12.9, 2.5, 2.9, u)
                Capsule().fill(QuiverInk.cream).grid(8 + side * 3.75, 14.1, 2.0, 0.85, u)
            }
        }
    }
}

/// The jumper: narrow at the neck, wide and saggy at the hem, a ribbed band and a coral patch; a heap once he's in it.
private struct QuiverJumper: View {
    let u: CGFloat
    let r: QuiverRig

    var body: some View {
        let shape = QuiverJumperShape(top: 8.6 + 2.6 * r.heap, halfTop: 2.2 + 0.7 * r.heap, halfHem: 3.35 + 1.35 * r.heap, hem: 13.6 + 0.8 * r.heap)
        ZStack(alignment: .topLeading) {
            shape.fill(QuiverInk.wool)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(QuiverInk.woolDark.opacity(0.55)).grid(8, 13.35 + 0.8 * r.heap, 11, 1.1, u)
                ForEach(0..<9, id: \.self) { i in
                    Capsule().fill(QuiverInk.woolLight.opacity(0.6)).grid(3.6 + CGFloat(i) * 1.1, 13.35 + 0.8 * r.heap, 0.42, 0.95, u)
                }
                RoundedRectangle(cornerRadius: 0.3 * u).fill(QuiverInk.coral)
                    .overlay(RoundedRectangle(cornerRadius: 0.3 * u).strokeBorder(QuiverInk.cream, style: StrokeStyle(lineWidth: 0.24 * u, dash: [0.35 * u, 0.3 * u])))
                    .rotationEffect(.degrees(-9)).grid(8.1, 11.9 + 0.9 * r.heap, 1.7, 1.6, u)
            }
            .mask(shape)
        }
    }
}

private struct QuiverJumperShape: Shape {
    let top: CGFloat, halfTop: CGFloat, halfHem: CGFloat, hem: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        var p = Path()
        p.move(to: pt(8 - halfTop, top))
        p.addLine(to: pt(8 + halfTop, top))
        p.addCurve(to: pt(8 + halfHem, hem - 0.6), control1: pt(8 + halfTop + 0.9, top + 0.8), control2: pt(8 + halfHem + 0.1, hem - 2.4))
        p.addQuadCurve(to: pt(8 + halfHem - 0.7, hem), control: pt(8 + halfHem, hem))
        p.addLine(to: pt(8 - halfHem + 0.7, hem))
        p.addQuadCurve(to: pt(8 - halfHem, hem - 0.6), control: pt(8 - halfHem, hem))
        p.addCurve(to: pt(8 - halfTop, top), control1: pt(8 - halfHem - 0.1, hem - 2.4), control2: pt(8 - halfTop - 0.9, top + 0.8))
        p.closeSubpath()
        return p
    }
}

/// The turtleneck, in front of his head: a ribbed tube with a rolled rim, as high as he has pulled it.
private struct QuiverCollar: View {
    let u: CGFloat
    let r: QuiverRig

    /// The inside of the collar, behind his head.
    struct Back: View {
        let u: CGFloat
        let r: QuiverRig

        var body: some View {
            Ellipse().fill(QuiverInk.woolDeep).grid(8, r.rim - 0.25, 2 * r.rimHalf + 0.3, 1.5, u)
        }
    }

    var body: some View {
        let foot = 9.5 + 2.3 * r.heap
        let height = max(foot - r.rim, 0.4)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.8 * u, style: .continuous).fill(QuiverInk.wool)
                .grid(8, r.rim + height / 2, 2 * r.rimHalf, height + 0.4, u)
            // Ribs, only once there's a stretch of tube to show them on.
            if height > 1.6 {
                ForEach(-2...2, id: \.self) { i in
                    Capsule().fill(QuiverInk.woolDark.opacity(0.5))
                        .grid(8 + CGFloat(i) * r.rimHalf * 0.4, r.rim + height / 2 + 0.35, 0.4, height - 0.9, u)
                }
            }
            Capsule().fill(LinearGradient(colors: [castColor(0xFDE39A), castColor(0xEDB642), castColor(0xBE8323)], startPoint: .top, endPoint: .bottom))
                .grid(8, r.rim, 2 * r.rimHalf + 0.7, 1.35, u)
        }
    }
}

/// His head from the front: ears, a narrow wedge of a face with a cream blaze, big eyes, a dark nose.
private struct QuiverHead: View {
    let u: CGFloat
    let r: QuiverRig

    var body: some View {
        ZStack(alignment: .topLeading) {
            QuiverEar(u: u, side: -1, angle: r.earLeft)
            QuiverEar(u: u, side: 1, angle: r.earRight)
            QuiverSkull().fill(QuiverInk.coat)
            face.offset(x: r.face.width * u, y: r.face.height * u).mask(QuiverSkull())
        }
        .offset(x: r.headX * u, y: r.headY * u)
    }

    private var face: some View {
        ZStack(alignment: .topLeading) {
            // The blaze, widening into a cream muzzle.
            Capsule().fill(QuiverInk.cream).grid(8, 4.2, 0.75, 4.4, u)
            Ellipse().fill(QuiverInk.cream).grid(8, 7.2, 2.9, 2.5, u)
            QuiverEye(u: u, r: r, side: -1)
            QuiverEye(u: u, r: r, side: 1)
            Ellipse().fill(QuiverInk.ink).grid(8, 6.4, 1.4, 1.0, u)
            Ellipse().fill(.white.opacity(0.65)).grid(7.75, 6.2, 0.45, 0.28, u)
            mouth
        }
    }

    @ViewBuilder private var mouth: some View {
        if r.joy > 0.5 {
            Capsule().fill(castColor(0x5A2233)).grid(8, 7.4, 1.5, 0.95, u)
            Capsule().fill(castColor(0xF58A98)).grid(8, 7.7, 0.95, 0.85, u)
        } else if r.chatter > 0.5 {
            RoundedRectangle(cornerRadius: 0.3 * u).fill(QuiverInk.ink).grid(8, 7.45, 1.95, 0.95, u)
            Rectangle().fill(.white).grid(8 + r.teethShift, 7.24, 1.4, 0.3, u)
            Rectangle().fill(.white).grid(8 - r.teethShift, 7.66, 1.4, 0.3, u)
        } else {
            QuiverWobble().stroke(QuiverInk.ink, style: StrokeStyle(lineWidth: 0.4 * u, lineCap: .round, lineJoin: .round))
                .grid(8, 7.35, 1.6, 0.6, u)
        }
    }
}

private struct QuiverSkull: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        var p = Path()
        p.move(to: pt(8, 2.1))
        p.addCurve(to: pt(10.85, 4.6), control1: pt(9.9, 2.1), control2: pt(10.85, 3.1))
        p.addCurve(to: pt(9.5, 7.3), control1: pt(10.85, 5.9), control2: pt(9.75, 6.3))
        p.addCurve(to: pt(6.5, 7.3), control1: pt(9.2, 8.75), control2: pt(6.8, 8.75))
        p.addCurve(to: pt(5.15, 4.6), control1: pt(6.25, 6.3), control2: pt(5.15, 5.9))
        p.addCurve(to: pt(8, 2.1), control1: pt(5.15, 3.1), control2: pt(6.1, 2.1))
        p.closeSubpath()
        return p
    }
}

/// One thin ear, `angle` degrees outwards from straight up.
private struct QuiverEar: View {
    let u: CGFloat
    let side: CGFloat
    let angle: Double

    var body: some View {
        let root = CGPoint(x: 8 + side * 1.85, y: 3.35)
        ZStack(alignment: .topLeading) {
            QuiverLeaf().fill(QuiverInk.coatDark).grid(root.x, root.y - 1.45, 1.75, 2.9, u)
            QuiverLeaf().fill(castColor(0xE3A3A8)).grid(root.x, root.y - 1.25, 0.85, 1.9, u)
        }
        .rotationEffect(.degrees(Double(side) * angle), anchor: UnitPoint(x: root.x / 16, y: root.y / 16))
    }
}

private struct QuiverLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.maxX + rect.width * 0.15, y: rect.minY + rect.height * 0.4),
                   control2: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.maxY),
                   control2: CGPoint(x: rect.minX - rect.width * 0.15, y: rect.minY + rect.height * 0.4))
        p.closeSubpath()
        return p
    }
}

private struct QuiverEye: View {
    let u: CGFloat
    let r: QuiverRig
    let side: CGFloat

    var body: some View {
        let x = 8 + side * 1.4, y: CGFloat = 4.65
        let line = StrokeStyle(lineWidth: 0.5 * u, lineCap: .round)
        ZStack(alignment: .topLeading) {
            if r.closed {
                QuiverArc(up: false).stroke(QuiverInk.ink, style: line).grid(x, y + 0.2, 1.3, 0.55, u)
            } else if r.joy > 0.5 {
                QuiverArc(up: true).stroke(QuiverInk.ink, style: line).grid(x, y, 1.35, 0.8, u)
            } else {
                let height = (1.95 + 0.45 * r.wide) * max(r.eyeOpen, 0.12)
                let pupil = 1.05 - 0.35 * r.wide
                Ellipse().fill(.white).grid(x, y, 1.65 + 0.25 * r.wide, height, u)
                Ellipse().fill(QuiverInk.ink)
                    .grid(x + r.face.width * 0.35, y + r.face.height * 0.4, pupil, min(pupil * 1.15, height), u)
                if r.eyeOpen > 0.5 {
                    Circle().fill(.white).grid(x + r.face.width * 0.35 - 0.2, y + r.face.height * 0.4 - 0.25, 0.36, 0.36, u)
                }
                Capsule().fill(castColor(0x33425E)).rotationEffect(.degrees(Double(side) * r.brow))
                    .grid(x, y - 1.4 - 0.3 * r.wide, 1.35, 0.42, u)
            }
        }
    }
}

private struct QuiverArc: Shape {
    let up: Bool

    func path(in rect: CGRect) -> Path {
        let ends = up ? rect.maxY : rect.minY, middle = up ? rect.minY - rect.height : rect.maxY + rect.height
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: ends))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: ends), control: CGPoint(x: rect.midX, y: middle))
        return p
    }
}

/// A mouth that can't decide: a small wave.
private struct QuiverWobble: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // Two shallow swells: smooth, so it never reads as fangs.
        let w = rect.width / 2, mid = rect.midY, swing = rect.height
        p.move(to: CGPoint(x: rect.minX, y: mid))
        p.addQuadCurve(to: CGPoint(x: rect.midX, y: mid), control: CGPoint(x: rect.minX + w / 2, y: mid - swing))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: mid), control: CGPoint(x: rect.midX + w / 2, y: mid + swing))
        return p
    }
}

private struct QuiverDrop: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.maxX, y: rect.midY), control2: CGPoint(x: rect.maxX + rect.width * 0.1, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX - rect.width * 0.1, y: rect.maxY), control2: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

/// A front leg in its sleeve, from the shoulder to wherever the paw is.
private struct QuiverArm: View {
    let u: CGFloat
    let shoulder: CGPoint
    let hand: CGPoint

    var body: some View {
        let cuff = CGPoint(x: shoulder.x + (hand.x - shoulder.x) * 0.55, y: shoulder.y + (hand.y - shoulder.y) * 0.55)
        ZStack(alignment: .topLeading) {
            line(shoulder, hand).stroke(QuiverInk.coatFlat, style: StrokeStyle(lineWidth: 1.15 * u, lineCap: .round))
            Ellipse().fill(QuiverInk.cream).grid(hand.x, hand.y, 1.6, 1.2, u)
            line(shoulder, cuff).stroke(QuiverInk.woolDark, style: StrokeStyle(lineWidth: 2.0 * u, lineCap: .round))
            line(shoulder, cuff).stroke(castColor(0xEDB642), style: StrokeStyle(lineWidth: 1.5 * u, lineCap: .round))
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { path in
            path.move(to: CGPoint(x: a.x * u, y: a.y * u))
            path.addLine(to: CGPoint(x: b.x * u, y: b.y * u))
        }
    }
}

// MARK: - Props

/// Reading: a bedtime story, its cover to us (a moon on plum).
private struct QuiverBook: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.3 * u).fill(QuiverInk.cream).grid(8, 11.35, 5.3, 3.5, u)
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xA9527A), castColor(0x6E2D50)], startPoint: .top, endPoint: .bottom))
                .grid(8, 11.65, 5.8, 3.5, u)
            Rectangle().fill(castColor(0x561F3D)).grid(5.8, 11.65, 0.45, 3.5, u)
            Circle().fill(castColor(0xFFE6A0)).grid(8.5, 11.6, 1.9, 1.9, u)
            Circle().fill(castColor(0x8B3F65)).grid(9.05, 11.3, 1.55, 1.55, u)
        }
    }
}

/// Writing: two needles, a coral scarf growing off them, the ball of wool on the floor.
private struct QuiverKnitting: View {
    let u: CGFloat
    let click: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 9.0 * u, y: 12.0 * u))
                path.addCurve(to: CGPoint(x: 13.2 * u, y: 13.4 * u), control1: CGPoint(x: 11.4 * u, y: 15.0 * u), control2: CGPoint(x: 11.8 * u, y: 12.4 * u))
            }
            .stroke(QuiverInk.coral, style: StrokeStyle(lineWidth: 0.42 * u, lineCap: .round))
            Circle().fill(RadialGradient(colors: [castColor(0xFFAA94), castColor(0xD85F4B)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.2 * u))
                .grid(13.6, 13.4, 2.1, 2.1, u)
            ForEach([-0.4, 0.4] as [CGFloat], id: \.self) { k in
                Capsule().fill(castColor(0xB84737)).rotationEffect(.degrees(38)).grid(13.6 + k, 13.4 + k * 0.4, 0.3, 1.5, u)
            }
            RoundedRectangle(cornerRadius: 0.3 * u).fill(QuiverInk.coral).grid(8, 12.6, 2.9, 2.7, u)
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(castColor(0xFFC3B2)).grid(8, 11.85 + CGFloat(i) * 0.8, 2.3, 0.36, u)
            }
            needle(from: CGPoint(x: 5.7, y: 12.0 + 0.25 * click), to: CGPoint(x: 10.3, y: 9.6 - 0.35 * click))
            needle(from: CGPoint(x: 10.3, y: 12.0 - 0.25 * click), to: CGPoint(x: 5.7, y: 9.6 + 0.35 * click))
        }
    }

    private func needle(from a: CGPoint, to b: CGPoint) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: a.x * u, y: a.y * u))
                path.addLine(to: CGPoint(x: b.x * u, y: b.y * u))
            }
            .stroke(QuiverInk.cream, style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
            Circle().fill(castColor(0x4FB8A8)).grid(b.x, b.y, 0.95, 0.95, u)
        }
    }
}

/// Running commands: a big red button on its box, `press` 0…1.
private struct QuiverButton: View {
    let u: CGFloat
    let press: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            SoftEllipse(color: castColor(0xFF4A3A), opacity: 0.7 * Double(press)).grid(13.2, 12.4, 5.2, 3.8, u)
            Capsule().fill(LinearGradient(colors: [castColor(0xFF7A66), castColor(0xC4231B)], startPoint: .top, endPoint: .bottom))
                .grid(13.2, 12.4 + 0.45 * press, 2.7, 2.2, u)
            RoundedRectangle(cornerRadius: 0.35 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0xDCE1E8), castColor(0x87909D)], startPoint: .top, endPoint: .bottom))
                .grid(13.2, 13.85, 3.6, 1.3, u)
            Rectangle().fill(castColor(0xF2C230)).grid(13.2, 13.95, 3.6, 0.45, u)
        }
    }
}

/// The web: a small, friendly spider on its thread, a globe for a body. He isn't sure about it.
private struct QuiverSpider: View {
    let u: CGFloat
    let y: CGFloat

    var body: some View {
        let x: CGFloat = 13.9
        ZStack(alignment: .topLeading) {
            Rectangle().fill(castColor(0xD5DCE6, 0.8)).grid(x, y / 2, 0.28, y, u)
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                ForEach(0..<3, id: \.self) { i in
                    let k = CGFloat(i) - 1
                    Path { path in
                        path.move(to: CGPoint(x: x * u, y: (y + 0.35 * k) * u))
                        path.addQuadCurve(to: CGPoint(x: (x + side * 1.9) * u, y: (y + 0.9 * k + 0.75) * u),
                                          control: CGPoint(x: (x + side * 1.5) * u, y: (y + 0.8 * k - 0.6) * u))
                    }
                    .stroke(castColor(0x9FB2C9), style: StrokeStyle(lineWidth: 0.36 * u, lineCap: .round))
                }
            }
            Circle().fill(RadialGradient(colors: [castColor(0x8FD8FF), castColor(0x2F86D8)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.3 * u))
                .grid(x, y, 2.1, 2.1, u)
            Ellipse().fill(castColor(0x5CCB7A)).grid(x - 0.45, y - 0.5, 0.95, 0.6, u)
            Ellipse().fill(castColor(0x5CCB7A)).grid(x + 0.5, y + 0.6, 0.8, 0.45, u)
            ForEach([-0.4, 0.4] as [CGFloat], id: \.self) { side in
                Circle().fill(.white).grid(x + side, y + 0.1, 0.72, 0.72, u)
                Circle().fill(QuiverInk.ink).grid(x + side - 0.1, y + 0.15, 0.36, 0.36, u)
            }
        }
    }
}

/// Sub-agents: a puppy in a jumper of its own.
private struct QuiverPup: View {
    let u: CGFloat
    let x: CGFloat
    let hop: CGFloat
    let wool: UInt32

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                QuiverLeaf().fill(QuiverInk.coatDark).rotationEffect(.degrees(Double(side) * 42), anchor: .bottom)
                    .grid(x + side * 0.75, 10.35, 0.95, 1.5, u)
            }
            Ellipse().fill(QuiverInk.coat).grid(x, 11.55, 2.4, 2.3, u)
            Ellipse().fill(QuiverInk.cream).grid(x, 12.1, 1.1, 1.1, u)
            ForEach([-0.6, 0.6] as [CGFloat], id: \.self) { side in
                Circle().fill(QuiverInk.ink).grid(x + side, 11.3, 0.55, 0.6, u)
            }
            Ellipse().fill(QuiverInk.ink).grid(x, 11.8, 0.6, 0.42, u)
            RoundedRectangle(cornerRadius: 0.75 * u, style: .continuous).fill(castColor(wool)).grid(x, 13.6, 2.7, 1.9, u)
            Capsule().fill(castColor(wool)).brightness(0.12).grid(x, 12.75, 2.3, 0.75, u)
        }
        .offset(y: -hop * u)
    }
}

// MARK: - Voice

extension MascotVoice {
    /// Frightened of nearly everything and at his post regardless: small brave steps, big sighs of relief, a jumper to
    /// hide in, a deep mistrust of doorbells, vacuum cleaners and thunder.
    static let quiver = MascotVoice(
        start: ["O-okay. Deep breath. Going in.", "I'm s-scared, but I'm starting.", "Collar up. Paws steady. Go.",
                "Is it dark in there? I'll look.", "New task! Eek. I mean: yay.", "If I'm not back by dinner… wait.",
                "Brave face on. Is it on?", "I'll go first. Why did I say that?", "One paw at a time.",
                "My knees are knocking. That's normal.", "Right behind you! Oh. I'm in front."],
        working: ["Still here. Still shaking.", "It's fine. It's fine. It's fine.", "What was that noise? …Me.",
                  "Doing it scared. Doing it anyway.", "So far nothing has bitten me.", "Tiptoeing along…",
                  "Shivering keeps me warm.", "I peeked. It wasn't so bad.", "Almost brave. Give me a minute.",
                  "Please nobody ring the doorbell.", "Humming so it's less spooky.", "Halfway! I think! Don't look down!",
                  "This jumper has seen things."],
        byActivity: [
            .read: ["Reading with one eye shut.", "Is this a scary file?", "Turning the page… slowly…",
                    "Oh no, a cliffhanger.", "Who leaves a function in the dark?", "Skipping to the end. It's okay!"],
            .write: ["Knit one, purl two, fix three.", "Mending the hole in this code.", "Knitting calms me down.",
                     "Careful stitches only.", "Dropped a semicolon. Picked it up.", "It'll be cosy when it's done."],
            .run: ["Pressing it! I can't look!", "Tell me when it's over.", "Is it supposed to hum like that?",
                   "Big red button. Small brave dog.", "Three… two… oh, I pressed it.", "If it beeps, I'm leaving."],
            .web: ["There's a spider on the web!", "It has so many legs. And links.", "The spider says hello. H-hi.",
                   "Going outside. The big outside.", "Asking the internet. Politely."],
            .delegate: ["The puppies are braver than me.", "Hold paws, everyone.", "Safety in numbers!",
                        "Stay close, little ones.", "You go left, I'll go… also left."],
            .think: ["Thinking. Also worrying.", "What if it works? What then?", "Nibbling a claw over this one.",
                     "Listing everything that could go wrong…", "Hmm. Was that a shadow or an idea?"],
        ],
        done: ["I did it! And I'm still here!", "Done! Can I stop shaking now?", "It was only a little scary!",
               "Finished! Did you see me? I was brave!", "All done. Tail: wagging.", "Phew. PHEW. Done.",
               "We survived! And it works!", "Look! No monsters left in it!", "Done! Biscuit? For bravery?",
               "That wasn't so bad. Don't tell anyone."],
        doneFailed: ["I knew it. I knew it. It failed.", "It went red. I don't like red.", "Something's wrong and I'm hiding.",
                     "It bit back.", "The last bit fell over. Loudly.", "Um. Don't be cross. It broke.",
                     "I tried! It growled at me."],
        doneBlocked: ["The door was locked. Good, honestly.", "A sign said no. I listened.", "They wouldn't let me in.",
                      "I got as far as the gate.", "Stopped at the door. My ears are down."],
        approval: ["Um. Excuse me? Is this allowed?", "I need a grown-up.", "Can you hold my paw for this one?",
                   "I'm not pressing it without you.", "Is it safe? Say it's safe.", "Permission? P-please?",
                   "I'll go if you say go."],
        reminder: ["Hello? It's dark and I'm waiting.", "Are you still there? Please be there.",
                   "I've been brave for minutes now.", "Still frozen to the spot. Yes or no?", "I can hear the clock. And my teeth.",
                   "Um. Me again. Sorry. Still need you."],
        poked: ["Eep! Oh. It's you.", "You startled my jumper!", "H-hello!", "Is that a friendly poke?",
                "*tail thumps once*", "Behind the ear, please.", "I wasn't scared. I was stretching.", "Oh! A hand! A nice one!"],
        annoyed: ["That's a lot of sudden movements.", "Please. My nerves.", "I'm going up the collar.",
                  "Poke the vacuum cleaner instead!", "My heart is very small, you know.", "I jumped every single time."],
        limit: [
            .warning: ["We're running low. I don't like low.", "The bar is filling up. Eek.", "Could we go a bit slower?",
                       "I'd save some for the dark."],
            .critical: ["It's nearly gone! It's nearly GONE!", "Hold me. We're almost out.", "This is the scary part.",
                        "Only crumbs left!"],
        ],
        meltdown: ["Nope. Living in the jumper now.", "Too much! Going in!", "Tell the biscuits I loved them…",
                   "There is no dog here. Only wool.", "*vanishes into knitwear*", "Lights out. Collar up. Goodbye."],
        sulk: ["…", "The jumper is not taking visitors.", "I'm brave enough to ignore you.", "Hmph. *sniff*",
               "Not coming out.", "Go and poke a cat."]
    )
}

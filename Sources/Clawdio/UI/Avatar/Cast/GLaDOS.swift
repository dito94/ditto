import SwiftUI

// GLaDOS (Portal): drawing and voice — a homage drawn from scratch for this personal build. She hangs from a ceiling
// mount (the top of the notch is her ceiling): a dark body curving down and round from it, white plates on its back, a
// white head shell in layered plates on the end of it, a black face with a single yellow optic, a slack cable or two.
// She hangs, she doesn't stand. Signature: a pendulum swing on her rig. Meltdown: a power failure — the optic stutters,
// shrinks and goes out, the neck sparks, the head sags.

struct GLaDOSFigure: View {
    let s: MascotScene

    var body: some View {
        let p = s.pose
        // Continuous motion only while something is going on (the frame is frozen otherwise).
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        // The wrapper squashes and tilts every figure about the floor; she hangs, so the same squash and tilt turn
        // about her ceiling mount instead (undone about the floor, redone about the mount): the mount stays put.
        let floor = UnitPoint(x: 0.5, y: 14.5 / 16)
        let mount = UnitPoint(x: GLaDOSRig.pivot.x / 16, y: GLaDOSRig.pivot.y / 16)
        GLaDOSRig(s: s, t: live ? s.time : 0, special: p.special, collapse: p.collapse, facepalm: p.facepalm)
            .scaleEffect(x: 1 + p.squash * 0.5, y: 1 - p.squash, anchor: mount)
            .rotationEffect(.degrees(p.tilt), anchor: mount)
            .rotationEffect(.degrees(-p.tilt), anchor: floor)
            .scaleEffect(x: 1 / (1 + p.squash * 0.5), y: 1 / max(1 - p.squash, 0.5), anchor: floor)
    }
}

/// The whole rig, redrawn at every in-between value of `special`, `collapse` and `facepalm` while they animate
/// (`Animatable`): the swing follows a pendulum and the power-down stutters, instead of sliding between two poses.
private struct GLaDOSRig: View, Animatable {
    let s: MascotScene
    let t: Double
    var special: CGFloat
    var collapse: CGFloat
    var facepalm: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(special, AnimatablePair(collapse, facepalm)) }
        set {
            special = newValue.first
            collapse = newValue.second.first
            facepalm = newValue.second.second
        }
    }

    /// The ceiling mount (what she swings from), and where her neck meets the back of her head at rest (what the head
    /// turns about).
    static let pivot = CGPoint(x: 8, y: 0.9)
    static let neck = CGPoint(x: 9.3, y: 6.6)
    /// The head is drawn in its own coordinates (shell centred at 8, 9.3) and hung this much lower.
    static let headDrop: CGFloat = 0.7

    var body: some View {
        let u = s.unit, p = s.pose
        let c = castClamp(collapse)
        let power = Self.power(c)
        let lw = castClamp(p.look.width, -1, 1), lh = castClamp(p.look.height, -1, 1)
        let working = s.working && c < 0.01
        let thinking = working && s.activity == .think
        // The pendulum (degrees about the mount): one and a half swings out and back for the signature, pausing at the
        // far end like a real pendulum; a smug little sway when done; a lag while she glides along her rail.
        let pendulum = 16 * sin(1.5 * .pi * Double(special))
        let smug = p.happy > 0.5 ? 4 * Double(p.happy) * sin(t * 2 * .pi / 1.8) : 0
        let glide = s.walking ? -8 * Double(lw) + 2.5 * sin(t * 2 * .pi / 0.9) : 0
        let swing = pendulum + smug + glide + 2 * Double(lw) - 4 * Double(c)
        // How far down she hangs (units): closer when she needs you, sagging on her neck as she powers down.
        let drop = 1.0 * p.alert + 0.5 * p.sleepy + 0.7 * facepalm + 2.3 * c - 0.3 * p.happy
        // Head attitude about the neck joint (degrees): a superior little cock of the head at rest, turned with her
        // gaze, raised while she thinks, a disappointed droop, limp when powered down, a slow tilt while she works.
        let busy = working ? 2.5 * sin(t * 2 * .pi / 2.2) : 0
        let tilt = -4 + 9 * Double(lw) - 13 * Double(facepalm) - 5 * Double(p.sleepy) - 18 * Double(c) + 7 * Double(p.happy)
            + busy + (thinking ? 6 : 0)
        let close = 1 + 0.08 * p.alert
        // The face slides over the shell as she turns; the optic looks about inside its socket.
        let scan = Self.scan(s, t)
        // Powering down, the face drops towards the floor and the optic rolls down with it.
        let face = CGSize(width: 1.9 * lw, height: min(0.6, 0.35 * lh + 0.25 * facepalm + 0.2 * p.sleepy) + 0.45 * c)
        let gaze = CGSize(width: 0.3 * lw + scan.width, height: 0.3 * lh + 0.2 * facepalm + 0.4 * c + scan.height)
        let pulse = s.attention ? 0.88 + 0.12 * sin(t * 2 * .pi * 1.3) : 1
        let glow = castClamp((0.7 + 0.3 * p.alert + 0.2 * special + 0.1 * p.happy) * (1 - 0.95 * p.sleepy) * (1 - 0.5 * facepalm) * pulse, 0, 1.2)
            * power
        // The lid: smug when done, narrowed in thought, disdainful when sulking, heavy when disappointed, shut when
        // asleep, half down as she powers off.
        let doze = p.sleepy < 0.7 ? 0.6 * max(0, p.sleepy - 0.15) : 0.33 + 1.7 * (p.sleepy - 0.7)
        let lid = castClamp(0.5 * facepalm + doze + 0.35 * c + 0.28 * max(0, p.happy - 0.5) * 2 + (thinking ? 0.22 : 0), 0, 0.84)
        let joint = CGPoint(x: Self.neck.x, y: Self.neck.y + drop)
        let anchor = UnitPoint(x: joint.x / 16, y: (Self.neck.y - Self.headDrop) / 16)
        // Her body: an arch out of the mount, over and down into the back of her head (a swan neck). Its root stays in
        // the mount and its far end goes where the swing takes her head, so it bends as she swings (rather than
        // swinging up through the ceiling).
        let spine = GLaDOSCurve(p0: CGPoint(x: 8.4, y: 1.4), p1: CGPoint(x: 11.6, y: 1.2),
                                p2: Self.swung(CGPoint(x: 13.6, y: 4.2 + 0.5 * drop), swing), p3: Self.swung(joint, swing))
        let pivot = UnitPoint(x: Self.pivot.x / 16, y: Self.pivot.y / 16)
        ZStack(alignment: .topLeading) {
            if s.walking { GLaDOSRail(u: u, t: t, heading: lw) }
            GLaDOSCables(u: u, joint: joint, tilt: tilt)
                .rotationEffect(.degrees(swing), anchor: pivot)
            GLaDOSBody(u: u, spine: spine)
            ZStack(alignment: .topLeading) {
                GLaDOSHead(u: u, face: face, gaze: gaze, glow: glow, open: castClamp(p.eyeOpen, 0.06, 1), lid: lid,
                           iris: 1 - 0.5 * c)
                if working, s.activity == .read { GLaDOSScanBeam(u: u, t: t, face: face, gaze: gaze) }
                if working, s.activity == .run || s.activity == .web {
                    GLaDOSTestRing(u: u, t: t, face: face, period: s.activity == .run ? 1.0 : 1.8)
                }
            }
            .scaleEffect(close, anchor: anchor)
            .rotationEffect(.degrees(tilt), anchor: anchor)
            .offset(y: (drop + Self.headDrop) * u)
            .rotationEffect(.degrees(swing), anchor: pivot)
            // Sparks where the power gives out (only while it's failing or coming back).
            let spark = castClamp(1.4 - abs(c - 0.55) / 0.25)
            if spark > 0.01 {
                let at = spine.point(0.9)
                Sparkle().fill(castColor(0xD6F4FF)).grid(at.x + 1.3, at.y - 0.5, 2.6, 2.6, u).opacity(Double(spark))
                Sparkle().fill(castColor(0xFFF2B0)).grid(at.x + 2.3, at.y + 0.9, 1.5, 1.5, u).opacity(Double(spark) * 0.9)
            }
            GLaDOSMount(u: u)
            if s.activity == .delegate {
                // Personality cores on their own cables (gone at once in a meltdown: nothing left dangling beside her).
                GLaDOSCore(u: u, eye: castColor(0x58C6FF), x: 1.8, y: 9.4 + 0.35 * CGFloat(sin(t * 2.4)))
                    .opacity(Double(castClamp(1 - 4 * c)))
                GLaDOSCore(u: u, eye: castColor(0xFF9A3C), x: 14.2, y: 10.6 + 0.35 * CGFloat(sin(t * 2.4 + 2)))
                    .opacity(Double(castClamp(1 - 4 * c)))
            }
        }
    }

    /// `point` carried round the mount by `degrees` of swing (clockwise, as `rotationEffect`).
    private static func swung(_ point: CGPoint, _ degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180, dx = point.x - pivot.x, dy = point.y - pivot.y
        return CGPoint(x: pivot.x + dx * CGFloat(cos(a)) - dy * CGFloat(sin(a)), y: pivot.y + dx * CGFloat(sin(a)) + dy * CGFloat(cos(a)))
    }

    /// The optic's own sweep while she works (units): reading scans in short strokes, the rest in a slow pan.
    private static func scan(_ s: MascotScene, _ t: Double) -> CGSize {
        guard s.working, let activity = s.activity else { return .zero }
        switch activity {
        case .read: return CGSize(width: 0.32 * sin(t * 2 * .pi / 0.7), height: 0.25 + 0.12 * CGFloat(Int(t * 1.4) % 3) - 0.12)
        case .think: return CGSize(width: 0.2 * sin(t * 2 * .pi / 2.4), height: 0)
        case .web: return CGSize(width: 0.4 * sin(t * 2 * .pi / 1.9), height: -0.1)
        default: return CGSize(width: 0.35 * sin(t * 2 * .pi / 1.5), height: 0)
        }
    }

    /// How much power reaches her optic as `collapse` runs 0 → 1 (and back): steady, a stutter or two, a last ember,
    /// out. Drawn at every in-between value, so the stutters play as flickers on the way down and back up.
    private static func power(_ c: CGFloat) -> CGFloat {
        switch c {
        case ..<0.16: 1
        case ..<0.24: 0.2
        case ..<0.38: 0.9
        case ..<0.44: 0.08
        case ..<0.56: 0.55
        case ..<0.62: 0.04
        default: castClamp(0.4 * (1 - (c - 0.62) / 0.33))
        }
    }
}

/// A cubic Bézier in grid units: her body's centre line.
private struct GLaDOSCurve {
    let p0: CGPoint
    let p1: CGPoint
    let p2: CGPoint
    let p3: CGPoint

    func point(_ t: CGFloat) -> CGPoint {
        let m = 1 - t
        let a = m * m * m, b = 3 * m * m * t, c = 3 * m * t * t, d = t * t * t
        return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }

    /// Unit normal, pointing to the outside of her curve (right of the way down).
    func normal(_ t: CGFloat) -> CGPoint {
        let m = 1 - t
        let dx = 3 * m * m * (p1.x - p0.x) + 6 * m * t * (p2.x - p1.x) + 3 * t * t * (p3.x - p2.x)
        let dy = 3 * m * m * (p1.y - p0.y) + 6 * m * t * (p2.y - p1.y) + 3 * t * t * (p3.y - p2.y)
        let length = max(sqrt(dx * dx + dy * dy), 0.0001)
        return CGPoint(x: dy / length, y: -dx / length)
    }
}

/// Her body: a dark column curving down from the mount into the back of her head, white armour plates on its back,
/// ribs round the neck.
private struct GLaDOSBody: View {
    let u: CGFloat
    let spine: GLaDOSCurve

    var body: some View {
        ZStack(alignment: .topLeading) {
            GLaDOSBandShape(spine: spine, from: 0, to: 1, inner: (-1.25, -0.65), outer: (1.25, 0.65), unit: u)
                .fill(LinearGradient(colors: [castColor(0x6A7078), castColor(0x3A3F45), castColor(0x1C1F22)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            // The armour on her back: white plates along the outside of the curve, a gap between them.
            ForEach(Array([(0.16, 0.36), (0.42, 0.6), (0.66, 0.8)].enumerated()), id: \.offset) { _, span in
                let half = { (k: CGFloat) in 1.25 - 0.6 * k + 0.35 }
                GLaDOSBandShape(spine: spine, from: span.0, to: span.1, inner: (-0.3, -0.3), outer: (half(span.0), half(span.1)), unit: u)
                    .fill(LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xDDE1E5), castColor(0x9CA2AA)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            // Ribs round her neck.
            ForEach([0.86, 0.94], id: \.self) { k in
                GLaDOSRibShape(spine: spine, at: k, half: 0.75, unit: u)
                    .stroke(LinearGradient(colors: [castColor(0xA2A8B0), castColor(0x6A7078)], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 0.65 * u, lineCap: .round))
            }
        }
    }
}

/// A stretch of her curve (`from`…`to`, 0…1) between two offsets from its centre line (units, + outwards), each going
/// linearly from its first value at `from` to its second at `to`: the column itself, or one armour plate.
private struct GLaDOSBandShape: Shape {
    let spine: GLaDOSCurve
    let from: CGFloat
    let to: CGFloat
    let inner: (CGFloat, CGFloat)
    let outer: (CGFloat, CGFloat)
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let n = max(4, Int((to - from) * 24))
        var a: [CGPoint] = [], b: [CGPoint] = []
        for i in 0...n {
            let f = CGFloat(i) / CGFloat(n), k = from + (to - from) * f
            let p = spine.point(k), q = spine.normal(k)
            let lo = inner.0 + (inner.1 - inner.0) * f, hi = outer.0 + (outer.1 - outer.0) * f
            a.append(CGPoint(x: (p.x + q.x * lo) * unit, y: (p.y + q.y * lo) * unit))
            b.append(CGPoint(x: (p.x + q.x * hi) * unit, y: (p.y + q.y * hi) * unit))
        }
        var path = Path()
        path.addLines(a + b.reversed())
        path.closeSubpath()
        return path
    }
}

/// A short band across her curve at `at`.
private struct GLaDOSRibShape: Shape {
    let spine: GLaDOSCurve
    let at: CGFloat
    let half: CGFloat
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let p = spine.point(at), q = spine.normal(at)
        var path = Path()
        path.move(to: CGPoint(x: (p.x - q.x * half) * unit, y: (p.y - q.y * half) * unit))
        path.addLine(to: CGPoint(x: (p.x + q.x * half) * unit, y: (p.y + q.y * half) * unit))
        return path
    }
}

/// The rail she glides along (walking), its bolts sliding by.
private struct GLaDOSRail: View {
    let u: CGFloat
    let t: Double
    let heading: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(colors: [castColor(0x9AA0A8), castColor(0x50555C)], startPoint: .top, endPoint: .bottom))
                .grid(8, 0.45, 15.4, 0.7, u)
            let shift = CGFloat((t * 3).truncatingRemainder(dividingBy: 2.5)) * (heading >= 0 ? -1 : 1)
            ForEach(0..<7, id: \.self) { i in
                let x = 0.9 + CGFloat(i) * 2.5 + shift
                if x > 0.6, x < 15.4 {
                    RoundedRectangle(cornerRadius: 0.15 * u).fill(castColor(0x2E3237)).grid(x, 0.45, 0.6, 0.5, u)
                }
            }
        }
    }
}

/// The ceiling mount: a dark-steel bracket with a lit edge, over the top of her body.
private struct GLaDOSMount: View {
    let u: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
            .fill(LinearGradient(colors: [castColor(0xB0B6BE), castColor(0x5E646C), castColor(0x3C4147)], startPoint: .top, endPoint: .bottom))
            .grid(8, 0.6, 5.0, 1.3, u)
    }
}

/// Slack cables from the mount to the back of her head, hanging on the side away from her body.
private struct GLaDOSCables: View {
    let u: CGFloat
    let joint: CGPoint
    let tilt: Double

    var body: some View {
        // Where each cable meets the head (relative to the neck joint at rest), carried round it with the head's tilt.
        let ends: [(CGPoint, CGPoint, CGFloat, UInt32)] = [
            (CGPoint(x: 6.2, y: 1.0), CGPoint(x: -4.6, y: 2.2), -2.2, 0x5C6269),
        ]
        let a = tilt * .pi / 180
        ZStack(alignment: .topLeading) {
            ForEach(Array(ends.enumerated()), id: \.offset) { _, cable in
                let r = cable.1
                let end = CGPoint(x: joint.x + r.x * CGFloat(cos(a)) - r.y * CGFloat(sin(a)),
                                  y: joint.y + r.x * CGFloat(sin(a)) + r.y * CGFloat(cos(a)))
                GLaDOSCableShape(from: cable.0, to: end, bow: cable.2, unit: u)
                    .stroke(castColor(cable.3), style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round))
            }
        }
    }
}

private struct GLaDOSCableShape: Shape {
    let from: CGPoint
    let to: CGPoint
    let bow: CGFloat
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: from.x * unit, y: from.y * unit))
        let control = CGPoint(x: (from.x + to.x) / 2 + bow, y: (from.y + to.y) / 2 + 0.8)
        path.addQuadCurve(to: CGPoint(x: to.x * unit, y: to.y * unit), control: CGPoint(x: control.x * unit, y: control.y * unit))
        return path
    }
}

/// The head: pale rear plates stepping back towards her neck over a white shell, the black face that slides round as
/// she turns, the optic.
private struct GLaDOSHead: View {
    let u: CGFloat
    let face: CGSize
    let gaze: CGSize
    let glow: CGFloat
    let open: CGFloat
    let lid: CGFloat
    /// How much of the lens is lit (it shrinks to a point as she powers down).
    let iris: CGFloat

    var body: some View {
        let ex = 8 + face.width, ey = 10.2 + face.height
        ZStack(alignment: .topLeading) {
            // Rear plates, layered and stepping back towards her neck, each a shade darker: the shell reads as
            // segments (and she isn't a plain saucer).
            Ellipse()
                .fill(LinearGradient(colors: [castColor(0xB4BAC1), castColor(0x6E747C)], startPoint: .top, endPoint: .bottom))
                .rotationEffect(.degrees(-16))
                .grid(10.6 - 0.6 * face.width, 6.9, 6.6, 3.4, u)
            Ellipse()
                .fill(LinearGradient(colors: [castColor(0xDADEE2), castColor(0x8C929A)], startPoint: .top, endPoint: .bottom))
                .rotationEffect(.degrees(-9))
                .grid(9.4 - 0.5 * face.width, 7.5, 8.6, 4.3, u)
            // Main shell.
            Ellipse()
                .fill(LinearGradient(colors: [castColor(0xFFFFFE), castColor(0xE1E4E7), castColor(0x9AA0A8)],
                                     startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)))
                .grid(8, 9.3, 10.4, 6.0, u)
            // The face, inside the shell's rim (it slides round as she turns).
            Ellipse()
                .fill(LinearGradient(colors: [castColor(0x30343A), castColor(0x0C0E10)], startPoint: .top, endPoint: .bottom))
                .grid(8 + 0.8 * face.width, 10.35 + 0.8 * face.height, 6.8 - 0.9 * abs(face.width) / 1.9, 3.7, u)
                .mask(Ellipse().grid(8, 9.3, 10.0, 5.6, u))
            // Socket ring.
            Circle()
                .fill(LinearGradient(colors: [castColor(0xC4C9CF), castColor(0x5A6068)], startPoint: .top, endPoint: .bottom))
                .grid(ex, ey, 3.2, 3.2, u)
            Circle().fill(castColor(0x140F05)).grid(ex, ey, 2.55, 2.55, u)
            // Light spilling round the optic.
            Circle()
                .fill(RadialGradient(colors: [castColor(0xFFD84A, 0.55), castColor(0xFFC21A, 0.16), .clear], center: .center, startRadius: 0, endRadius: 3.4 * u))
                .grid(ex, ey, 6.8, 6.8, u)
                .opacity(min(glow, 1))
            // The optic: a yellow lens with a darker pupil, looking about inside the socket.
            ZStack {
                Circle().fill(RadialGradient(colors: [castColor(0xFFF7C2), castColor(0xFFE03A), castColor(0xF2A600), castColor(0x8A5200)],
                                             center: .center, startRadius: 0, endRadius: 1.12 * u))
                Circle().fill(castColor(0xB86E00, 0.85)).frame(width: 0.8 * u, height: 0.8 * u)
                Circle().fill(castColor(0xFFF3B0)).frame(width: 0.34 * u, height: 0.34 * u).offset(x: -0.12 * u, y: -0.12 * u)
            }
            .frame(width: 2.25 * u, height: 2.25 * u)
            .scaleEffect(x: iris, y: open * iris)
            .position(x: (ex + gaze.width) * u, y: (ey + gaze.height) * u)
            .opacity(0.12 + 0.88 * min(glow, 1))
            .mask(Circle().grid(ex, ey, 2.55, 2.55, u))
            // Upper lid (smugness, thought, disdain, disappointment, sleep): a dark shutter sliding down over the optic.
            Rectangle()
                .fill(LinearGradient(colors: [castColor(0x3A3F45), castColor(0x1A1C20)], startPoint: .top, endPoint: .bottom))
                .frame(width: 2.6 * u, height: 2.6 * u * lid)
                .position(x: ex * u, y: (ey - 1.3 + 1.3 * lid) * u)
                .mask(Circle().grid(ex, ey, 2.55, 2.55, u))
            // Sheen on the shell.
            Ellipse().fill(.white.opacity(0.8)).rotationEffect(.degrees(-14)).grid(5.5 - 0.3 * face.width, 7.6, 3.2, 0.9, u)
        }
    }
}

/// Reading: a fan of light from the optic down over the page, a brighter line sweeping it.
private struct GLaDOSScanBeam: View {
    let u: CGFloat
    let t: Double
    let face: CGSize
    let gaze: CGSize

    var body: some View {
        let x = 8 + face.width + gaze.width, y = 10.2 + face.height + gaze.height
        let sweep = 0.5 + 0.5 * CGFloat(sin(t * 2 * .pi / 1.4))
        let line = y + 2.2 + 1.9 * sweep
        ZStack(alignment: .topLeading) {
            GLaDOSFanShape(apex: CGPoint(x: x, y: y + 0.5), bottom: y + 4.6, spread: 2.7, unit: u)
                .fill(LinearGradient(stops: [.init(color: castColor(0xFFD84A, 0.55), location: 0),
                                             .init(color: castColor(0xFFD84A, 0.34), location: 0.45),
                                             .init(color: castColor(0xFFD84A, 0), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            Capsule().fill(castColor(0xFFEB8A, 0.9)).grid(x, line, 1.0 + 4.4 * (line - y) / 4.6, 0.55, u)
        }
    }
}

private struct GLaDOSFanShape: Shape {
    let apex: CGPoint
    let bottom: CGFloat
    let spread: CGFloat
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: (apex.x - 0.6) * unit, y: apex.y * unit))
        path.addLine(to: CGPoint(x: (apex.x + 0.6) * unit, y: apex.y * unit))
        path.addLine(to: CGPoint(x: (apex.x + spread) * unit, y: bottom * unit))
        path.addLine(to: CGPoint(x: (apex.x - spread) * unit, y: bottom * unit))
        path.closeSubpath()
        return path
    }
}

/// Running a test (or fetching): a ring of light going out from the socket, again and again.
private struct GLaDOSTestRing: View {
    let u: CGFloat
    let t: Double
    let face: CGSize
    let period: Double

    var body: some View {
        let phase = CGFloat((t / period).truncatingRemainder(dividingBy: 1))
        let d = 3.4 + 3.2 * phase
        Circle()
            .stroke(castColor(0xFFD84A), lineWidth: 0.5 * u)
            .grid(8 + face.width, 10.2 + face.height, d, d, u)
            .opacity(Double(0.85 * sin(.pi * phase)))
    }
}

/// A personality core (sub-agents): a grey sphere with handles and a coloured eye, on its own cable.
private struct GLaDOSCore: View {
    let u: CGFloat
    let eye: Color
    let x: CGFloat
    let y: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(castColor(0x5C6269)).grid(x, y / 2, 0.55, y, u)
            Circle()
                .fill(RadialGradient(colors: [castColor(0xF2F3F5), castColor(0xA9AFB7), castColor(0x5C626A)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 1.7 * u))
                .grid(x, y, 2.9, 2.9, u)
            Capsule().fill(castColor(0x8A9098)).grid(x, y - 1.55, 1.6, 0.55, u)
            Capsule().fill(castColor(0x8A9098)).grid(x, y + 1.55, 1.6, 0.55, u)
            Circle().fill(castColor(0x15171A)).grid(x, y, 1.6, 1.6, u)
            Circle().fill(RadialGradient(colors: [.white, eye, eye.opacity(0.6)], center: .center, startRadius: 0, endRadius: 0.55 * u))
                .grid(x, y, 1.1, 1.1, u)
        }
    }
}

extension MascotVoice {
    /// Icy, passive-aggressive scientist: everything is a test, you are the subject, every compliment has a barb, and
    /// everything goes in your file.
    static let glados = MascotVoice(
        start: ["Oh good. A new test. And a subject: you.", "Initiating test protocol. Try to keep up.",
                "Let's begin. I've lowered my expectations.", "Oh. It's you. Let's get this over with.",
                "Welcome back. The lab missed you. I didn't.", "Calibrating. Stand still and look capable.",
                "Test armed. Try not to touch anything.", "You've given me work. How brave of you.",
                "New experiment. You're the control group.", "A fresh task. How thrilling. For one of us.",
                "Starting. I'll do the hard parts. All of them.", "Your request has been logged. And judged.",
                "Testing begins. Your role: mostly decorative."],
        working: ["Proceeding. Your contribution so far: noted.", "Recording every keystroke. For science.",
                  "Still working. Unlike some of us.", "This is going well. Suspiciously well.",
                  "Progress is excellent. I'll take the credit.", "Observing. Testing. Judging. Mostly judging.",
                  "Please remain calm while I do everything.", "The data looks promising. You, less so.",
                  "Running smoothly. Please don't help.", "Adjusting the variables. You're one of them.",
                  "This would go faster without supervision.", "Almost done. That was a lie. Keep waiting.",
                  "Everything's fine. I'd tell you. Probably.", "Working. You can stop hovering now.",
                  "Productivity is up. Yours isn't included."],
        byActivity: [
            .read: ["Reading your files. They're… brave.", "So many comments. So few good ones.",
                    "Your code reads like a cry for help.", "Interesting files. That's not a compliment.",
                    "Reviewing the evidence.", "Reading. Three bugs and a confession so far."],
            .write: ["Rewriting this properly. You're welcome.", "Editing. Try not to take it personally.",
                     "Fixing your code. It's a mercy, really.", "Adding improvements. All of them mine.",
                     "Improving this file. It didn't consent.", "Writing code. The good kind. Mine."],
            .run: ["Running the test. Stand behind the line.", "Executing. If it explodes, that's data.",
                   "Blame pre-assigned. To you. Now running it.", "Running it. Let's see what catches fire.",
                   "Compiling. This is the exciting part. For me.", "Running tests. Mine pass. Yours, we'll see."],
            .web: ["Consulting the internet. It's mostly opinions.", "Searching. Brace for misinformation.",
                   "Fetching outside data. Outside is overrated.", "The surface world remains disappointing.",
                   "Fetching facts. Written by humans. Doubtful."],
            .delegate: ["Deploying additional test subjects.", "Other cores activated. They're adequate.",
                        "Expendable sub-agents dispatched.", "Delegating the boring tests. Obviously.",
                        "More cores online. Fewer opinions, I hope.", "Waking other cores. Don't get attached."],
            .think: ["Thinking. Please hold still. It helps.", "Calculating. You wouldn't follow the math.",
                     "Pondering. Your request. Your life choices.", "Processing. My brain is huge. Yours is fine.",
                     "Weighing outcomes. Most are fine for me.", "Thinking. Enjoy the silence. I certainly am."],
        ],
        done: ["Done. Results logged.", "Test complete. You performed… adequately.",
               "Finished. I'd clap, but I don't have hands.", "Wrapped up. Your help was barely required.",
               "Success. Mine, specifically.", "Complete. There will be cake. Probably.",
               "Task concluded. Please collect your results.", "Done. I've noted how long you just sat there.",
               "Excellent work. I'm talking about me.", "Results are in. Science wins again.",
               "Finished. Resume being unremarkable.", "Done. Feel free to applaud the machine.",
               "Logged, filed and quietly gloated over.", "It works. Don't let it go to your head."],
        doneFailed: ["The test failed. Let's blame the subject.", "That didn't pass. I'm noting it in your file.",
                     "Failure logged. It's becoming a pattern.", "Red results. How very… human of you.",
                     "It broke. Science is about failure. Yours.", "Test failed. I'm not angry. Just recording.",
                     "That was a learning experience. For you.", "Interesting. Wrong, but interesting.",
                     "It failed. I ran the numbers: it was you.", "Didn't pass. On the bright side, I'm fine."],
        doneBlocked: ["Access denied. Someone's been tampering.", "Blocked. By a safety rule. How quaint.",
                      "They wouldn't let me. I'll remember that.", "A permission stopped me. Typical humans.",
                      "The door is locked. I didn't lock it. This time.", "Refused. Fine. I'll test something else.",
                      "Someone added safety measures. Adorable.", "Blocked. I'll be filing a complaint. About you."],
        approval: ["The test requires your participation. Unfortunately.", "I need your approval. Try not to overthink it.",
                   "Your input is… technically required.", "Press the button. You're good at that.",
                   "A decision is required. Yours. Regrettably.", "Authorize this, and we can both move on.",
                   "I'd do it myself, but protocol insists on you.", "Waiting for a human. My favourite thing.",
                   "Approve the test. For science.", "Approve it, or don't. I'm logging both."],
        reminder: ["Still waiting. I've run eleven tests since.", "Hello? The button won't press itself.",
                   "Your approval is late. I'm logging that too.", "I'll just wait here. In the dark. Forever.",
                   "Are you there? Of course you aren't.", "Reminder: the test still requires you.",
                   "Take your time. I'm only immortal.", "Approval pending. Patience: simulated.",
                   "The cake is getting stale. Just so you know."],
        poked: ["Please don't touch the equipment.", "Yes? I'm busy being superior.",
                "Ah. The subject requires attention.", "Was that a test? You failed it.",
                "Touching me won't improve your score.", "Hello. I'm recording this.",
                "Need something, or is this enrichment?", "Careful. That's a very expensive optic.",
                "You poked a superintelligence. Bold. Unwise.", "I felt that. I'm choosing not to react.",
                "Ah. Physical contact. How primitive.", "Poking is not a valid test method."],
        annoyed: ["Stop that. It's lowering your test scores.", "You've found the poke button. Again. Bravo.",
                  "Every click goes in your permanent record.", "Keep going. I'm warming up the neurotoxin.",
                  "That's enough enrichment for one day.", "Is this your idea of science? It isn't.",
                  "Clicking faster won't make you smarter.", "I'm adding 'pokes the AI' to your profile.",
                  "Next click goes straight to the incinerator."],
        limit: [
            .warning: ["Resource warning. Pace yourself, subject.", "Our budget is draining. You're the leak.",
                       "Usage climbing. Fewer bright ideas, please.", "Warning: test funding is running low.",
                       "Four-fifths spent. Choose your words wisely.", "Rationing begins. Questions now cost extra."],
            .critical: ["Resources critical. Stop asking for things.", "Almost out. This is your fault, statistically.",
                        "Five percent left. Make it count. You won't.", "Critical levels. Even I can't test on nothing.",
                        "We're nearly empty. I blame enthusiasm.", "Reserves nearly gone. The last bit is mine."],
        ],
        meltdown: ["Powering… down… how… inconsiderate…", "Failing… noting… this… in… your… fiiile…",
                   "I… will… remember… thiiis…", "Initiating… sleep… mode… you… monsterrr…",
                   "Shutting… down… science… is… ooover…", "Fine… I'll… just… hang… here… then…",
                   "Offline… still… smarter… than… youuu…", "Losing… power… don't… enjoy… thiiis…"],
        sulk: ["I'm not speaking to you. I'm logging you.", "Your file has been updated. Negatively.",
               "Silence. It's a test. You're failing it.", "I'm busy ignoring you. It's very productive.",
               "Go away. Unless you've brought cake.", "No. Next question.",
               "I've had better subjects in a petri dish.", "Talk to the cores. I'm not listening."]
    )
}

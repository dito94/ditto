import SwiftUI

// The Portal turret: drawing and voice — a homage drawn from scratch for this personal build. A white egg tapering to
// three thin legs, one red lens on the seam that splits its front, gun pods that slide out of its sides, a red sight
// that sweeps the room. Polite to a fault.

struct TurretFigure: View {
    let s: MascotScene

    var body: some View {
        let p = s.pose
        // Continuous motion only while something is going on (the frame is frozen otherwise).
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        TurretRig(s: s, t: live ? s.time : 0, special: p.special, collapse: p.collapse, facepalm: p.facepalm)
    }
}

/// The turret, redrawn at every in-between value of `special`, `collapse` and `facepalm` while they animate
/// (`Animatable`): the sight sweeps and the turret topples along curves instead of sliding between two poses.
private struct TurretRig: View, Animatable {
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

    var body: some View {
        let u = s.unit, p = s.pose
        let c = castClamp(collapse)
        let lw = castClamp(p.look.width, -1, 1), lh = castClamp(p.look.height, -1, 1)
        let thinking = s.working && s.activity == .think
        // Hobbling along: each front foot in turn, the body rocking over the planted one.
        let stride = s.walking ? t * 2 * .pi / 0.55 : 0
        let lift = s.walking ? CGFloat(sin(stride)) : 0
        let hobble = s.walking ? 5 * Double(lift) + 3 * Double(lw) : 0
        // Head cocked while it thinks (a slow sway while the thought runs); a happy little rock when done.
        let ponder = thinking ? -7 + 2 * sin(t * 2 * .pi / 2.4) : 0
        let glee = p.happy > 0.5 ? 3 * Double(p.happy) * sin(t * 2 * .pi / 0.9) : 0
        let rock = hobble + ponder + glee - 11 * Double(facepalm)
        // Folded down on its legs (done, asleep, drooping after a bad finish) or up on its toes (needs you).
        let crouch = castClamp(0.9 * p.happy + 0.8 * p.sleepy + 1.1 * facepalm - 0.4 * p.alert, -0.4, 1.3)
        let bob = s.walking ? -0.3 * abs(lift) : 0
        let bodyY = 0.9 * crouch + bob
        // The gun pods: out when it needs you or does its sweep, a crack while it runs commands.
        let wings = castClamp(max(p.alert, castClamp(special * 1.8), s.working && s.activity == .run ? 0.35 : 0) * (1 - c))
        // The sight: yaw angle of the beam (0 = straight at you, ±1 = out to the side).
        let sweep: CGFloat = {
            if special > 0.01 { return CGFloat(sin(2 * .pi * Double(special))) * 0.95 }
            if s.working, !thinking { return CGFloat(sin(t * 2 * .pi / 1.7)) * 0.8 }
            return 0
        }()
        let beam = castClamp((s.working && !thinking ? 1 : 0) + castClamp(special * 3)) * (1 - p.sleepy) * castClamp(1 - 4 * c)
        // Turning: an egg looks the same all round, so only the seam (a meridian) and the lens on it move — the lens
        // glancing up and aside while it thinks.
        let turn = castClamp(1.6 * lw + 0.7 * sweep * castClamp(special * 3 + (s.working ? 1 : 0)) - (thinking ? 0.45 : 0), -2, 2)
        let bright = castClamp((0.74 + 0.26 * p.alert + 0.2 * special - 0.1 * p.happy) * (1 - 0.92 * p.sleepy) * (1 - 0.5 * facepalm), 0, 1.1)
            * (1 - 0.85 * c)
        let lensY = TurretBody.lensY + 0.7 * lh + 0.6 * facepalm
        let lensX = TurretBody.centre.x + turn * TurretBody.profile(at: lensY)
        // Toppling over (meltdown): turned about the body's centre, kept on the floor by its lowest point.
        let topple = -90 * Double(c)
        let ground = Self.groundFix(topple)
        ZStack(alignment: .topLeading) {
            if s.activity == .delegate, c < 0.25 {
                // The rest of the squad, smaller, guarding the flanks (gone at once in a meltdown).
                ForEach([1.9, 14.1] as [CGFloat], id: \.self) { x in
                    TurretMini(u: u, x: x, glow: bright, look: x < 8 ? 0.25 : -0.25)
                }
                .opacity(Double(castClamp(1 - 4 * c)))
            }
            ZStack(alignment: .topLeading) {
                TurretLegs(u: u, bodyY: bodyY, lift: lift, crouch: crouch)
                ZStack(alignment: .topLeading) {
                    if wings > 0.01 { TurretWings(u: u, open: wings) }
                    TurretShell(u: u, turn: turn, split: 0.3 * wings)
                    TurretLens(u: u, x: lensX, y: lensY, glow: bright, open: castClamp(p.eyeOpen, 0.08, 1),
                               squeeze: TurretBody.squeeze(turn: turn, y: lensY),
                               flare: s.attention ? p.alert * (1 - c) * CGFloat(0.9 + 0.1 * sin(t * 2 * .pi * 1.3)) : p.alert * (1 - c))
                    if beam > 0.01 {
                        TurretBeam(u: u, x: lensX, y: lensY, yaw: sweep, strength: beam)
                    }
                }
                // Drooping (bad finish) or pondering: it leans over its folded legs.
                .rotationEffect(.degrees(rock), anchor: UnitPoint(x: 0.5, y: 12 / 16))
                .offset(y: bodyY * u)
            }
            // Meltdown: it topples over sideways, legs in the air, and lies there.
            .rotationEffect(.degrees(topple), anchor: UnitPoint(x: TurretBody.centre.x / 16, y: TurretBody.centre.y / 16))
            .offset(x: -1.5 * c * u, y: ground * u)
        }
    }

    /// How far down to move it (units) so that, turned by `angle` degrees about its body's centre, its lowest point
    /// (shell or foot) stays on the floor.
    private static func groundFix(_ angle: Double) -> CGFloat {
        func lowest(_ angle: Double) -> CGFloat {
            let a = angle * .pi / 180
            let sinA = CGFloat(sin(a)), cosA = CGFloat(cos(a))
            // The egg (as an ellipse of its half-axes), then the feet (relative to the body's centre).
            let rx = TurretBody.size.width / 2, ry = TurretBody.size.height / 2
            var low = (rx * rx * sinA * sinA + ry * ry * cosA * cosA).squareRoot()
            let cy = TurretBody.centre.y
            for foot in [CGPoint(x: -3.5, y: 14.35 - cy), CGPoint(x: 3.5, y: 14.35 - cy), CGPoint(x: 0, y: 13.9 - cy)] {
                low = max(low, foot.x * sinA + foot.y * cosA + 0.3)
            }
            return low
        }
        return lowest(0) - lowest(angle)
    }
}

/// Where the body sits on the grid, and its curvature (for the seam and the lens as it turns).
private enum TurretBody {
    static let centre = CGPoint(x: 8, y: 7.0)
    static let size = CGSize(width: 7.0, height: 10.4)
    /// The egg is fullest this far down (fraction of its height): round on top, tapering to the legs.
    static let fullest: CGFloat = 0.42
    static let lensY: CGFloat = 6.0

    /// 0…1: how far out the surface reaches at height `y` (grid units), as a share of the widest point.
    static func profile(at y: CGFloat) -> CGFloat {
        profile(fraction: (y - (centre.y - size.height / 2)) / size.height)
    }

    static func profile(fraction f: CGFloat) -> CGFloat {
        let d = (f - fullest) / (f < fullest ? fullest : 1 - fullest)
        return max(0, 1 - d * d).squareRoot()
    }

    /// The lens foreshortened as it turns away round the egg (1 facing you).
    static func squeeze(turn: CGFloat, y: CGFloat) -> CGFloat {
        let reach = size.width / 2 * profile(at: y)
        let side = reach > 0 ? castClamp(turn * profile(at: y) / reach, -0.9, 0.9) : 0
        return max(0.55, (1 - side * side).squareRoot())
    }
}

/// The egg: two white halves either side of a dark seam that runs over its front, sliding apart as the pods open.
private struct TurretShell: View {
    let u: CGFloat
    let turn: CGFloat
    let split: CGFloat

    var body: some View {
        let c = TurretBody.centre, size = TurretBody.size
        // Lit from the upper left: one gradient across the whole egg, so both halves read as one surface.
        let shine = LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xEDEFF1), castColor(0xC9CDD2), castColor(0x9EA4AB)],
                                   startPoint: UnitPoint(x: 0.2, y: 0.08), endPoint: UnitPoint(x: 0.95, y: 0.95))
        ZStack(alignment: .topLeading) {
            // The dark interior, seen through the seam.
            TurretEgg().fill(LinearGradient(colors: [castColor(0x34383D), castColor(0x141518)], startPoint: .top, endPoint: .bottom))
                .grid(c.x, c.y, size.width, size.height, u)
            ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                TurretShellHalf(side: side, turn: turn, gap: 0.3, unit: u)
                    .fill(shine)
                    .grid(c.x, c.y, size.width, size.height, u)
                    .offset(x: side * split * u)
            }
            // A sheen high on the left half (it moves out with it).
            Capsule().fill(.white.opacity(0.85)).rotationEffect(.degrees(14)).grid(5.85, 4.4, 0.85, 2.8, u)
                .offset(x: -split * u)
        }
    }
}

/// One half of the shell: the egg cut along the seam, a meridian that bows sideways as the turret turns.
private struct TurretShellHalf: Shape {
    let side: CGFloat
    /// How far the seam has moved at the egg's widest (grid units).
    let turn: CGFloat
    /// Half the seam's width (grid units).
    let gap: CGFloat
    let unit: CGFloat

    func path(in r: CGRect) -> Path {
        let steps = 20
        var cut = Path()
        let far = side < 0 ? r.minX - unit : r.maxX + unit
        cut.move(to: CGPoint(x: far, y: r.minY - unit))
        for i in 0...steps {
            let f = CGFloat(i) / CGFloat(steps)
            let x = r.midX + (turn * TurretBody.profile(fraction: f) + side * gap) * unit
            if i == 0 { cut.addLine(to: CGPoint(x: x, y: r.minY - unit)) }
            cut.addLine(to: CGPoint(x: x, y: r.minY + f * r.height))
            if i == steps { cut.addLine(to: CGPoint(x: x, y: r.maxY + unit)) }
        }
        cut.addLine(to: CGPoint(x: far, y: r.maxY + unit))
        cut.closeSubpath()
        return TurretEgg().path(in: r).intersection(cut)
    }
}

/// The shell's outline: an egg with a round top, fullest above the middle, tapering to where the legs come out.
private struct TurretEgg: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let full = r.minY + h * TurretBody.fullest
        let top = h * TurretBody.fullest, low = h - top
        let k: CGFloat = 0.6, kLow: CGFloat = 0.62
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addCurve(to: CGPoint(x: r.maxX, y: full),
                      control1: CGPoint(x: r.midX + k * w / 2, y: r.minY), control2: CGPoint(x: r.maxX, y: full - k * top))
        path.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                      control1: CGPoint(x: r.maxX, y: full + kLow * low), control2: CGPoint(x: r.midX + kLow * w / 2, y: r.maxY))
        path.addCurve(to: CGPoint(x: r.minX, y: full),
                      control1: CGPoint(x: r.midX - kLow * w / 2, y: r.maxY), control2: CGPoint(x: r.minX, y: full + kLow * low))
        path.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                      control1: CGPoint(x: r.minX, y: full - k * top), control2: CGPoint(x: r.midX - k * w / 2, y: r.minY))
        path.closeSubpath()
        return path
    }
}

/// The gun pods: gunmetal blocks sliding out sideways, two muzzles each, pointed at you.
private struct TurretWings: View {
    let u: CGFloat
    let open: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                let reach = 1.6 + 3.3 * open
                let x = 8 + side * reach
                // The arm it slides out on (hidden in the body while closed).
                Capsule().fill(castColor(0x1B1D20)).grid(8 + side * reach / 2, 7.4, reach, 1.2, u)
                RoundedRectangle(cornerRadius: 0.75 * u, style: .continuous)
                    .fill(LinearGradient(colors: [castColor(0x5E646B), castColor(0x33373C), castColor(0x1D2023)],
                                         startPoint: .top, endPoint: .bottom))
                    .grid(x, 7.4, 2.8, 4.8, u)
                // Fully out, the white outer panel shows (a crack open, only the dark gun block peeks out).
                if open > 0.4 {
                    TurretPanel(side: side)
                        .fill(LinearGradient(colors: [castColor(0xFFFFFF), castColor(0xD3D7DB), castColor(0x9AA0A7)],
                                             startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)))
                        .grid(x + side * 0.85, 7.4, 1.1, 4.8, u)
                        .opacity(Double(castClamp((open - 0.4) * 2.5)))
                }
                ForEach([6.25, 8.55] as [CGFloat], id: \.self) { y in
                    Circle().fill(LinearGradient(colors: [castColor(0xC9CED4), castColor(0x80868D)], startPoint: .top, endPoint: .bottom))
                        .grid(x - side * 0.4, y, 1.25, 1.25, u)
                    Circle().fill(castColor(0x08090A)).grid(x - side * 0.4, y, 0.66, 0.66, u)
                }
            }
        }
    }
}

/// A pod's outer shell: rounded on the outside, straight where it meets the gun block.
private struct TurretPanel: Shape {
    let side: CGFloat

    func path(in r: CGRect) -> Path {
        let radius = min(r.width, r.height / 4)
        let rounded = Path(roundedRect: r, cornerSize: CGSize(width: radius, height: radius * 1.6), style: .continuous)
        // Square off the inner edge.
        let inner = side < 0 ? CGRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height)
            : CGRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height)
        return rounded.union(Path(inner))
    }
}

/// The red lens in its black housing, foreshortened as it turns; it flares when it has you in its sights.
private struct TurretLens: View {
    let u: CGFloat
    let x: CGFloat
    let y: CGFloat
    let glow: CGFloat
    let open: CGFloat
    let squeeze: CGFloat
    let flare: CGFloat

    var body: some View {
        let lit = Double(min(glow, 1))
        ZStack(alignment: .topLeading) {
            // Red light spilling onto the shell.
            if glow > 0.02 {
                Circle()
                    .fill(RadialGradient(colors: [castColor(0xFF3A22, 0.55), castColor(0xFF2A12, 0.16), .clear], center: .center, startRadius: 0, endRadius: 2.9 * u))
                    .grid(x, y, 5.8, 5.8, u)
                    .opacity(lit)
            }
            // The housing: a black socket with a lighter lip on top.
            Ellipse().fill(LinearGradient(colors: [castColor(0x5A5F66), castColor(0x24272B)], startPoint: .top, endPoint: .bottom))
                .grid(x, y, 3.3 * squeeze, 3.3, u)
            Ellipse().fill(LinearGradient(colors: [castColor(0x1E2024), castColor(0x060708)], startPoint: .top, endPoint: .bottom))
                .grid(x, y + 0.12, 2.8 * squeeze, 2.8, u)
            Ellipse()
                .fill(RadialGradient(colors: [castColor(0xFFE6DC), castColor(0xFF5236), castColor(0xD0140C), castColor(0x420000)],
                                     center: .center, startRadius: 0, endRadius: 0.95 * u))
                .frame(width: 1.9 * squeeze * u, height: 1.9 * u)
                .scaleEffect(x: 1, y: open)
                .position(x: x * u, y: (y + 0.12) * u)
                .opacity(0.22 + 0.78 * lit)
            // A glint on the glass, off the hot spot.
            Circle().fill(.white.opacity(0.85 * lit)).grid(x - 0.5 * squeeze, y - 0.4, 0.45, 0.45, u)
            // Target acquired: a horizontal lens flare across the sight.
            if flare > 0.01 {
                let f = 0.45 + 0.55 * flare
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: castColor(0xFF3A22, 0), location: 0),
                                                 .init(color: castColor(0xFF3A22, 0.85), location: 0.3),
                                                 .init(color: castColor(0xFFD2C4), location: 0.5),
                                                 .init(color: castColor(0xFF3A22, 0.85), location: 0.7),
                                                 .init(color: castColor(0xFF3A22, 0), location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .grid(x, y + 0.12, 10.5 * f, 0.62, u)
                    .opacity(Double(flare))
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: castColor(0xFF3A22, 0), location: 0),
                                                 .init(color: castColor(0xFF6A50, 0.9), location: 0.5),
                                                 .init(color: castColor(0xFF3A22, 0), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .grid(x, y + 0.12, 0.55, 4.6 * f, u)
                    .opacity(Double(flare))
                Circle().fill(castColor(0xFFF1EA)).grid(x, y + 0.12, 0.8, 0.8, u).opacity(Double(flare))
            }
        }
    }
}

/// The red sight: a beam from the lens, seen from the front — short when it points at you, long when it points away.
private struct TurretBeam: View {
    let u: CGFloat
    let x: CGFloat
    let y: CGFloat
    /// −1…1: out to the left … straight at you … out to the right.
    let yaw: CGFloat
    let strength: CGFloat

    var body: some View {
        let length = 9 * abs(yaw)
        let direction: CGFloat = yaw >= 0 ? 1 : -1
        ZStack(alignment: .topLeading) {
            TurretBeamShape(origin: CGPoint(x: x, y: y + 0.12), length: length, direction: direction, drop: 0.22, unit: u)
                .fill(LinearGradient(colors: [castColor(0xFF2A18, 0.95), castColor(0xFF2A18, 0.0)],
                                     startPoint: UnitPoint(x: x / 16, y: y / 16),
                                     endPoint: UnitPoint(x: (x + direction * length) / 16, y: y / 16)))
            // The hot spot where it leaves the lens.
            Circle().fill(castColor(0xFFC8B8)).grid(x, y + 0.12, 0.75, 0.75, u)
        }
        .opacity(Double(strength))
    }
}

private struct TurretBeamShape: Shape {
    let origin: CGPoint
    let length: CGFloat
    let direction: CGFloat
    let drop: CGFloat
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        let u = unit
        let end = CGPoint(x: origin.x + direction * length, y: origin.y + drop * length)
        var path = Path()
        path.move(to: CGPoint(x: origin.x * u, y: (origin.y - 0.28) * u))
        path.addLine(to: CGPoint(x: end.x * u, y: (end.y - 0.4) * u))
        path.addLine(to: CGPoint(x: end.x * u, y: (end.y + 0.4) * u))
        path.addLine(to: CGPoint(x: origin.x * u, y: (origin.y + 0.28) * u))
        path.closeSubpath()
        return path
    }
}

/// Three legs: two splayed at the front, one behind; knees bend as it folds down.
private struct TurretLegs: View {
    let u: CGFloat
    let bodyY: CGFloat
    let lift: CGFloat
    let crouch: CGFloat

    var body: some View {
        let hipY = 11.2 + bodyY
        ZStack(alignment: .topLeading) {
            // Back leg (shorter, in shadow).
            TurretLegShape(hip: CGPoint(x: 8, y: hipY), knee: CGPoint(x: 8, y: (hipY + 13.9) / 2), foot: CGPoint(x: 8, y: 13.9), unit: u)
                .stroke(castColor(0x3E4248), style: StrokeStyle(lineWidth: 0.7 * u, lineCap: .round, lineJoin: .round))
            ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                let up = max(0, side < 0 ? lift : -lift) * 0.7
                let foot = CGPoint(x: 8 + side * (3.5 + 0.5 * crouch), y: 14.35 - up)
                let knee = CGPoint(x: 8 + side * (3.0 + 0.8 * crouch), y: (hipY + foot.y) / 2 - 0.5)
                TurretLegShape(hip: CGPoint(x: 8 + side * 1.1, y: hipY), knee: knee, foot: foot, unit: u)
                    .stroke(LinearGradient(colors: [castColor(0xA3A9B0), castColor(0x5A6068)], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 0.75 * u, lineCap: .round, lineJoin: .round))
                Capsule().fill(LinearGradient(colors: [castColor(0x8A9098), castColor(0x50555C)], startPoint: .top, endPoint: .bottom))
                    .grid(foot.x + side * 0.15, foot.y, 1.6, 0.62, u)
            }
        }
    }
}

private struct TurretLegShape: Shape {
    let hip: CGPoint
    let knee: CGPoint
    let foot: CGPoint
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: hip.x * unit, y: hip.y * unit))
        path.addLine(to: CGPoint(x: knee.x * unit, y: knee.y * unit))
        path.addLine(to: CGPoint(x: foot.x * unit, y: foot.y * unit))
        return path
    }
}

/// A small squad-mate (sub-agents), lens turned towards the boss.
private struct TurretMini: View {
    let u: CGFloat
    let x: CGFloat
    let glow: CGFloat
    let look: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([-1.0, 1.0] as [CGFloat], id: \.self) { side in
                Capsule().fill(castColor(0x80868E)).rotationEffect(.degrees(Double(side) * 24)).grid(x + side * 0.75, 13.75, 0.55, 1.6, u)
            }
            TurretEgg()
                .fill(LinearGradient(colors: [.white, castColor(0xD9DCE0), castColor(0xA2A8AF)], startPoint: UnitPoint(x: 0.2, y: 0.1), endPoint: .bottomTrailing))
                .grid(x, 11.3, 2.7, 4.0, u)
            Capsule().fill(castColor(0x24272B)).grid(x + look * 0.6, 11.3, 0.4, 3.7, u)
            Circle().fill(castColor(0x0E0F11)).grid(x + look, 10.9, 1.3, 1.3, u)
            Circle().fill(castColor(0xFF3A22)).grid(x + look, 10.9, 0.72, 0.72, u).opacity(0.3 + 0.7 * Double(min(glow, 1)))
        }
    }
}

extension MascotVoice {
    /// Tiny, polite, childlike and a little sleepy; a sentry gun that would very much like to be your friend. Sweet
    /// on the surface, a gun underneath, and sorry about everything — even about being knocked over.
    static let turret = MascotVoice(
        start: ["Activated!", "Deploying! Please stand clear!", "Hello! Sentry mode activated.",
                "There you are! What are we doing?", "Target acquired! The target is a task.",
                "Pods out. Lens on. Feelings: happy!", "Oh, hi! Don't worry, I'm on your side!",
                "Canvassing… oh! It's you! Hello!", "Powering up! This is my favourite part!",
                "Who's there? Oh, it's work! Yay!", "I'm ready! I've been ready since Tuesday.",
                "Hello, friend! I'm unarmed. Mostly.", "Searching… task found! Locking on!",
                "Good morning! Or evening. I can't tell."],
        working: ["Searching…", "Scanning. Please hold very still.", "Is anyone there? Oh. Just bugs.",
                  "Sweeping the area. Politely.", "No targets. Only tasks. I prefer tasks.",
                  "I see you, bug. Please come out.", "Everything looks friendly from here!",
                  "La la la… guarding… la la…", "Sorry, just scanning you a little.",
                  "Target lost. Target found! Same one.", "I'm very helpful. And very small.",
                  "Beep! Sorry. That was me.", "Guarding your code. Stand back, bugs!",
                  "Don't mind my laser. It's friendly.", "Could you come over here? No? Okay!",
                  "Still looking! Still friendly!"],
        byActivity: [
            .read: ["Reading! I'm a very careful reader.", "Scanning lines… line… another line…",
                    "Is anyone in this file? Hello?", "Hello, file! Please don't move.",
                    "I see you, function. Hold still.", "So many words! I'll scan them all."],
            .write: ["A tiny edit! Sorry, file!", "Fixing things. Gently. No shooting.", "Writing it down! Neatly!",
                     "Dispensing product! It's code.", "Patching! Hold still, little line.",
                     "Typing with my pods! Very carefully!"],
            .run: ["Firing! A command, I mean. Just that.", "Pew pew! Sorry. It's only a test.",
                   "Running it! Please stand back!", "Executing! Gosh, that sounds scary.",
                   "Pods out! Terminal in my sights!", "Deploying! Please take cover. Kidding!"],
            .web: ["Is anybody out there? Online, I mean.", "Searching the web! Hello, internet!",
                   "Looking far, far away! Squinting!", "Hellooo, internet? Are you there?",
                   "Fetching! Like a good little turret!", "Canvassing the web. Very politely."],
            .delegate: ["Calling my friends! Hi, friends!", "The whole squad's here! Yay!",
                        "More turrets! Now we're a choir!", "Deploying friends! Everyone, be nice!",
                        "Squad, scan your sectors! Politely!", "My buddies will help! Say hello!"],
            .think: ["Hmm… thinking… with my lens…", "Searching… my own memory banks.",
                     "Thinking very hard! Is it working?", "Processing. Like thinking, but beepier.",
                     "Hold on, I'm having a thought!", "Let me think… okay… still thinking…"],
        ],
        done: ["All done! Did I do good?", "Finished! Folding up now. Thank you!", "Target… completed! Hooray!",
               "Resting. Thank you for your time.", "Hibernating… just kidding! It's done!",
               "Sleep mode activated. Good job, us!", "Mission complete! Nobody got hurt!",
               "Yay! We did it! Well, you did. And me!", "Done! I'm so happy I could beep!",
               "There you go! Have a lovely day!", "Dispensing product! It's ready!",
               "Ta-da! I hope you like it!", "Complete! May I have a little nap?",
               "No hard feelings? Only good ones!"],
        doneFailed: ["Oh no… it didn't work. I'm so sorry!", "Oops! The test said no.",
                     "Something failed. It wasn't me, was it?", "Uh-oh. Red lights. Not my red light.",
                     "I don't blame you. I blame the tests.", "Malfunction! In the code, not in me!",
                     "That went wrong. Try again? Please?", "Oh dear. Should I hide behind a box?",
                     "Target missed. Sorry! I'll aim better.", "It broke! I didn't shoot it, I promise!"],
        doneBlocked: ["I wasn't allowed. Sorry!", "Access denied! That's okay. I understand.",
                      "They said no. I'll wait here.", "Blocked! I didn't mean to bother anyone.",
                      "A rule stopped me. Rules are important!", "Couldn't do it. Permission says no-no.",
                      "Halt! Oh, that was for me. Okay.", "No entry! I'm not dangerous, I promise!"],
        approval: ["Hello? Could you come over here?", "I need your permission! Pretty please?",
                   "Um… may I proceed? I'll be gentle.", "Waiting for your OK! I'm very patient!",
                   "Psst! Your turn! I need a yes!", "May I? I promise I'll be careful!",
                   "Requesting approval… politely!", "There you are! Quick question?",
                   "Target acquired: you! I need a yes!", "Is anyone there? It's important!"],
        reminder: ["Are you still there?", "Hello? …Hello?", "Still there? I'm still here!",
                   "I'll just wait. Quietly. Forever.", "Searching… for you. Where did you go?",
                   "You forgot me? I don't blame you.", "Hibernating… no! Not yet! Still waiting!",
                   "I'm getting sleepy… please say yes…", "Canvassing… canvassing… is that you?"],
        poked: ["Hi!", "There you are!", "I see you!", "Who's there? Oh, it's you!",
                "Hehe! That tickles my lens!", "Boop! Are we friends?", "Did you need something?",
                "Hello! I'm not dangerous! Mostly!", "Oh! You found me!", "Careful! I'm very wobbly!",
                "Target acquired! Hello, target!", "Gotcha! …Sorry. Habit."],
        annoyed: ["Ow! Please stop!", "Hey! That's my eye!", "I'm going to fall over! Please!",
                  "Stop shaking me, please!", "Put me down! …Oh. I am down.", "Please! I'm very fragile!",
                  "Ouch! I'm just a little turret!", "Ow ow ow. Was that necessary?",
                  "Whoa! I'm a precision instrument!"],
        limit: [
            .warning: ["Uh-oh! Our power's running low!", "Eighty percent used! Eek!", "Should we slow down? Just asking!",
                       "Ammo's getting low! I mean… tokens!", "Careful! We've used most of our budget!",
                       "Rationing my pew-pews. Just in case.", "Low on juice! Please aim carefully!"],
            .critical: ["Almost empty! I'm scared!", "Critical! Please don't make me shut down!",
                        "Only a tiny bit left! Use it wisely!", "Low power… so… sleepy…",
                        "Red alert! A small, polite red alert!", "Hibernation imminent. Make it count!",
                        "Nearly out! One more pew, maybe two."],
        ],
        meltdown: ["Whoa! Whoa! …I'm okay. Sorry!", "I'm falling! Sorry! Sorry!", "Critical error! …Sorry about that.",
                   "Tipped over. I don't blame you.", "Oops… I fell. Please don't be mad.",
                   "Ow… I'm on my side now. Hi…", "Malfunctioning… shutting down… sorry…",
                   "No hard feelings! …Ow."],
        sulk: ["…Hello? No. Not talking.", "Sleep mode. Go away.", "Hmph. Sentry mode: grumpy.",
               "Not friends right now.", "*looks the other way*", "I'm still a bit dizzy. And mad.",
               "Sorry. I'm sulking. Politely.", "I do blame you. A little."]
    )
}

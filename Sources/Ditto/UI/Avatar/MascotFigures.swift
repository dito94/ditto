import SwiftUI

// Drawings of the pop-culture mascots on the 16 × 16 grid (see `MascotView`). Each reads the shared pose and the
// clock (`s.time`, seconds) for continuous motion while it works. Homages drawn for this personal build.

private func hex(_ value: UInt32, _ alpha: Double = 1) -> Color {
    Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255, opacity: alpha)
}

private func clamp(_ x: CGFloat, _ lo: CGFloat = 0, _ hi: CGFloat = 1) -> CGFloat { min(max(x, lo), hi) }

// MARK: - HAL 9000

/// The camera eye: chrome bezel, black glass, a red iris that breathes while it works and flares when it needs you.
struct HALFigure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit, p = s.pose
        let breathe = s.working ? 0.5 + 0.5 * sin(s.time * 2 * .pi / 1.8) : 0.45
        let flicker = s.attention ? 0.82 + 0.18 * sin(s.time * 2 * .pi * 2.5) : 1
        // Meltdown (`collapse`): he powers down, the eye fading all the way to black.
        // Facepalm (a bad finish): he dims, a dark lid slides down over the eye, the iris looks down and away.
        let glow = clamp((0.5 + 0.3 * breathe + 0.35 * p.alert + 0.35 * p.special + 0.2 * p.happy) * (1 - 0.8 * p.sleepy) * flicker, 0.12, 1.2) * (1 - p.collapse) * (1 - 0.5 * p.facepalm)
        let iris = (5.2 + 1.6 * glow) * (1 - 0.3 * p.collapse)
        ZStack(alignment: .topLeading) {
            // Chrome bezel and its inner black ring.
            Circle()
                .fill(LinearGradient(colors: [hex(0xF4F6F9), hex(0xB4BBC4), hex(0x5C636C)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(.black.opacity(0.55), lineWidth: 0.25 * u))
                .grid(8, 8, 13.4, 13.4, u)
            Circle().fill(hex(0x0A0A0B)).grid(8, 8, 10.6, 10.6, u)
            // Red light spilling on the glass (fixed gradient; only its opacity follows the glow).
            Circle()
                .fill(RadialGradient(colors: [hex(0xFF2A12, 0.55), .clear], center: .center, startRadius: 0, endRadius: 5.3 * u))
                .grid(8, 8, 10.6, 10.6, u)
                .opacity(min(glow, 1))
            // The iris: white-hot centre, amber, red, dark rim.
            Circle()
                .fill(RadialGradient(
                    colors: [hex(0xFFF6D0), hex(0xFFC24A), hex(0xFF2A12), hex(0x7A0000), hex(0x150000)],
                    center: .center, startRadius: 0, endRadius: 3.4 * u
                ))
                .frame(width: 6.8 * u, height: 6.8 * u)
                .scaleEffect(x: iris / 6.8, y: iris / 6.8 * max(p.eyeOpen, 0.08))
                .position(x: (8 + p.look.width * 0.45 - 0.6 * p.facepalm) * u, y: (8 + p.look.height * 0.45 + 0.7 * p.facepalm) * u)
                .opacity((0.3 + 0.7 * min(glow, 1)) * (1 - p.collapse))
            if p.facepalm > 0.01 {
                Rectangle().fill(hex(0x0A0A0B))
                    .frame(width: 10.6 * u, height: 10.6 * u * 0.5 * p.facepalm)
                    .frame(width: 10.6 * u, height: 10.6 * u, alignment: .top)
                    .clipShape(Circle())
                    .position(x: 8 * u, y: 8 * u)
            }
            // Reflection on the glass.
            Ellipse().fill(.white.opacity(0.26)).rotationEffect(.degrees(-35)).grid(5.4, 5.0, 3.4, 1.3, u)
            Circle().fill(.white.opacity(0.35)).grid(10.9, 10.6, 0.7, 0.7, u)
            if s.activity == .delegate {
                // Other units of the series, watching (powering down with him in a meltdown).
                ForEach([1.6, 14.4], id: \.self) { x in
                    Circle().fill(RadialGradient(colors: [hex(0xFFC24A), hex(0xFF2A12), hex(0x300000)], center: .center, startRadius: 0, endRadius: 0.9 * u))
                        .overlay(Circle().strokeBorder(hex(0xB4BBC4), lineWidth: 0.3 * u))
                        .grid(x, 13.4, 2.2, 2.2, u)
                        .opacity(1 - p.collapse)
                }
            }
        }
    }
}

// MARK: - WALL-E

/// Rusty yellow compactor on treads, binocular eyes on a neck. Compacts while working; eyes rise when he's curious or
/// pleased, sink when he powers down; EVE floats by for sub-agents.
struct WallEFigure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit, p = s.pose
        let compact = s.working ? CGFloat(sin(s.time * 2 * .pi / 0.9)) : 0
        // Meltdown (`collapse`): he folds into his cube — eyes down into the body, arms in, onto the ground.
        let fold = p.collapse
        let rise = 0.9 * p.alert + 0.8 * p.happy - 1.7 * p.sleepy + 0.4 * p.special - 4.2 * fold
        let eyesY = 3.9 - rise
        let sink = 1.9 * fold
        let tiltEyes = 10 + 14 * Double(p.special) - 6 * Double(p.alert)
        ZStack(alignment: .topLeading) {
            // Treads (tucked under him when he folds up).
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous)
                    .fill(LinearGradient(colors: [hex(0x55575B), hex(0x2B2C2E)], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        HStack(spacing: 0.55 * u) { ForEach(0..<8, id: \.self) { _ in Rectangle().fill(.black.opacity(0.35)).frame(width: 0.22 * u) } }
                            .padding(.vertical, 0.35 * u)
                            .offset(x: s.working || s.walking ? CGFloat((s.time * (s.walking ? 3.2 : 1.6)).truncatingRemainder(dividingBy: 1)) * 0.77 * u : 0)
                            .clipped()
                    )
                    .grid(8, 13.5, 11.2, 2.4, u)
                ForEach([3.2, 12.8], id: \.self) { x in
                    Circle().fill(hex(0x8A8D92)).overlay(Circle().fill(hex(0x3A3B3E)).padding(0.45 * u)).grid(x, 13.5, 2.0, 2.0, u)
                }
            }
            .scaleEffect(x: 1 - 0.3 * fold, y: 1 - 0.6 * fold, anchor: UnitPoint(x: 0.5, y: 14.7 / 16))
            // Arms (grabbers), up when he's pleased.
            ForEach([false, true], id: \.self) { right in
                RoundedRectangle(cornerRadius: 0.3 * u).fill(hex(0x8E9196))
                    .grid(right ? 13.2 : 2.8, 10.4, 2.4, 0.8, u)
                    .rotationEffect(.degrees((right ? -1 : 1) * Double(-40 * p.happy + 8 * compact)),
                                    anchor: UnitPoint(x: (right ? 12.0 : 4.0) / 16, y: 10.4 / 16))
                    .offset(y: sink * u)
                    .opacity(1 - fold)
            }
            // The body: a rusty cube that squeezes while compacting.
            ZStack {
                RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                    .fill(LinearGradient(colors: [hex(0xEDC060), hex(0xC8902C), hex(0x8E5E1C)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous).strokeBorder(hex(0x5A3A10, 0.6), lineWidth: 0.22 * u)
                // Front hatch with the charge meter.
                RoundedRectangle(cornerRadius: 0.25 * u).fill(hex(0x6B4716, 0.45)).padding(.horizontal, 1.1 * u).padding(.top, 2.6 * u).padding(.bottom, 0.7 * u)
                HStack(spacing: 0.18 * u) {
                    ForEach(0..<5, id: \.self) { i in
                        let lit = s.working ? (Int(s.time * 3) % 6) > i : i < 4
                        RoundedRectangle(cornerRadius: 0.08 * u).fill(lit ? hex(0xFFE04A) : hex(0x3A2A10, 0.6)).frame(width: 0.55 * u, height: 0.7 * u)
                    }
                }
                .offset(y: -1.6 * u)
                // Rust.
                Circle().fill(hex(0x7A3E12, 0.35)).frame(width: 1.0 * u).offset(x: -2.2 * u, y: 1.9 * u)
                Circle().fill(hex(0x7A3E12, 0.3)).frame(width: 0.6 * u).offset(x: 2.4 * u, y: -0.4 * u)
            }
            .grid(8, 9.6, 7.4, 6.0, u)
            .scaleEffect(x: 1 + 0.04 * compact, y: 1 - 0.05 * compact, anchor: UnitPoint(x: 0.5, y: 12.6 / 16))
            .offset(y: sink * u)
            // Neck.
            Capsule().fill(hex(0x7E8187)).grid(8, (eyesY + 6.6) / 2 + 0.4, 0.8, max(0.6, 6.6 - eyesY), u)
                .opacity(1 - fold)
            // Binocular eyes.
            ForEach([false, true], id: \.self) { right in
                ZStack {
                    RoundedRectangle(cornerRadius: 0.9 * u, style: .continuous)
                        .fill(LinearGradient(colors: [hex(0xB9BEC4), hex(0x6E747B)], startPoint: .top, endPoint: .bottom))
                    Circle().fill(hex(0x121416)).frame(width: 1.9 * u)
                        .overlay(Circle().fill(hex(0x3B5A6E)).frame(width: 0.9 * u).offset(x: p.look.width * 0.25 * u, y: p.look.height * 0.25 * u))
                        .overlay(alignment: .topTrailing) { Circle().fill(.white.opacity(0.85)).frame(width: 0.45 * u).offset(x: -0.25 * u, y: 0.3 * u) }
                        .scaleEffect(x: 1, y: max(p.eyeOpen * (1 - 0.85 * p.sleepy), 0.08))
                }
                .grid(right ? 9.85 : 6.15, eyesY, 3.3, 2.7, u)
                .rotationEffect(.degrees(right ? -tiltEyes : tiltEyes), anchor: UnitPoint(x: (right ? 9.85 : 6.15) / 16, y: (eyesY + 1.2) / 16))
                .opacity(clamp((1 - fold) / 0.3)) // still peeking out at 0.72
            }
            // Facepalm: a grabber comes up over his right eye, and his eyes sag.
            if p.facepalm > 0.01, fold < 0.001 {
                RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                    .fill(LinearGradient(colors: [hex(0xA4A8AD), hex(0x6E7378)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous).strokeBorder(.black.opacity(0.35), lineWidth: 0.2 * u))
                    .grid(9.9, eyesY + 0.3 + (1 - p.facepalm) * 5, 3.6, 1.6, u)
                    .rotationEffect(.degrees(-14), anchor: UnitPoint(x: 9.9 / 16, y: (eyesY + 0.3) / 16))
                    .opacity(min(1, p.facepalm * 1.6))
            }
            // The cube and EVE stay out of his meltdown: he folds up alone.
            if s.working, s.activity != .delegate, fold < 0.001 {
                // A freshly compacted cube.
                RoundedRectangle(cornerRadius: 0.25 * u).fill(LinearGradient(colors: [hex(0xA7865A), hex(0x6A5232)], startPoint: .top, endPoint: .bottom))
                    .grid(14.6, 13.8 - 0.3 * max(0, compact), 1.6, 1.6, u)
            }
            if s.activity == .delegate, fold < 0.001 {
                // EVE, floating by.
                Ellipse().fill(LinearGradient(colors: [.white, hex(0xD6DCE4)], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().fill(hex(0x0C1220)).frame(width: 1.6 * u, height: 0.8 * u).offset(y: -0.5 * u)
                        .overlay(HStack(spacing: 0.3 * u) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(hex(0x56C8FF)).frame(width: 0.45 * u, height: 0.25 * u) } }.offset(y: -0.5 * u)))
                    .grid(14.3, 5.2 + 0.5 * sin(s.time * 2.2), 2.6, 3.4, u)
            }
        }
    }
}

// MARK: - R2-D2

/// White-and-blue astromech: the dome turns (its eye sweeps), the logic lights blink, he rocks when excited.
struct R2D2Figure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit, p = s.pose
        // Looking turns the dome even while working (sulking: turned right round, the eye facing away).
        let dome = (s.working ? s.time * 1.5 : 0) + Double(p.look.width) * 0.9 + Double(p.special) * 2 * .pi + Double(p.facepalm) * 2.6
        let eyeX = 8 + 2.3 * CGFloat(sin(dome))
        let eyeFront = cos(dome) > -0.2
        let blink = (s.working || s.attention) ? (sin(s.time * (s.attention ? 14 : 7)) > 0) : true
        // Excited or alarmed he rocks; walking he waddles foot to foot; a bad finish, he droops forward.
        let rock = ((p.happy > 0.5 || s.attention) ? 5 * sin(s.time * (s.attention ? 9 : 7)) : 0)
            + (s.walking ? 6 * sin(s.time * 10) : 0) + 7 * Double(p.facepalm)
        // Meltdown (`collapse`): he keels over and his lights go out.
        let dim = (1 - 0.7 * Double(p.sleepy)) * (1 - Double(p.collapse))
        let unlit = 0.25 * (1 - Double(p.collapse))
        ZStack(alignment: .topLeading) {
            // Outer legs and feet.
            ForEach([3.5, 12.5], id: \.self) { x in
                RoundedRectangle(cornerRadius: 0.5 * u).fill(LinearGradient(colors: [.white, hex(0xC9CED6)], startPoint: .leading, endPoint: .trailing))
                    .overlay(RoundedRectangle(cornerRadius: 0.2 * u).fill(hex(0x2C5DB8)).padding(.horizontal, 0.45 * u).padding(.vertical, 1.4 * u))
                    .grid(x, 10.6, 1.7, 6.2, u)
                RoundedRectangle(cornerRadius: 0.3 * u).fill(hex(0x9AA1AA)).grid(x, 14.1, 2.4, 1.0, u)
            }
            ZStack(alignment: .topLeading) {
                // Body: a cylinder, lit from the left.
                RoundedRectangle(cornerRadius: 0.9 * u, style: .continuous)
                    .fill(LinearGradient(colors: [hex(0xBFC5CE), .white, hex(0xE3E7EC), hex(0x9AA2AC)], startPoint: .leading, endPoint: .trailing))
                    .grid(8, 10.1, 7.0, 7.4, u)
                // Blue panels, vents.
                RoundedRectangle(cornerRadius: 0.2 * u).fill(hex(0x2C5DB8)).grid(6.4, 9.6, 1.4, 2.6, u)
                RoundedRectangle(cornerRadius: 0.2 * u).fill(hex(0x2C5DB8)).grid(9.6, 9.0, 1.8, 1.2, u)
                VStack(spacing: 0.3 * u) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(hex(0x8C94A0)).frame(height: 0.25 * u) } }.grid(9.6, 11.4, 1.8, 1.4, u)
                Capsule().fill(hex(0x2C5DB8)).grid(8, 13.2, 4.8, 0.5, u)
                // Logic lights.
                Circle().fill(hex(0xFF3B30, blink ? dim : unlit)).grid(6.4, 12.0, 0.7, 0.7, u)
                Circle().fill(hex(0x4FB3FF, blink ? unlit : dim)).grid(7.3, 12.0, 0.7, 0.7, u)
                // Dome.
                DomeShape()
                    .fill(LinearGradient(colors: [hex(0xF2F4F7), hex(0xB7BEC7), hex(0x7F8893)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .grid(8, 4.7, 7.6, 3.9, u)
                // Dome panels, turning with it.
                ForEach(0..<3, id: \.self) { i in
                    let a = dome + Double(i) * 2.1
                    if cos(a) > 0 {
                        RoundedRectangle(cornerRadius: 0.15 * u).fill(hex(0x2C5DB8))
                            .grid(8 + 2.6 * CGFloat(sin(a)), 4.9, 1.1 * CGFloat(cos(a)) + 0.2, 1.0, u)
                    }
                }
                Capsule().fill(hex(0x2C5DB8)).grid(8, 6.3, 7.4, 0.45, u)
                // The eye.
                if eyeFront {
                    Circle().fill(hex(0x0B0D10)).grid(eyeX, 4.0, 1.5, 1.5, u)
                        .overlay(Circle().fill(hex(0xFF3B30, dim)).grid(eyeX + 0.25, 3.8, 0.45, 0.45, u))
                        .scaleEffect(x: 1, y: max(p.eyeOpen, 0.1), anchor: UnitPoint(x: eyeX / 16, y: 4.0 / 16))
                }
                // Holo-projector beam when he needs you.
                if s.attention {
                    Path { path in
                        path.move(to: CGPoint(x: 10.6 * u, y: 4.6 * u))
                        path.addLine(to: CGPoint(x: 15.6 * u, y: 1.0 * u))
                        path.addLine(to: CGPoint(x: 15.6 * u, y: 6.4 * u))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [hex(0x9FE2FF, 0.85), hex(0x7FD4FF, 0.15)], startPoint: .leading, endPoint: .trailing))
                    .opacity(0.6 + 0.4 * sin(s.time * 6))
                }
            }
            .rotationEffect(.degrees(rock), anchor: UnitPoint(x: 0.5, y: 13.8 / 16))
        }
        // Keeled over onto his left foot (outwards, clear of the notch).
        .rotationEffect(.degrees(-38 * Double(p.collapse)), anchor: UnitPoint(x: 2.4 / 16, y: 14.6 / 16))
    }
}

private struct DomeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.minY - rect.height * 0.3),
                      control2: CGPoint(x: rect.maxX, y: rect.minY - rect.height * 0.3))
        path.closeSubpath()
        return path
    }
}

// MARK: - Pac-Man

/// Chomps through a line of dots while working; a ghost chases him for sub-agents and turns blue when he's done.
struct PacManFigure: View {
    let s: MascotScene

    private static let ghostColors = [hex(0xFF2E2E), hex(0xFFB8DE), hex(0x2EE6FF), hex(0xFFB852)]

    var body: some View {
        let u = s.unit, p = s.pose
        let chomp = s.working || s.walking ? abs(sin(s.time * .pi * 4.4)) : 0
        // Meltdown (`collapse`): the arcade death — mouth turned up (to 0.2), then opening all the way round (to 1).
        let dying = p.collapse
        // Can reach 0 (needs you, asleep): PacShape then draws him shut, a whole disc.
        let mouth = dying > 0.001
            ? 0.28 + (PacShape.gone - 0.28) * clamp((dying - 0.2) / 0.8)
            : clamp(0.28 + 0.62 * chomp + 0.7 * p.special - 0.3 * p.alert - 0.3 * p.sleepy - 0.3 * p.facepalm, 0, 0.95)
        let facingLeft = p.look.width < -0.3
        // Done, but… (`worried`: half asleep and looking down): his mouth is shut then, and a plain dot eye on a shut
        // disc reads as asleep or needs-you. A heavy lid and a brow raised at the front say it went badly.
        let glum = p.sleepy > 0.3 && p.sleepy <= 0.6 && p.look.height > 0.3 && p.alert < 0.5
        let eaten = (s.time * 2.2).truncatingRemainder(dividingBy: 1)
        ZStack(alignment: .topLeading) {
            if s.working, dying < 0.001 {
                ForEach(0..<3, id: \.self) { i in
                    let x = 13.2 + (CGFloat(i) - CGFloat(eaten)) * 1.7
                    if x > 12.6 {
                        Circle().fill(hex(0xFFD7B0)).grid(facingLeft ? 16 - x : x, 9.0, 0.8, 0.8, u)
                    }
                }
            }
            if s.activity == .delegate || p.happy > 0.6, dying < 0.001 {
                // One ghost in his lane, right behind him (drawn before him, so his back overlaps its edge). The old
                // column of three 2-unit ghosts read as a dashed line beside him at notch size.
                let frightened = p.happy > 0.6
                let color = frightened ? hex(0x2B3BFF) : Self.ghostColors[Int(max(s.time, 0) / 2.5) % Self.ghostColors.count]
                GhostView(color: color, frightened: frightened, unit: u * 0.85)
                    .scaleEffect(x: facingLeft ? -1 : 1) // eyes on him
                    .position(x: (facingLeft ? 14.6 : 1.4) * u, y: (9.4 + 0.25 * CGFloat(sin(s.time * 5))) * u)
            }
            ZStack(alignment: .topLeading) {
                PacShape(mouth: mouth)
                    .fill(RadialGradient(colors: [hex(0xFFF27A), hex(0xFFD21F), hex(0xE0A800)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 6 * u))
                    .grid(8, 9, 10.6, 10.6, u)
                    .rotationEffect(.degrees(-90 * Double(clamp(dying / 0.2))), anchor: UnitPoint(x: 0.5, y: 9 / 16))
                // Eye (none on the dying sprite).
                Group {
                    if p.sleepy > 0.6 || p.eyeOpen < 0.3 || p.facepalm > 0.5 {
                        Capsule().fill(.black).grid(8.4, 5.9, 1.3, 0.35, u)
                    } else if p.alert > 0.5 {
                        Circle().fill(.white).overlay(Circle().fill(.black).padding(0.35 * u)).grid(8.4, 5.9, 1.7, 1.7, u)
                    } else if glum {
                        Capsule().fill(.black).grid(8.4, 5.9 + 0.6 * p.look.height, 1.2, 0.6, u)
                        Capsule().fill(.black).rotationEffect(.degrees(-22)).grid(8.1, 4.75, 1.5, 0.38, u)
                    } else {
                        Circle().fill(.black).grid(8.4, 5.9, 1.1, 1.1, u)
                    }
                }
                .opacity(dying > 0.001 ? 0 : 1)
            }
            .scaleEffect(x: facingLeft ? -1 : 1, y: 1, anchor: .center)
            if p.facepalm > 0.3, dying < 0.001 {
                // A bad finish: a sweat drop on his brow.
                PacSweat().fill(LinearGradient(colors: [hex(0xBFE9FF), hex(0x5AB8F0)], startPoint: .top, endPoint: .bottom))
                    .grid(facingLeft ? 4.6 : 11.4, 4.2, 1.4, 2.0, u)
                    .opacity(min(1, (p.facepalm - 0.3) * 2.5))
            }
            if p.ready > 0.01 {
                // "READY!" in the arcade's yellow, in his place, before he pops back.
                Text("READY!")
                    .font(.system(size: 4.2 * u, weight: .black, design: .monospaced))
                    .foregroundStyle(hex(0xFFE81A))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .grid(8, 9.4, 15.8, 5.6, u)
                    .opacity(p.ready)
            }
        }
        // He turns round in one frame, like the arcade sprite: animated, the flip squeezed him (and moved the ghost
        // and dots) through a vertical line.
        .animation(nil, value: facingLeft)
    }
}

/// A circle missing a wedge (the mouth), facing right. `mouth` 0…1 = closed…wide.
private struct PacShape: Shape {
    /// Below this the mouth is drawn shut (a whole disc): a sliver of a wedge renders as a dark hairline from his
    /// centre to his rim, which reads as a scratch, not a mouth (6.3° half-angle ≈ 2 pt at the rim at notch size).
    static let shut: CGFloat = 0.24 // every resting mouth is ≥ 0.28 or < 0.15: only in-between frames snap shut
    /// Open all the way round (180° each side): nothing left of him (the end of his death).
    static let gone: CGFloat = 180 / 42

    var mouth: CGFloat
    var animatableData: CGFloat {
        get { mouth }
        set { mouth = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        guard mouth >= Self.shut else {
            return Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
        }
        let half = Angle.degrees(Double(mouth) * 42)
        guard half.degrees < 179 else { return Path() }
        var path = Path()
        path.move(to: c)
        path.addArc(center: c, radius: radius, startAngle: half, endAngle: .degrees(360) - half, clockwise: false)
        path.closeSubpath()
        return path
    }
}

private struct GhostView: View {
    let color: Color
    let frightened: Bool
    let unit: CGFloat

    var body: some View {
        let u = unit
        ZStack {
            GhostShape().fill(color)
            if frightened {
                HStack(spacing: 0.9 * u) { ForEach(0..<2, id: \.self) { _ in Circle().fill(hex(0xFFD7B0)).frame(width: 0.6 * u) } }.offset(y: -0.4 * u)
            } else {
                HStack(spacing: 0.5 * u) {
                    ForEach(0..<2, id: \.self) { _ in
                        Ellipse().fill(.white).frame(width: 1.0 * u, height: 1.25 * u)
                            .overlay(Circle().fill(hex(0x2140FF)).frame(width: 0.55 * u).offset(x: 0.18 * u))
                    }
                }
                .offset(y: -0.45 * u)
            }
        }
        .frame(width: 3.6 * u, height: 3.8 * u)
    }
}

private struct GhostShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        // Wavy hem.
        let step = rect.width / 4
        for i in 0..<4 {
            let x = rect.maxX - CGFloat(i) * step
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY - step * 0.6))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Marvin

/// The paranoid android: a big round head, heavy-lidded eyes, a hunch and long dangling arms. Always a little slumped;
/// his signature move is the long sigh.
struct MarvinFigure: View {
    let s: MascotScene

    var body: some View {
        let u = s.unit, p = s.pose
        let shuffle = s.working || s.walking ? CGFloat(sin(s.time * (s.walking ? 5 : 1.7))) * 0.35 : 0
        let bob = s.working || s.walking ? CGFloat(sin(s.time * (s.walking ? 10 : 3.4))) * 0.12 : 0
        let droop = 0.5 + 0.9 * p.sleepy - 0.55 * p.alert + 1.1 * p.special - 0.2 * p.happy + 0.6 * p.facepalm
        let openness = clamp((0.42 + 0.33 * p.alert + 0.15 * p.happy - 0.45 * p.sleepy - 0.25 * p.special) * p.eyeOpen, 0.04, 0.95)
        let headY = 5.5 + droop + bob
        let sway = s.working ? 7 * sin(s.time * 1.7) : Double(p.special) * -8
        ZStack(alignment: .topLeading) {
            // Legs.
            ForEach([7.0, 9.0], id: \.self) { x in
                Capsule().fill(LinearGradient(colors: [hex(0xD9DCE1), hex(0x9BA1A9)], startPoint: .leading, endPoint: .trailing))
                    .grid(x + shuffle * 0.5, 13.3, 0.9, 3.0, u)
            }
            // Torso: small and hunched.
            RoundedRectangle(cornerRadius: 1.2 * u, style: .continuous)
                .fill(LinearGradient(colors: [hex(0xEEF0F3), hex(0xB4BAC2)], startPoint: .top, endPoint: .bottom))
                .grid(8 + shuffle, 10.9, 4.6, 3.6, u)
            // Long arms, dangling.
            ForEach([false, true], id: \.self) { right in
                let x: CGFloat = (right ? 10.3 : 5.7) + shuffle
                Capsule().fill(LinearGradient(colors: [hex(0xDDE0E5), hex(0xA2A8B0)], startPoint: .top, endPoint: .bottom))
                    .grid(x, 11.9, 0.75, 4.4, u)
                    // Facepalm: the right hand comes up to his forehead.
                    .rotationEffect(.degrees((right ? -1 : 1) * (4 + sway) + (right ? 158 * Double(p.facepalm) : 0)), anchor: UnitPoint(x: x / 16, y: 9.8 / 16))
            }
            // The head.
            ZStack {
                Circle().fill(RadialGradient(colors: [.white, hex(0xD3D7DD), hex(0x8E959E)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 4.6 * u))
                ForEach([false, true], id: \.self) { right in
                    ZStack(alignment: .top) {
                        Ellipse().fill(LinearGradient(colors: [hex(0x2A2E35), hex(0x07080A)], startPoint: .top, endPoint: .bottom))
                            .overlay(alignment: .topTrailing) { Circle().fill(.white.opacity(0.45)).frame(width: 0.45 * u).offset(x: -0.45 * u, y: 0.35 * u) }
                        // Heavy eyelid.
                        Rectangle().fill(hex(0xCFD3D9)).frame(height: 1.7 * u * (1 - openness))
                    }
                    .frame(width: 2.4 * u, height: 1.7 * u)
                    .clipShape(Ellipse())
                    .offset(x: (right ? 1.55 : -1.55) * u + p.look.width * 0.2 * u, y: 0.5 * u + p.look.height * 0.15 * u)
                    .rotationEffect(.degrees(right ? 16 : -16)) // inner corners up: gloomy, not cross
                }
            }
            .grid(8 + shuffle * 1.2, headY, 8.4, 8.4, u)
            .rotationEffect(.degrees(Double(-4 * shuffle) + Double(p.special) * 6), anchor: UnitPoint(x: 0.5, y: 0.6))
        }
        // Meltdown (`collapse`): lies down flat on the floor, head outwards.
        .rotationEffect(.degrees(-90 * Double(p.collapse)), anchor: UnitPoint(x: 0.5, y: 11 / 16))
        .offset(y: 0.6 * p.collapse * u)
    }
}

// MARK: - Soot sprites

/// A huddle of soot sprites: fuzzy black balls with big eyes. They hop in turn while working (one carries a star
/// candy), more of them come out for sub-agents, and they scatter when you hover.
struct SootFigure: View {
    let s: MascotScene

    private static let crew: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (4.2, 11.4, 5.4), (8.4, 10.2, 6.4), (12.3, 11.6, 5.0), (1.6, 13.2, 3.0), (14.6, 13.3, 2.8),
    ]
    /// Where each one runs off to in a meltdown (`collapse` 1: past the edges); at 0.4 they peek back in.
    private static let flee: [CGSize] = [
        CGSize(width: -16, height: 0), CGSize(width: 0, height: -22), CGSize(width: 16, height: 0),
        CGSize(width: -14, height: 0), CGSize(width: 14, height: 0),
    ]

    var body: some View {
        let u = s.unit, p = s.pose
        let count = s.activity == .delegate ? 5 : 3
        ZStack(alignment: .topLeading) {
            // Back row first (smaller y), so no sprite hides another's eyes.
            ForEach(Array(0..<count).sorted { Self.crew[$0].y < Self.crew[$1].y }, id: \.self) { i in
                let m = Self.crew[i]
                let phase = s.time * 2 * .pi * 1.3 + Double(i) * 2.1
                let hop: CGFloat = s.working || s.walking ? CGFloat(max(0, sin(phase * (s.walking ? 1.8 : 1)))) * 1.2 : (s.attention ? CGFloat(max(0, sin(phase * 1.6))) * 0.8 : 0)
                let scatter = p.special * (CGFloat(i) - 1) * 1.4
                let huddle = (p.sleepy + 0.6 * p.facepalm) * (8 - m.x) * 0.25
                SootSprite(size: m.size, pose: p, unit: u)
                    .position(x: (m.x + scatter + huddle + Self.flee[i].width * p.collapse) * u,
                              y: (m.y - hop + Self.flee[i].height * p.collapse) * u)
            }
            if s.working, p.collapse < 0.01 {
                // Star candy carried above the middle one (dropped when they scatter).
                let lift = CGFloat(max(0, sin(s.time * 2 * .pi * 1.3 + 2.1))) * 1.2
                Sparkle().fill(Color(hue: (s.time * 0.15).truncatingRemainder(dividingBy: 1), saturation: 0.45, brightness: 1))
                    .grid(8.4, 5.8 - lift, 2.1, 2.1, u)
            }
            if p.happy > 0.6 {
                ForEach(0..<6, id: \.self) { i in
                    Sparkle().fill(Color(hue: Double(i) / 6, saturation: 0.4, brightness: 1))
                        .grid(2 + CGFloat(i) * 2.4, 4 + CGFloat((i * 7) % 4), 1.2, 1.2, u)
                        .opacity(p.happy)
                }
            }
        }
    }
}

private struct SootSprite: View {
    let size: CGFloat
    let pose: MascotPose
    let unit: CGFloat

    var body: some View {
        let u = unit, d = size * u
        let wide = 1 + 0.25 * pose.alert
        ZStack {
            Circle().fill(hex(0x141414))
            // Fuzz: a dotted ring of round caps around the edge.
            Circle().stroke(hex(0x141414), style: StrokeStyle(lineWidth: d * 0.16, lineCap: .round, dash: [0.001, d * 0.13]))
                .padding(d * 0.04)
            HStack(spacing: d * 0.1) {
                ForEach(0..<2, id: \.self) { _ in
                    if pose.sleepy > 0.6 || pose.eyeOpen < 0.3 || pose.facepalm > 0.5 {
                        Capsule().fill(.white.opacity(0.85)).frame(width: d * 0.26, height: d * 0.06)
                    } else {
                        Circle().fill(.white).frame(width: d * 0.3 * wide)
                            .overlay(Circle().fill(.black).frame(width: d * 0.14)
                                .offset(x: pose.look.width * d * 0.06, y: pose.look.height * d * 0.06))
                    }
                }
            }
            .offset(y: -d * 0.04)
        }
        .frame(width: d, height: d)
    }
}

/// Pac-Man's sweat drop (a bad finish): round at the bottom, pointed at the top.
private struct PacSweat: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = rect.width / 2
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.45))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.45))
        path.closeSubpath()
        return path
    }
}

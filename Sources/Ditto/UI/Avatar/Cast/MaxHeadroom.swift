import SwiftUI

// Max Headroom: drawing and voice. Homage for this personal build (not the show's art): a slick-haired TV host in dark
// shades and a huge grin, broadcasting out of a little CRT while neon lines wheel behind him. His signature is the
// glitch-stutter (the head jerks sideways in held steps, colours splitting); he leans out of the glass when he needs
// you, tips one lens up to wink when it's done, dozes off with his shades slipping down his nose, and in a meltdown
// his signal tears into static, collapses to a bright line and goes black.

struct MaxHeadroomFigure: View {
    let s: MascotScene

    var body: some View {
        MaxHeadroomSet(s: s, knobs: MaxHeadroomKnobs(s.pose))
    }
}

// MARK: - The set

/// The picture area on the 16 × 16 grid (inside the case's black glass).
private let maxHeadroomScreen = CGRect(x: 1.9, y: 2.45, width: 12.2, height: 9.5)
/// The head's box (grid units): hair top to neck, ears included. Head-local shapes use this size.
private let maxHeadroomHeadBox = CGRect(x: 4.2, y: 2.75, width: 7.6, height: 9.0)
private let maxHeadroomNeon = [castColor(0x3FE6FF), castColor(0xFF4FD8), castColor(0x5C7BFF)]

/// The pose values the set redraws itself from on every in-between frame (`Animatable`): the static, the stutter's
/// held steps and the CRT switching off only exist between the start and the end of an animation (a plain tween would
/// slide straight from one to the other).
private struct MaxHeadroomKnobs: VectorArithmetic {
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

private struct MaxHeadroomSet: View, Animatable {
    let s: MascotScene
    var knobs: MaxHeadroomKnobs

    var animatableData: MaxHeadroomKnobs {
        get { knobs }
        set { knobs = newValue }
    }

    var body: some View {
        let u = s.unit, k = knobs, scr = maxHeadroomScreen, box = maxHeadroomHeadBox
        let live = s.working || s.attention || s.walking || k.happy > 0.5 || k.special > 0.01
        let t = live ? s.time : 0
        let calm = k.collapse < 0.01

        // Moods, 0…1 each. Sulking = lids heavy (`sleepy` ~0.3, eyes half shut) while turned well away; done-but-worried
        // = lids heavy, eyes wide or looking down; drowsy = heavy lids, eyes half shut (the lead-in to sleep). Lids held
        // half shut keep his mouth closed (`mope`), even while the pointer has his eyes.
        let asleep = castClamp((k.sleepy - 0.55) / 0.4)
        let sulk = castClamp(k.sleepy / 0.3) * castClamp((-k.lookX - 0.4) / 0.35) * (1 - asleep)
        let mope = castClamp(k.sleepy / 0.3) * castClamp((0.8 - k.eyeOpen) / 0.3) * (1 - asleep)
        let glum = castClamp((k.sleepy - 0.2) / 0.25) * max(castClamp((k.lookY - 0.15) / 0.3), castClamp((k.eyeOpen - 0.6) / 0.3))
            * (1 - sulk) * (1 - asleep)
        let worry = max(glum, k.facepalm * (1 - asleep))
        let drowse = castClamp((k.sleepy - 0.3) / 0.6) * (1 - glum) * (1 - sulk)
        let alert = k.alert * (1 - asleep)
        let smug = castClamp(k.happy) * (1 - alert) * (1 - worry)
        let wink = castClamp((k.happy - 0.55) / 0.35) * (1 - alert)
        let blink = 1 - castClamp(k.eyeOpen)

        // Meltdown (`collapse`): the picture tears and splits, static floods in, it squashes to a bright line, shrinks
        // to a dot, and the glass goes black.
        let c = k.collapse
        let breakup = castClamp(c / 0.4)
        let squash = castClamp((c - 0.5) / 0.25)
        let shrink = castClamp((c - 0.75) / 0.15)
        let fade = castClamp((c - 0.88) / 0.12)
        let snow = max(castClamp(c / 0.3) * (1 - castClamp((c - 0.62) / 0.2)), 0.22 * k.facepalm, 0.3 * k.special)

        // Signature: the glitch-stutter — the head jerks sideways in held steps from a fixed table, colours split.
        let step = min(Int(k.special * 8.99), 8)
        let stutter: CGFloat = k.special > 0.01 ? [0, 0.9, -0.6, 1.5, 0.3, 1.9, -0.4, 1.2, 1.6][step] : 0
        let stutterTilt: Double = k.special > 0.01 ? [0, -4, 3, -7, 1, -9, 2, -5, -6][step] : 0
        // Tics: a repeat-frame twitch every couple of seconds at work; a "W-w-wait!" jitter when he needs you.
        var tic: CGFloat = 0
        if live, calm {
            if s.attention {
                tic = [0, 0.4, -0.3, 0.25, -0.4, 0][Int(t * 8) % 6]
            } else if s.working {
                let beat = (t / 1.9).truncatingRemainder(dividingBy: 1)
                if beat > 0.84 { tic = [0.6, -0.4, 0.5, 0][min(Int((beat - 0.84) * 25), 3)] }
            }
        }

        // Walking along the pill: the set bobs on its little feet, leaning into the heading; the lines race.
        let stride = s.walking ? t * 2 * .pi * 2.2 : 0
        // (The wrapper already bobs and leans every walker into its heading: this is only the set's own wobble.)
        let bob = s.walking ? CGFloat(abs(sin(stride))) * 0.22 : 0
        let sway = s.walking ? 2.0 * sin(stride) : 0

        // The host: turned by `look` (the heading while walking), aside in a facepalm, away when sulking.
        let turn = castClamp(k.lookX * 0.8 - 0.9 * k.facepalm - 0.3 * sulk, -1, 1)
        let place = MaxHeadroomPlace(
            dx: turn * 0.6 + stutter + tic,
            dy: 0.3 * k.lookY + 0.55 * asleep + 0.2 * drowse * (1 - asleep) + 0.2 * worry - 0.15 * alert,
            scale: 1 + 0.16 * alert,
            tilt: stutterTilt - 10 * Double(k.facepalm) + 8 * Double(asleep) + 4 * Double(smug) - 3 * Double(sulk)
                - 6 * Double(max(0, -k.lookY)), // thinking: a pondering tilt
            u: u
        )

        // Thinking: the grin shrinks to a sideways "hmm" while he ponders, chin up.
        let ponder: CGFloat = s.activity == .think && calm ? castClamp(-k.lookY / 0.4) * (1 - alert) : 0
        var mouth = MaxHeadroomMouth.grin
        mouth.width *= 1 - 0.22 * blink
        mouth = mouth.mix(.hmm, 0.85 * ponder)
        mouth = mouth.mix(.smug, smug)
        mouth = mouth.mix(.shout, alert)
        mouth = mouth.mix(.grimace, worry)
        mouth = mouth.mix(.pout, max(sulk, mope))
        mouth = mouth.mix(.snooze, max(asleep, drowse))
        if s.working, live, calm {
            // Talking: the grin opens and shuts as he chats away.
            mouth.depth *= 0.7 + 0.5 * CGFloat(0.5 + 0.5 * sin(t * 2 * .pi * 2.6))
        }
        let head = MaxHeadroomHead(
            u: u, turn: turn, featuresY: 0.3 * k.lookY - 0.12 * smug,
            // Asleep, his shades slip down his nose: eyes shut over the top.
            drop: alert * 1.0 + wink * 0.1 - blink * 0.35 * (1 - asleep) + 0.8 * asleep, wide: alert, wink: wink,
            lids: asleep, eyeOpen: max(k.eyeOpen, 0.12),
            mouth: mouth, grimace: worry, glint: castClamp((k.happy - 0.6) / 0.3) * (1 - alert),
            pupils: CGSize(width: k.lookX, height: k.lookY)
        )

        // Torn picture: horizontal bands of him slip sideways (glitch, facepalm, meltdown).
        let glitch = max(0.35 * k.special, 0.32 * k.facepalm, 1.5 * breakup)
        let seed = c > 0.01 ? Int(c * 30) : step + 11 * Int(k.facepalm * 2.5)
        let cuts: [CGFloat] = [-8, 4.7, 5.9, 7.1, 8.5, 9.8, 24]
        let bands: [(top: CGFloat, bottom: CGFloat, dx: CGFloat)] = glitch > 0.01
            ? (0..<(cuts.count - 1)).map { i in (cuts[i], cuts[i + 1], (maxHeadroomNoise(seed, i) * 2 - 1) * glitch) }
            : [(-8, 24, 0)]
        let split = 0.5 * k.special + 0.22 * k.facepalm + 0.7 * breakup + (s.attention ? 0.5 * abs(tic) : 0)
        let dim = 0.32 * asleep + 0.15 * drowse * (1 - asleep) + 0.28 * sulk + 0.12 * worry

        // The lines behind him: two walls of neon stripes meeting at a seam, like the inside of a turning box.
        let speed = s.walking ? 1.6 : 0.45
        let phase = live ? CGFloat((t * speed).truncatingRemainder(dividingBy: 1)) : 0.3
        let seam = 8 + (live ? 2.4 * CGFloat(sin(t * 0.9)) : 0.9)
        // The power light flickers red and amber through a meltdown and goes out with the picture.
        let led = c > 0.01 ? castColor(Int(c * 30) % 2 == 0 ? 0xFF3B30 : 0xFFB020) : ledColor(asleep: asleep, worry: worry, t: t, live: live)

        return ZStack(alignment: .topLeading) {
            MaxHeadroomCase(u: u, stride: stride, walking: s.walking)
            // The broadcast.
            ZStack(alignment: .topLeading) {
                MaxHeadroomBackdrop(u: u, phase: phase, seam: seam, lines: (1 - asleep) * (1 - 0.4 * sulk), bars: asleep)
                if let activity = s.activity, calm {
                    MaxHeadroomOTS(u: u, activity: activity, t: t, live: live)
                }
                MaxHeadroomShoulders(u: u)
                    .modifier(place)
                    .clipShape(MaxHeadroomScreenClip())
                if split > 0.01 {
                    ForEach(Array(zip([CGFloat(-1), 1], [castColor(0x00E5FF), castColor(0xFF2BD6)]).enumerated()), id: \.offset) { _, ghost in
                        ZStack(alignment: .topLeading) {
                            MaxHeadroomFaceShape().fill(ghost.1)
                            MaxHeadroomHairShape().fill(ghost.1)
                        }
                        .compositingGroup()
                        .opacity(0.8)
                        .grid(box.midX, box.midY, box.width, box.height, u)
                        .modifier(place)
                        .offset(x: ghost.0 * split * u)
                    }
                }
                ForEach(0..<bands.count, id: \.self) { i in
                    head
                        .grid(box.midX, box.midY, box.width, box.height, u)
                        .modifier(place)
                        .offset(x: bands[i].dx * u)
                        .clipShape(MaxHeadroomBand(top: bands[i].top, bottom: bands[i].bottom))
                }
                if snow > 0.01 {
                    ZStack(alignment: .topLeading) {
                        MaxHeadroomStatic(seed: seed, count: Int(3 + 12 * snow), salt: 0).fill(Color.white.opacity(0.75))
                        MaxHeadroomStatic(seed: seed, count: Int(2 + 6 * snow), salt: 1).fill(castColor(0x3FE6FF, 0.7))
                        MaxHeadroomStatic(seed: seed, count: Int(2 + 6 * snow), salt: 2).fill(castColor(0xFF4FD8, 0.7))
                    }
                    .opacity(Double(min(1, snow * 1.6)))
                    .clipShape(MaxHeadroomScreenClip())
                }
                MaxHeadroomScreenClip().fill(Color.black.opacity(Double(dim)))
            }
            .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
            .scaleEffect(x: 1 - 0.93 * shrink, y: 1 - 0.94 * squash, anchor: UnitPoint(x: 0.5, y: scr.midY / 16))
            .opacity(Double(1 - squash))
            // He can lean out of the glass (needs you); a meltdown keeps everything on it.
            .mask(MaxHeadroomScreenClip(expand: 5 * (1 - castClamp(c * 4))))
            if squash > 0.001 {
                // The picture collapsed into a bright line, then a dot that fades.
                let lineW = scr.width * (1 - 0.93 * shrink)
                let lineH = max(0.6, scr.height * (1 - squash))
                SoftEllipse(color: castColor(0xBFF2FF), opacity: Double(0.75 * squash * (1 - fade)))
                    .grid(8, scr.midY, lineW + 2.6, lineH + 2.2, u)
                Capsule().fill(Color.white.opacity(Double(min(1, squash * 1.6) * (1 - 0.8 * fade))))
                    .grid(8, scr.midY, lineW, lineH, u)
            }
            MaxHeadroomGlass(u: u)
            MaxHeadroomLED(u: u, color: led, lit: c < 0.9)
        }
        .offset(y: -bob * u)
        .rotationEffect(.degrees(sway), anchor: UnitPoint(x: 0.5, y: 14.5 / 16))
    }

    /// Green on air, blinking red when he needs you, amber when it went badly, the red standby dot asleep.
    private func ledColor(asleep: CGFloat, worry: CGFloat, t: Double, live: Bool) -> Color {
        if s.attention { return live && Int(t * 4) % 2 == 1 ? castColor(0x5A1410) : castColor(0xFF3B30) }
        if asleep > 0.5 { return castColor(0xE0352B) }
        if worry > 0.5 { return castColor(0xFFB020) }
        return castColor(0x3DFF8A)
    }
}

/// The head and shoulders move together: turned, tilted, leaning in (scaled from the bottom of the glass), jerking.
private struct MaxHeadroomPlace: ViewModifier {
    let dx: CGFloat
    let dy: CGFloat
    let scale: CGFloat
    let tilt: Double
    let u: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: maxHeadroomScreen.maxY / 16))
            .rotationEffect(.degrees(tilt), anchor: UnitPoint(x: 0.5, y: 10.6 / 16))
            .offset(x: dx * u, y: dy * u)
    }
}

// MARK: - Case, glass, backdrop

/// The little CRT: graphite case on two stubby feet (stepping while walked), black glass, a speaker grille and a knob.
private struct MaxHeadroomCase: View {
    let u: CGFloat
    let stride: Double
    let walking: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([false, true], id: \.self) { right in
                let lift = walking ? CGFloat(max(0, sin(stride + (right ? .pi : 0)))) * 0.5 : 0
                RoundedRectangle(cornerRadius: 0.4 * u, style: .continuous)
                    .fill(LinearGradient(colors: [castColor(0x4A4F5C), castColor(0x1C1E25)], startPoint: .top, endPoint: .bottom))
                    .grid(right ? 11.3 : 4.7, 14.0 - lift, 2.6, 1.1, u)
            }
            RoundedRectangle(cornerRadius: 2.1 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x737A8B), castColor(0x3E4350), castColor(0x22252D)], startPoint: .top, endPoint: .bottom))
                .grid(8, 7.7, 14.0, 12.2, u)
            RoundedRectangle(cornerRadius: 1.8 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x5B6271), castColor(0x30343E)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .grid(8, 7.72, 13.1, 11.4, u)
            RoundedRectangle(cornerRadius: 1.7 * u, style: .continuous)
                .fill(castColor(0x06070B))
                .grid(8, maxHeadroomScreen.midY, maxHeadroomScreen.width + 0.7, maxHeadroomScreen.height + 0.7, u)
            Capsule().fill(castColor(0x17191F)).grid(4.0, 13.1, 3.0, 0.6, u)
            Circle()
                .fill(LinearGradient(colors: [castColor(0x9AA0AD), castColor(0x3A3F4A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .grid(11.3, 13.1, 1.0, 1.0, u)
        }
    }
}

private struct MaxHeadroomLED: View {
    let u: CGFloat
    let color: Color
    let lit: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if lit { SoftEllipse(color: color, opacity: 0.55).grid(12.9, 13.1, 2.0, 2.0, u) }
            Circle().fill(lit ? color : castColor(0x2A2C31)).grid(12.9, 13.1, 0.8, 0.8, u)
        }
    }
}

/// Glare across the top-left of the glass, darker corners.
private struct MaxHeadroomGlass: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            MaxHeadroomScreenClip().fill(RadialGradient(colors: [.clear, .black.opacity(0.38)], center: UnitPoint(x: 0.5, y: maxHeadroomScreen.midY / 16),
                                                        startRadius: 4.6 * u, endRadius: 8.4 * u))
            MaxHeadroomScreenClip().fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0)],
                                                        startPoint: UnitPoint(x: 0.12, y: 0.15), endPoint: UnitPoint(x: 0.42, y: 0.45)))
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// Deep blue, and the neon lines: stripes on two walls meeting at `seam`, sliding by `phase`. Asleep, a dim test card.
private struct MaxHeadroomBackdrop: View {
    let u: CGFloat
    let phase: CGFloat
    let seam: CGFloat
    let lines: CGFloat
    let bars: CGFloat

    private static let card: [UInt32] = [0xBFBFBF, 0xBFBF00, 0x00BFBF, 0x00BF00, 0xBF00BF, 0xBF0000, 0x0000BF]
    private static let cardFoot: [UInt32] = [0x0000BF, 0x131313, 0xBF00BF, 0x131313, 0x00BFBF, 0x131313, 0xBFBFBF]

    var body: some View {
        let scr = maxHeadroomScreen
        ZStack(alignment: .topLeading) {
            Rectangle().fill(LinearGradient(colors: [castColor(0x0A0F33), castColor(0x1B1552), castColor(0x0A0F33)], startPoint: .top, endPoint: .bottom))
            if lines > 0.01 {
                ForEach(0..<3, id: \.self) { group in
                    ForEach([true, false], id: \.self) { left in
                        MaxHeadroomStripes(phase: phase, seam: seam, group: group, left: left)
                            .fill(maxHeadroomNeon[group].opacity(Double(0.5 * lines)))
                            .clipShape(MaxHeadroomHalf(seam: seam, left: left))
                    }
                }
            }
            if bars > 0.01 {
                HStack(spacing: 0) { ForEach(0..<7, id: \.self) { i in Rectangle().fill(castColor(Self.card[i])) } }
                    .grid(8, scr.minY + 3.4, scr.width, 6.8, u)
                    .opacity(Double(0.42 * bars))
                HStack(spacing: 0) { ForEach(0..<7, id: \.self) { i in Rectangle().fill(castColor(Self.cardFoot[i])) } }
                    .grid(8, scr.minY + 7.4, scr.width, 1.2, u)
                    .opacity(Double(0.34 * bars))
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
        .clipShape(MaxHeadroomScreenClip())
    }
}

/// One colour's stripes on one wall (every third stripe), leaning one way on the left wall and the other on the right.
private struct MaxHeadroomStripes: Shape {
    var phase: CGFloat
    var seam: CGFloat
    var group: Int
    var left: Bool

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16, scr = maxHeadroomScreen
        let spacing: CGFloat = 1.7, band: CGFloat = 0.7
        let lean = (left ? 1 : -1) * (0.75 + 0.12 * (seam - 8))
        var path = Path()
        for i in -12...12 where ((i % 3) + 3) % 3 == group {
            let x = seam + (CGFloat(i) + (left ? phase : -phase)) * spacing
            let dx = lean * scr.height
            path.addLines([
                CGPoint(x: rect.minX + x * k, y: rect.minY + scr.minY * k),
                CGPoint(x: rect.minX + (x + band) * k, y: rect.minY + scr.minY * k),
                CGPoint(x: rect.minX + (x + band + dx) * k, y: rect.minY + scr.maxY * k),
                CGPoint(x: rect.minX + (x + dx) * k, y: rect.minY + scr.maxY * k),
            ])
            path.closeSubpath()
        }
        return path
    }
}

private struct MaxHeadroomHalf: Shape {
    var seam: CGFloat
    var left: Bool

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + seam * rect.width / 16
        return Path(left ? CGRect(x: rect.minX - rect.width, y: rect.minY, width: x - rect.minX + rect.width, height: rect.height)
                         : CGRect(x: x, y: rect.minY, width: rect.maxX - x + rect.width, height: rect.height))
    }
}

/// The picture area, grown by `expand` grid units on every side.
private struct MaxHeadroomScreenClip: Shape {
    var expand: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        let r = maxHeadroomScreen.insetBy(dx: -expand, dy: -expand)
        return Path(roundedRect: CGRect(x: rect.minX + r.minX * k, y: rect.minY + r.minY * k, width: r.width * k, height: r.height * k),
                    cornerRadius: (1.5 + expand) * k, style: .continuous)
    }
}

/// A horizontal slice of the picture (grid units), wide enough for the slices that slip sideways.
private struct MaxHeadroomBand: Shape {
    var top: CGFloat
    var bottom: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16
        return Path(CGRect(x: rect.minX - 8 * k, y: rect.minY + top * k, width: rect.width + 16 * k, height: (bottom - top) * k))
    }
}

/// Static: bars of noise at made-up places (`seed`), each at least half a unit tall.
private struct MaxHeadroomStatic: Shape {
    var seed: Int
    var count: Int
    var salt: Int

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 16, scr = maxHeadroomScreen
        var path = Path()
        for i in 0..<count {
            let y = scr.minY + (scr.height - 0.6) * maxHeadroomNoise(seed, i, salt * 4)
            let h = 0.5 + 0.55 * maxHeadroomNoise(seed, i, salt * 4 + 1)
            let w = scr.width * (0.12 + 0.55 * maxHeadroomNoise(seed, i, salt * 4 + 2))
            let x = scr.minX - 1 + (scr.width + 2 - w) * maxHeadroomNoise(seed, i, salt * 4 + 3)
            path.addRect(CGRect(x: rect.minX + x * k, y: rect.minY + y * k, width: w * k, height: h * k))
        }
        return path
    }
}

/// 0…1 from three integers: the same picture for the same frame of a glitch.
private func maxHeadroomNoise(_ seed: Int, _ i: Int, _ salt: Int = 0) -> CGFloat {
    var h = UInt64(bitPattern: Int64((seed &* 73_856_093) ^ (i &* 19_349_663) ^ (salt &* 83_492_791) ^ 0x5EED))
    h = (h ^ (h >> 33)) &* 0xFF51_AFD7_ED55_8CCD
    h = (h ^ (h >> 33)) &* 0xC4CE_B9FE_1A85_EC53
    h ^= h >> 33
    return CGFloat(h % 10_000) / 10_000
}

/// The tool he's on, as a news graphic over his shoulder (top right of the picture).
private struct MaxHeadroomOTS: View {
    let u: CGFloat
    let activity: AvatarActivity
    let t: Double
    let live: Bool

    var body: some View {
        let x: CGFloat = 12.75, y: CGFloat = 4.05
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.45 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x41C9F2), castColor(0x2A4FD0)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .grid(x, y, 2.6, 2.4, u)
            RoundedRectangle(cornerRadius: 0.3 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x1E2470), castColor(0x0E1240)], startPoint: .top, endPoint: .bottom))
                .grid(x, y, 2.0, 1.8, u)
            switch activity {
            case .read:
                RoundedRectangle(cornerRadius: 0.12 * u).fill(.white).grid(x, y, 1.05, 1.35, u)
                ForEach([-0.25, 0.25] as [CGFloat], id: \.self) { dy in
                    Capsule().fill(castColor(0x2A4FD0)).grid(x, y + dy, 0.7, 0.36, u)
                }
            case .write:
                Capsule().fill(LinearGradient(colors: [castColor(0xFFE066), castColor(0xF2A81D)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1.7 * u, height: 0.55 * u)
                    .overlay(alignment: .leading) { Capsule().fill(castColor(0x3A2A20)).frame(width: 0.45 * u, height: 0.55 * u) }
                    .rotationEffect(.degrees(-40))
                    .position(x: x * u, y: y * u)
            case .run:
                Text(">").font(.system(size: 1.5 * u, weight: .black, design: .monospaced)).foregroundStyle(castColor(0x3DFF8A))
                    .grid(x - 0.35, y - 0.05, 1.0, 1.6, u)
                if !live || Int(t * 3) % 2 == 0 {
                    Rectangle().fill(castColor(0x3DFF8A)).grid(x + 0.4, y + 0.3, 0.5, 0.5, u)
                }
            case .web:
                let spin = live ? CGFloat(cos(t * 2.4)) : 0.6
                Circle().fill(RadialGradient(colors: [castColor(0x8FE8FF), castColor(0x2B7BE0)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 0.9 * u))
                    .grid(x, y, 1.45, 1.45, u)
                Ellipse().stroke(castColor(0xE8FBFF, 0.9), lineWidth: 0.35 * u).grid(x, y, 1.1 * abs(spin) + 0.35, 1.3, u)
                Capsule().fill(castColor(0xE8FBFF, 0.9)).grid(x, y, 1.45, 0.35, u)
            case .delegate:
                ForEach([-0.5, 0.5] as [CGFloat], id: \.self) { dx in
                    RoundedRectangle(cornerRadius: 0.15 * u).fill(castColor(0xC9CED8)).grid(x + dx, y + 0.1, 0.9, 0.8, u)
                    RoundedRectangle(cornerRadius: 0.1 * u).fill(castColor(0x3FE6FF)).grid(x + dx, y + 0.08, 0.66, 0.55, u)
                }
            case .think:
                Text("?").font(.system(size: 1.9 * u, weight: .heavy, design: .rounded)).foregroundStyle(castColor(0xFFE066))
                    .grid(x, y, 1.6, 2.0, u)
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

// MARK: - Shoulders and head

/// Dark suit, white shirt and collar, a red tie, his neck going into the collar (grid units, moved with the head).
private struct MaxHeadroomShoulders: View {
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 0.5 * u)
                .fill(LinearGradient(colors: [castColor(0xDDB09B), castColor(0xB27E6A)], startPoint: .leading, endPoint: .trailing))
                .grid(8, 10.0, 2.5, 2.6, u)
            MaxHeadroomPoly(points: [(1.4, 12.5), (2.1, 11.1), (4.2, 10.2), (6.5, 9.85), (9.5, 9.85), (11.8, 10.2), (13.9, 11.1), (14.6, 12.5)])
                .fill(LinearGradient(colors: [castColor(0x40486A), castColor(0x1A1E2E)], startPoint: .top, endPoint: .bottom))
            MaxHeadroomPoly(points: [(6.7, 9.9), (9.3, 9.9), (8.0, 12.6)]).fill(castColor(0xF2F3F7))
            MaxHeadroomPoly(points: [(7.55, 10.6), (8.45, 10.6), (8.75, 12.6), (7.25, 12.6)])
                .fill(LinearGradient(colors: [castColor(0xE0405E), castColor(0x8E1E36)], startPoint: .top, endPoint: .bottom))
            ForEach([false, true], id: \.self) { right in
                let m: CGFloat = right ? -1 : 1
                MaxHeadroomPoly(points: [(8 - 1.75 * m, 9.7), (8 - 0.9 * m, 9.85), (8.0, 11.35), (8 - 2.3 * m, 11.0)])
                    .fill(LinearGradient(colors: [.white, castColor(0xBFC5D2)], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// A closed polygon, points in units of `span` across the frame (16: the grid; the head box's 7.6: head units).
private struct MaxHeadroomPoly: Shape {
    var points: [(CGFloat, CGFloat)]
    var span: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        let k = rect.width / span
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * k, y: rect.minY + $0.1 * k) })
        path.closeSubpath()
        return path
    }
}

/// The mouth's shape: half width, corners raised, smirk (right corner up), top lip dipping in the middle, bottom lip's
/// depth below the corners, teeth showing at the top and bottom.
private struct MaxHeadroomMouth {
    var width: CGFloat
    var lift: CGFloat
    var skew: CGFloat
    var sag: CGFloat
    var depth: CGFloat
    var upper: CGFloat
    var lower: CGFloat

    static let grin = Self(width: 2.15, lift: 0.5, skew: 0, sag: 0.1, depth: 1.15, upper: 0.5, lower: 0.32)
    static let smug = Self(width: 2.3, lift: 0.6, skew: 0.5, sag: 0.12, depth: 0.95, upper: 0.5, lower: 0.25)
    static let shout = Self(width: 1.35, lift: 0.05, skew: 0, sag: -0.2, depth: 1.6, upper: 0.42, lower: 0.3)
    static let grimace = Self(width: 1.75, lift: 0, skew: -0.1, sag: -0.1, depth: 1.0, upper: 0.45, lower: 0.45)
    /// Pondering: a closed, sideways "hmm", one corner up.
    static let hmm = Self(width: 1.15, lift: 0.08, skew: 0.38, sag: -0.04, depth: 0.28, upper: 0, lower: 0)
    /// Sulking: a flat, lopsided scowl (a closed line, corners down) — not a pucker.
    static let pout = Self(width: 1.3, lift: -0.34, skew: 0.2, sag: -0.1, depth: 0.12, upper: 0, lower: 0)
    /// Asleep: a small round snore, a touch to one side.
    static let snooze = Self(width: 0.48, lift: 0.02, skew: -0.08, sag: -0.26, depth: 0.36, upper: 0, lower: 0)

    func mix(_ o: Self, _ w: CGFloat) -> Self {
        func m(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * w }
        return Self(width: m(width, o.width), lift: m(lift, o.lift), skew: m(skew, o.skew), sag: m(sag, o.sag),
                    depth: m(depth, o.depth), upper: m(upper, o.upper), lower: m(lower, o.lower))
    }
}

private struct MaxHeadroomMouthShape: Shape {
    var m: MaxHeadroomMouth
    var cx: CGFloat
    var cy: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / maxHeadroomHeadBox.width
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        let ly = cy - m.lift + 0.3 * m.skew, ry = cy - m.lift - m.skew
        var path = Path()
        path.move(to: p(cx - m.width, ly))
        // Quadratic control for a curve whose middle passes through the target (2·mid − mean of the ends).
        path.addQuadCurve(to: p(cx + m.width, ry), control: p(cx, 2 * (cy + m.sag) - (ly + ry) / 2))
        path.addQuadCurve(to: p(cx - m.width, ly), control: p(cx + 0.15 * m.skew, 2 * (cy + m.depth) - (ly + ry) / 2))
        path.closeSubpath()
        return path
    }
}

/// The face: long, angular, a big chin (head units, 7.6 × 9).
private struct MaxHeadroomFaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / maxHeadroomHeadBox.width
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(1.1, 1.6))
        for (x, y) in [(0.8, 3.4), (0.95, 4.9), (1.55, 6.55), (2.75, 7.75), (3.8, 8.05), (4.85, 7.75), (6.05, 6.55), (6.65, 4.9), (6.8, 3.4), (6.5, 1.6)] as [(CGFloat, CGFloat)] {
            path.addLine(to: p(x, y))
        }
        path.addQuadCurve(to: p(1.1, 1.6), control: p(3.8, 0.6))
        path.closeSubpath()
        return path
    }
}

/// Slicked-back hair with a high front (head units).
private struct MaxHeadroomHairShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / maxHeadroomHeadBox.width
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(0.55, 3.4))
        path.addQuadCurve(to: p(1.0, 0.9), control: p(0.25, 1.9))
        path.addQuadCurve(to: p(4.3, -0.15), control: p(2.0, -0.15))
        path.addQuadCurve(to: p(6.95, 1.3), control: p(6.4, -0.05))
        path.addQuadCurve(to: p(7.05, 3.4), control: p(7.4, 2.3))
        path.addLine(to: p(6.55, 3.1))
        path.addQuadCurve(to: p(5.95, 1.95), control: p(6.45, 2.25))
        path.addQuadCurve(to: p(3.6, 1.45), control: p(4.9, 1.4))
        path.addQuadCurve(to: p(1.5, 2.0), control: p(2.3, 1.45))
        path.addQuadCurve(to: p(1.05, 3.1), control: p(1.1, 2.3))
        path.closeSubpath()
        return path
    }
}

/// The gloss on his hair: a crescent along the top.
private struct MaxHeadroomHairShineShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / maxHeadroomHeadBox.width
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(1.2, 1.55))
        path.addQuadCurve(to: p(4.3, 0.3), control: p(2.0, 0.35))
        path.addQuadCurve(to: p(6.1, 0.8), control: p(5.4, 0.3))
        path.addQuadCurve(to: p(4.2, 0.95), control: p(5.1, 0.8))
        path.addQuadCurve(to: p(1.6, 2.0), control: p(2.3, 1.0))
        path.closeSubpath()
        return path
    }
}

/// Dark shades with a straight brow bar, a notch for the nose (head units), slid down by `drop`, moved by `shift`.
private struct MaxHeadroomShadesShape: Shape {
    var shift: CGFloat
    var drop: CGFloat
    var squeeze: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = rect.width / maxHeadroomHeadBox.width
        let cx = 3.8 + shift
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (cx + (x - 3.8) * squeeze) * k, y: rect.minY + (y + drop) * k)
        }
        var path = Path()
        path.move(to: p(0.7, 3.1))
        for (x, y) in [(6.9, 3.1), (6.85, 3.5), (6.45, 4.5), (4.45, 4.55), (3.8, 3.9), (3.15, 4.55), (1.15, 4.5), (0.75, 3.5)] as [(CGFloat, CGFloat)] {
            path.addLine(to: p(x, y))
        }
        path.closeSubpath()
        return path
    }
}

/// A closed, happy eye: "^".
private struct MaxHeadroomWinkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6))
        return path
    }
}

/// His head, in its own 7.6 × 9 box: faceted face, slick hair, shades (slid down: eyes over the top), the grin.
private struct MaxHeadroomHead: View {
    let u: CGFloat
    let turn: CGFloat
    let featuresY: CGFloat
    let drop: CGFloat
    let wide: CGFloat
    let wink: CGFloat
    let lids: CGFloat
    let eyeOpen: CGFloat
    let mouth: MaxHeadroomMouth
    let grimace: CGFloat
    let glint: CGFloat
    let pupils: CGSize

    var body: some View {
        let shift = turn * 0.55, fy = featuresY
        let ridge = (3.8 + shift) / maxHeadroomHeadBox.width
        // Eyes show over slid-down shades (needs you), and under the lens he tips up to wink (done).
        let eyes = max(castClamp(drop / 0.45), wink)
        ZStack(alignment: .topLeading) {
            ForEach([0.6, 7.0] as [CGFloat], id: \.self) { x in
                Capsule().fill(castColor(0xD3A28D)).grid(x - turn * 0.3, 4.35, 0.8, 1.7, u)
            }
            // The face: hard-edged facets, the computer-graphics look.
            MaxHeadroomFaceShape().fill(LinearGradient(stops: [
                .init(color: castColor(0xFDF1E8), location: 0),
                .init(color: castColor(0xF3D8C8), location: ridge),
                .init(color: castColor(0xDDB19D), location: ridge),
                .init(color: castColor(0xC28B76), location: 1),
            ], startPoint: UnitPoint(x: 0, y: 0.42), endPoint: UnitPoint(x: 1, y: 0.58)))
            MaxHeadroomPoly(points: [(6.65 , 4.9), (6.05, 6.55), (5.0 + shift, 5.7)], span: maxHeadroomHeadBox.width)
                .fill(castColor(0xA9705C, 0.45))
            MaxHeadroomPoly(points: [(0.95, 4.9), (2.2 + shift, 4.8), (1.5, 6.3)], span: maxHeadroomHeadBox.width)
                .fill(Color.white.opacity(0.4))
            MaxHeadroomPoly(points: [(2.75, 7.75), (3.8, 8.05), (4.85, 7.75), (3.8 + shift, 7.35)], span: maxHeadroomHeadBox.width)
                .fill(castColor(0xA9705C, 0.35))
            // Nose: a shadow wedge under the bridge of the shades.
            MaxHeadroomPoly(points: [(3.85 + shift, 4.5 + fy), (4.4 + shift, 5.4 + fy), (3.5 + shift, 5.5 + fy)], span: maxHeadroomHeadBox.width)
                .fill(castColor(0xA9705C, 0.55))
            if eyes > 0.01 {
                MaxHeadroomEyes(u: u, x: 3.8 + shift, y: 3.5 + fy, wide: wide, wink: wink, lids: lids, eyeOpen: eyeOpen, pupils: pupils)
                    .opacity(Double(eyes))
            }
            MaxHeadroomShades(u: u, shift: shift, drop: drop + fy, squeeze: 1 - 0.08 * abs(turn), tilt: -20 * Double(wink), glint: glint)
            MaxHeadroomMouthView(u: u, m: mouth, cx: 3.8 + shift * 0.9, cy: 6.15 + fy)
                .opacity(Double(1 - grimace))
            if grimace > 0.01 {
                MaxHeadroomGrit(u: u, cx: 3.8 + shift * 0.9, cy: 6.15 + fy).opacity(Double(grimace))
            }
            MaxHeadroomHairShape().fill(LinearGradient(stops: [
                .init(color: castColor(0xFFF8E2), location: 0),
                .init(color: castColor(0xF2DDA4), location: 0.5),
                .init(color: castColor(0xD3B26A), location: 0.5),
                .init(color: castColor(0x9C7A3A), location: 1),
            ], startPoint: UnitPoint(x: 0.1 + 0.05 * turn, y: 0), endPoint: UnitPoint(x: 0.95 + 0.05 * turn, y: 0.38)))
            MaxHeadroomHairShineShape().fill(Color.white.opacity(0.75)).offset(x: turn * 0.15 * u)
        }
        .frame(width: maxHeadroomHeadBox.width * u, height: maxHeadroomHeadBox.height * u, alignment: .topLeading)
    }
}

/// Eyes over the slid-down shades: wide (needs you), shut (asleep: his shades slipped), or one winking under the tipped
/// lens (done), and brows.
private struct MaxHeadroomEyes: View {
    let u: CGFloat
    let x: CGFloat
    let y: CGFloat
    let wide: CGFloat
    let wink: CGFloat
    let lids: CGFloat
    let eyeOpen: CGFloat
    let pupils: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([false, true], id: \.self) { right in
                let ex = x + (right ? 1.55 : -1.55)
                let winking = right ? wink : 0
                ZStack {
                    Ellipse().fill(.white)
                    Circle().fill(castColor(0x1D2A4A)).frame(width: (0.64 - 0.14 * wide) * u)
                        .offset(x: pupils.width * 0.25 * u, y: pupils.height * 0.2 * u)
                }
                .frame(width: (1.3 + 0.3 * wide) * u, height: (1.05 + 0.35 * wide) * u)
                .clipShape(Ellipse())
                .scaleEffect(x: 1, y: eyeOpen)
                .opacity(Double((1 - winking) * (1 - lids)))
                .position(x: ex * u, y: y * u)
                // The wink: a happy "^", low enough to clear the lifted lens.
                MaxHeadroomWinkShape().stroke(castColor(0x5B3A2E), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                    .grid(ex, y + 0.3, 1.15, 0.5, u)
                    .opacity(Double(winking))
                if lids > 0.01 {
                    // Asleep: lids shut, a soft downward curve.
                    MaxHeadroomWinkShape().stroke(castColor(0x5B3A2E), style: StrokeStyle(lineWidth: 0.5 * u, lineCap: .round))
                        .scaleEffect(x: 1, y: -1)
                        .grid(ex, y + 0.05, 1.2, 0.45, u)
                        .opacity(Double(lids))
                }
                let up = 0.4 * wide + (right ? -0.15 : 0.3) * wink - 0.12 * lids
                Capsule().fill(castColor(0xB08E50)).rotationEffect(.degrees(right ? 8 : -8))
                    .grid(ex, y - 0.88 - up, 1.45, 0.5, u)
            }
        }
    }
}

/// The grin: dark mouth, a row of top teeth and a few bottom ones; a closed line when he sulks.
private struct MaxHeadroomMouthView: View {
    let u: CGFloat
    let m: MaxHeadroomMouth
    let cx: CGFloat
    let cy: CGFloat

    var body: some View {
        let shape = MaxHeadroomMouthShape(m: m, cx: cx, cy: cy)
        let top = cy - m.lift - max(m.skew, 0) - 0.6
        let teethBottom = cy + m.sag + m.upper
        // The lip line thins on a small mouth (a full-weight rim round a little "o" reads as lipstick).
        let rim = (0.2 + 0.065 * min(m.width, 2.15)) * u
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                shape.fill(castColor(0x42101B))
                if m.upper > 0.01 {
                    Rectangle().fill(castColor(0xFCFBF5)).grid(cx, (top + teethBottom) / 2, 2 * m.width + 1, teethBottom - top, u)
                }
                if m.lower > 0.01 {
                    Rectangle().fill(castColor(0xE9E6DC)).grid(cx, cy + m.depth - m.lower + 0.5, 2 * m.width + 1, 1.0, u)
                }
            }
            .clipShape(shape)
            shape.stroke(castColor(0x5E1C24, 0.9), style: StrokeStyle(lineWidth: rim, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Gritted teeth (a bad finish, the facepalm): a wide, flat, slightly crooked bar of teeth.
private struct MaxHeadroomGrit: View {
    let u: CGFloat
    let cx: CGFloat
    let cy: CGFloat

    var body: some View {
        let mouth = RoundedRectangle(cornerRadius: 0.42 * u, style: .continuous)
        ZStack(alignment: .topLeading) {
            ZStack {
                mouth.fill(LinearGradient(colors: [castColor(0xFCFBF5), castColor(0xDAD5C8)], startPoint: .top, endPoint: .bottom))
                HStack(spacing: 0.8 * u) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().fill(castColor(0xB9B2A2)).frame(width: 0.22 * u, height: 0.9 * u) }
                }
                Capsule().fill(castColor(0x6E242B)).frame(width: 3.2 * u, height: 0.26 * u)
            }
            .frame(width: 3.7 * u, height: 1.1 * u)
            .clipShape(mouth)
            .overlay(mouth.stroke(castColor(0x5E1C24, 0.9), lineWidth: 0.34 * u))
            .rotationEffect(.degrees(-4))
            .position(x: cx * u, y: (cy + 0.45) * u)
        }
    }
}

/// The shades, their shine, and (smug) a glint; tipped up on his left temple (the right lens lifted, the viewer's
/// right) when he winks under them, so the grin below stays clear.
private struct MaxHeadroomShades: View {
    let u: CGFloat
    let shift: CGFloat
    let drop: CGFloat
    let squeeze: CGFloat
    let tilt: Double
    let glint: CGFloat

    var body: some View {
        let shades = MaxHeadroomShadesShape(shift: shift, drop: drop, squeeze: squeeze)
        ZStack(alignment: .topLeading) {
            shades
                .fill(LinearGradient(stops: [
                    .init(color: castColor(0x3C4466), location: 0),
                    .init(color: castColor(0x11131B), location: 0.42),
                    .init(color: castColor(0x0B0B10), location: 0.62),
                    .init(color: castColor(0x4A2A66), location: 1),
                ], startPoint: .init(x: 0.5, y: (3.1 + drop) / 9), endPoint: .init(x: 0.5, y: (4.55 + drop) / 9)))
                .overlay(shades.stroke(castColor(0x0B0B10), style: StrokeStyle(lineWidth: 0.3 * u, lineJoin: .round)))
            ForEach([1.9, 5.0] as [CGFloat], id: \.self) { x in
                Capsule().fill(Color.white.opacity(0.6)).rotationEffect(.degrees(-14))
                    .grid(x + shift, 3.55 + drop, 1.0, 0.5, u)
            }
            if glint > 0.01 {
                // The smug "ting!".
                Sparkle().fill(Color.white).grid(1.35 + shift, 3.2 + drop, 1.7, 1.7, u).opacity(Double(glint))
            }
        }
        .rotationEffect(.degrees(tilt), anchor: UnitPoint(x: (3.8 + (0.85 - 3.8) * squeeze + shift) / maxHeadroomHeadBox.width,
                                                          y: (3.75 + drop) / maxHeadroomHeadBox.height))
    }
}

// MARK: - Voice

/// A smug, vain, fast-talking 80s TV host who st-st-stutters, loops his words and glitches his own name: broadcast,
/// ratings and channel puns, a head with no body and no modesty.
extension MascotVoice {
    static let maxHeadroom = MascotVoice(
        start: ["M-m-Max here! Live from your terminal!", "Good evening, viewers! Let's c-c-code!",
                "Stay tuned: your task, in glorious c-c-colour!", "Lights, camera, c-c-commit!",
                "Welcome back to the show! Tonight: your bug!", "This just in: a brand new t-t-task!",
                "On air in three, two… r-r-ready!", "Roll the opening credits! Mine first.",
                "It's prime time for p-p-programming!", "Live from twenty minutes into the future!",
                "Hello, studio audience! Hold your applause.", "Cue the music! Cue it! C-c-cue it!",
                "Broadcasting from Network 23. Well, your Mac."],
        working: ["Don't touch that d-d-dial!", "St-st-stay tuned, it's getting good!",
                  "Ratings are through the r-r-roof!", "We'll be right b-b-back after this edit.",
                  "Live and unscripted! Mostly.", "And now a w-w-word from our compiler.",
                  "Is this thing on? It's on. It's ON!", "No body, no problem. All b-b-brains!",
                  "Keep watching — the plot thickens!", "The audience is on the edge of its s-s-seat!",
                  "Still on air. Still adorable-dorable-dorable.", "No reruns here. Fresh code only!",
                  "Coming up after the break: more c-c-code!", "Clear picture, crisp sound, perfect h-h-hair.",
                  "Who needs a body with a f-f-face like this?", "Smile for the camera! Not you. M-m-me."],
        byActivity: [
            .read: ["R-r-reading the script. Riveting!", "Let's see what's in the f-f-files tonight.",
                    "Skimming the teleprompter… fascinating!", "Every line, in high d-d-definition!",
                    "Previously, on this codebase…", "Speed-reading! Sp-sp-sp-speed-reading!"],
            .write: ["Rewriting the script! Ad-libbing allowed.", "A little e-e-edit here, a cut there!",
                     "Fixing it in post!", "New lines! The writers' room is on fire!",
                     "T-t-typing faster than the news ticker!", "Rewrites! The talent approves. I'm the talent."],
            .run: ["C-c-compiling! Hold for applause.", "Running it live! No safety d-d-delay!",
                   "Rolling the t-t-tape… in the terminal!", "Terminal cam, go! And… action!",
                   "Testing, t-t-testing, one, two, three!", "Live test! What could go wr-wr-wr-wrong?"],
            .web: ["Flipping through the ch-ch-channels!", "Tuning in to the world wide w-w-web!",
                   "Satellite link up! Wave at the s-s-satellite!", "Our correspondent on the web reports…",
                   "Channel surfing for answers!", "Five hundred channels and nothing on. Next!"],
            .delegate: ["Sending out the f-f-field reporters!", "More screens! More Maxes! More ratings!",
                        "Cut to our team on location!", "Syndicating to the sub-agents!",
                        "Guest stars! Almost as charming as m-m-me.", "Edison! Get out there with a c-c-camera!"],
            .think: ["Hmm… thinking. On air. Awkward.", "D-d-dead air while I ponder. Sorry!",
                     "Thinking face! Very photogenic.", "Pondering… cue the elevator music.",
                     "One moment — the genius is l-l-loading.", "Th-th-thinking. Big head. Takes a while."],
        ],
        done: ["And that's a wrap! Thank you, thank you!", "Done! Ratings: s-s-spectacular!",
               "Roll credits! Starring: m-m-me.", "That's the show, folks! Same time tomorrow?",
               "Finished! Cue the a-a-applause!", "Another hit episode! You're welcome.",
               "Nailed it in one t-t-take!", "And we're off air. Flawless, as usual.",
               "Done! Syndication rights: m-m-mine.", "Mission accomplished! Wink. W-w-wink.",
               "Ta-da! Live television at its f-f-finest!", "Too good for TV. Possibly too good for y-y-you."],
        doneFailed: ["Technical d-d-difficulties! Please stand by.", "The tests flopped. Worse than my pilot.",
                     "We seem to have l-l-lost the signal…", "Build failed! Roll the b-b-blooper reel.",
                     "That episode tested p-p-poorly.", "The red light's on. Not the on-air kind.",
                     "Cancelled after one t-t-test run!", "Bad reception! The last run went f-f-fuzzy.",
                     "That was the blooper. Pretend you didn't see."],
        doneBlocked: ["Censored! Somebody bleeped me.", "The network said n-n-no.",
                      "Blocked by the standards department!", "Pulled off the air! Just like that.",
                      "They cut my f-f-feed!", "Permission denied. How un-entertaining.",
                      "The producers vetoed my b-b-big moment.", "Network 23 pulled the plug! Philistines."],
        approval: ["W-w-wait! I need your OK!", "Viewer vote! Yes or no?",
                   "Phone lines are open: approve me!", "Hold it! The control room needs you!",
                   "Your call, studio audience! Literally.", "D-d-decision time, darling!",
                   "Stand by for your approval… please?", "Cue the viewer! That's you!",
                   "Psst! Press the b-b-big button!", "W-w-wait! Don't change the channel! Decide!"],
        reminder: ["Still waiting! This is d-d-dead air!", "Hello? Is anybody w-w-watching?",
                   "Ratings are dropping! Approve me!", "We're stalling live on air here!",
                   "R-r-reminder: I'm still on hold!", "Filling time… nice weather we're having.",
                   "Don't leave me on a c-c-cliffhanger!", "This commercial break is getting l-l-long.",
                   "I'll just t-t-talk about myself, then. Love it."],
        poked: ["Oh! A f-f-fan!", "Hello there! Autographs later.", "Yes, it's really m-m-me!",
                "You've got the remote! Be gentle.", "Ooh, interactive television!",
                "M-m-Max Headroom, at your service!", "Tap the glass again. I dare you.",
                "Hi! You're my f-f-favourite viewer.", "Careful! This face is fully insured.",
                "Channel changed? No — still m-m-me!", "Fan mail! Well, a f-f-fan finger."],
        annoyed: ["Stop t-t-tapping the screen!", "Hey! I'm not a remote control!",
                  "You're smudging my c-c-close-up!", "Easy! The glass is all I've got!",
                  "Changing the channel won't help!", "Do you poke all your TVs like this?",
                  "One more tap and I call my l-l-lawyer!", "Hands off the tube, please!",
                  "I bruise in sixteen m-m-million colours!"],
        limit: [
            .warning: ["Broadcast time is r-r-running out!", "We're nearly over budget on air time!",
                       "Psst — the 5-hour slot is filling up!", "This time slot's nearly sold out!",
                       "The network's watching the c-c-clock!", "Wrap it up soon! The schedule's tight.",
                       "The producer's giving me the wrap-up s-s-sign!"],
            .critical: ["We're about to go off the a-a-air!", "Final minutes! Make them c-c-count!",
                        "Signal fading! Nearly out of time!", "This could be the season f-f-finale!",
                        "Last call before the test card!", "Roll the credits! Well… almost."],
        ],
        meltdown: ["T-t-t-too m-m-many c-c-clicks… kzzzt!", "We are experiencing t-t-technical—",
                   "Please st-st-st-stand by… *static*", "Signal l-l-l-lost!",
                   "*kzzzzt* …this is not a d-d-drill…", "Off the a-a-a-air! *bzzt*",
                   "Lost the h-h-h-horizontal hold!", "M-m-m-m-m-Max… Head… r-r-r… *pfft*"],
        sulk: ["No comment. Talk to my agent.", "This channel is off the air.", "I'm not s-s-speaking to you.",
               "Please stand by. Forever.", "Interview over.", "*shows the test card*", "Hmph. Reruns only.",
               "Don't call us. We'll call y-y-you."]
    )
}

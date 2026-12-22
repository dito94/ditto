import SwiftUI

/// Settings → Launch animation: how the pill appears when Ditto starts.
enum LaunchStyle: String, CaseIterable, Identifiable {
    /// The notch floods open into an island that bursts into dust, the mascot forms and says hello, the dust fills
    /// the notch's limit bars in their own spots, and the island folds back into the pill (`LaunchBurst`).
    case burst
    /// The mascot pushes the pill's walls open (`NotchRootView.birthSequence`).
    case push

    var id: String { rawValue }
}

/// One of the notch's limit bars or rings, where it is laid out (`LaunchBarAnchors`): the burst fills it in its own spot.
struct LaunchBar {
    /// The whole row (label, bar, number: `QuotaBar`) or the ring alone (`UsageRing`), in the notch view's coordinates.
    var frame: CGRect
    var label: String
    /// Used, 0…100; nil when unknown ("–").
    var percent: Double?
    var agent: AgentSource
    /// A ring round the agent's logo rather than a bar (Settings → Limits).
    var ring = false
    /// The ring's inner one.
    var inner: UsageRing.Inner?

    /// The bar itself inside the row: 16 × 4 pt after the 25 pt label column and 3 pt (`QuotaBar`).
    var track: CGRect { CGRect(x: frame.minX + 28, y: frame.midY - 2, width: 16, height: 4) }

    /// Where its fill ends at `fill` (0…1 of its number): the grains land there.
    func tip(_ fill: Double) -> CGPoint {
        if ring {
            let radius = (frame.width - UsageRing.Metrics(diameter: frame.width, hasInner: inner != nil).stroke) / 2
            let angle = 2 * .pi * UsageRing.sweep((percent ?? 0) * fill) - .pi / 2
            return CGPoint(x: frame.midX + radius * CGFloat(cos(angle)), y: frame.midY + radius * CGFloat(sin(angle)))
        }
        let value = min(max((percent ?? 0) / 100, 0), 1) * fill
        return CGPoint(x: track.minX + (value <= 0 ? 0 : max(4, 16 * value)), y: track.midY)
    }

    /// The grains' colours: the bar's own (its usage level), white, and its agent's.
    var tints: [Color] {
        [UsageLevel(percent: percent ?? 0).color, .white, agent.tint]
    }
}

/// The notch's limit bars as laid out, reported by each bar row for the burst launch animation.
struct LaunchBarAnchors: PreferenceKey {
    struct Entry {
        let bounds: Anchor<CGRect>
        let label: String
        let percent: Double?
        let agent: AgentSource
        var ring = false
        var inner: UsageRing.Inner?
    }
    static let defaultValue: [Entry] = []
    static func reduce(value: inout [Entry], nextValue: () -> [Entry]) { value += nextValue() }
}

/// The "burst" launch animation, after bborakurt/notch-launch-animation (MIT; plain SVG + JavaScript there, redrawn
/// here in SwiftUI with Ditto's own mascot and limits). One Canvas at the display's rate for ~6.5 s, then nothing:
/// - 0–1 s: the notch floods open into an island (critically damped spring, rippling lower edge) and bursts into
///   coloured dust that hangs in the air (each grain slows exponentially);
/// - ~1 s: the mascot forms in the middle and says hello; it looks at each bar as it fills;
/// - 2.3–5.5 s: the notch's own limit bars, in their own spots in the wing (the view draws them: `BurstBars`); the dust
///   streams into each along an S-shaped ribbon while it fills to its number (quintic ease); the mascot glances at its
///   spot in the pill and dissolves into grains that fly there and gather (`home`);
/// - 5.15–6.4 s: the island folds back into the pill (another critically damped spring), a glint runs along it, and
///   the pill's own content takes over: the mascot appears out of its gathered dust.
/// Times are the original's (its opening clock runs 1.29× until 2.75 s).
struct LaunchBurst: View {
    let notch: CGSize
    /// The pill the island folds into: its frame in this view and its corner radii (`MorphShape.geometry`).
    let pill: (frame: CGRect, top: CGFloat, bottom: CGFloat)
    let bars: [LaunchBar]
    /// Where the resting mascot stands in the pill (centre of its figure, this view's coordinates): its dust goes there.
    let home: CGPoint
    let start: Date

    static let duration: Double = 6.4
    /// When the mascot dissolves into dust that flies to its spot (the view showing it reads this too).
    static let dissolveAt: Double = 4.85
    static let mascotAt: Double = 0.95

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { canvas, size in
                draw(in: &canvas, size: size, t: context.date.timeIntervalSince(start))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Clock and curves

    /// The original's opening clock: 3.55 s of opening played in the first 2.75 s.
    static func openingClock(_ t: Double) -> Double { t <= 2.75 ? t * 3.55 / 2.75 : t + 0.8 }

    /// Critically damped spring, 0 → 1: `1 − (1 + ωt)e^(−ωt)`, ω = 2π / `response`.
    static func crit(_ t: Double, _ response: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * .pi / response
        return 1 - (1 + w * t) * exp(-w * t)
    }

    /// How far bar `index` has filled at `t` (0…1 of its number).
    static func fill(_ t: Double, index: Int) -> Double { smooth5((t - 3.3 - 0.1 * Double(index)) / 2.06) }

    /// Quintic smoothstep.
    static func smooth5(_ u: Double) -> Double {
        let x = min(max(u, 0), 1)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    // MARK: Layout

    private struct Island {
        var frame: CGRect
        var top: CGFloat
        var bottom: CGFloat
    }

    private func island(size: CGSize, t: Double) -> Island {
        let oc = Self.openingClock(t)
        let notchFrame = CGRect(x: size.width / 2 - notch.width / 2, y: 0, width: notch.width, height: notch.height)
        let width = min(size.width - 28, 500), height = min(176, size.height - 24)
        let open = CGRect(x: size.width / 2 - width / 2, y: 0, width: width, height: height)
        let opening = Self.crit(oc - 0.5, 0.7)
        let folding = Self.crit(t - 5.15, 0.8)
        func mix(_ a: CGFloat, _ b: CGFloat, _ p: Double) -> CGFloat { a + (b - a) * p }
        func mix(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
            CGRect(x: mix(a.minX, b.minX, p), y: mix(a.minY, b.minY, p), width: mix(a.width, b.width, p), height: mix(a.height, b.height, p))
        }
        let opened = Island(frame: mix(notchFrame, open, opening), top: mix(6, 22, opening), bottom: mix(12, 32, opening))
        guard folding > 0 else { return opened }
        return Island(frame: mix(opened.frame, pill.frame, folding), top: mix(opened.top, pill.top, folding),
                      bottom: mix(opened.bottom, pill.bottom, folding))
    }

    /// Where the mascot stands in the open island.
    static func mascotCenter(size: CGSize, notch: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2, y: notch.height + 62)
    }

    // MARK: Drawing

    private func draw(in canvas: inout GraphicsContext, size: CGSize, t: Double) {
        let oc = Self.openingClock(t)
        let shape = island(size: size, t: t)
        var outline = NotchShape(topRadius: shape.top, bottomRadius: shape.bottom).path(in: shape.frame)
        // The lower edge ripples like liquid while the island floods open, and settles.
        if oc > 0.4, oc < 3 {
            let damp = exp(-2.2 * max(0, oc - 0.6))
            for lobe in 0..<11 {
                let x = shape.frame.minX + shape.frame.width * (Double(lobe) + 0.5) / 11
                let r = (9 + 5 * sin(oc * 7 + Double(lobe) * 1.7)) * damp * min(1, (oc - 0.4) * 4)
                guard r > 0.5 else { continue }
                // Mostly inside the edge: a ripple of the edge, not drops hanging under it.
                outline.addEllipse(in: CGRect(x: x - 1.6 * r, y: shape.frame.maxY - 1.75 * r, width: 3.2 * r, height: 2 * r))
            }
        }
        let fade = 1 - Self.smooth5((t - 6.05) / 0.35) // the pill's own content takes over
        canvas.opacity = fade
        canvas.fill(outline, with: .color(.black))

        var inside = canvas
        inside.clip(to: outline)
        drawWave(in: &inside, size: size, oc: oc)
        drawDust(in: &inside, size: size, t: t, oc: oc)
        drawMotes(in: &inside, shape: shape, t: t)
        drawRibbons(in: &inside, size: size, t: t)
        drawDissolve(in: &inside, size: size, t: t)
        drawHalos(in: &canvas, t: t)
        drawGlint(in: &inside, shape: shape, t: t)
    }

    /// The burst: an ellipse of light spreading from the middle and fading.
    private func drawWave(in canvas: inout GraphicsContext, size: CGSize, oc: Double) {
        let b = oc - 0.58
        guard b > 0, b < 1.4 else { return }
        let grow = 1 - exp(-3 * b)
        let r = 300 * grow
        let center = CGPoint(x: size.width / 2, y: notch.height + 52)
        let rect = CGRect(x: center.x - r, y: center.y - r * 0.42, width: 2 * r, height: 2 * r * 0.42)
        canvas.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.55 * (1 - b / 1.4))), lineWidth: 2 - 1.7 * grow)
    }

    private static let dustColors: [Color] = [
        ClawdFigure.coral, Color(red: 1.0, green: 0.54, blue: 0.36), CodexLimits.tint, Color(red: 0.56, green: 0.78, blue: 1.0),
        .white, Color(red: 0.24, green: 0.82, blue: 0.56), Color(red: 0.55, green: 0.49, blue: 1.0),
    ]

    /// 320 grains, the same every launch (seeded): angle, speed, spin, size, colour.
    private static let grains: [(angle: Double, speed: Double, spin: Double, radius: Double, color: Int, phase: Double)] = {
        var random = SeededRandom(seed: 11)
        return (0..<320).map { index in
            (random.next() * 2 * .pi, 0.45 + 0.55 * random.next(), (random.next() - 0.5) * 1.6, 0.7 + random.next(), index % 7,
             random.next() * 2 * .pi)
        }
    }()

    /// Bursts out at 0.58 (opening clock) and slows to a hang, drifting; drawn into the bars while they fill.
    private func drawDust(in canvas: inout GraphicsContext, size: CGSize, t: Double, oc: Double) {
        let since = oc - 0.58
        guard since > 0 else { return }
        let b = 1 - exp(-3.6 * since)
        // Pulled away into the ribbons while the rings fill.
        let left = 1 - Self.smooth5((t - 3.3) / 2.1)
        guard left > 0.01 else { return }
        let origin = CGPoint(x: size.width / 2, y: notch.height + 52)
        for grain in Self.grains {
            let r = (20 + 320 * grain.speed) * b * 0.44
            let angle = grain.angle + grain.spin * b * 0.3
            let drift = CGSize(width: 3 * sin(t * 0.7 + grain.phase), height: 2 * cos(t * 0.9 + grain.phase))
            let x = origin.x + cos(angle) * r * 1.6 + drift.width
            let y = origin.y + sin(angle) * r * 0.55 + drift.height
            let size = grain.radius * (0.6 + 0.4 * left)
            canvas.fill(Path(ellipseIn: CGRect(x: x - size, y: y - size, width: 2 * size, height: 2 * size)),
                        with: .color(Self.dustColors[grain.color].opacity(min(1, since * 4) * left)))
        }
    }

    /// Small white motes rising through the island.
    private func drawMotes(in canvas: inout GraphicsContext, shape: Island, t: Double) {
        guard t > 0.6 else { return }
        for index in 0..<60 {
            let seed = Self.grains[index * 5]
            let rise = (t * (0.08 + 0.06 * seed.speed) + seed.phase / (2 * .pi)).truncatingRemainder(dividingBy: 1)
            let x = shape.frame.minX + shape.frame.width * (Double(index) + 0.5) / 60 + 6 * sin(t + seed.phase)
            let y = shape.frame.maxY - rise * shape.frame.height
            let r = 0.5 + 0.4 * seed.speed
            canvas.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                        with: .color(.white.opacity(0.28 * sin(.pi * rise) * min(1, t - 0.6))))
        }
    }

    /// The S-shaped stream from the island's lower corner, on the bar's side, up to the end of its fill.
    private func ribbon(to tip: CGPoint, size: CGSize) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
        let mid = size.width / 2
        let side: CGFloat = tip.x < mid ? -1 : 1
        return (CGPoint(x: mid + side * 205, y: 160), CGPoint(x: mid + side * 60, y: 174),
                CGPoint(x: tip.x + side * 40, y: tip.y + 90), tip)
    }

    private static func bezier(_ p: (CGPoint, CGPoint, CGPoint, CGPoint), _ u: Double) -> CGPoint {
        let v = 1 - u
        let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
        return CGPoint(x: a * p.0.x + b * p.1.x + c * p.2.x + d * p.3.x, y: a * p.0.y + b * p.1.y + c * p.2.y + d * p.3.y)
    }

    /// Grains running along each bar's ribbon while it fills (0.95 ribbon lengths a second, easing up to speed),
    /// landing on the end of its fill.
    private func drawRibbons(in canvas: inout GraphicsContext, size: CGSize, t: Double) {
        for (index, bar) in bars.enumerated() {
            let start = 3.3 + 0.1 * Double(index), end = start + 2.06
            guard t > start, t < end + 0.4 else { continue }
            let path = ribbon(to: bar.tip(Self.fill(t, index: index)), size: size)
            let flow = (t - start) - 0.35 * (1 - exp(-(t - start) / 0.35))
            let alpha = min(1, (t - start) / 0.35) * (1 - Self.smooth5((t - end) / 0.4))
            let tints = bar.tints
            for grain in 0..<70 {
                let seed = Self.grains[grain * 4 + index]
                let u = (flow * 0.95 + Double(grain) / 70).truncatingRemainder(dividingBy: 1)
                var point = Self.bezier(path, u)
                // The stream is ~22 pt wide where it starts and narrows to the bar.
                point.x += (1 - u) * 11 * sin(seed.phase)
                point.y += (1 - u) * 5 * cos(seed.phase)
                let r = 0.6 + 0.8 * seed.radius / 1.7 * (1 - 0.5 * u)
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)),
                            with: .color(tints[grain % tints.count].opacity(alpha * (0.4 + 0.6 * sin(.pi * u)))))
            }
        }
    }

    /// The mascot dissolving: grains from where it stood fly in an arc to its spot in the pill (`home`) and gather there,
    /// twinkling in a cloud its size that tightens and glows, until the pill's own mascot appears out of it (the stars
    /// meanwhile fill the bars: `drawRibbons`).
    private func drawDissolve(in canvas: inout GraphicsContext, size: CGSize, t: Double) {
        let since = t - Self.dissolveAt
        guard since > 0 else { return }
        let from = Self.mascotCenter(size: size, notch: notch)
        // Arcs out on the side away from the middle, so the stream reads as heading for the wing.
        let side: CGFloat = home.x < from.x ? -1 : 1
        // The cloud tightens onto the figure once the grains are in (≈5.6 s on).
        let gather = 1 - 0.25 * Self.smooth5((t - 5.55) / 0.5)
        let glow = Self.smooth5((t - 5.3) / 0.5)
        if glow > 0 {
            let r: CGFloat = 16
            canvas.fill(Path(ellipseIn: CGRect(x: home.x - r, y: home.y - r, width: 2 * r, height: 2 * r)),
                        with: .radialGradient(Gradient(colors: [.white.opacity(0.16 * glow), .white.opacity(0)]),
                                              center: home, startRadius: 0, endRadius: r))
        }
        for grain in 0..<140 {
            let seed = Self.grains[grain * 2]
            let delay = 0.12 * Double(grain) / 140 + 0.25 * seed.speed
            let u = Self.smooth5((since - delay) / 0.55)
            // Where it was in the figure (it turns to dust where it stands, then each grain sets off).
            let spread = CGFloat(seed.radius - 0.7).squareRoot()
            let start = CGPoint(x: from.x + 16 * spread * CGFloat(cos(seed.angle)), y: from.y + 20 * spread * CGFloat(sin(seed.angle)))
            // Its place in the cloud: an ellipse the size of the figure (16 × 16 units of 1.75 pt), denser in the middle.
            let reach = spread * gather
            let target = CGPoint(x: home.x + 10 * reach * CGFloat(cos(seed.phase)),
                                 y: home.y + 11 * reach * CGFloat(sin(seed.phase)))
            let arc = CGFloat(sin(.pi * u))
            var x = start.x + (target.x - start.x) * u + side * 26 * arc * CGFloat(0.6 + 0.4 * cos(seed.phase))
            var y = start.y + (target.y - start.y) * u - 22 * arc
            var alpha = min(1, since / 0.12) * (1 - u * 0.3)
            if u >= 1 {
                // Landed: a slight shimmer in place.
                x += 0.8 * CGFloat(sin(t * 7 + seed.phase))
                y += 0.8 * CGFloat(cos(t * 6 + seed.phase))
                alpha = 0.45 + 0.3 * sin(t * 9 + seed.phase * 3)
            }
            let r = (0.8 + 0.6 * seed.speed) * (u >= 1 ? 0.75 : 1)
            let color: Color = grain % 4 == 0 ? Self.dustColors[seed.color] : .white
            canvas.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color.opacity(alpha)))
        }
    }

    /// Each bar's tip glows while it fills; a filled bar's glow swells out once.
    private func drawHalos(in canvas: inout GraphicsContext, t: Double) {
        for (index, bar) in bars.enumerated() where bar.percent != nil {
            let fill = Self.fill(t, index: index)
            let color = UsageLevel(percent: bar.percent ?? 0).color
            if fill > 0.002, fill < 0.999 {
                let tip = bar.tip(fill)
                canvas.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)), with: .color(color.opacity(0.4)))
                canvas.fill(Path(ellipseIn: CGRect(x: tip.x - 1.2, y: tip.y - 1.2, width: 2.4, height: 2.4)), with: .color(.white))
            }
            let pulse = (t - 5.36 - 0.1 * Double(index)) / 0.6
            if pulse > 0, pulse < 1 {
                let grow = 7 * pulse
                let glow = bar.ring ? Path(ellipseIn: bar.frame.insetBy(dx: -grow, dy: -grow))
                    : Path(roundedRect: bar.track.insetBy(dx: -grow, dy: -grow), cornerRadius: 2 + grow)
                canvas.stroke(glow, with: .color(color.opacity(0.6 * (1 - pulse))), lineWidth: 1.5)
            }
        }
    }

    /// A highlight running along the folded bar.
    private func drawGlint(in canvas: inout GraphicsContext, shape: Island, t: Double) {
        let u = (t - 5.6) / 0.6
        guard u > 0, u < 1 else { return }
        let x = shape.frame.minX + (shape.frame.width + 60) * u - 30
        let band = Path(CGRect(x: x - 22, y: shape.frame.minY, width: 44, height: shape.frame.height))
        canvas.fill(band, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.22), .clear]),
                                                startPoint: CGPoint(x: x - 22, y: 0), endPoint: CGPoint(x: x + 22, y: 0)))
    }
}

/// SplitMix64: the same grains every launch.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    /// 0 ..< 1.
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

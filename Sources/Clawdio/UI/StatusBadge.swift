import SwiftUI

/// Beside the avatar: a graphite bubble whose three dots light up in turn while the agent works (coral for Claude, blue
/// for Codex), a white "…" bubble when it replied, an orange "!" when it needs your approval. Vector, to match the
/// avatars. 12 × 10 units of `scale` points.
struct StatusBadge: View {
    static let units = CGSize(width: 12, height: 10)

    let state: AgentState
    var scale: CGFloat = 1
    /// Sessions in this state: shown on the badge when more than one.
    var count = 1
    /// Bubble tail on the right (the avatar is to the badge's right).
    var mirrored = false
    /// Whose work the busy bubble shows: its dots take that agent's colour.
    var source: AgentSource = .claude

    @State private var lift: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Look {
        let fill: Color
        let ink: Color
        let mark: Mark
        /// Pause between two hops, in seconds (nil: no hops, the busy dots move instead).
        let every: ClosedRange<Double>?
        /// A thin rim in the ink's colour (the dark busy bubble, so it stands out on the black pill).
        var rim = false
    }

    private enum Mark { case busy, dots, bang }

    private static func look(for state: AgentState, source: AgentSource) -> Look? {
        switch state {
        case .idle: nil
        case .working: Look(fill: Color(white: 0.12), ink: source.tint,
                            mark: .busy, every: nil, rim: true)
        case .waitingReply: Look(fill: Color(white: 0.97), ink: Color(white: 0.15), mark: .dots, every: 4...5)
        case .needsApproval: Look(fill: Color(red: 1.0, green: 0.60, blue: 0.22), ink: .white, mark: .bang, every: 1.5...2)
        }
    }

    var body: some View {
        let width = Self.units.width * scale, height = Self.units.height * scale
        ZStack(alignment: .topLeading) {
            if let look = Self.look(for: state, source: source) {
                bubble(look, width: width, height: height)
                    .scaleEffect(x: mirrored ? -1 : 1)
                    .offset(y: -lift)
                    .transition(.scale(scale: 0.4, anchor: .bottomLeading).combined(with: .opacity))
                    .id(state)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        // Several sessions in this state: their number, on the outer bottom corner (the top is the screen's edge).
        .overlay(alignment: mirrored ? .bottomLeading : .bottomTrailing) {
            if count > 1, state != .idle {
                Text("\(count)")
                    .font(.system(size: 6 * scale, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 1.6 * scale)
                    .frame(minWidth: 6.4 * scale, minHeight: 6.4 * scale)
                    .background(ClawdFigure.coral, in: Capsule())
                    .overlay(Capsule().strokeBorder(.black.opacity(0.6), lineWidth: 0.5 * scale))
                    .offset(x: (mirrored ? -2 : 2) * scale, y: 1.5 * scale)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: count)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: state)
        .task(id: state) { await run() }
    }

    private func bubble(_ look: Look, width: CGFloat, height: CGFloat) -> some View {
        let body = height * 0.78
        return ZStack(alignment: .topLeading) {
            // Tail towards the avatar (bottom left).
            BubbleTail()
                .fill(look.fill)
                .frame(width: width * 0.28, height: height * 0.34)
                .offset(x: width * 0.1, y: body - height * 0.08)
            RoundedRectangle(cornerRadius: body * 0.42, style: .continuous)
                .fill(look.fill)
                .frame(width: width, height: body)
                .overlay {
                    if look.rim {
                        // Tinted with the agent's colour and ringed with it: reads as "busy" on the black pill.
                        RoundedRectangle(cornerRadius: body * 0.42, style: .continuous)
                            .fill(look.ink.opacity(0.24))
                        RoundedRectangle(cornerRadius: body * 0.42, style: .continuous)
                            .strokeBorder(look.ink.opacity(0.9), lineWidth: max(0.6, scale * 0.45))
                    }
                }
                .overlay { mark(look, size: body) }
        }
        .shadow(color: .black.opacity(0.3), radius: scale * 0.6, y: scale * 0.3)
    }

    @ViewBuilder
    private func mark(_ look: Look, size: CGFloat) -> some View {
        switch look.mark {
        case .busy:
            BusyDots(ink: look.ink, size: size)
        case .dots:
            HStack(spacing: size * 0.14) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(look.ink).frame(width: size * 0.2, height: size * 0.2)
                }
            }
        case .bang:
            Text("!")
                .font(.system(size: size * 0.78, weight: .black, design: .rounded))
                .foregroundStyle(look.ink)
        }
    }

    /// A small hop on appearing, then now and then to catch the eye without being pushy.
    private func run() async {
        guard !reduceMotion, let look = Self.look(for: state, source: source), let every = look.every else { return }
        while !Task.isCancelled {
            withAnimation(.easeOut(duration: 0.12)) { lift = scale * 1.5 }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { lift = 0 }
            try? await Task.sleep(for: .seconds(Double.random(in: every)))
        }
    }
}

extension AgentSource {
    /// Each agent's colour in the notch: its busy bubble, its name in the lists (coral Claude, blue Codex, violet
    /// Antigravity).
    var tint: Color {
        switch self {
        case .claude: ClawdFigure.coralLight
        case .codex: CodexLimits.tint
        case .antigravity: Color(red: 0.70, green: 0.55, blue: 1.0)
        }
    }
}

/// The busy bubble's dots: one after the other turns white and lifts a little, like someone typing. Steps, not an
/// animation: about three redraws a second, only while it is shown; still with Reduce Motion.
private struct BusyDots: View {
    let ink: Color
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: Probe.isOff("dots") ? 3600 : 0.3)) { context in
            let _ = Probe.count("view.busydots")
            // 0, 1, 2: that dot is lit; 3: a beat with none.
            let lit = reduceMotion ? -1 : Int(context.date.timeIntervalSinceReferenceDate / 0.3) % 4
            HStack(spacing: size * 0.13) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(lit == index ? Color.white : ink)
                        .frame(width: size * 0.23, height: size * 0.23)
                        .offset(y: lit == index ? -size * 0.1 : 0)
                }
            }
        }
    }
}

/// Busy ring: a coral-to-white arc going round. Redraws at 30 fps only while it is shown.
struct WorkingSpinner: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = size * 0.2
        // A plain 30 fps timer: an `.animation` timeline wakes on every display refresh to see whether a frame is due.
        TimelineView(MascotTicks(fps: reduceMotion ? 0 : 30)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: line)
                Circle()
                    .trim(from: 0, to: 0.34)
                    .stroke(
                        AngularGradient(colors: [ClawdFigure.coral.opacity(0), ClawdFigure.coral, .white],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(122)),
                        style: StrokeStyle(lineWidth: line, lineCap: .round)
                    )
                    .rotationEffect(.degrees(turn * 360))
            }
            .padding(line / 2)
        }
        .frame(width: size, height: size)
    }
}

/// Bubble tail: a curved wedge pointing down-left.
private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY), control: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

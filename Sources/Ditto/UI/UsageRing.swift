import SwiftUI

/// Settings → Limits: how the notch and the panel draw them.
enum LimitStyle: String, CaseIterable, Identifiable {
    /// The agent's logo with its use as an arc round it (`UsageRing`), one ring per agent in the notch.
    case rings
    /// A label, a small bar and the number, one or two rows in the notch (`QuotaBar`).
    case bars

    var id: String { rawValue }
}

/// Settings → Percentage in the notch: which window the number and the outer ring show; the other is the thin ring inside.
enum RingLead: String, CaseIterable, Identifiable {
    /// The shortest one: 5 hours.
    case short
    /// The longest one: the week.
    case long

    var id: String { rawValue }
}

private struct LimitStyleKey: EnvironmentKey {
    static let defaultValue = LimitStyle.rings
}

extension EnvironmentValues {
    /// Set on the whole notch from Settings (`NotchRootView`).
    var limitStyle: LimitStyle {
        get { self[LimitStyleKey.self] }
        set { self[LimitStyleKey.self] = newValue }
    }
}

/// An agent's logo with its use as an arc round it, from the top clockwise, in the colour of its level; optionally a
/// second, thinner arc inside for its other window. After vinzdg/codenotch's `ProviderRing` (MIT, Copyright (c) 2026
/// Vinz), redrawn at Ditto's sizes. Nothing in it moves by itself: it costs nothing between two readings.
struct UsageRing: View {
    let agent: AgentSource
    /// Used, 0…100; nil when unknown (the track alone, the logo dimmed).
    let percent: Double?
    /// The other window's ring inside; nil = the agent has none.
    var inner: Inner? = nil
    /// Where the window ends up at this pace: a lighter arc beyond the use.
    var projected: Double? = nil
    /// Numbers that can no longer be refreshed (Claude Code signed out): the logo turns orange.
    var alert = false
    var diameter: CGFloat = 22
    /// Changes ease in (false: the launch animation sets every frame itself).
    var animated = true

    struct Inner: Equatable {
        var percent: Double?
    }

    /// Stroke widths, gaps and logo for a diameter: the logo takes what the rings leave.
    struct Metrics: Equatable {
        let stroke, innerStroke, innerInset, glyph: CGFloat

        init(diameter: CGFloat, hasInner: Bool) {
            stroke = max(2, diameter * 0.105)
            innerStroke = max(1.2, diameter * 0.055)
            innerInset = stroke + max(0.8, diameter * 0.04)
            let used = hasInner ? innerInset + innerStroke + diameter * 0.05 : stroke + diameter * 0.1
            glyph = diameter - 2 * used
        }
    }

    /// The share of the circle for a percentage: nothing at 0 % (and when unknown), else never less than a dot, and a
    /// full circle only at 100 % (the round ends would close it from about 95 %).
    static func sweep(_ percent: Double?) -> Double {
        guard let percent, percent > 0 else { return 0 }
        return percent >= 99.5 ? 1 : min(max(percent / 100, 0.02), 0.95)
    }

    var body: some View {
        let metrics = Metrics(diameter: diameter, hasInner: inner != nil)
        // A window used up blocks the agent whatever the other says: both rings go red.
        let spent = (percent ?? 0) >= 99.5 || (inner?.percent ?? 0) >= 99.5
        ZStack {
            if let projected, let percent, projected > percent {
                arc(Self.sweep(projected), color: UsageLevel(percent: projected).color.opacity(0.26), width: metrics.stroke, inset: 0)
            }
            ring(percent, width: metrics.stroke, inset: 0, spent: spent)
            if let inner {
                ring(inner.percent, width: metrics.innerStroke, inset: metrics.innerInset, spent: spent).opacity(0.85)
            }
            AgentGlyph(agent: agent)
                .fill(alert ? Color.orange : agent.logoTint, style: FillStyle(eoFill: true))
                .frame(width: metrics.glyph, height: metrics.glyph)
                .opacity(percent == nil ? 0.45 : spent ? 0.5 : 1)
        }
        .frame(width: diameter, height: diameter)
        .animation(animated ? .smooth(duration: 0.8) : nil, value: percent)
        .animation(animated ? .smooth(duration: 0.8) : nil, value: inner)
        .accessibilityElement()
        .accessibilityLabel("\(agent.limitsName) \(percent.map { "\(Int($0.rounded()))%" } ?? "–")")
    }

    private func ring(_ percent: Double?, width: CGFloat, inset: CGFloat, spent: Bool) -> some View {
        ZStack {
            Circle().inset(by: inset).strokeBorder(.white.opacity(0.16), lineWidth: width)
            arc(Self.sweep(percent), color: spent ? UsageLevel.critical.color : UsageLevel(percent: percent ?? 0).color, width: width, inset: inset)
        }
    }

    private func arc(_ sweep: Double, color: Color, width: CGFloat, inset: CGFloat) -> some View {
        Circle()
            .inset(by: inset + width / 2)
            .trim(from: 0, to: sweep)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

/// One agent in the notch (`UsageModel.notchRings`): the ring's window, and the thin one inside.
struct NotchRing: Equatable, Identifiable {
    struct Window: Equatable {
        /// "5h", "7d"; "–" while there is no reading.
        var label: String
        var percent: Double?
    }

    let agent: AgentSource
    var main: Window
    var other: Window?

    var id: AgentSource { agent }
    /// The number under the ring: the main window's, or the other's once that one is used up (it is what blocks you).
    var shown: Double? { (other?.percent ?? 0) >= 99.5 ? other?.percent : main.percent }
    var inner: UsageRing.Inner? { other.map { UsageRing.Inner(percent: $0.percent) } }
}

/// The notch's rings, in the limits wing (`CollapsedContent`), 66–70 pt wide:
/// - several agents: a ring each with its number under it;
/// - one agent: its ring, the number beside it, and under that number the task timer, the session dots or the other
///   window;
/// - a Pomodoro under way: one ring, the rounds and the countdown beside it.
struct RingWing: View {
    let rings: [NotchRing]
    let height: CGFloat
    let font: TimeFont
    /// Claude's numbers are old / can no longer be refreshed.
    let stale: Bool
    let signedOut: Bool
    let dots: [SessionDot]
    let since: Date?
    let pomodoro: PomodoroStore
    let onTapPomodoro: () -> Void

    var body: some View {
        if pomodoro.isActive, let ring = rings.first {
            HStack(spacing: 4) {
                gauge(ring, diameter: wide)
                PomodoroWingRow(store: pomodoro, font: font, stacked: true)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTapPomodoro)
            }
            .transition(.opacity)
        } else if rings.count > 1 {
            HStack(spacing: rings.count > 2 ? 2.5 : 8) {
                ForEach(rings) { ring in
                    VStack(spacing: 1) {
                        gauge(ring, diameter: small)
                        number(ring.shown, size: 8, alert: alert(ring))
                            .frame(minWidth: small, minHeight: 8, maxHeight: 8)
                            .opacity(opacity(ring))
                    }
                }
            }
            .transition(.opacity)
        } else if let ring = rings.first {
            HStack(spacing: 4) {
                gauge(ring, diameter: wide)
                column(ring)
            }
            .transition(.opacity)
        }
    }

    /// Ring over number: 1 pt clear of the pill's edges on a 32 pt notch, up to 24 pt on taller ones. Three fit in 70 pt.
    private var small: CGFloat { min(max(height - 11, 16), rings.count > 2 ? 20 : 24) }
    /// Ring alone.
    private var wide: CGFloat { min(max(height - 6, 18), 26) }

    /// Several rings: their numbers sit at the bottom, so clear of the pill's rounded corner (`CollapsedContent` pads).
    static func cornerInset(rings: Int, pomodoro: Bool) -> CGFloat { rings > 1 && !pomodoro ? 4 : 0 }

    private func alert(_ ring: NotchRing) -> Bool { ring.agent == .claude && signedOut }

    private func opacity(_ ring: NotchRing) -> Double { ring.agent == .claude && stale && !signedOut ? 0.45 : 1 }

    private func gauge(_ ring: NotchRing, diameter: CGFloat) -> some View {
        UsageRing(agent: ring.agent, percent: ring.main.percent, inner: ring.inner,
                  alert: alert(ring), diameter: diameter)
            .opacity(opacity(ring))
            .animation(.easeInOut(duration: 0.4), value: stale)
            .anchorPreference(key: LaunchBarAnchors.self, value: .bounds) {
                [LaunchBarAnchors.Entry(bounds: $0, label: ring.main.label, percent: ring.main.percent, agent: ring.agent, ring: true, inner: ring.inner)]
            }
    }

    private func column(_ ring: NotchRing) -> some View {
        // The timer takes the other window's line: once that one is used up (it is what blocks you), it is the one to say.
        let first = since != nil && (ring.other?.percent ?? 0) >= 99.5 ? ring.other ?? ring.main : ring.main
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                // The dots need the room of the label and of the "%" (the ring says what the number is).
                if dots.isEmpty { label(first.label, alert: alert(ring)) }
                number(first.percent, size: 10, unit: dots.isEmpty, alert: alert(ring))
                if !dots.isEmpty { SessionDots(dots: dots).scaleEffect(0.75, anchor: .leading).frame(width: 18, alignment: .leading) }
            }
            .opacity(opacity(ring))
            if let since {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Elapsed.clock(context.date.timeIntervalSince(since)))
                        .font(font.font(size: font == .minecraft ? 8 : 10))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .transition(.opacity)
            } else if let other = ring.other {
                HStack(spacing: 3) {
                    label(other.label, alert: alert(ring))
                    number(other.percent, size: 10, alert: alert(ring)).opacity(0.6)
                }
                .opacity(opacity(ring))
                .transition(.opacity)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 37, alignment: .leading)
        .animation(.easeOut(duration: 0.25), value: since == nil)
        .animation(.easeOut(duration: 0.25), value: dots.isEmpty)
    }

    private func label(_ text: String, alert: Bool) -> some View {
        Text(text)
            .font(font.font(size: font == .minecraft ? 7 : 9))
            .foregroundStyle(alert ? Color.orange : .white.opacity(0.5))
    }

    /// `alert`: signed out, the number in orange like the logo (whose own coral is close to it).
    private func number(_ percent: Double?, size: CGFloat, unit: Bool = true, alert: Bool) -> some View {
        Text(percent.map { "\(Int($0.rounded()))\(unit ? "%" : "")" } ?? "–")
            .font(font.font(size: font == .minecraft ? size - 1.5 : size))
            .foregroundStyle(alert ? Color.orange : .white.opacity(0.92))
            .contentTransition(.numericText())
            .lineLimit(1)
            .fixedSize()
    }
}

/// One agent's limits, for the hover card.
struct AgentLimits: Identifiable {
    struct Window: Identifiable {
        let id: String
        /// "5h", "7d".
        let label: String
        let percent: Double
        let resetsAt: Date?
        let pace: PaceForecast?
    }

    let agent: AgentSource
    let windows: [Window]
    var id: AgentSource { agent }

    /// Every agent followed that has a reading, Claude first; at most four windows each, what the card has room for.
    @MainActor
    static func all(_ usage: UsageModel) -> [AgentLimits] {
        // Codex: the plan's own limit, as in the notch (a model's own would be a second "5h" and "7d"; the panel names them).
        let plan = usage.codexRows.filter { $0.title.isEmpty }
        let rows = usage.shownRows.filter { !CodexLimits.isCodex(rowID: $0.id) } + (plan.isEmpty ? usage.codexRows : plan) + usage.antigravityNotchRows
        return [AgentSource.claude, .codex, .antigravity].compactMap { agent in
            let windows = rows.filter { AgentSource(ofRow: $0.id) == agent }.prefix(4).map { row in
                Window(id: row.id, label: label(row, agent: agent), percent: row.percent, resetsAt: row.resetsAt, pace: usage.forecast(row))
            }
            return windows.isEmpty ? nil : AgentLimits(agent: agent, windows: Array(windows))
        }
    }

    private static func label(_ row: UsageRow, agent: AgentSource) -> String {
        switch agent {
        case .claude: row.id == "session" ? "5h" : row.id == "weekly" ? "7d" : row.title
        case .codex: CodexLimits.shortLabel(ofRow: row.id)
        case .antigravity: AntigravityLimits.shortWindowLabel(row.title)
        }
    }

    /// A line under the limits: one used up, or where it is heading.
    struct Forecast: Identifiable {
        let id: String
        /// "7d", or "Claude 7d" when several agents are listed.
        let name: String
        let usedUp: Bool
        let resetsAt: Date?
        let pace: PaceForecast?

        /// "Claude 7d used up · resets Sun 2 PM", else the pace's sentence.
        func text(_ time: (Date) -> String) -> String {
            if usedUp { return "\(name) used up" + (resetsAt.map { " · resets \(time($0))" } ?? "") }
            return pace?.sentence(name, time) ?? ""
        }
    }

    /// What the card says under the limits (two lines at most): those used up, the longest to wait for first; those that
    /// run out before their reset, soonest first. With none, that Claude's 5 hours last: never that one lasts while
    /// another is used up or runs out.
    static func forecasts(_ limits: [AgentLimits]) -> [Forecast] {
        let all = limits.flatMap { agent in
            agent.windows.map { window in
                Forecast(id: window.id, name: limits.count > 1 ? "\(agent.agent.limitsName) \(window.label)" : window.label,
                         usedUp: window.percent >= 99.5, resetsAt: window.resetsAt, pace: window.pace)
            }
        }
        let spent = all.filter(\.usedUp).sorted { ($0.resetsAt ?? .distantPast) > ($1.resetsAt ?? .distantPast) }
        let out = all.filter { !$0.usedUp && $0.pace?.runsOut == true }.sorted { ($0.pace?.fullAt ?? .distantFuture) < ($1.pace?.fullAt ?? .distantFuture) }
        let worth = spent + out
        return worth.isEmpty ? all.filter { $0.id == "session" && $0.pace != nil } : Array(worth.prefix(2))
    }
}

/// The hover card's lines for an agent: each window's own ring (the logo alone with the bars style) beside its number and
/// its reset, two to a line, as in the panel.
struct AgentLimitsRow: View {
    let limits: AgentLimits
    let signedOut: Bool
    /// Claude's numbers are old: dimmed, as in the notch.
    var stale = false
    let now: Date
    /// false: the rings are still empty (they fill as the card comes down).
    var revealed = true
    @Environment(\.t) private var t
    @Environment(\.limitStyle) private var style

    var body: some View {
        VStack(spacing: 7) {
            ForEach(Array(stride(from: 0, to: limits.windows.count, by: 2)), id: \.self) { start in
                HStack(spacing: 10) {
                    cell(limits.windows[start])
                    if start + 1 < limits.windows.count { cell(limits.windows[start + 1]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    private func cell(_ window: AgentLimits.Window) -> some View {
        let alert = limits.agent == .claude && signedOut
        return HStack(spacing: 8) {
            if style == .rings {
                UsageRing(agent: limits.agent, percent: revealed ? window.percent : 0, projected: revealed ? window.pace?.atReset : nil,
                          alert: alert, diameter: 28)
            } else {
                AgentGlyph(agent: limits.agent)
                    .fill(alert ? Color.orange : limits.agent.logoTint, style: FillStyle(eoFill: true))
                    .frame(width: 14, height: 14)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(window.label).foregroundStyle(.white.opacity(0.5))
                    Text("\(Int(window.percent.rounded()))%").foregroundStyle(UsageLevel(percent: window.percent).color)
                }
                .font(.system(size: 11.5, weight: .semibold))
                reset(window)
                    .font(.system(size: 9.5))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .opacity(limits.agent == .claude && stale && !signedOut ? 0.45 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reset(_ window: AgentLimits.Window) -> Text {
        if let end = window.resetsAt, end > now {
            return Text(t(.resetFmt, AntigravityGroupRow.compactRemaining(until: end, from: now))).foregroundStyle(.white.opacity(0.45))
        }
        return Text(" ")
    }
}

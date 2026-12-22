import Charts
import SwiftUI

// MARK: - Formatage (respecte la locale : "3,7B", "$9,83")

enum Fmt {
    /// "3.8B", like the words (`Strings`).
    static let locale = Strings.locale

    static func dollars(_ v: Double) -> String {
        "$" + v.formatted(.number.precision(.fractionLength(v >= 100 ? 0 : 2)).locale(locale))
    }

    static func tokens(_ n: Double) -> String {
        // On passe à l'unité suivante dès que l'arrondi y mène : "1.0M", jamais "1000k".
        let (value, suffix): (Double, String) =
            n >= 999.5e6 ? (n / 1e9, "B") : n >= 999.5e3 ? (n / 1e6, "M") : n >= 999.5 ? (n / 1e3, "k") : (n, "")
        let digits = (suffix.isEmpty || value >= 9.95) ? 0 : 1
        return value.formatted(.number.precision(.fractionLength(digits)).locale(locale)) + suffix
    }
}

/// Teintes d'orange Claude : le modèle le plus utilisé est le plus soutenu, les suivants s'éclaircissent.
enum ModelPalette {
    /// Orange Claude principal (aussi utilisé hors graphique, ex. barres par projet).
    static var accent: Color { shades[0] }

    private static let shades: [Color] = [
        Color(red: 0.79, green: 0.36, blue: 0.20),
        Color(red: 0.89, green: 0.56, blue: 0.40),
        Color(red: 0.95, green: 0.74, blue: 0.62),
        Color(red: 0.62, green: 0.62, blue: 0.72),
    ]

    static func colors(for models: [ModelTotal]) -> [String: Color] {
        Dictionary(uniqueKeysWithValues: models.enumerated().map { ($1.model, shades[min($0, shades.count - 1)]) })
    }
}

/// "à l'instant", "il y a 3 min", "il y a 2 h 05". Mis à jour toutes les 30 s au plus :
/// `Text(date, style: .relative)` se rafraîchit chaque seconde, et chaque rafraîchissement invalide la fenêtre
/// (verre liquide = recomposition coûteuse).
struct AgeText: View {
    let date: Date
    @Environment(\.t) private var t

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text(Self.phrase(from: date, to: context.date, t: t))
        }
    }

    static func phrase(from date: Date, to now: Date, t: Strings) -> String {
        let seconds = max(now.timeIntervalSince(date), 0)
        if seconds < 45 { return t(.ageNow) }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return t(.ageMinutes, max(minutes, 1)) }
        let hours = minutes / 60
        if hours < 24 { return t(.ageHours, hours, minutes % 60) }
        return t(.ageDays, hours / 24)
    }
}

// MARK: - Rangée d'étiquettes

struct StatsRow: View {
    let stats: UsageStats?
    @Environment(\.t) private var t

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            cell(t(.today), stats.map { Fmt.dollars($0.todayCost) })
            cell(t(.tokensToday), stats.map { Fmt.tokens(Double($0.todayTokens)) })
            cell(t(.period30), stats.map { Fmt.dollars($0.periodCost) })
            cell(t(.tokens30), stats.map { Fmt.tokens(Double($0.periodTokens)) })
            cell(t(.topModel), stats.flatMap { $0.topModel?.model })
        }
        .frame(height: ExpandedLayout.statsRowHeight)
    }

    private func cell(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
            Text(value ?? "–")
                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(value == nil ? .white.opacity(0.3) : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // Les chiffres qui changent au fil des mises à jour "roulent" doucement.
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.45), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Graphique minimaliste (30 jours, sans axes) + survol jour par jour

/// Deux couches indépendantes :
/// - `ChartCanvas` : le tracé Swift Charts. Ses entrées ne contiennent PAS l'index survolé, et `.equatable()`
///   lui interdit tout recalcul tant que données / métrique ne changent pas (un `Chart` complet coûte cher).
/// - `HoverLayer` : bandeau + bulle, quelques rectangles. Seule cette couche suit la souris.
struct MinimalChart: View {
    let stats: UsageStats?
    let metric: ChartMetric
    let state: NotchState
    @State private var shown = Reveal.instant
    @Environment(\.t) private var t

    var body: some View {
        GeometryReader { geo in
            if let stats, !stats.isEmpty {
                ZStack(alignment: .topLeading) {
                    ChartCanvas(stats: stats, metric: metric, shown: shown).equatable()
                    HoverLayer(stats: stats, state: state, size: geo.size)
                }
            } else {
                Text(stats == nil ? t(.analyzing) : t(.noActivity))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: ExpandedLayout.chartHeight)
        .onAppear { withAnimation(.smooth(duration: 0.4)) { shown = true } }
    }
}

private struct ChartCanvas: View, Equatable {
    let stats: UsageStats
    let metric: ChartMetric
    let shown: Bool

    var body: some View {
        let colors = ModelPalette.colors(for: stats.models)
        let names = stats.models.map(\.model)
        let value: (UsagePoint) -> Double = { metric == .cost ? $0.cost : Double($0.tokens) }
        let daily = Dictionary(grouping: stats.points, by: \.day).values.map { $0.reduce(0) { $0 + value($1) } }
        let top = max((daily.max() ?? 0) * 1.06, 0.0001) // axe masqué → pas besoin d'une borne "ronde"

        Chart(stats.points) { point in
            BarMark(
                x: .value("Jour", point.day, unit: .day),
                y: .value(metric.rawValue, shown ? value(point) : 0),
                width: .ratio(0.7)
            )
            .foregroundStyle(by: .value("Modèle", point.model))
            .cornerRadius(2.5)
        }
        .chartForegroundStyleScale(domain: names, range: names.map { colors[$0] ?? .gray })
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...top)
        // Quand les chiffres se mettent à jour, les barres glissent vers leur nouvelle hauteur.
        .animation(.smooth(duration: 0.6), value: stats)
        .animation(.smooth(duration: 0.6), value: metric)
    }
}

private struct HoverLayer: View {
    let stats: UsageStats
    let state: NotchState
    let size: CGSize
    @Environment(\.t) private var t

    var body: some View {
        // `hoveredDay` n'est publié par le controller que quand la barre survolée change.
        if let index = state.hoveredDay, index < stats.dayTotals.count {
            let slot = size.width / CGFloat(stats.dayTotals.count)
            ZStack(alignment: .topLeading) {
                // Bandeau de mise en valeur : le tracé dessous n'est jamais touché.
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(.white.opacity(0.13))
                    .frame(width: slot, height: size.height)
                    .offset(x: slot * CGFloat(index))
                tooltip(index: index, slot: slot)
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func tooltip(index: Int, slot: CGFloat) -> some View {
        let day = stats.dayTotals[index]
        let tipWidth: CGFloat = 196
        // À côté de la barre survolée (jamais dessus) : à droite s'il reste de la place, sinon à gauche.
        let slotLeft = slot * CGFloat(index)
        let x = slotLeft + slot + 8 + tipWidth <= size.width ? slotLeft + slot + 8 : max(slotLeft - tipWidth - 8, 0)
        let perModel = stats.points.filter { $0.day == day.day && $0.cost > 0 }

        return VStack(alignment: .leading, spacing: 2) {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(t.locale)))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text("\(Fmt.dollars(day.cost)) · \(Fmt.tokens(Double(day.totalTokens))) \(t(.tokensWord))")
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            if perModel.count > 1 {
                Text(perModel.map { "\($0.model) \(Fmt.dollars($0.cost))" }.joined(separator: " · "))
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(width: tipWidth, alignment: .leading)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.5))
        .offset(x: x, y: -2)
    }
}

/// Ligne sous le graphique : avertissement de prix partiel (orange) ou légende, + sélecteur Coût/Tokens.
struct ChartNote: View {
    let stats: UsageStats?
    @Binding var metric: ChartMetric
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 10) {
            if let stats, stats.hasUnpricedModels {
                Text(t(.partialCost))
                    .foregroundStyle(Color(red: 1.0, green: 0.60, blue: 0.22))
            } else if let stats, !stats.isEmpty {
                let colors = ModelPalette.colors(for: stats.models)
                ForEach(stats.models.prefix(3)) { model in
                    HStack(spacing: 4) {
                        Circle().fill(colors[model.model] ?? .gray).frame(width: 6, height: 6)
                        Text(model.model).foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            Spacer(minLength: 0)
            MetricToggle(metric: $metric)
        }
        .font(.system(size: 10, weight: .medium))
        .lineLimit(1)
        .frame(height: ExpandedLayout.noteHeight)
    }
}

/// Sélecteur Coût / Tokens (partagé entre le graphique et la page projets).
struct MetricToggle: View {
    @Binding var metric: ChartMetric
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ChartMetric.allCases, id: \.self) { item in
                Text(item == .cost ? t(.metricCost) : t(.metricTokens))
                    .foregroundStyle(.white.opacity(metric == item ? 0.95 : 0.4))
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy(duration: 0.3)) { metric = item } }
            }
        }
        .font(.system(size: 10, weight: .medium))
    }
}

/// Compact 2-column row for Claude and Codex quota bars, matching `AntigravityGroupRow`'s half-width grid.
/// A limit without a partner keeps its half, the same size as the others.
struct QuotaPairRow: View {
    let pair: [UsageRow]
    let revealed: Bool
    /// Where a limit is heading (`UsageModel.forecast`).
    var pace: (UsageRow) -> PaceForecast? = { _ in nil }
    var readAt: (String) -> Date? = { _ in nil }
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 20) {
            ForEach(Array(pair.prefix(2))) { row in
                quotaCell(row)
            }
            if pair.count == 1 { Color.clear.frame(maxWidth: .infinity) }
        }
        .frame(height: ExpandedLayout.rowHeight)
    }

    private func quotaCell(_ row: UsageRow) -> some View {
        let isCodex = CodexLimits.isCodex(rowID: row.id)
        let dotColor = isCodex ? CodexLimits.tint : ModelPalette.accent
        let label: (name: String, windowSuffix: String?) = {
            if isCodex {
                let name = row.title.isEmpty ? "Codex" : row.title
                return (name, CodexLimits.shortLabel(ofRow: row.id))
            }
            switch row.id {
            case "session": return ("Claude", "5h")
            case "weekly": return ("Claude", "7d")
            default: return (t.quotaTitle(id: row.id, fallback: row.title), nil)
            }
        }()
        let rowPace = pace(row)
        let readingDate = readAt(row.id)
        let helpTitle = isCodex
            ? CodexLimits.title(of: row, t: t)
            : [label.name, label.windowSuffix].compactMap { $0 }.joined(separator: " ")

        return LimitRowItem(
            agent: isCodex ? .codex : .claude,
            accent: dotColor,
            name: label.name,
            windowSuffix: label.windowSuffix,
            percent: row.percent,
            resetsAt: row.resetsAt,
            pace: rowPace,
            readAt: readingDate,
            revealed: revealed
        )
        .help(tooltip(title: helpTitle, row: row, pace: rowPace, readAt: readingDate))
    }

    private func tooltip(title: String, row: UsageRow, pace: PaceForecast?, readAt: Date?) -> String {
        var parts = [title, "\(Int(row.percent.rounded()))% used"]
        if let resetsAt = row.resetsAt {
            parts.append("resets in \(AntigravityGroupRow.compactRemaining(until: resetsAt, from: .now))")
        }
        if let pace { parts.append(pace.short { t.moment($0) }) }
        if let readAt { parts.append(AgeText.phrase(from: readAt, to: .now, t: t)) }
        return parts.joined(separator: " · ")
    }
}

/// Compact 2-column row for Gemini quota bars (`Gemini 5h`, `Gemini 7d`) showing % used and reset countdown.
struct AntigravityGroupRow: View {
    let group: AntigravityQuotaReading.Group
    let revealed: Bool
    var readAt: Date? = nil
    @Environment(\.t) private var t

    var body: some View {
        let buckets = Array(group.buckets.prefix(2))
        HStack(spacing: 20) {
            ForEach(buckets) { bucket in
                LimitRowItem(
                    agent: .antigravity,
                    accent: AntigravityLimits.tint,
                    name: group.shortName,
                    windowSuffix: AntigravityLimits.shortWindowLabel(bucket.window),
                    percent: bucket.usedPercent,
                    resetsAt: bucket.resetsAt,
                    pace: PaceForecast.steady(percent: bucket.usedPercent, resetsAt: bucket.resetsAt,
                                              minutes: AntigravityLimits.shortWindowLabel(bucket.window) == "5h" ? 300 : 7 * 1440),
                    readAt: readAt,
                    revealed: revealed
                )
            }
        }
        .frame(height: ExpandedLayout.rowHeight)
        .help(tooltipText(for: buckets))
    }

    private func tooltipText(for buckets: [AntigravityQuotaReading.Bucket]) -> String {
        let usageSummary = buckets.map { "\(AntigravityLimits.shortWindowLabel($0.window)) \(Int($0.usedPercent.rounded()))% used" }.joined(separator: ", ")
        var parts = [group.name, usageSummary]
        if let desc = group.description, !desc.isEmpty { parts.append(desc) }
        if let readAt { parts.append(AgeText.phrase(from: readAt, to: .now, t: t)) }
        return parts.joined(separator: " · ")
    }

    static func compactRemaining(until date: Date, from now: Date) -> String {
        let minutes = max(Int(date.timeIntervalSince(now) / 60), 0)
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let mins = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}

/// Frameless, minimalistic row for a single model/window limit in the expanded panel.
private struct LimitRowItem: View {
    let agent: AgentSource
    let accent: Color
    let name: String
    let windowSuffix: String?
    let percent: Double
    let resetsAt: Date?
    let pace: PaceForecast?
    let readAt: Date?
    let revealed: Bool
    @Environment(\.t) private var t
    @Environment(\.limitStyle) private var style

    var body: some View {
        if style == .rings { ringRow } else { barRow }
    }

    /// The agent's logo in its ring (lighter arc: where the window ends up at this pace); the window and its number on one
    /// line, its reset and (when it runs out before) when it is full on the next. The same two lines for every limit.
    private var ringRow: some View {
        let percentInt = Int(percent.rounded())
        return HStack(spacing: 9) {
            UsageRing(agent: agent, percent: revealed ? percent : 0, projected: revealed ? pace?.atReset : nil, diameter: 30)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .minimumScaleFactor(0.85)
                    if let windowSuffix, !windowSuffix.isEmpty {
                        Text(windowSuffix)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .fixedSize()
                    }
                    Spacer(minLength: 4)
                    Text("\(percentInt)%")
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(UsageLevel(percent: percent).color)
                        .contentTransition(.numericText())
                        .animation(.smooth(duration: 0.45), value: percentInt)
                        .fixedSize()
                }
                timesLine(percentInt: percentInt)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: ExpandedLayout.rowHeight)
    }

    /// The window and its number, the bar, then the same line as the rings': its reset, and when it is full.
    private var barRow: some View {
        let level = UsageLevel(percent: percent)
        let percentInt = Int(percent.rounded())

        return VStack(spacing: 2.5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: accent.opacity(0.45), radius: 2)
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let windowSuffix, !windowSuffix.isEmpty {
                    Text(windowSuffix)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize()
                }
                Spacer(minLength: 4)
                Text("\(percentInt)%")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(level.color)
                    .contentTransition(.numericText())
                    .animation(.smooth(duration: 0.45), value: percentInt)
                    .fixedSize()
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.11))
                    if let pace, revealed, pace.atReset > percent {
                        Capsule()
                            .fill(UsageLevel(percent: pace.atReset).color.opacity(0.24))
                            .frame(width: proxy.size.width * min(pace.atReset / 100, 1))
                    }
                    if percentInt > 0 {
                        Capsule()
                            .fill(LinearGradient(colors: [level.color.opacity(0.82), level.color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: proxy.size.width * (revealed ? min(max(percent / 100, 0.02), 1) : 0))
                            .shadow(color: level.color.opacity(0.28), radius: 2.5, y: 0)
                            .animation(.smooth(duration: 0.35), value: revealed)
                            .animation(.smooth(duration: 0.6), value: percent)
                    }
                }
            }
            .frame(height: 4.5)
            timesLine(percentInt: percentInt)
        }
        .frame(maxWidth: .infinity)
        .frame(height: ExpandedLayout.rowHeight)
    }

    /// "resets 3h 12m", and at the other end, in amber, "full ~Fri 3 PM" when it runs out before that at this pace.
    private func timesLine(percentInt: Int) -> some View {
        HStack(spacing: 4) {
            metaText(percentInt: percentInt)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if let fullAt = pace?.fullAt {
                Text("full ~\(t.moment(fullAt))")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(UsageLevel.warning.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// When it resets, else how old the reading is.
    @ViewBuilder
    private func metaText(percentInt: Int) -> some View {
        if let resetsAt {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let left = AntigravityGroupRow.compactRemaining(until: resetsAt, from: context.date)
                Text(t(.resetFmt, left))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
        } else if let readAt {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if context.date.timeIntervalSince(readAt) > 30 * 60 {
                    Text(AgeText.phrase(from: readAt, to: context.date, t: t))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }
        } else if percentInt == 0 {
            Text("Ready")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.30))
                .lineLimit(1)
        }
    }
}

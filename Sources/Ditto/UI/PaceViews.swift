import SwiftUI

/// A limit's forecast as one line of the hover card (`AgentLimits.forecasts`): amber "Claude 7d full ~Thu 11 AM · resets
/// Sun 2 PM" when it runs out before its reset, red "Claude 7d used up · resets Sun 2 PM", otherwise a dimmed "Claude 5h
/// lasts at this pace · ~64% at reset".
struct PaceLine: View {
    let forecast: AgentLimits.Forecast
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14, height: 14) // lines up with the session rows' icons
            Text(forecast.text { t.moment($0) })
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .truncationMode(.tail)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .foregroundStyle(forecast.usedUp ? UsageLevel.critical.color : forecast.pace?.runsOut == true ? UsageLevel.warning.color : .white.opacity(0.6))
        .lineLimit(1)
    }
}

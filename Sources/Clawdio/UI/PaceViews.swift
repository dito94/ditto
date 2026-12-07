import SwiftUI

/// The 5-hour pace as one line of the hover card: amber "At this pace: 100% ~15:40" when the window runs out before its
/// reset, with the pace itself on the right; otherwise a dimmed "At this pace it lasts · ~64% by 17:00", which needs
/// the whole width (with a 12-hour clock it would be cut short beside the pace).
struct PaceLine: View {
    let pace: PaceForecast
    @Environment(\.t) private var t

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14, height: 14) // lines up with the session rows' icons
            Text(pace.sentence(t.time))
                .font(.system(size: 11, weight: .medium))
                .truncationMode(.tail)
            Spacer(minLength: 6)
            if pace.runsOut, pace.perHour >= 1 {
                Text("+\(Int(pace.perHour.rounded()))%/h")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .foregroundStyle(pace.runsOut ? UsageLevel.warning.color : .white.opacity(0.6))
        .lineLimit(1)
    }
}

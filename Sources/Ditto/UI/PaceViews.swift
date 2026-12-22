import SwiftUI

/// The 5-hour pace as one line of the hover card: amber "Full ~15:40 at this pace · resets 17:00" when the window runs
/// out before its reset, otherwise a dimmed "At this pace it lasts · ~64% by 17:00". Either takes the whole width.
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
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .foregroundStyle(pace.runsOut ? UsageLevel.warning.color : .white.opacity(0.6))
        .lineLimit(1)
    }
}

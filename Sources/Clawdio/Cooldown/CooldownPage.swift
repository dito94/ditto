import AppKit
import SwiftUI

/// The groups' colors, the same eight hues in the same order as the phone app's charts (light and dark steps).
enum CooldownPalette {
    static let count = 8
    private static let light: [UInt32] = [0x2A78D6, 0xEB6834, 0x1BAF7A, 0xEDA100, 0xE87BA4, 0x008300, 0x6250D6, 0xE34948]
    private static let dark: [UInt32] = [0x3987E5, 0xD95926, 0x199E70, 0xC98500, 0xD55181, 0x008300, 0x9085E9, 0xE66767]

    /// Follows the window's light or dark appearance.
    static func color(_ slot: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor((isDark ? dark : light)[slot % count])
        })
    }

    /// For the notch panel, which is always dark.
    static func onDark(_ slot: Int) -> Color { Color(nsColor: nsColor(dark[slot % count])) }

    private static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// A ring in the group's color that empties as its session or cooldown runs out.
struct CooldownRing<Center: View>: View {
    let group: CooldownGroup
    let phase: CooldownPhase
    let now: CooldownMillis
    let size: CGFloat
    let lineWidth: CGFloat
    var color: Color?
    @ViewBuilder var center: () -> Center

    private var fraction: Double {
        switch phase {
        case .session(let endsAt, _): Double(endsAt - now) / Double(max(group.sessionSeconds * 1000, 1))
        // Out of the whole cooldown, so after an emergency session the ring goes on from where it was, not full again.
        case .cooldown(let endsAt): Double(endsAt - now) / Double(max(endsAt - group.sessionEndsAt, Int64(group.cooldownSeconds) * 1000, 1))
        default: 0
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color ?? CooldownPalette.color(group.colorSlot), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: fraction)
            center()
        }
        .frame(width: size, height: size)
    }
}

/// What a group is doing, in a few words.
func cooldownStatus(_ group: CooldownGroup, _ phase: CooldownPhase) -> String {
    switch phase {
    case .ready:
        (group.breatherSeconds > 0 ? "Breather, then " : "")
            + "\(CooldownFormat.duration(group.sessionSeconds)), then \(CooldownFormat.duration(group.cooldownSeconds)) cooldown"
    case .session(let endsAt, _): "Session · closes at \(CooldownFormat.clock(endsAt))"
    case .cooldown(let endsAt): "Cooling down · back at \(CooldownFormat.clock(endsAt))"
    case .offSchedule(let next): next.map { "Free until \(CooldownFormat.dayAndTime($0))" } ?? "Free, no days scheduled"
    }
}

/// The time left that a group's ring stands for, if any.
func cooldownTimeLeft(_ phase: CooldownPhase, now: CooldownMillis) -> String? {
    switch phase {
    case .session(let endsAt, _), .cooldown(let endsAt): CooldownFormat.countdown(endsAt - now)
    default: nil
    }
}

// MARK: - The notch panel's page

/// Cooldown in the notch panel (hourglass button): every group at a glance. Setting them up happens in the Cooldown
/// window ("Open").
struct CooldownPage: View {
    let store: CooldownStore

    var body: some View {
        let now = store.now.cooldownMillis
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Cooldown").font(.system(size: 12, weight: .semibold))
                Text("· \(today)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                Spacer(minLength: 0)
                Button {
                    CooldownWindow.show()
                } label: {
                    Text(store.groups.isEmpty ? "Set up" : "Open")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(.white.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
            }
            .lineLimit(1)
            .frame(height: 24)

            if store.groups.isEmpty {
                Text("Limit apps and websites: open one and a short session starts, then a cooldown blocks them.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollIfLive {
                    VStack(spacing: 6) {
                        ForEach(store.groups) { group in
                            PanelRow(group: group, now: now)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var today: String {
        let day = CooldownStore.dayKey(.now)
        let opened = store.groups.reduce(0) { $0 + store.count(day: day, group: $1.id, stat: .opened) }
        let blocked = store.groups.reduce(0) { $0 + store.count(day: day, group: $1.id, stat: .blocked) }
        return "today \(opened) opened · \(blocked) blocked"
    }
}

private struct PanelRow: View {
    let group: CooldownGroup
    let now: CooldownMillis

    var body: some View {
        let phase = group.phase(at: now)
        HStack(spacing: 10) {
            CooldownRing(group: group, phase: phase, now: now, size: 26, lineWidth: 3, color: CooldownPalette.onDark(group.colorSlot)) {
                EmptyView()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.displayName).font(.system(size: 12, weight: .semibold))
                Text(cooldownStatus(group, phase))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            if let left = cooldownTimeLeft(phase, now: now) {
                Text(left)
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { CooldownWindow.show(group: group.id) }
    }
}

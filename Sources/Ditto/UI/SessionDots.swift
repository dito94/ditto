import SwiftUI

// MARK: - Session dots: one per active session, under the wing's limit bar

/// What one active session is up to, as its dot in the wing (`SessionDots`). Ordered by urgency: the strip shows the
/// most urgent first and, short of room, leaves out the least urgent.
enum SessionDot: Int, Comparable {
    /// Working only because of its background agents / workflow (`AgentSession.waitingOnAgents`): a coral ring.
    case agents
    /// Its own turn is running: coral, like the hover card's spinner.
    case working
    /// Replied and not looked at yet (a few seconds at most, see `SessionStore.applySeenReplies`): white, like "…".
    case replied
    /// Waiting for your approval, an answer or a plan review: orange, like "!".
    case needsYou

    init?(_ session: AgentSession) {
        switch session.state {
        case .idle: return nil
        case .working: self = session.waitingOnAgents ? .agents : .working
        case .waitingReply: self = .replied
        case .needsApproval: self = .needsYou
        }
    }

    static func < (a: SessionDot, b: SessionDot) -> Bool { a.rawValue < b.rawValue }
}

extension SessionStore {
    /// The wing's dots: one per active session, most urgent first. None while fewer than two are active (one session:
    /// the mascot and its badge already say it all), nor in debug captures that force the headline.
    /// Sorted by look, not taken in `active` order: within one state `active` goes by last write, so a dot and a ring
    /// would swap places on every republish; dots that look alike can't be told apart anyway.
    var sessionDots: [SessionDot] {
        guard forcedHeadline == nil else { return [] }
        let dots = active.compactMap(SessionDot.init).sorted(by: >)
        return dots.count >= 2 ? dots : []
    }
}

/// The dots, in the second row of the limits wing (when it holds no second bar), from its 25 pt label column. At most `limit`; beyond that
/// three dots and "+N" (the hover card lists them all). Static: nothing moves until a session changes, then a short fade.
struct SessionDots: View {
    let dots: [SessionDot]

    /// 4 × 4.5 pt + 3 × 2 pt = 24 pt, inside the 25 pt column; three dots + "+N" ≈ 26 pt still clears "1h 05m".
    static let limit = 4
    private static let size: CGFloat = 4.5
    /// The "!" badge's orange (`StatusBadge`, the needs-you bubble).
    private static let orange = Color(red: 1.0, green: 0.60, blue: 0.22)

    var body: some View {
        let overflow = dots.count > Self.limit
        // Most urgent first, so the dots left out are never the needs-you ones.
        let shown = overflow ? Array(dots.prefix(Self.limit - 1)) : dots
        HStack(spacing: 1) {
            HStack(spacing: 2) {
                // By place, not by session: a session changing state recolours its dot instead of sliding it along.
                ForEach(Array(shown.enumerated()), id: \.offset) { _, dot in
                    mark(dot)
                        .frame(width: Self.size, height: Self.size)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            if overflow {
                Text("+\(dots.count - shown.count)")
                    .font(.system(size: 6.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize()
            }
        }
        .animation(.easeOut(duration: 0.25), value: dots)
    }

    @ViewBuilder
    private func mark(_ dot: SessionDot) -> some View {
        switch dot {
        // The glow keeps it apart from the coral ones at notch size.
        case .needsYou: Circle().fill(Self.orange).shadow(color: Self.orange.opacity(0.7), radius: 1.5)
        case .replied: Circle().fill(Color(white: 0.97))
        case .working: Circle().fill(ClawdFigure.coral)
        // A ring read better than a dimmed dot at Retina size.
        case .agents: Circle().strokeBorder(ClawdFigure.coral, lineWidth: 1.2)
        }
    }
}

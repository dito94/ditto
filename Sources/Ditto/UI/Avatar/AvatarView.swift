import SwiftUI

/// The avatar in the notch and the popup: Clawd or Clippy (Settings), both drawn in vector on a 16 × 16 grid.
/// `scale` = points per grid unit (1.75 in the notch, 2 in the popup). What plays when: see `ClawdView`.
struct AvatarView: View {
    /// The avatars' grid: 16 × 16 units of `scale` points.
    static let units: CGFloat = 16

    let scale: CGFloat
    var mood: AvatarMood = .idle
    /// Says hello when it appears (popup).
    var greets = false
    /// false = invisible (pre-warmed popup): nothing plays.
    var active = true
    /// Changes on every hover: a little hop.
    var nudge = 0
    /// Changes on every click on the mascot: he reacts (`poke.reaction`).
    var poke = Poke()
    /// Goes up on each approval reminder (`SessionStore.reminders`): the mascot insists again, harder.
    var remind = 0
    /// What goes on around it, set by the notch: walking along the pill, the pointer, a bubble appearing, the hour.
    var cues = MascotCues()
    @Environment(\.avatarCharacter) private var character

    var body: some View {
        switch character {
        case .clawd: ClawdView(scale: scale, mood: mood, greets: greets, active: active, nudge: nudge, poke: poke, remind: remind, cues: cues)
        case .clippy: ClippyView(scale: scale, mood: mood, greets: greets, active: active, nudge: nudge, poke: poke, remind: remind, cues: cues)
        default: MascotView(character: character, scale: scale, mood: mood, greets: greets, active: active, nudge: nudge, poke: poke, remind: remind, cues: cues)
        }
    }
}

/// What goes on around the mascot that it reacts to: set by the notch (`CollapsedContent`, the side switch walk),
/// read by every avatar view.
struct MascotCues: Equatable {
    /// Being walked along the pill (a stroll, a peek at the numbers, the move to the other wing): it strides.
    var walking = false
    /// Which way it walks or turns its head: -1 left … 1 right (0: no preference).
    var heading: CGFloat = 0
    /// Where the pointer is while it hovers the pill, seen from the mascot: -1…1 on each axis (y down); nil otherwise.
    var gaze: CGSize? = nil
    /// Goes up each time a speech bubble appears under it: it glances down at it.
    var glance = 0
    /// Which way the pill's outer edge is (-1: left wing, 1: right): where it leans when idle.
    var outward: CGFloat = -1
    /// Between midnight and five: slower blinks, yawns, dozes off sooner.
    var lateNight = false

    /// Local hour in the late-night range (00:00–04:59).
    static func isLateNight(_ date: Date = .now) -> Bool {
        Calendar.current.component(.hour, from: date) < 5
    }
}

/// A click on the mascot: `count` changes on every click; `reaction` is how he takes it (`SessionStore.poke`).
struct Poke: Equatable {
    /// Pleased; annoyed at four clicks within 6 s; at ten within 10 s his signature collapse, after which he sulks
    /// (`\.mascotSulking`); clicked while sulking, a cold shoulder.
    enum Reaction: Equatable { case pleased, annoyed, meltdown, sulk }

    var count = 0
    var reaction = Reaction.pleased

    /// Clicks within `meltdownWindow` seconds that make him melt down…
    static let meltdownClicks = 10
    static let meltdownWindow: TimeInterval = 10
    /// …and how long he sulks from then on (the meltdown itself plays during the first 4–7 s of it).
    static let sulkFor: TimeInterval = 30
}

// MARK: - Sulking (after a meltdown)

private struct MascotSulkingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The mascot sulks after a meltdown (`SessionStore.sulking`): set on the notch's root view, read by every avatar.
    var mascotSulking: Bool {
        get { self[MascotSulkingKey.self] }
        set { self[MascotSulkingKey.self] = newValue }
    }
}

import SwiftUI

// Pose changes played on the mascot's own clock (2026-10-15). Every avatar moves by changing its pose along a curve
// (a blink, a hop, a signature move). SwiftUI's `withAnimation` played those at the display's rate — 120 Hz on a
// ProMotion screen — and each frame re-renders the whole figure: two thirds of a mascot's redraws while it worked.
// Here the avatar keeps the change (`PoseMotion`) and its timeline draws it at `PoseCurve.fps`, along the same curves
// (SwiftUI's own `UnitCurve` and `Spring`).

/// A pose an avatar can be caught halfway through: numbers in between, anything else (which eyes, a prop held) as
/// the target from the start.
protocol MixablePose: Equatable {
    /// `a` + (`b` − `a`) × `t` for every number (`t` beyond 0…1 overshoots, as a spring does); the rest as in `b`.
    static func mix(_ a: Self, _ b: Self, _ t: Double) -> Self
    /// Whether nothing but numbers differ (`shapeChanges`): otherwise views come and go, and their transitions want
    /// a SwiftUI animation.
    func sameShape(as other: Self) -> Bool
}

extension MixablePose {
    func sameShape(as other: Self) -> Bool { true }
}

/// A pose change under way: from `from` to `to` along `curve`, started at `start`.
struct PoseMotion<Pose: MixablePose> {
    let id = UUID()
    let from: Pose
    let to: Pose
    let curve: PoseCurve
    let start: Date

    /// Towards `to` from wherever the avatar is now: where `current` has got to, else `rest`.
    init(to: Pose, along curve: PoseCurve, from current: PoseMotion?, rest: Pose, now: Date = .now) {
        from = current?.pose(at: now) ?? rest
        self.to = to
        self.curve = curve
        start = now
    }

    func pose(at date: Date) -> Pose {
        pose(after: date.timeIntervalSince(start))
    }

    /// Where it has got to `t` seconds in.
    func pose(after t: Double) -> Pose {
        t >= curve.duration ? to : Pose.mix(from, to, curve.progress(at: max(0, t)))
    }
}

/// The curves avatars move along: SwiftUI's own (`UnitCurve`, `Spring`), evaluated at the avatar's frame times. Named
/// like SwiftUI's animations, so the moves read the same: `set(.spring(response: 0.3, dampingFraction: 0.6))`.
struct PoseCurve {
    /// Frame rate of pose changes (debug builds: CLAWDIO_POSE_FPS to measure others).
    static let fps: Double = {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["CLAWDIO_POSE_FPS"].flatMap(Double.init) { return value }
        #endif
        return 30
    }()

    let duration: Double
    /// The same curve as a SwiftUI animation: for the views that come and go with a change (`sameShape`).
    let animation: Animation
    private let progress: (Double) -> Double

    func progress(at t: Double) -> Double { progress(t) }

    private init(duration: Double, animation: Animation, progress: @escaping (Double) -> Double) {
        self.duration = duration
        self.animation = animation
        self.progress = progress
    }

    private static func timing(_ curve: UnitCurve, _ duration: Double, _ animation: Animation) -> PoseCurve {
        PoseCurve(duration: duration, animation: animation) { duration > 0 ? curve.value(at: min(1, $0 / duration)) : 1 }
    }

    static func linear(duration: Double) -> PoseCurve { timing(.linear, duration, .linear(duration: duration)) }
    static func easeIn(duration: Double) -> PoseCurve { timing(.easeIn, duration, .easeIn(duration: duration)) }
    static func easeOut(duration: Double) -> PoseCurve { timing(.easeOut, duration, .easeOut(duration: duration)) }
    static func easeInOut(duration: Double) -> PoseCurve { timing(.easeInOut, duration, .easeInOut(duration: duration)) }

    static func spring(response: Double, dampingFraction: Double) -> PoseCurve {
        let spring = Spring(response: response, dampingRatio: dampingFraction)
        return PoseCurve(duration: spring.settlingDuration, animation: .spring(response: response, dampingFraction: dampingFraction)) {
            spring.value(target: 1.0, time: $0)
        }
    }
}

/// An avatar's frame times: every 1/`fps` s while something moves, none while it is still (`fps` 0).
struct MascotTicks: TimelineSchedule {
    let fps: Double

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard fps > 0 else { return AnyIterator(CollectionOfOne(startDate).makeIterator()) }
        let step = 1 / fps
        var next = startDate
        return AnyIterator {
            defer { next += step }
            return next
        }
    }
}

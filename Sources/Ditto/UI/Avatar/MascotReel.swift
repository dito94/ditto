import AppKit
import SwiftUI

// The notch's mascot on its own layer (2026-10-15). A frame from `MascotFrames` was only a picture swap, but each one
// still cost ~2 ms of main thread: SwiftUI updating the whole notch window for it (its graph, the display list, a
// constraints pass in the hosting view), 15–30 times a second while the mascot moved. Now a pop-culture mascot in the
// notch hands what it is about to draw (`MascotReel`: the pose change under way, its own motion's clock) to a plain Core
// Animation layer, which plays the cached pictures as one keyframe animation on `contents` (discrete): the window server
// flips the frames, and the app does nothing until the pose changes again. Frames the cache hasn't got yet are drawn
// when they are due, as before, and set straight on the layer. Same frames at the same moments as `MascotView.frame(at:)`.

/// What the mascot's layer plays: everything `MascotView` draws a frame from, for any moment from now on.
struct MascotReel: Equatable {
    var character: AvatarCharacter
    var activity: AvatarActivity?
    var attention: Bool
    var walking: Bool
    var unit: CGFloat
    /// Pixels per point on this screen (the pictures' resolution).
    var scale: CGFloat
    /// Where the pose is going, and where it stays once `motion` is over.
    var pose: MascotPose
    var motion: PoseMotion<MascotPose>?
    /// The figure's own motion (chomping, the dome, a stride…) runs from here; nil: it stands still.
    var liveSince: Date?

    /// Debug builds: CLAWDIO_MASCOT_LAYER=0 draws the notch's mascot through SwiftUI as before, to compare. Never in
    /// `--snapshot` captures (`ImageRenderer` can't draw a layer) or with the frame cache off.
    @MainActor static var enabled: Bool {
        guard MascotFrames.enabled, !Reveal.instant else { return false }
        #if DEBUG
        return ProcessInfo.processInfo.environment["CLAWDIO_MASCOT_LAYER"] != "0"
        #else
        return true
        #endif
    }

    /// At most this many frames are planned at once (the cache keeps 2 s of motion: 60 at 30 fps).
    static let most = 200

    static func == (a: MascotReel, b: MascotReel) -> Bool {
        a.character == b.character && a.activity == b.activity && a.attention == b.attention && a.walking == b.walking
            && a.unit == b.unit && a.scale == b.scale && a.pose == b.pose && a.motion?.id == b.motion?.id
            && a.liveSince == b.liveSince
    }

    /// The frame showing `pose` with the figure's clock at `clock` s.
    func scene(pose: MascotPose, clock: Double) -> MascotScene {
        MascotScene(pose: pose, activity: activity, working: activity != nil, attention: attention, time: clock, unit: unit,
                    walking: walking)
    }

    /// One frame: when it comes on screen, and what it shows.
    struct Frame {
        let start: Date
        let scene: MascotScene
        let key: MascotFrames.Key
    }

    /// The frames from `now` on, each with the moment it comes on screen (the first one is on screen at `now`). Looked
    /// at every 1/`PoseCurve.fps` s from the start of the pose change under way (else from the start of the figure's
    /// motion): the pose on whole frames of its change, the figure's clock on whole frames at `MascotView.fps` — as
    /// `MascotView.frame(at:)` reads them — and a new frame only when the picture changes. Ends on the still frame once
    /// nothing moves, or at the last frame the cache keeps (`MascotFrames.span` of the figure's clock: from there
    /// `MascotView` draws live).
    func frames(from now: Date) -> [Frame] {
        let rate = PoseCurve.fps
        let changing = motion.map { now.timeIntervalSince($0.start) < $0.curve.duration } ?? false
        guard changing || liveSince != nil else {
            let still = scene(pose: pose, clock: 0)
            return [Frame(start: now, scene: still, key: MascotFrames.key(character: character, scene: still, scale: scale))]
        }
        let anchor = changing ? motion!.start : liveSince!
        // (A hair past: whole frames computed in floating point land a hair short of their step.)
        var n = max(0, Int((now.timeIntervalSince(anchor) * rate + 1e-6).rounded(.down)))
        var frames: [Frame] = []
        while frames.count < Self.most {
            let offset = Double(n) / rate
            var shown = pose
            var settled = true
            if changing, let motion {
                shown = motion.pose(after: offset)
                settled = offset >= motion.curve.duration
            }
            var clock = 0.0
            if let liveSince {
                let elapsed = offset + anchor.timeIntervalSince(liveSince)
                if elapsed >= MascotFrames.span { break }
                clock = MascotFrames.step(elapsed + 1e-6, fps: MascotView.fps)
            }
            let next = scene(pose: shown, clock: clock)
            let key = MascotFrames.key(character: character, scene: next, scale: scale)
            if key != frames.last?.key {
                frames.append(Frame(start: anchor.addingTimeInterval(offset), scene: next, key: key))
            }
            // Not moving on its own: the change is over, this is the still frame.
            if liveSince == nil, settled { break }
            n += 1
        }
        return frames
    }
}

/// The notch's mascot on its own Core Animation layer (see the top of this file).
struct MascotReelView: NSViewRepresentable {
    let reel: MascotReel

    func makeNSView(context: Context) -> MascotReelLayerView { MascotReelLayerView() }

    func updateNSView(_ view: MascotReelLayerView, context: Context) { view.play(reel) }

    static func dismantleNSView(_ view: MascotReelLayerView, coordinator: ()) { view.stop() }
}

/// Plays a `MascotReel`: every frame the cache already has as one keyframe animation on the layer's `contents`; a frame
/// it hasn't got is drawn when it is due, and the rest planned again from there.
final class MascotReelLayerView: NSView {
    /// The layer the pictures play on (filling the view).
    let player = CALayer()
    private var reel: MascotReel?
    /// Goes up with every plan: a wake-up left over from an older one does nothing.
    private var generation = 0
    private var wake: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        player.contentsGravity = .resize
        // No implicit animations: a new picture or size is there at once.
        player.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "contentsScale": NSNull()]
        layer?.addSublayer(player)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Clicks go through to the SwiftUI views it sits in (a click on the mascot pokes it; elsewhere it opens the panel).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        player.frame = bounds
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        player.frame = bounds
    }

    func play(_ reel: MascotReel) {
        guard reel != self.reel else { return }
        self.reel = reel
        plan(from: .now)
    }

    func stop() {
        wake?.cancel()
        generation += 1
    }

    private func plan(from now: Date) {
        wake?.cancel()
        generation += 1
        guard let reel else { return }
        let frames = reel.frames(from: now)
        guard let first = frames.first else { return } // past what the cache keeps: `MascotView` draws it live now
        Probe.count("reel.plan")
        let cache = MascotFrames.shared
        // The frame on screen now (drawn now if it is new), then every following one the cache already has.
        guard let image = cache.image(character: reel.character, scene: first.scene, scale: reel.scale, key: first.key) else { return }
        var images = [image]
        while images.count < frames.count, let next = cache.cached(frames[images.count].key) {
            images.append(next)
        }
        let cut = images.count

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        player.removeAnimation(forKey: "reel")
        player.contentsScale = reel.scale
        // Where it stays when the animation is over (the last frame of the change, or of what the cache has).
        player.contents = images.last
        if cut > 1 {
            let start = first.start
            // Until the next frame to draw, else one frame past the last (which then stays, as the layer's contents).
            let end = cut < frames.count ? frames[cut].start : frames[cut - 1].start.addingTimeInterval(1 / PoseCurve.fps)
            let duration = end.timeIntervalSince(start)
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = images
            animation.keyTimes = frames[..<cut].map { NSNumber(value: $0.start.timeIntervalSince(start) / duration) } + [1]
            animation.calculationMode = .discrete
            animation.duration = duration
            // The first frame came on a moment ago (at most a frame): the animation is already that far in.
            animation.beginTime = player.convertTime(CACurrentMediaTime() + start.timeIntervalSinceNow, from: nil)
            player.add(animation, forKey: "reel")
            Probe.count("reel.animation")
        }
        CATransaction.commit()

        guard cut < frames.count else { return }
        let due = frames[cut].start
        let generation = generation
        wake = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
            guard let self, !Task.isCancelled, self.generation == generation else { return }
            self.plan(from: max(due, .now))
        }
    }
}

private struct MascotOnLayerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The pop-culture mascot plays its frames on its own layer (`MascotReelView`): set for the notch's mascot only (the
    /// panel's, the launch animation's and the walkers' are drawn by SwiftUI: they are scaled, mirrored or rarely seen).
    var mascotOnLayer: Bool {
        get { self[MascotOnLayerKey.self] }
        set { self[MascotOnLayerKey.self] = newValue }
    }
}

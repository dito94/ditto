#if DEBUG
import AppKit
import SwiftUI

/// `Clawdio --reel-selftest`: the notch mascot's own layer (`MascotReel`, `MascotReelLayerView`). The frames it plans
/// (same pictures at the same moments as `MascotView.frame(at:)`, no repeats, where they stop); the keyframe animation
/// it builds from cached pictures and the missing frame drawn when it is due; then, in a small window shown for ~2 s at
/// the bottom left of the screen, the layer inside SwiftUI: a SwiftUI view above it stays above it, a mask clips it,
/// and a click on it reaches the mascot's tap gesture.
@MainActor
enum ReelSelftest {
    struct Out {
        var lines: [String] = []
        var failed = 0
        mutating func check(_ name: String, _ ok: Bool) {
            lines.append((ok ? "ok   " : "FAIL ") + name)
            if !ok { failed += 1 }
        }
    }

    static func run() async -> ([String], Bool) {
        var out = Out()
        let now = Date.now
        let frame = 1 / PoseCurve.fps
        var reel = MascotReel(character: .bender, activity: .run, attention: false, walking: false, unit: 1.75, scale: 2,
                              pose: MascotPose(), motion: nil, liveSince: nil)

        // What `MascotView.frame(at:)` draws at `date` (its date arithmetic), to compare with the plan.
        func drawn(_ reel: MascotReel, at date: Date) -> MascotFrames.Key {
            let clock = reel.liveSince.map { MascotFrames.step(date.timeIntervalSince($0), fps: MascotView.fps) } ?? 0
            let pose = reel.motion.map { $0.pose(at: $0.start + MascotFrames.step(date.timeIntervalSince($0.start), fps: PoseCurve.fps)) } ?? reel.pose
            return MascotFrames.key(character: reel.character, scene: reel.scene(pose: pose, clock: clock), scale: reel.scale)
        }
        func consistent(_ reel: MascotReel, _ frames: [MascotReel.Frame]) -> Bool {
            // Each frame is what the old path's timeline drew at each of its 30 fps ticks (here on the change's own
            // frames) from when the frame comes on until the next one.
            zip(frames, frames.dropFirst().map(\.start) + [frames.last!.start.addingTimeInterval(frame)]).allSatisfy { f, next in
                stride(from: 0, to: next.timeIntervalSince(f.start) - 1e-4, by: frame).allSatisfy { drawn(reel, at: f.start.addingTimeInterval($0 + 0.001)) == f.key }
            }
        }
        func noRepeats(_ frames: [MascotReel.Frame]) -> Bool { zip(frames, frames.dropFirst()).allSatisfy { $0.key != $1.key } }

        // Still.
        let still = reel.frames(from: now)
        out.check("still: one frame, now, clock 0", still.count == 1 && still[0].start == now && still[0].scene.time == 0)

        // A pose change alone (a hop's rise: easeOut 0.17 s, begun 0.05 s ago).
        var up = MascotPose()
        up.hop = 1.8
        up.squash = -0.06
        reel.pose = up
        reel.motion = PoseMotion(to: up, along: .easeOut(duration: 0.17), from: nil, rest: MascotPose(), now: now.addingTimeInterval(-0.05))
        let change = reel.frames(from: now)
        out.check("change: first frame on screen now", change[0].start <= now && now.timeIntervalSince(change[0].start) < frame)
        out.check("change: whole frames of the change", change.allSatisfy { f in
            let n = f.start.timeIntervalSince(reel.motion!.start) * PoseCurve.fps
            return abs(n - n.rounded()) < 1e-3
        })
        out.check("change: ends on its target, held", change.last!.scene.pose == up && change.count <= 6)
        out.check("change: same pictures at the same moments as before", consistent(reel, change))
        out.check("change: no repeated frame", noRepeats(change))

        // The figure's own motion alone (a burst begun 0.5 s ago): 15 fps on its clock, up to the cache's span.
        reel.pose = MascotPose()
        reel.motion = nil
        reel.liveSince = now.addingTimeInterval(-0.5)
        let burst = reel.frames(from: now)
        let gaps = zip(burst, burst.dropFirst()).map { $1.start.timeIntervalSince($0.start) }
        // (The first one came on before now, mid-way through its frame.)
        out.check("burst: a frame every 1/15 s", gaps.dropFirst().allSatisfy { abs($0 - 1 / MascotView.fps) < 1e-6 })
        out.check("burst: clock on whole frames up to the span", burst.first!.scene.time == MascotFrames.step(0.5 + 1e-6, fps: MascotView.fps)
                    && abs(burst.last!.scene.time - (MascotFrames.span - 1 / MascotView.fps)) < 1e-6)
        out.check("burst: same pictures at the same moments as before", consistent(reel, burst))

        // Both: a spring under way during a burst (the motion's frames at 30 fps, the clock still at 15).
        var happy = MascotPose()
        happy.happy = 0.8
        reel.pose = happy
        reel.motion = PoseMotion(to: happy, along: .spring(response: 0.25, dampingFraction: 0.6), from: nil, rest: MascotPose(),
                                 now: now.addingTimeInterval(-0.02))
        reel.liveSince = now.addingTimeInterval(-0.3137)
        let both = reel.frames(from: now)
        out.check("both: same pictures at the same moments as before", consistent(reel, both))
        out.check("both: no repeated frame", noRepeats(both))
        out.check("both: stops at the span", both.last!.scene.time < MascotFrames.span
                    && both.last!.start.timeIntervalSince(reel.liveSince!) > MascotFrames.span - 2 / MascotView.fps)

        // Past the span: nothing planned (MascotView draws live from there).
        reel.motion = nil
        reel.liveSince = now.addingTimeInterval(-MascotFrames.span - 0.01)
        out.check("past the span: no frames", reel.frames(from: now).isEmpty)

        // The layer: a burst whose first frames are cached plays them as one animation; the next is drawn when due.
        reel.pose = MascotPose()
        reel.liveSince = Date.now
        for f in reel.frames(from: reel.liveSince!).prefix(8) {
            _ = MascotFrames.shared.image(character: reel.character, scene: f.scene, scale: reel.scale, key: f.key)
        }
        // The same burst starting now (its pictures go by its clock, not the time of day).
        reel.liveSince = Date.now
        let plan = reel.frames(from: reel.liveSince!)
        let missing = plan[8].key
        out.check("layer: frame 9 not drawn yet", MascotFrames.shared.cached(missing) == nil)
        let view = MascotReelLayerView()
        view.setFrameSize(NSSize(width: 42, height: 42))
        view.play(reel)
        let animation = view.currentAnimation
        out.check("layer: 8 cached frames as one discrete animation", animation?.values?.count == 8 && animation?.calculationMode == .discrete
                    && animation?.keyTimes?.count == 9)
        out.check("layer: holds the last of them after", (view.currentContents as AnyObject?) === (MascotFrames.shared.cached(plan[7].key) as AnyObject?))
        try? await Task.sleep(for: .seconds(plan[8].start.timeIntervalSinceNow + 0.1))
        out.check("layer: frame 9 drawn when due", MascotFrames.shared.cached(missing) != nil)
        view.stop()

        // In SwiftUI: z-order, mask, click.
        await window(&out)
        return (out.lines + ["\(out.failed == 0 ? "all passed" : "\(out.failed) failed")"], out.failed == 0)
    }

    /// What the window's mascot does (the test changes it as it goes).
    final class Driver: ObservableObject {
        @Published var mood: AvatarMood = .working(.run)
        @Published var gaze: CGSize?
        var taps = 0
    }

    /// A Bender on the layer in an 80 × 80 pt window; a red dot drawn by SwiftUI over its middle-left; the whole masked
    /// to its left half.
    struct Harness: View {
        @ObservedObject var driver: Driver

        var body: some View {
            ZStack {
                AvatarView(scale: 1.75, mood: driver.mood, cues: MascotCues(gaze: driver.gaze))
                    .environment(\.mascotOnLayer, true)
                    .contentShape(Rectangle())
                    .onTapGesture { driver.taps += 1 }
                Color.red.frame(width: 4, height: 4).offset(x: -8, y: 0).allowsHitTesting(false)
            }
            .frame(width: 80, height: 80)
            .mask(alignment: .leading) { Rectangle().frame(width: 40) }
            .environment(\.avatarCharacter, .bender)
        }
    }

    /// The harness, working: captured, clicked; then its eyes follow a pointer (drawn live) and come back (the layer
    /// again); then a session needs it: its hops run past the cached span (live) and the layer takes over again.
    private static func window(_ out: inout Out) async {
        let driver = Driver()
        let content = Harness(driver: driver)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let window = NSWindow(contentRect: NSRect(x: screen.minX + 4, y: screen.minY + 4, width: 80, height: 80), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        let host = FirstMouseHostingView(rootView: content)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try? await Task.sleep(for: .seconds(1.2))

        let layered = host.subviewsDeep.contains { $0 is MascotReelLayerView }
        out.check("window: the mascot is on its layer", layered)
        guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]),
              let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            return out.check("window: captured", false)
        }
        if let path = ProcessInfo.processInfo.environment["CLAWDIO_REEL_SHOT"] {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        let px = CGFloat(image.width) / 80
        // (r, g, b, a) at (x, y) points from the top left; the capture is BGRA or RGBA depending on the info.
        func pixel(_ x: CGFloat, _ y: CGFloat) -> (r: Int, g: Int, b: Int, a: Int) {
            let i = Int(y * px) * image.bytesPerRow + Int(x * px) * 4
            let bgra = image.bitmapInfo.contains(.byteOrder32Little)
            let (c0, c1, c2, c3) = (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
            return bgra ? (c2, c1, c0, c3) : (c0, c1, c2, c3)
        }
        let dot = pixel(32, 40)
        // (Red in the display's colour space: ~(235, 80, 70).)
        out.check("window: SwiftUI drawn after it stays above it", dot.r > 200 && dot.g < 120 && dot.b < 120 && dot.a > 200)
        var right = 0, left = 0
        for y in stride(from: 20.0, through: 60, by: 1) {
            for x in stride(from: 41.0, through: 60, by: 1) where pixel(x, y).a > 0 { right += 1 }
            // (Not the red dot: 30–34 × 38–42.)
            for x in stride(from: 20.0, through: 38, by: 1) where pixel(x, y).a > 40 && !(29...35 ~= x && 37...43 ~= y) { left += 1 }
        }
        out.check("window: drawn inside the mask (\(left) points)", left > 40)
        out.check("window: nothing outside the mask (\(right) points)", right == 0)

        // A click on it (left half, clear of the dot; window points from the bottom left): the tap gesture around it, not
        // the layer, gets it.
        let point = NSPoint(x: 30, y: 48)
        out.check("window: the layer lets clicks through", !(host.hitTest(point).map { $0 is MascotReelLayerView } ?? false))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(event)
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        try? await Task.sleep(for: .milliseconds(200))
        out.check("window: a click on it reaches its tap gesture", driver.taps == 1)

        func onLayer() -> Bool { host.subviewsDeep.contains { $0 is MascotReelLayerView } }
        driver.gaze = CGSize(width: 0.6, height: -0.2)
        try? await Task.sleep(for: .milliseconds(300))
        out.check("window: eyes following the pointer are drawn live", !onLayer())
        driver.gaze = nil
        try? await Task.sleep(for: .milliseconds(300))
        out.check("window: back on the layer when the pointer leaves", onLayer())

        // Needs you: settles (0.4 s), then hops twice with its own motion running (from ~0.4 s) for 2.5–2.9 s in all.
        let start = Date.now
        driver.mood = .attention
        func at(_ t: Double) async { try? await Task.sleep(for: .seconds(max(0, t - Date.now.timeIntervalSince(start)))) }
        await at(1.2)
        out.check("window: needs you, hopping on the layer", onLayer())
        await at(2.65)
        out.check("window: past the cached span, drawn live", !onLayer())
        await at(3.8)
        out.check("window: still again, back on the layer", onLayer())
    }
}

private extension NSView {
    var subviewsDeep: [NSView] { subviews + subviews.flatMap(\.subviewsDeep) }
}

extension MascotReelLayerView {
    /// The keyframe animation playing now, and what stays after it (`--reel-selftest`).
    var currentAnimation: CAKeyframeAnimation? { player.animation(forKey: "reel") as? CAKeyframeAnimation }
    var currentContents: Any? { player.contents }
}
#endif

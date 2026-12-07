import AppKit
import Metal
import Observation
import QuartzCore
import SwiftUI

/// Extra brightness on XDR displays (Settings → Extra brightness, the sun in the panel's band), the way Vivid does it:
/// up to twice as bright at every brightness-key step, never past ~1,000 nits (what the panel sustains full-screen).
///
/// How: a 1-point window in the screen's top-left corner (under the display's rounded corner) shows one pixel brighter
/// than white. That puts the display in HDR (EDR) mode: macOS raises the backlight and dims ordinary content to match, so
/// nothing looks different, but the screen's headroom (`maximumExtendedDynamicRangeColorComponentValue`, peak ÷ white)
/// goes above 1. Then the display's gamma table is multiplied by the boost, so ordinary content uses that headroom.
/// Nothing covers the screen: password prompts, Mission Control and screenshots are untouched, and macOS restores the
/// gamma table itself if Ditto quits or crashes. Technique as in BrightIntosh (github.com/niklasr22/BrightIntosh,
/// GPL-3.0); the code here is Ditto's own.
@MainActor @Observable
final class ExtraBrightness {
    static let shared = ExtraBrightness()

    private(set) var enabled: Bool
    /// 0…1: how much of the 2× the boost may use (Settings slider).
    private(set) var strength: Double
    /// Whether a display here can be boosted (the built-in XDR panel, a Pro / Studio Display XDR).
    private(set) var supported = false
    /// The boost on the main boosted display right now (1 = none), for Settings.
    private(set) var appliedBoost: Double = 1
    /// The boost is held below the strength by the 1,000-nit ceiling (brightness keys near the top).
    private(set) var heldAtCeiling = false

    /// The most the slider allows: twice as bright.
    nonisolated static let maxBoost = 2.0
    /// Share of the headroom the boost may use: the headroom is peak ÷ white and the peak is 1,600 nits, so white × boost
    /// stays at or under 1,000 nits (the sustained full-screen maximum), well short of clipping.
    nonisolated static let sustainedShare = 1000.0 / 1600.0
    /// Headroom above which the display is in HDR mode.
    nonisolated static let hdrReady = 1.05
    /// Warm sun yellow: the band's sun while it's on, the strength slider.
    nonisolated static let tint = Color(red: 1.0, green: 0.80, blue: 0.32)

    @ObservationIgnored private var boosters: [CGDirectDisplayID: Booster] = [:]
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// The displays must be looked at again (turned on, screens changed) before the next step.
    @ObservationIgnored private var needsSync = true

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "clawdio.extraBrightness")
        strength = UserDefaults.standard.object(forKey: "clawdio.extraBrightnessStrength") as? Double ?? 1
        supported = NSScreen.screens.contains(where: Self.canBoost)
        #if DEBUG
        // Snapshots: CLAWDIO_BRIGHTNESS=on shows it on at 1.8× (nothing is boosted: `start` isn't called there), =held
        // held at the 1,000-nit ceiling.
        if let shown = ProcessInfo.processInfo.environment["CLAWDIO_BRIGHTNESS"] {
            enabled = true
            supported = true
            strength = 0.8
            appliedBoost = shown == "held" ? 1.66 : 1.8
            heldAtCeiling = shown == "held"
        }
        #endif
    }

    /// From `NotchController`: follows screen changes and wake-ups, and boosts at once if it was left on.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            },
        ] + [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification].map {
            workspace.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            }
        }
        if enabled { kick() }
    }

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        needsSync = true
        UserDefaults.standard.set(on, forKey: "clawdio.extraBrightness")
        UsageModel.diag("extra brightness: \(on ? "on" : "off") (strength \(Int((strength * 100).rounded())) %)")
        kick()
    }

    func setStrength(_ value: Double) {
        strength = min(1, max(0, value))
        UserDefaults.standard.set(strength, forKey: "clawdio.extraBrightnessStrength")
        if enabled { kick() }
    }

    /// The boost for this strength at this headroom: 1 + strength (up to 2×), held to the 1,000-nit ceiling; none while
    /// the display isn't in HDR mode (a gamma table above 1 would only clip).
    nonisolated static func boost(strength: Double, headroom: Double) -> Double {
        guard headroom > hdrReady else { return 1 }
        let wanted = 1 + (maxBoost - 1) * min(1, max(0, strength))
        return max(1, min(wanted, headroom * sustainedShare))
    }

    /// The built-in XDR panel (HDR headroom up to 16; other built-in panels report far less) or an external XDR display.
    nonisolated static func canBoost(_ screen: NSScreen) -> Bool {
        guard let id = screen.displayID else { return false }
        if CGDisplayIsBuiltin(id) != 0 { return screen.maximumPotentialExtendedDynamicRangeColorComponentValue >= 4 }
        return ["Pro Display XDR", "Studio Display XDR"].contains(screen.localizedName)
    }

    // MARK: Running

    private func screensChanged() {
        supported = NSScreen.screens.contains(where: Self.canBoost)
        guard enabled || !boosters.isEmpty else { return }
        for booster in boosters.values { booster.trigger.redraw() }
        needsSync = true
        kick()
    }

    /// (Re)starts the loop at once: it fades to the new target, then settles to a slow check.
    private func kick() {
        loopTask?.cancel()
        loopTask = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        if enabled, needsSync {
            needsSync = false
            syncBoosters()
        }
        var lastCheck = Date.distantPast
        while !Task.isCancelled {
            let moving = step()
            if !enabled, !moving {
                tearDown()
                return
            }
            // Something else (a wake-up, a display change, another app) may have reset a gamma table.
            if Date.now.timeIntervalSince(lastCheck) > 2 {
                lastCheck = .now
                for booster in boosters.values { booster.reapplyIfReset() }
            }
            try? await Task.sleep(for: moving ? .milliseconds(16) : .milliseconds(400))
        }
    }

    /// One boosted display per screen that can take it; displays gone are handed back.
    private func syncBoosters() {
        let screens = NSScreen.screens.filter(Self.canBoost)
        let ids = Set(screens.compactMap(\.displayID))
        for (id, booster) in boosters where !ids.contains(id) {
            booster.close()
            boosters[id] = nil
        }
        for screen in screens {
            guard let id = screen.displayID else { continue }
            if let booster = boosters[id] {
                booster.trigger.place(on: screen)
            } else if let booster = Booster(id: id, screen: screen) {
                boosters[id] = booster
                UsageModel.diag("extra brightness: boosting \(screen.localizedName) (display \(id))")
            } else {
                UsageModel.diag("extra brightness: no gamma table for \(screen.localizedName) (display \(id))")
            }
        }
    }

    /// Moves every display a step towards its target. Returns whether one is still on its way.
    private func step() -> Bool {
        var moving = false
        var shown: (boost: Double, held: Bool)?
        for booster in boosters.values {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == booster.id }) else { continue }
            let headroom = Double(screen.maximumExtendedDynamicRangeColorComponentValue)
            let target = enabled ? Self.boost(strength: strength, headroom: headroom) : 1
            if enabled, CGDisplayIsAsleep(booster.id) == 0 { booster.trigger.keepAlive(hdr: headroom > Self.hdrReady) }
            // Headroom gone (HDR mode ended): straight down, a boost past it would clip. Otherwise a short fade.
            let next = booster.applied > headroom * 0.98 || abs(target - booster.applied) <= 0.04
                ? target
                : booster.applied + (target > booster.applied ? 0.04 : -0.04)
            if abs(next - booster.applied) > 0.0005 { booster.apply(next) }
            moving = moving || abs(target - booster.applied) > 0.0005
            if shown == nil || CGDisplayIsBuiltin(booster.id) != 0 {
                let wanted = 1 + (Self.maxBoost - 1) * strength
                shown = (booster.applied, enabled && headroom > Self.hdrReady && target < wanted - 0.01)
            }
        }
        if appliedBoost != shown?.boost ?? 1 { appliedBoost = shown?.boost ?? 1 }
        if heldAtCeiling != shown?.held ?? false { heldAtCeiling = shown?.held ?? false }
        return moving
    }

    private func tearDown() {
        for booster in boosters.values { booster.close() }
        boosters.removeAll()
        CGDisplayRestoreColorSyncSettings()
        appliedBoost = 1
        heldAtCeiling = false
    }
}

/// One display: its untouched gamma table, the boost in it now, and its HDR trigger.
@MainActor
private final class Booster {
    let id: CGDirectDisplayID
    let trigger: EDRTrigger
    private(set) var applied = 1.0
    private let base: GammaRamp
    private var resets = 0

    init?(id: CGDirectDisplayID, screen: NSScreen) {
        guard let base = GammaRamp(display: id) else { return nil }
        self.id = id
        self.base = base
        trigger = EDRTrigger(screen: screen)
    }

    func apply(_ boost: Double) {
        applied = boost
        base.set(on: id, times: boost)
    }

    /// The table isn't what was set (the system restored it): set it again. Logged the first few times.
    func reapplyIfReset() {
        guard applied > 1.0005, let current = GammaRamp(display: id),
              abs(current.top - base.top * Float(applied)) > 0.003 else { return }
        resets += 1
        if resets <= 3 { UsageModel.diag("extra brightness: display \(id)'s gamma table was reset, boosting again") }
        base.set(on: id, times: applied)
    }

    func close() {
        base.set(on: id, times: 1)
        trigger.close()
    }
}

/// A display's gamma table (256 steps per channel), as `CGGetDisplayTransferByTable` gives it.
private struct GammaRamp {
    static let size: UInt32 = 256
    var red = [CGGammaValue](repeating: 0, count: Int(size))
    var green = [CGGammaValue](repeating: 0, count: Int(size))
    var blue = [CGGammaValue](repeating: 0, count: Int(size))

    init?(display: CGDirectDisplayID) {
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, Self.size, &red, &green, &blue, &count) == .success, count == Self.size else {
            return nil
        }
    }

    /// The white end of the red ramp: how a reset is noticed.
    var top: Float { red.last ?? 0 }

    func set(on display: CGDirectDisplayID, times boost: Double) {
        let factor = CGGammaValue(boost)
        var r = red.map { $0 * factor }, g = green.map { $0 * factor }, b = blue.map { $0 * factor }
        CGSetDisplayTransferByTable(display, Self.size, &r, &g, &b)
    }
}

/// The 1-point window that keeps a display in HDR mode: one pixel brighter than white, drawn once (macOS keeps the
/// headroom up as long as it stays on screen). Above everything, on every Space, and never clickable.
@MainActor
private final class EDRTrigger {
    private let window: NSWindow
    private let layer = CAMetalLayer()
    private var waitingSince: Date?
    private static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()

    init(screen: NSScreen) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: .borderless, backing: .buffered, defer: false)
        // Shielding level + 1: games that capture the display put their windows at shielding level.
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        window.collectionBehavior = [.stationary, .canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.sharingType = .none

        layer.device = Self.device
        layer.pixelFormat = .rgba16Float
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.wantsExtendedDynamicRangeContent = true
        layer.isOpaque = false
        layer.drawableSize = CGSize(width: 1, height: 1)
        layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        let view = NSView(frame: layer.frame)
        view.wantsLayer = true
        view.layer?.addSublayer(layer)
        window.contentView = view
        place(on: screen)
        redraw()
    }

    /// Top-left corner of the screen, under the panel's rounded corner.
    func place(on screen: NSScreen) {
        window.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.maxY - 1, width: 1, height: 1), display: false)
        window.orderFrontRegardless()
    }

    func redraw() {
        guard let queue = Self.queue, let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(1.6, 1.6, 1.6, 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// HDR mode hasn't come (or came back) within 4 s: bring the window forward and draw the pixel again.
    func keepAlive(hdr: Bool) {
        guard !hdr else { waitingSince = nil; return }
        let since = waitingSince ?? .now
        waitingSince = since
        if Date.now.timeIntervalSince(since) > 4 {
            waitingSince = .now
            window.orderFrontRegardless()
            redraw()
        }
    }

    func close() {
        window.orderOut(nil)
        window.close()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

#if DEBUG
extension ExtraBrightness {
    /// Sets in-memory `@Observable` preview state without touching `UserDefaults`, `start()`, or display gamma tables.
    /// Returns a closure that restores the previous in-memory values.
    @discardableResult
    func setDemoSnapshot(
        enabled: Bool,
        strength: Double = 0.8,
        appliedBoost: Double = 1.8,
        supported: Bool = true,
        heldAtCeiling: Bool = false
    ) -> () -> Void {
        let prevEnabled = self.enabled
        let prevStrength = self.strength
        let prevBoost = self.appliedBoost
        let prevSupported = self.supported
        let prevHeld = self.heldAtCeiling
        self.enabled = enabled
        self.strength = strength
        self.appliedBoost = appliedBoost
        self.supported = supported
        self.heldAtCeiling = heldAtCeiling
        return {
            self.enabled = prevEnabled
            self.strength = prevStrength
            self.appliedBoost = prevBoost
            self.supported = prevSupported
            self.heldAtCeiling = prevHeld
        }
    }
}
#endif

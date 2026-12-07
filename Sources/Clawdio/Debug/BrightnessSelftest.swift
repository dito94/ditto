import AppKit
import Metal
import QuartzCore

/// `Clawdio --brightness-selftest`: the extra-brightness rules (the boost for each strength and headroom), then the real
/// plumbing on this Mac's XDR display — HDR mode from a 1-point trigger, a gamma table set and read back, then handed
/// back. The live part uses a 1.03× boost for half a second, too little to see; the user's own setting is not touched.
@MainActor
enum BrightnessSelftest {
    static func run() async -> (lines: [String], passed: Bool) {
        var lines: [String] = []
        var passed = true
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append("\(ok ? "ok  " : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
            passed = passed && ok
        }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

        // Rules.
        let boost = ExtraBrightness.boost
        check("full strength, low brightness (headroom 8.4): twice as bright", near(boost(1, 8.4), 2))
        check("half strength: 1.5×", near(boost(0.5, 8.4), 1.5))
        check("no strength: no boost", near(boost(0, 8.4), 1))
        check("brightness keys at the top (headroom 2.66): held at 1,000 nits",
              near(boost(1, 2.66), 2.66 * 1000 / 1600), String(format: "%.3f×", boost(1, 2.66)))
        check("auto-brightness already at 1,000 nits (headroom 1.6): no boost", near(boost(1, 1.6), 1))
        check("not in HDR mode (headroom 1): no boost", near(boost(1, 1), 1))
        check("headroom just short of HDR mode: no boost", near(boost(1, 1.04), 1))
        for headroom in stride(from: 1.0, through: 16.0, by: 0.25) {
            let b = boost(1, headroom)
            if b > headroom * 0.98 && b > 1 { check("never past the headroom at \(headroom)", false, "\(b)") }
            // White is 1,600 nits ÷ headroom; boosted, it must stay at or under 1,000.
            if b > 1, 1600 / headroom * b > 1000.5 { check("never past 1,000 nits at \(headroom)", false, "\(b)") }
        }

        // Live plumbing.
        guard let screen = NSScreen.screens.first(where: ExtraBrightness.canBoost), let id = screen.displayID else {
            lines.append("skip live checks: no XDR display here")
            return (lines, passed)
        }
        lines.append("display: \(screen.localizedName) (\(id)), potential headroom \(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)")
        var red = [CGGammaValue](repeating: 0, count: 256), green = red, blue = red
        var count: UInt32 = 0
        check("gamma table readable", CGGetDisplayTransferByTable(id, 256, &red, &green, &blue, &count) == .success && count == 256)
        let top = red[255]

        let window = NSWindow(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.maxY - 1, width: 1, height: 1),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        let layer = CAMetalLayer()
        let device = MTLCreateSystemDefaultDevice()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.wantsExtendedDynamicRangeContent = true
        layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        layer.drawableSize = CGSize(width: 1, height: 1)
        let view = NSView(frame: layer.frame)
        view.wantsLayer = true
        view.layer?.addSublayer(layer)
        window.contentView = view
        window.orderFrontRegardless()
        if let queue = device?.makeCommandQueue(), let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColorMake(1.6, 1.6, 1.6, 1)
            buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
        let start = Date.now
        while screen.maximumExtendedDynamicRangeColorComponentValue <= ExtraBrightness.hdrReady, Date.now.timeIntervalSince(start) < 6 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let headroom = Double(screen.maximumExtendedDynamicRangeColorComponentValue)
        check("HDR mode from the 1-point trigger", headroom > ExtraBrightness.hdrReady,
              String(format: "headroom %.2f after %.1f s → boost at full strength %.2f×", headroom, Date.now.timeIntervalSince(start), boost(1, headroom)))

        var r = red.map { $0 * 1.03 }, g = green.map { $0 * 1.03 }, b = blue.map { $0 * 1.03 }
        check("boosted gamma table set", CGSetDisplayTransferByTable(id, 256, &r, &g, &b) == .success)
        var readRed = red, readGreen = green, readBlue = blue
        _ = CGGetDisplayTransferByTable(id, 256, &readRed, &readGreen, &readBlue, &count)
        check("boosted table reads back above white", abs(readRed[255] - top * 1.03) < 0.003, String(format: "white end %.4f", readRed[255]))
        try? await Task.sleep(for: .milliseconds(500))
        CGDisplayRestoreColorSyncSettings()
        _ = CGGetDisplayTransferByTable(id, 256, &readRed, &readGreen, &readBlue, &count)
        check("table handed back", abs(readRed[255] - top) < 0.003, String(format: "white end %.4f", readRed[255]))
        window.orderOut(nil)

        // The engine itself, at 5 % strength (1.05×): on, a reset by "the system", off. The setting is put back after.
        let engine = ExtraBrightness.shared
        let saved = (enabled: engine.enabled, strength: engine.strength)
        func whiteEnd() -> Float {
            _ = CGGetDisplayTransferByTable(id, 256, &readRed, &readGreen, &readBlue, &count)
            return readRed[255]
        }
        func wait(_ seconds: Double, until done: () -> Bool) async {
            let start = Date.now
            while !done(), Date.now.timeIntervalSince(start) < seconds { try? await Task.sleep(for: .milliseconds(50)) }
        }
        engine.setStrength(0.05)
        engine.setEnabled(true)
        await wait(6) { abs(engine.appliedBoost - 1.05) < 0.001 }
        check("engine on: fades to 1.05×", abs(engine.appliedBoost - 1.05) < 0.001 && abs(whiteEnd() - top * 1.05) < 0.003,
              String(format: "boost %.3f, white end %.4f", engine.appliedBoost, whiteEnd()))
        CGDisplayRestoreColorSyncSettings()
        await wait(3) { abs(whiteEnd() - top * 1.05) < 0.003 }
        check("table reset by the system: boosted again", abs(whiteEnd() - top * 1.05) < 0.003, String(format: "white end %.4f", whiteEnd()))
        engine.setEnabled(false)
        await wait(3) { engine.appliedBoost == 1 && abs(whiteEnd() - top) < 0.003 }
        check("engine off: table handed back", engine.appliedBoost == 1 && abs(whiteEnd() - top) < 0.003, String(format: "white end %.4f", whiteEnd()))
        engine.setStrength(saved.strength)
        engine.setEnabled(saved.enabled)
        return (lines, passed)
    }
}

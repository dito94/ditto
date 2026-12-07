#if DEBUG
import AppKit
import SwiftUI

/// `Ditto --make-icon <dir>`: renders the app icon from the Ditto robot (`DittoFigure`) into <dir>/AppIcon.iconset,
/// every size macOS asks for (16…1024 px, each drawn at its own size rather than scaled down), plus
/// <dir>/icon-preview.png, then exits. scripts/make-icon.sh packs the iconset into Resources/AppIcon.icns. Debug only.
@MainActor
enum IconMaker {
    /// The iconset's files and their size in pixels: 16, 32, 128, 256 and 512 pt, each at @1x and @2x.
    static let files: [(name: String, pixels: Int)] = [16, 32, 128, 256, 512].flatMap { pt in
        [("icon_\(pt)x\(pt).png", pt), ("icon_\(pt)x\(pt)@2x.png", pt * 2)]
    }

    static func run(outputDirectory: String) -> Bool {
        let folder = URL(fileURLWithPath: outputDirectory)
        let iconset = folder.appendingPathComponent("AppIcon.iconset")
        try? FileManager.default.removeItem(at: iconset)
        do {
            try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        } catch {
            print("cannot create \(iconset.path): \(error.localizedDescription)")
            return false
        }
        for file in files {
            let pixels = CGFloat(file.pixels)
            guard let png = png(AppIconArt(pixels: pixels).frame(width: pixels, height: pixels)),
                  (try? png.write(to: iconset.appendingPathComponent(file.name))) != nil
            else {
                print("failed to render \(file.name)")
                return false
            }
        }
        // Each distinct size at 1:1, on a light and a dark background (Finder, Dock).
        let preview = VStack(spacing: 0) {
            ForEach([Color(white: 0.93), Color(white: 0.12)], id: \.self) { background in
                HStack(alignment: .bottom, spacing: 24) {
                    ForEach([512, 256, 128, 64, 32, 16], id: \.self) { px in
                        AppIconArt(pixels: CGFloat(px)).frame(width: CGFloat(px), height: CGFloat(px))
                    }
                }
                .padding(24)
                .background(background)
            }
        }
        if let png = png(preview) { try? png.write(to: folder.appendingPathComponent("icon-preview.png")) }
        print("wrote", iconset.path)
        return true
    }

    /// `view` at one pixel per point (the iconset's sizes are pixels), as PNG with alpha.
    private static func png(_ view: some View) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

/// The app icon at `pixels` × `pixels`: Ditto (the robot with ditto-mark eyes) on a notch-black tile lit along its
/// sides and bottom by the pill's halo colours (like the halo, nothing over the top). Apple's macOS icon grid: at
/// 1024 px the tile is 824 px with a 100 px margin. At 16 and 32 px the robot fills more of the tile.
struct AppIconArt: View {
    let pixels: CGFloat

    /// Pixels per point of the 1024 px layout.
    private var k: CGFloat { pixels / 1024 }
    private var small: Bool { pixels <= 32 }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 185.4 * k, style: .continuous)
        ZStack {
            tile
                .fill(LinearGradient(colors: [Color(white: 0.17), Color(red: 0.035, green: 0.03, blue: 0.045)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.3), radius: 10 * k, y: 6 * k)
            ZStack {
                // Faint violet light behind him, so he doesn't stand on flat black.
                RadialGradient(colors: [Aurora.violet.opacity(0.32), Aurora.violet.opacity(0)],
                               center: UnitPoint(x: 0.5, y: 0.6), startRadius: 0, endRadius: 400 * k)
                rim(tile)
                ditto
            }
            .clipShape(tile)
            // Glassy top edge: keeps the tile's outline readable on a dark Dock.
            tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .center),
                              lineWidth: max(2.5 * k, 0.5))
        }
        .frame(width: 824 * k, height: 824 * k)
        .frame(width: pixels, height: pixels)
    }

    /// The pill's halo as a light strip inside the tile's edge: `HaloBorder.cycle` laid across once (orange at the
    /// shoulders, rose and violet, blue at the bottom centre), a core and two glows, fading out towards the top.
    private func rim(_ tile: RoundedRectangle) -> some View {
        let light = LinearGradient(colors: HaloBorder.cycle, startPoint: .leading, endPoint: .trailing)
        return ZStack {
            tile.strokeBorder(light, lineWidth: 70 * k).blur(radius: 40 * k).opacity(0.6)
            tile.strokeBorder(light, lineWidth: 22 * k).blur(radius: 9 * k).opacity(0.9)
            tile.strokeBorder(light, lineWidth: max(7 * k, 0.75))
        }
        .mask(LinearGradient(colors: [.white.opacity(0), .white], startPoint: UnitPoint(x: 0.5, y: 0.1), endPoint: UnitPoint(x: 0.5, y: 0.8)))
    }

    /// The robot spans ~0.2…14.8 of its 16 units (antenna to shoulders): centred, then lowered a touch so the
    /// shoulders sit just above the bright bottom edge.
    private var ditto: some View {
        let unit = (small ? 50 : 42) * k
        return DittoFigure(unit: unit)
            .position(x: 412 * k, y: 412 * k + 0.5 * unit + (small ? 0 : 14) * k)
    }
}
#endif

import SwiftUI

/// Ditto, the app's own little robot (its icon): a rounded screen-face head whose eyes are ditto marks (〃) — "the same
/// again", since it mirrors what your assistant is doing — with an antenna, ear discs and a smile. On the 16 × 16 grid
/// like the mascots; `glow` (0…1) brightens its eyes and antenna bulb.
struct DittoFigure: View {
    let unit: CGFloat
    var glow: CGFloat = 1

    private static let shell = [castColor(0xF4F2FB), castColor(0xD6D1E8), castColor(0xA9A2C4)]
    private static let screen = [castColor(0x221E3A), castColor(0x0D0B18)]
    private static let light = [castColor(0xFFC08A), castColor(0xFF8A5C), castColor(0xD9634A)]

    var body: some View {
        let u = unit
        ZStack(alignment: .topLeading) {
            // Shoulders, under the head.
            RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
                .fill(LinearGradient(colors: Self.shell, startPoint: .top, endPoint: .bottom))
                .grid(8, 13.6, 7.4, 2.4, u)
            // Antenna: stem and glowing bulb.
            Capsule().fill(LinearGradient(colors: [castColor(0xC9C4DD), castColor(0x8E87AD)], startPoint: .leading, endPoint: .trailing))
                .grid(8, 2.2, 0.7, 2.2, u)
            Circle().fill(RadialGradient(colors: Self.light, center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: 0.9 * u))
                .grid(8, 1.1, 1.8, 1.8, u)
                .shadow(color: castColor(0xFF8A5C, 0.7 * Double(glow)), radius: 0.8 * u)
            // Ear discs.
            ForEach([2.3, 13.7], id: \.self) { x in
                Circle().fill(LinearGradient(colors: Self.shell, startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().fill(castColor(0x8E87AD)).padding(0.55 * u))
                    .grid(x, 7.6, 2.2, 2.2, u)
            }
            // The head shell, lit from above.
            RoundedRectangle(cornerRadius: 3 * u, style: .continuous)
                .fill(LinearGradient(colors: Self.shell, startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 3 * u, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0)], startPoint: .top, endPoint: .center),
                                      lineWidth: 0.35 * u)
                )
                .grid(8, 7.6, 11.4, 9.4, u)
            // The screen face.
            RoundedRectangle(cornerRadius: 2 * u, style: .continuous)
                .fill(LinearGradient(colors: Self.screen, startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    // Glass sheen across the top of the screen.
                    Capsule().fill(.white.opacity(0.1)).frame(width: 6.4 * u, height: 0.9 * u).offset(y: 0.45 * u)
                }
                .grid(8, 7.9, 8.8, 6.4, u)
            // Eyes: a ditto mark each (two slanted ticks), glowing.
            ForEach([6.25, 9.75], id: \.self) { x in
                ForEach([-0.55, 0.55], id: \.self) { dx in
                    Capsule()
                        .fill(LinearGradient(colors: Self.light, startPoint: .top, endPoint: .bottom))
                        .grid(x + dx, 7.2, 0.72, 1.9, u)
                        .rotationEffect(.degrees(16), anchor: UnitPoint(x: (x + dx) / 16, y: 7.2 / 16))
                        .shadow(color: castColor(0xFF8A5C, 0.55 * Double(glow)), radius: 0.5 * u)
                }
            }
            // Smile.
            DittoSmile()
                .stroke(LinearGradient(colors: Self.light, startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round))
                .grid(8, 9.55, 2.8, 1.0, u)
            // Cheeks.
            ForEach([4.9, 11.1], id: \.self) { x in
                Ellipse().fill(castColor(0xFF7A8A, 0.35)).grid(x, 9.3, 1.3, 0.7, u)
            }
        }
        .frame(width: 16 * u, height: 16 * u, alignment: .topLeading)
    }
}

/// A small upward curve.
private struct DittoSmile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.6))
        return path
    }
}

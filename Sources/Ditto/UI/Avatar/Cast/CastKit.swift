import SwiftUI

// Shared drawing helpers for the cast files (one file per character: its figure and its voice). Figures draw on the
// 16 × 16 grid with `.grid(x, y, w, h, u)` (MascotView.swift) and read `MascotScene`: see the contract below.
//
// FIGURE CONTRACT (every `<Name>Figure`):
// - `let s: MascotScene`; u = s.unit points per grid unit (1.75 in the notch, 2 in the panel, 5–6 in galleries).
// - The wrapper (`MascotFigure`) already applies hop, squash, tilt, shake, the ground shadow and sparkles; don't.
// - Stand on the ground at y ≈ 14.3–14.6; keep the head below y ≈ 1 (hops lift it 2+ units).
// - Read: look (eyes / head turn, -1…1 per axis; heading while walking), eyeOpen (blink), alert (needs you),
//   happy (done, joy), sleepy (1 asleep, 0.45 worried), special (signature move 0…1), collapse (meltdown 0…1),
//   facepalm (bad finish 0…1, its own version), activity (tool while working), working, attention, walking.
// - Continuous motion uses s.time ONLY while working / attention / walking / happy > 0.5 / special > 0.01; at
//   other times the frame is frozen (s.time constant) — still poses must look right.
// - Notch size is tiny (28 pt): no hairlines (nothing thinner than ~0.5 unit), no blur, no text below ~2 units.
// - Name private helpers uniquely (file scope), use `castColor` / `castClamp` below.
// - Ditto (PokemonDitto.swift) transforms into every other figure with its own face put over theirs: redrawing a face
//   (or adding a character) means updating its entry in Ditto's disguise table.

/// `0xRRGGBB` → Color.
func castColor(_ value: UInt32, _ alpha: Double = 1) -> Color {
    Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255, opacity: alpha)
}

func castClamp(_ x: CGFloat, _ lo: CGFloat = 0, _ hi: CGFloat = 1) -> CGFloat { min(max(x, lo), hi) }

/// Stand-in until a character's real drawing lands: a tinted block with eyes.
struct CastPlaceholder: View {
    let s: MascotScene
    let tint: Color

    var body: some View {
        let u = s.unit, p = s.pose
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2 * u, style: .continuous).fill(tint).grid(8, 9, 10, 10, u)
            ForEach([6.0, 10.0], id: \.self) { x in
                Capsule().fill(.black).grid(x + p.look.width * 0.5, 8, 1.3, 2.4 * max(p.eyeOpen, 0.1), u)
            }
        }
        .rotationEffect(.degrees(80 * Double(p.collapse)), anchor: UnitPoint(x: 0.5, y: 0.9))
    }
}

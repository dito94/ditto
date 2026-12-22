import SwiftUI

/// The hover card's way in and out: a drop swells under the notch, falls on a neck of liquid that thins and lets go, and
/// spreads into the card, a little too wide at first (the spring's overshoot). `progress`: 0 = inside the notch, 1 = the
/// card. One shape redrawn per frame, with nothing blurred: no metaball filter over the whole window.
/// (Not animatable itself: `DropletModifier` hands it each frame's progress.)
struct DropletShape: Shape {
    let progress: CGFloat
    /// From the notch's bottom edge to the card's top.
    let gap: CGFloat
    var cornerRadius: CGFloat = 14

    /// The drop as it hangs, before it spreads.
    private static let drop: CGFloat = 30

    /// 0…1 over `range`, eased at both ends.
    static func ramp(_ value: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
        let x = min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// The drop's or the card's outline, without the neck. It hangs lower than the card on its way (the neck stretches),
    /// and rises back as it spreads. Past 1 the width goes on a little and the height gives way.
    func bodyFrame(in rect: CGRect) -> CGRect {
        let beyond = max(progress - 1, 0)
        let fall = Self.ramp(progress, 0...0.42)
        let widen = Self.ramp(progress, 0.34...1) + beyond * 0.9
        let deepen = Self.ramp(progress, 0.4...1) - beyond * 0.6
        let hang = 15 * Self.ramp(progress, 0.12...0.44) * (1 - Self.ramp(progress, 0.44...0.9))
        let swell = 0.6 + 0.4 * Self.ramp(progress, 0...0.3)
        let drop = CGSize(width: Self.drop * swell, height: Self.drop * swell * (1 + 0.012 * hang))
        let size = CGSize(width: drop.width + (rect.width - drop.width) * widen, height: drop.height + (rect.height - drop.height) * deepen)
        // Starts inside the notch, its underside at the edge: it shows from the first frame.
        let start = -gap - Self.drop * 0.6
        return CGRect(x: rect.midX - size.width / 2, y: rect.minY + start * (1 - fall) + hang, width: size.width, height: size.height)
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0.001 else { return Path() }
        let body = bodyFrame(in: rect)
        let round = min(body.width, body.height) / 2
        let radius = round + (min(cornerRadius, round) - round) * Self.ramp(progress, 0.6...1)
        var path = Path(roundedRect: body, cornerRadius: radius, style: .continuous)

        // The neck: from the notch's edge, wide, to the drop's shoulders; it thins as the drop falls, then lets go and
        // each half draws back.
        let edge = rect.minY - gap - 1
        let hold = 1 - Self.ramp(progress, 0.32...0.66)
        let bottom = body.minY + min(radius, 9)
        guard hold > 0.02, bottom > edge else { return path }
        let top = 22 + 44 * Self.ramp(progress, 0...0.3) * hold
        let waist = Self.drop * 0.72 * hold
        let foot = Self.drop * 0.78 + 30 * Self.ramp(progress, 0.36...0.66)
        let mid = (edge + bottom) / 2
        var neck = Path()
        neck.move(to: CGPoint(x: rect.midX - top / 2, y: edge))
        neck.addCurve(to: CGPoint(x: rect.midX - waist / 2, y: mid), control1: CGPoint(x: rect.midX - waist / 2 - 3, y: edge),
                      control2: CGPoint(x: rect.midX - waist / 2, y: mid - (mid - edge) * 0.4))
        neck.addCurve(to: CGPoint(x: rect.midX - foot / 2, y: bottom), control1: CGPoint(x: rect.midX - waist / 2, y: mid + (bottom - mid) * 0.4),
                      control2: CGPoint(x: rect.midX - waist / 2 - 3, y: bottom))
        neck.addLine(to: CGPoint(x: rect.midX + foot / 2, y: bottom))
        neck.addCurve(to: CGPoint(x: rect.midX + waist / 2, y: mid), control1: CGPoint(x: rect.midX + waist / 2 + 3, y: bottom),
                      control2: CGPoint(x: rect.midX + waist / 2, y: mid + (bottom - mid) * 0.4))
        neck.addCurve(to: CGPoint(x: rect.midX + top / 2, y: edge), control1: CGPoint(x: rect.midX + waist / 2, y: mid - (mid - edge) * 0.4),
                      control2: CGPoint(x: rect.midX + waist / 2 + 3, y: edge))
        neck.closeSubpath()
        path = path.union(neck)
        return path
    }
}

/// The card on its drop: the shape behind, the content showing through it once there is room.
struct DropletModifier: ViewModifier, Animatable {
    var progress: CGFloat
    let gap: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    #if DEBUG
    /// When each frame of the last fall was made, for `--open-selftest`.
    nonisolated(unsafe) static var frames: [CFAbsoluteTime] = []
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        let _ = Self.frames.append(CFAbsoluteTimeGetCurrent())
        #endif
        let shape = DropletShape(progress: progress, gap: gap)
        let settled = DropletShape.ramp(progress, 0.8...1)
        content
            // Grows with the drop, from its middle.
            .visualEffect { content, proxy in
                let frame = shape.bodyFrame(in: CGRect(origin: .zero, size: proxy.size))
                let scale = progress >= 1 ? 1 : max(0.3, frame.width / max(proxy.size.width, 1))
                return content.scaleEffect(scale, anchor: .top).offset(y: progress >= 1 ? 0 : max(frame.minY, 0))
            }
            .opacity(DropletShape.ramp(progress, 0.46...0.86))
            .clipShape(shape)
            .background {
                // Solid, like the notch it falls from: whatever is behind must not show through the text.
                shape.fill(.black)
                    .overlay { shape.stroke(.white.opacity(0.12 * settled), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.35 * settled), radius: 10, y: 4)
            }
    }
}

extension AnyTransition {
    /// `calm` (Reduce Motion): a fade. One modifier both ways, its curve set by whoever shows it (`Animation.droplet`):
    /// `.asymmetric` keeps both of its modifiers on the view, and each would draw a card.
    static func droplet(gap: CGFloat, calm: Bool) -> AnyTransition {
        calm ? .opacity : .modifier(active: DropletModifier(progress: 0, gap: gap), identity: DropletModifier(progress: 1, gap: gap))
    }
}

extension Animation {
    /// In on a soft spring that overshoots once; out faster, without a bounce.
    static func droplet(falling: Bool, calm: Bool) -> Animation {
        calm ? .easeOut(duration: 0.15) : falling ? .spring(response: 0.78, dampingFraction: 0.72) : .smooth(duration: 0.3)
    }
}

extension View {
    @ViewBuilder func modifier<M: ViewModifier>(_ modifier: M, when condition: Bool) -> some View {
        if condition { self.modifier(modifier) } else { self }
    }
}

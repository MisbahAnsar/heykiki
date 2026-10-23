import SwiftUI

/// The Island silhouette.
/// - `earRadius > 0`: attached to the top edge, with small concave "ears" that blend into the
///   display bezel/notch like the hardware cut-out, and continuous-curvature bottom corners.
/// - `earRadius == 0`: a free-floating continuous rounded rectangle / capsule.
struct IslandShape: Shape {
    var bottomRadius: CGFloat
    var earRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, earRadius) }
        set { bottomRadius = newValue.first; earRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        guard w > 1, h > 1 else { return Path() }
        if earRadius < 0.5 {
            return RoundedRectangle(cornerRadius: min(bottomRadius, h / 2, w / 2), style: .continuous).path(in: rect)
        }
        let e = min(earRadius, w / 4, h / 2)
        let r = max(0, min(bottomRadius, (w - 2 * e) / 2, h - e))
        let k: CGFloat = 0.45 // control-point factor approximating a continuous (squircle-like) corner
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + e, y: rect.minY + e), control: CGPoint(x: rect.minX + e, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + e, y: rect.maxY - r))
        p.addCurve(to: CGPoint(x: rect.minX + e + r, y: rect.maxY),
                   control1: CGPoint(x: rect.minX + e, y: rect.maxY - r * k),
                   control2: CGPoint(x: rect.minX + e + r * k, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - e - r, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.maxX - e, y: rect.maxY - r),
                   control1: CGPoint(x: rect.maxX - e - r * k, y: rect.maxY),
                   control2: CGPoint(x: rect.maxX - e, y: rect.maxY - r * k))
        p.addLine(to: CGPoint(x: rect.maxX - e, y: rect.minY + e))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - e, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Content transition: soft blur + fade + tiny scale from the top, the way iOS live activities morph.
struct BlurFade: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: 8 * amount)
            .scaleEffect(1 - 0.05 * amount, anchor: .top)
    }
}

extension AnyTransition {
    static func islandContent(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.15)) }
        return .asymmetric(
            insertion: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeOut(duration: 0.3).delay(0.07)),
            removal: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeIn(duration: 0.13)))
    }
}

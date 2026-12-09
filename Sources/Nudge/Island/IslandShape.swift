import SwiftUI
import NudgeCore

/// The Island silhouette.
/// - `earRadius > 0`: attached to the top edge, with circular concave "ears" that blend into the
///   display bezel/notch like the hardware cut-out, and continuous-curvature (squircle-like) bottom corners.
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
        // κ for a quarter-circle cubic; slightly reduced on bottom corners for a softer squircle.
        let kappa: CGFloat = 0.5522847498
        let bk = kappa * 0.92
        var p = Path()

        // Top-left concave ear (quarter-circle centered at the left edge, bowing along the top).
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.minX + e, y: rect.minY + e),
                   control1: CGPoint(x: rect.minX + e * kappa, y: rect.minY),
                   control2: CGPoint(x: rect.minX + e, y: rect.minY + e * (1 - kappa)))

        // Left side → bottom-left continuous corner.
        p.addLine(to: CGPoint(x: rect.minX + e, y: rect.maxY - r))
        p.addCurve(to: CGPoint(x: rect.minX + e + r, y: rect.maxY),
                   control1: CGPoint(x: rect.minX + e, y: rect.maxY - r * (1 - bk)),
                   control2: CGPoint(x: rect.minX + e + r * (1 - bk), y: rect.maxY))

        // Bottom edge → bottom-right continuous corner.
        p.addLine(to: CGPoint(x: rect.maxX - e - r, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.maxX - e, y: rect.maxY - r),
                   control1: CGPoint(x: rect.maxX - e - r * (1 - bk), y: rect.maxY),
                   control2: CGPoint(x: rect.maxX - e, y: rect.maxY - r * (1 - bk)))

        // Right side → top-right concave ear.
        p.addLine(to: CGPoint(x: rect.maxX - e, y: rect.minY + e))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                   control1: CGPoint(x: rect.maxX - e, y: rect.minY + e * (1 - kappa)),
                   control2: CGPoint(x: rect.maxX - e * kappa, y: rect.minY))

        p.closeSubpath()
        return p
    }
}

/// Content transition: soft blur + fade + tiny scale from the top, the way iOS live activities morph.
struct BlurFade: ViewModifier {
    let amount: Double
    var anchor: UnitPoint = .top
    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: 8 * amount)
            .scaleEffect(1 - 0.05 * amount, anchor: anchor)
    }
}

extension AnyTransition {
    static func islandContent(reduceMotion: Bool, anchor: UnitPoint = .top) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.15)) }
        return .asymmetric(
            insertion: .modifier(active: BlurFade(amount: 1, anchor: anchor), identity: BlurFade(amount: 0, anchor: anchor))
                .animation(.easeOut(duration: 0.28).delay(0.14)),
            removal: .modifier(active: BlurFade(amount: 1, anchor: anchor), identity: BlurFade(amount: 0, anchor: anchor))
                .animation(.easeIn(duration: 0.18)))
    }
}

extension IslandEdge {
    /// Where an Island anchored to this edge scales and fades from.
    var unitPoint: UnitPoint {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }
}

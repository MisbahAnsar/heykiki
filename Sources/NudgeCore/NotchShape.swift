import SwiftUI

/// The Island silhouette, in every state and placement.
///
/// The path is always the same nine elements (four corner curves joined by three sides, closed along the top), so
/// opening and closing only changes numbers. Width and height come from the animated frame, the three corner values
/// from `animatableData`, and one animation drives them all.
/// - attached: flush with the top edge (`topRadius` 0), with concave ears, rounded at the bottom.
/// - floating / dock / side: a rounded rectangle or capsule (`topRadius` = `bottomRadius`).
/// - `earRadius`: concave flare where the sides meet the top edge, blending into the bezel like the hardware notch
///   (0 for the free-standing styles).
public struct IslandShape: Shape, Equatable {
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat
    public var earRadius: CGFloat

    public init(topRadius: CGFloat, bottomRadius: CGFloat, earRadius: CGFloat = 0) {
        self.topRadius = topRadius; self.bottomRadius = bottomRadius; self.earRadius = earRadius
    }

    public init(_ layout: IslandLayout) {
        self.init(topRadius: layout.topRadius, bottomRadius: layout.bottomRadius, earRadius: layout.earRadius)
    }

    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(topRadius, bottomRadius), earRadius) }
        set { topRadius = newValue.first.first; bottomRadius = newValue.first.second; earRadius = newValue.second }
    }

    public func path(in rect: CGRect) -> Path {
        let w = max(0, rect.width), h = max(0, rect.height)
        let e = min(max(0, earRadius), w / 4, h / 2)
        let side = max(0, (w - 2 * e) / 2)
        let t = min(max(0, topRadius), side, h / 2)
        let r = min(max(0, bottomRadius), side, max(0, h - e - t))
        // κ: the control-point distance that makes a cubic look like a quarter circle.
        let k: CGFloat = 0.5522847498
        // The attached Island's bottom corners are a touch softer than a circle.
        let bk = k * (1 - 0.08 * min(1, e))
        let left = rect.minX, right = rect.maxX, top = rect.minY, bottom = rect.maxY
        var p = Path()

        // Top-left: a convex corner (`t`), a concave ear (`e`), or a plain square corner when both are 0.
        p.move(to: CGPoint(x: left + t, y: top))
        p.addCurve(to: CGPoint(x: left + e, y: top + e + t),
                   control1: CGPoint(x: left + t * (1 - k) + e * k, y: top),
                   control2: CGPoint(x: left + e, y: top + t * (1 - k) + e * (1 - k)))
        p.addLine(to: CGPoint(x: left + e, y: bottom - r))
        p.addCurve(to: CGPoint(x: left + e + r, y: bottom),
                   control1: CGPoint(x: left + e, y: bottom - r * (1 - bk)),
                   control2: CGPoint(x: left + e + r * (1 - bk), y: bottom))
        p.addLine(to: CGPoint(x: right - e - r, y: bottom))
        p.addCurve(to: CGPoint(x: right - e, y: bottom - r),
                   control1: CGPoint(x: right - e - r * (1 - bk), y: bottom),
                   control2: CGPoint(x: right - e, y: bottom - r * (1 - bk)))
        p.addLine(to: CGPoint(x: right - e, y: top + e + t))
        p.addCurve(to: CGPoint(x: right - t, y: top),
                   control1: CGPoint(x: right - e, y: top + t * (1 - k) + e * (1 - k)),
                   control2: CGPoint(x: right - t * (1 - k) - e * k, y: top))
        p.closeSubpath()
        return p
    }
}

/// Timing of the open / close morph. Both springs are critically damped: no overshoot, no bounce.
public enum IslandMorphTiming {
    /// Spring response when the Island grows.
    public static let openResponse = Double(CommandPanelKeys.openMs) / 1000
    /// Closing is a little quicker.
    public static let closeResponse = 0.30
    public static let damping = 1.0
    /// The old content is gone (`contentFadeOut`) about as the shape starts to shrink.
    public static let closeDelay = 0.05
    public static let contentFadeOut = 0.08
    /// New content waits until the shape is mostly at its new size (about 85%), then fades in.
    public static let contentFadeInDelay = 0.20
    public static let contentFadeIn = 0.18
    /// Reduce Motion: nothing moves, the old and new Island cross-fade.
    public static let reducedFade = 0.20
}

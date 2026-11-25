import CoreGraphics

/// Physical notch information for one display, derived from real screen geometry
/// (`NSScreen.safeAreaInsets` + `auxiliaryTopLeftArea/RightArea`), never hardcoded.
public struct NotchInfo: Equatable, Sendable {
    public var hasNotch: Bool
    /// Notch width in points (0 when there is no notch).
    public var width: CGFloat
    /// Notch height (== top safe-area inset) or the menu bar height on notch-less displays.
    public var height: CGFloat

    public init(hasNotch: Bool, width: CGFloat, height: CGFloat) {
        self.hasNotch = hasNotch; self.width = width; self.height = height
    }

    public static func detect(screenWidth: CGFloat, safeAreaTop: CGFloat, auxiliaryLeftWidth: CGFloat?,
                              auxiliaryRightWidth: CGFloat?, menuBarHeight: CGFloat) -> NotchInfo {
        if safeAreaTop > 0, let l = auxiliaryLeftWidth, let r = auxiliaryRightWidth {
            let w = screenWidth - l - r
            if w > 40 && w < screenWidth / 2 { return NotchInfo(hasNotch: true, width: w, height: safeAreaTop) }
        }
        return NotchInfo(hasNotch: false, width: 0, height: max(menuBarHeight, 22))
    }
}

/// `attached`: the Island grows out of the notch (flush with the top edge).
/// `floating`: a free-standing capsule below the menu bar (Macs without a notch, or by preference).
public enum IslandStyle: String, Sendable, CaseIterable {
    case attached, floating
}

public enum IslandPresentation: Equatable, Sendable {
    case compact, hovered, expanded
}

/// What kind of content is on screen; determines the Island's size.
public enum IslandContentKind: Equatable, Sendable {
    case idle
    case media
    case mediaBump        // brief "now playing" banner after a track change
    case assistant
    /// Kiki Actions session (listening, timeline, result).
    case aiSession
    /// Kiki Actions approval with a reviewable diff (tallest state).
    case aiApproval
    case timer
    case notice
    /// Idle while Kiki is shown in the closed notch: as wide as a compact live activity.
    case idleLive
}

public struct IslandLayout: Equatable, Sendable {
    public var size: CGSize
    public var bottomRadius: CGFloat
    /// Outward "ear" radius where an attached Island meets the top edge (0 for floating).
    public var earRadius: CGFloat
    /// Distance from the top of the window to the top of the Island.
    public var topOffset: CGFloat
    /// Height reserved at the top of an attached Island for the physical notch (no content there).
    public var notchInset: CGFloat
    /// Width of each "wing" beside the notch in compact live-activity mode.
    public var wingWidth: CGFloat

    /// The body width excluding the ears.
    public var bodyWidth: CGFloat { size.width - 2 * earRadius }
}

public enum IslandGeometry {
    /// Fixed, transparent panel size. Larger than any Island state; click-through outside the Island.
    public static let windowSize = CGSize(width: 760, height: 320)
    public static let wing: CGFloat = 40
    /// Slightly narrower wings for the closed notch that shows Kiki.
    public static let liveWing: CGFloat = 34

    /// `ai`: what Kiki is showing, so the expanded card is only as big as it needs to be.
    public static func layout(presentation: IslandPresentation, content: IslandContentKind, notch: NotchInfo,
                              style: IslandStyle, floatingTopOffset: CGFloat, ai: AISizeHint? = nil,
                              compactWing: CGFloat = wing) -> IslandLayout {
        switch style {
        case .attached: return attached(presentation, content, notch, ai, compactWing)
        case .floating: return floating(presentation, content, floatingTopOffset, ai, compactWing)
        }
    }

    private static func attached(_ p: IslandPresentation, _ c: IslandContentKind, _ notch: NotchInfo, _ ai: AISizeHint? = nil,
                                 _ compactWing: CGFloat = wing) -> IslandLayout {
        let nw = notch.hasNotch ? notch.width : 184
        let nh = notch.hasNotch ? notch.height : max(notch.height, 30)
        // Compact ears stay tight to the hardware cut-out; expanded ears open into a smoother bezel blend.
        let compactEar: CGFloat = 5, hoverEar: CGFloat = 8, bigEar: CGFloat = 14
        func make(_ w: CGFloat, _ h: CGFloat, r: CGFloat, ear: CGFloat) -> IslandLayout {
            IslandLayout(size: CGSize(width: w + 2 * ear, height: h), bottomRadius: r, earRadius: ear,
                         topOffset: 0, notchInset: nh, wingWidth: compactWing)
        }
        switch (p, c) {
        case (.expanded, .media):
            return make(max(nw + 210, 420), nh + 140, r: 32, ear: bigEar)
        case (.expanded, .assistant):
            return make(max(nw + 210, 420), nh + 116, r: 32, ear: bigEar)
        case (.expanded, .aiSession), (.expanded, .aiApproval):
            if let ai { return make(max(nw + 190, ai.width), nh + AISizing.chrome + ai.contentHeight, r: 30, ear: bigEar) }
            return c == .aiSession ? make(max(nw + 270, 470), nh + 176, r: 32, ear: bigEar) : make(max(nw + 290, 490), nh + 258, r: 32, ear: bigEar)
        case (.expanded, .timer):
            return make(max(nw + 210, 400), nh + 108, r: 30, ear: bigEar)
        case (.expanded, .idle), (.expanded, .idleLive):
            return make(max(nw + 160, 360), nh + 78, r: 28, ear: bigEar)
        case (.expanded, .notice), (_, .notice):
            return make(max(nw + 160, 360), nh + 58, r: 24, ear: bigEar)
        case (.expanded, .mediaBump), (_, .mediaBump):
            return make(max(nw + 2 * wing + 48, 340), nh + 36, r: 22, ear: bigEar)
        case (.hovered, .idle):
            return make(nw + 36, nh + 10, r: 16, ear: hoverEar)
        case (.hovered, _):
            return make(nw + 2 * compactWing + 16, nh + 6, r: 16, ear: hoverEar)
        case (.compact, .idle):
            return make(nw, nh, r: 11, ear: compactEar)
        case (.compact, _):
            return make(nw + 2 * compactWing, nh, r: 13, ear: compactEar)
        }
    }

    private static func floating(_ p: IslandPresentation, _ c: IslandContentKind, _ top: CGFloat, _ ai: AISizeHint? = nil,
                                 _ compactWing: CGFloat = wing) -> IslandLayout {
        let narrower = 2 * (wing - compactWing)
        func make(_ w: CGFloat, _ h: CGFloat, r: CGFloat? = nil) -> IslandLayout {
            IslandLayout(size: CGSize(width: w, height: h), bottomRadius: r ?? h / 2, earRadius: 0,
                         topOffset: top, notchInset: 0, wingWidth: compactWing)
        }
        switch (p, c) {
        case (.expanded, .media): return make(400, 150, r: 34)
        case (.expanded, .assistant): return make(420, 132, r: 34)
        case (.expanded, .aiSession), (.expanded, .aiApproval):
            if let ai { return make(ai.width, AISizing.chrome + 20 + ai.contentHeight, r: 30) }
            return c == .aiSession ? make(470, 196, r: 32) : make(490, 278, r: 32)
        case (.expanded, .timer): return make(380, 124, r: 32)
        case (.expanded, .idle), (.expanded, .idleLive): return make(340, 92, r: 32)
        case (.expanded, .notice), (_, .notice): return make(350, 66)
        case (.expanded, .mediaBump), (_, .mediaBump): return make(328, 54)
        case (.hovered, .idle): return make(148, 36)
        case (.hovered, _): return make(220 - narrower, 40)
        case (.compact, .idle): return make(128, 32)
        case (.compact, _): return make(204 - narrower, 36)
        }
    }

    /// The Island's rect in window coordinates (origin top-left, y down).
    public static func islandRect(_ layout: IslandLayout, windowSize: CGSize = windowSize) -> CGRect {
        CGRect(x: (windowSize.width - layout.size.width) / 2, y: layout.topOffset,
               width: layout.size.width, height: layout.size.height)
    }
}

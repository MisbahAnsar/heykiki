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
/// `dock`: the same capsule, centred just above the Dock; it grows upwards.
/// `sideLeft` / `sideRight`: a vertical capsule on a screen edge, vertically centred; it grows into the screen.
public enum IslandStyle: String, Sendable, CaseIterable {
    case attached, floating, dock, sideLeft, sideRight

    public var isSide: Bool { self == .sideLeft || self == .sideRight }
    /// The Island is drawn on its own (everything except the notch-attached style).
    public var isFree: Bool { self != .attached }
}

/// The screen edge an Island style is anchored to (its animation grows away from it).
public enum IslandEdge: Equatable, Sendable { case top, bottom, left, right }

extension IslandStyle {
    public var anchorEdge: IslandEdge {
        switch self {
        case .attached, .floating: return .top
        case .dock: return .bottom
        case .sideLeft: return .left
        case .sideRight: return .right
        }
    }
}

/// How the Dock is set up (read from the Dock's own preferences). Only used to keep the Island clear of it.
public struct DockInfo: Equatable, Sendable {
    public enum Position: String, Sendable { case bottom, left, right }
    public var position: Position
    public var autoHide: Bool
    /// The Dock's "Size" setting (icon size in points).
    public var tileSize: CGFloat

    public init(position: Position = .bottom, autoHide: Bool = false, tileSize: CGFloat = 54) {
        self.position = position; self.autoHide = autoHide; self.tileSize = tileSize
    }

    /// Thickness the Dock takes when it slides in (icons plus its padding). Measured: a 54 pt Dock leaves 80 pt.
    public var shownThickness: CGFloat { tileSize + 26 }

    public static func parse(position: String?, autoHide: Bool?, tileSize: Double?) -> DockInfo {
        DockInfo(position: position.flatMap(Position.init(rawValue:)) ?? .bottom, autoHide: autoHide ?? false,
                 tileSize: CGFloat(min(128, max(16, tileSize ?? 54))))
    }
}

public enum IslandPresentation: Equatable, Sendable {
    case compact, hovered, expanded
}

/// What kind of content is on screen; determines the Island's size.
public enum IslandContentKind: Equatable, Sendable {
    case idle
    case media
    case mediaBump        // brief "now playing" banner after a track change
    case looking          // the same banner while Kiki looks at the screen, or something up on the web
    case assistant
    /// Kiki Actions session (listening, timeline, result).
    case aiSession
    /// Kiki Actions approval with a reviewable diff (tallest state).
    case aiApproval
    case timer
    case notice
    /// Idle while Kiki is shown in the closed notch: as wide as a compact live activity.
    case idleLive
    /// Click-opened command panel (Commands, Music, Timer, Saved, Ask).
    case commandPanel
    /// A monitor was just connected: ask where Kiki should show up.
    case displayAsk
}

public struct IslandLayout: Equatable, Sendable {
    public var size: CGSize
    public var bottomRadius: CGFloat
    /// Outward "ear" radius where an attached Island meets the top edge (0 for floating).
    public var earRadius: CGFloat
    /// Distance from the window edge the style is anchored to (top, bottom or the screen edge) to the Island.
    public var topOffset: CGFloat
    /// Height reserved at the top of an attached Island for the physical notch (no content there).
    public var notchInset: CGFloat
    /// Width of each "wing" beside the notch in compact live-activity mode.
    public var wingWidth: CGFloat

    /// Corner radius along the top: square where the Island is flush with the screen edge, otherwise the same as the bottom.
    public var topRadius: CGFloat { notchInset > 0 ? 0 : bottomRadius }

    /// The body width excluding the ears.
    public var bodyWidth: CGFloat { size.width - 2 * earRadius }

    public init(size: CGSize, bottomRadius: CGFloat, earRadius: CGFloat, topOffset: CGFloat, notchInset: CGFloat, wingWidth: CGFloat) {
        self.size = size; self.bottomRadius = bottomRadius; self.earRadius = earRadius
        self.topOffset = topOffset; self.notchInset = notchInset; self.wingWidth = wingWidth
    }
}

public enum IslandGeometry {
    /// Fixed, transparent panel size. Larger than any Island state; click-through outside the Island.
    public static let windowSize = CGSize(width: 760, height: 420)
    public static let wing: CGFloat = 40
    /// Slightly narrower wings for the closed notch that shows Kiki.
    public static let liveWing: CGFloat = 34

    /// `ai`: what Kiki is showing, so the expanded card is only as big as it needs to be.
    /// `bounds`: the largest size the Island may take on this screen (`maxExpandedSize`); nil keeps the old behaviour.
    public static func layout(presentation: IslandPresentation, content: IslandContentKind, notch: NotchInfo,
                              style: IslandStyle, floatingTopOffset: CGFloat, ai: AISizeHint? = nil,
                              compactWing: CGFloat = wing, bounds: CGSize? = nil) -> IslandLayout {
        let l = unclampedLayout(presentation: presentation, content: content, notch: notch, style: style,
                                floatingTopOffset: floatingTopOffset, ai: ai, compactWing: compactWing)
        guard let bounds else { return l }
        return clamped(l, to: bounds)
    }

    private static func unclampedLayout(presentation: IslandPresentation, content: IslandContentKind, notch: NotchInfo,
                                        style: IslandStyle, floatingTopOffset: CGFloat, ai: AISizeHint?,
                                        compactWing: CGFloat) -> IslandLayout {
        switch style {
        case .attached: return attached(presentation, content, notch, ai, compactWing)
        // Above the Dock it is the same capsule; `floatingTopOffset` is then the gap above the Dock.
        case .floating, .dock: return floating(presentation, content, floatingTopOffset, ai, compactWing)
        // `floatingTopOffset` is the gap to the screen edge.
        case .sideLeft, .sideRight: return side(presentation, content, floatingTopOffset, ai, compactWing)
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
        case (.expanded, .commandPanel):
            return make(max(nw + 400, 600), nh + 310, r: 26, ear: bigEar)
        case (.expanded, .displayAsk), (_, .displayAsk):
            return make(max(nw + 220, 440), nh + 118, r: 28, ear: bigEar)
        case (.expanded, .aiSession), (.expanded, .aiApproval):
            if let ai { return make(max(nw + 190, ai.width), nh + AISizing.chrome + ai.contentHeight, r: 30, ear: bigEar) }
            return c == .aiSession ? make(max(nw + 270, 470), nh + 176, r: 32, ear: bigEar) : make(max(nw + 290, 490), nh + 258, r: 32, ear: bigEar)
        case (.expanded, .timer):
            return make(max(nw + 210, 400), nh + 108, r: 30, ear: bigEar)
        case (.expanded, .idle), (.expanded, .idleLive):
            return make(max(nw + 160, 360), nh + 78, r: 28, ear: bigEar)
        case (.expanded, .notice), (_, .notice):
            return make(max(nw + 160, 360), nh + 58, r: 24, ear: bigEar)
        case (.expanded, .mediaBump), (_, .mediaBump), (_, .looking):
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
        case (.expanded, .commandPanel): return make(620, 340, r: 28)
        case (.expanded, .displayAsk), (_, .displayAsk): return make(440, 148, r: 30)
        case (.expanded, .aiSession), (.expanded, .aiApproval):
            if let ai { return make(ai.width, AISizing.chrome + 20 + ai.contentHeight, r: 30) }
            return c == .aiSession ? make(470, 196, r: 32) : make(490, 278, r: 32)
        case (.expanded, .timer): return make(380, 124, r: 32)
        case (.expanded, .idle), (.expanded, .idleLive): return make(340, 92, r: 32)
        case (.expanded, .notice), (_, .notice): return make(350, 66)
        case (.expanded, .mediaBump), (_, .mediaBump), (_, .looking): return make(328, 54)
        case (.hovered, .idle): return make(148, 36)
        case (.hovered, _): return make(220 - narrower, 40)
        case (.compact, .idle): return make(128, 32)
        case (.compact, _): return make(204 - narrower, 36)
        }
    }

    /// The Island's rect in window coordinates (origin top-left, y down) for the top-anchored styles.
    public static func islandRect(_ layout: IslandLayout, windowSize: CGSize = windowSize) -> CGRect {
        CGRect(x: (windowSize.width - layout.size.width) / 2, y: layout.topOffset,
               width: layout.size.width, height: layout.size.height)
    }

    // MARK: Vertical capsule on a screen edge

    /// Widest card of the side style (Kiki sessions).
    public static let sideCardWidth: CGFloat = 316

    /// `size.width` is the thickness (how far it reaches into the screen), `size.height` its length.
    /// `topOffset` is the gap between the screen edge and the Island.
    private static func side(_ p: IslandPresentation, _ c: IslandContentKind, _ gap: CGFloat, _ ai: AISizeHint? = nil,
                             _ compactWing: CGFloat = wing) -> IslandLayout {
        func make(_ w: CGFloat, _ h: CGFloat, r: CGFloat? = nil) -> IslandLayout {
            IslandLayout(size: CGSize(width: w, height: h), bottomRadius: r ?? w / 2, earRadius: 0,
                         topOffset: gap, notchInset: 0, wingWidth: compactWing)
        }
        switch (p, c) {
        case (.expanded, .media): return make(228, 160, r: 26)
        case (.expanded, .assistant): return make(260, 150, r: 26)
        case (.expanded, .commandPanel): return make(sideCardWidth, 340, r: 26)
        case (.expanded, .displayAsk), (_, .displayAsk): return make(sideCardWidth, 210, r: 26)
        case (.expanded, .aiSession), (.expanded, .aiApproval):
            if let ai {
                // Narrower than the horizontal card, so the body wraps onto more lines.
                let body = ai.contentHeight * (ai.width > sideCardWidth ? 1.35 : 1.1)
                return make(sideCardWidth, min(480, max(176, AISizing.chrome + 20 + body)), r: 26)
            }
            return c == .aiSession ? make(sideCardWidth, 230, r: 26) : make(sideCardWidth, 340, r: 26)
        case (.expanded, .timer): return make(208, 188, r: 26)
        case (.expanded, .idle), (.expanded, .idleLive): return make(212, 186, r: 26)
        case (_, .notice): return make(288, 74, r: 26)
        case (_, .mediaBump), (_, .looking): return make(260, 54, r: 24)
        case (.hovered, .idle): return make(34, 66)
        case (.hovered, _): return make(44, 96)
        case (.compact, .idle): return make(30, 58)
        case (.compact, _): return make(40, 90)
        }
    }

    /// The fixed, transparent panel size for a style.
    public static func windowSize(for style: IslandStyle) -> CGSize {
        style.isSide ? sideWindowSize : windowSize
    }
    public static let sideWindowSize = CGSize(width: 400, height: 560)

    /// The Island's rect in window coordinates (origin top-left, y down), for any style.
    public static func islandRect(_ layout: IslandLayout, style: IslandStyle) -> CGRect {
        let ws = windowSize(for: style)
        let w = layout.size.width, h = layout.size.height
        switch style {
        case .attached, .floating:
            return islandRect(layout, windowSize: ws)
        case .dock:
            return CGRect(x: (ws.width - w) / 2, y: ws.height - layout.topOffset - h, width: w, height: h)
        case .sideLeft:
            return CGRect(x: layout.topOffset, y: (ws.height - h) / 2, width: w, height: h)
        case .sideRight:
            return CGRect(x: ws.width - layout.topOffset - w, y: (ws.height - h) / 2, width: w, height: h)
        }
    }

    // MARK: Panel placement (AppKit coordinates, y up)

    /// The part of the screen the Island may use: `visible` (menu bar and Dock excluded), with room kept for an
    /// auto-hidden Dock, which `visible` does not account for.
    public static func usableArea(screen: CGRect, visible: CGRect, dock: DockInfo) -> CGRect {
        var r = visible
        guard dock.autoHide else { return r }
        let t = dock.shownThickness
        switch dock.position {
        case .bottom: let m = screen.minY + t; if r.minY < m { r.size.height -= m - r.minY; r.origin.y = m }
        case .left: let m = screen.minX + t; if r.minX < m { r.size.width -= m - r.minX; r.origin.x = m }
        case .right: let m = screen.maxX - t; if r.maxX > m { r.size.width -= r.maxX - m }
        }
        return r
    }

    /// Panel for `.dock`: centred in the usable width, its bottom edge on top of the Dock.
    public static func dockWindowFrame(screen: CGRect, visible: CGRect, dock: DockInfo, horizontalOffset: CGFloat) -> CGRect {
        let area = usableArea(screen: screen, visible: visible, dock: dock)
        let size = windowSize
        let cx = min(area.maxX - 40, max(area.minX + 40, area.midX + horizontalOffset))
        return CGRect(x: (cx - size.width / 2).rounded(), y: area.minY.rounded(), width: size.width, height: size.height)
    }

    /// Panel for `.sideLeft` / `.sideRight`: flush with the usable edge, vertically centred plus `verticalOffset`
    /// (positive moves it up), kept inside the usable height where it fits.
    public static func sideWindowFrame(_ style: IslandStyle, screen: CGRect, visible: CGRect, dock: DockInfo, verticalOffset: CGFloat) -> CGRect {
        let area = usableArea(screen: screen, visible: visible, dock: dock)
        let size = sideWindowSize
        let h = min(size.height, area.height)
        var cy = area.midY + verticalOffset
        if area.height > h { cy = min(area.maxY - h / 2, max(area.minY + h / 2, cy)) } else { cy = area.midY }
        let x = style == .sideLeft ? area.minX : area.maxX - size.width
        return CGRect(x: x.rounded(), y: (cy - size.height / 2).rounded(), width: size.width, height: size.height)
    }
}

// MARK: - Maximum size (contract 5.4)

extension IslandGeometry {
    /// Room kept between the Island and the far edge of its panel, so the drop shadow isn't cut off.
    public static let shadowRoom: CGFloat = 18
    /// The expanded Island never takes more than this share of the screen's width…
    public static let maxWidthShare: CGFloat = 0.40
    /// …or of its height (attached: measured below the notch).
    public static let maxHeightShare: CGFloat = 0.36
    /// Widest expanded Island on any screen (wide external displays included).
    public static let maxExpandedWidth: CGFloat = 640
    /// Tallest side card (unchanged from the side layout's own cap).
    public static let maxSideHeight: CGFloat = 480

    /// The space the panel leaves for the Island in a style, after `topOffset` (the gap to the anchored edge) and the
    /// shadow. Anything bigger would be clipped by the panel itself.
    public static func panelFit(style: IslandStyle, topOffset: CGFloat) -> CGSize {
        let ws = windowSize(for: style)
        switch style {
        case .attached, .floating, .dock:
            return CGSize(width: ws.width - 2 * shadowRoom, height: max(0, ws.height - topOffset - shadowRoom))
        case .sideLeft, .sideRight:
            return CGSize(width: max(0, ws.width - topOffset - shadowRoom), height: ws.height - 2 * shadowRoom)
        }
    }

    /// Largest expanded Island for this screen and style: never covers more than a set share of the screen, never
    /// the menu bar beyond the Island's own row, and always fits the panel (`windowSize(for:)`).
    /// `screen` is the display's full size and `visible` its `visibleFrame` (only its size is used, so global
    /// coordinates are fine). `topOffset` is the layout's gap to its anchored edge, the same value passed to
    /// `layout(…floatingTopOffset:)`; nil estimates it (attached 0, floating below the menu bar, dock and side 8).
    public static func maxExpandedSize(style: IslandStyle, screen: CGSize, visible: CGRect, notch: NotchInfo,
                                       topOffset: CGFloat? = nil) -> CGSize {
        let off: CGFloat = topOffset ?? {
            switch style {
            case .attached: return 0
            case .floating: return notch.height + 8
            case .dock, .sideLeft, .sideRight: return 8
            }
        }()
        let fit = panelFit(style: style, topOffset: off)
        // A display that reports nothing useful (0 × 0) is limited by the panel alone.
        let sw = screen.width > 0 ? screen.width : .greatestFiniteMagnitude
        let sh = screen.height > 0 ? screen.height : .greatestFiniteMagnitude
        let vh = visible.height > 0 ? visible.height : sh
        switch style {
        case .attached, .floating, .dock:
            let w = min(maxExpandedWidth, sw * maxWidthShare, fit.width)
            // Attached hangs from the top edge, so the notch row counts on top of the share.
            let notchRow = style == .attached ? notch.height : 0
            let h = min(fit.height, sh * maxHeightShare + notchRow, vh * 0.5 + notchRow)
            return CGSize(width: max(0, w.rounded(.down)), height: max(0, h.rounded(.down)))
        case .sideLeft, .sideRight:
            let w = min(fit.width, max(sideCardWidth, sw * 0.30))
            let h = min(maxSideHeight, fit.height, vh * 0.75)
            return CGSize(width: max(0, w.rounded(.down)), height: max(0, h.rounded(.down)))
        }
    }

    /// The same layout clamped to `bounds` (width and height); radii are kept consistent with the new size, and the
    /// notch row and ears are never squeezed away.
    public static func clamped(_ layout: IslandLayout, to bounds: CGSize) -> IslandLayout {
        var l = layout
        let minW = 2 * l.earRadius + 2 * min(l.bottomRadius, 12)
        let minH = l.notchInset + 2 * min(l.bottomRadius, 12)
        let w = min(l.size.width, max(bounds.width, minW))
        let h = min(l.size.height, max(bounds.height, minH))
        guard w != l.size.width || h != l.size.height else { return l }
        l.size = CGSize(width: w, height: h)
        l.bottomRadius = min(l.bottomRadius, h / 2, (w - 2 * l.earRadius) / 2)
        return l
    }
}

/// How an open Island closes. Same for every plan: click outside, not hover-leave, not a click on it.
public enum IslandDismiss {
    public static func hoverLeaveCollapses(expanded: Bool) -> Bool { !expanded }
    public static func islandClickCollapsesExpanded() -> Bool { false }
    public static func outsideClickCollapses(expanded: Bool) -> Bool { expanded }
}

import CoreGraphics

/// Where HeyKiki's ordinary windows (Settings, the welcome tour) open: exactly in the middle of the usable screen,
/// below the menu bar and beside the Dock. Pure so it can be tested.
public enum WindowPlacement {
    /// The frame for a window of `size` in `visible` (screen coordinates, y pointing up). A window larger than the
    /// screen is shrunk to fit, so its controls can always be reached.
    public static func centered(size: CGSize, in visible: CGRect) -> CGRect {
        let width = min(size.width, visible.width), height = min(size.height, visible.height)
        return CGRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(),
                      width: width, height: height)
    }
}

/// How much a window's content grows when the window does. 1 at the size the window opens at; text is then drawn
/// at the larger size (not stretched), so a maximised or full-screen window stays sharp.
public enum LayoutScale {
    /// The size both windows open at: the content plus the toolbar strip.
    public static let base = CGSize(width: 880, height: 652)

    private static func growth(_ size: CGSize) -> CGFloat {
        min(size.width / base.width, size.height / base.height)
    }

    /// Steps of 0.05, so text doesn't shimmer while the window is being dragged.
    private static func stepped(_ value: CGFloat, max limit: CGFloat) -> CGFloat {
        min(limit, Swift.max(1, (value * 20).rounded(.down) / 20))
    }

    /// Settings grows gently and spends the rest of the room on columns.
    public static func settings(_ size: CGSize) -> CGFloat { stepped(1 + (growth(size) - 1) * 0.55, max: 1.3) }

    /// The welcome tour is one page, so it grows with the window.
    public static func tour(_ size: CGSize) -> CGFloat { stepped(growth(size), max: 1.5) }

    /// Card pages use two columns once each card still has a comfortable line length.
    public static func columns(_ size: CGSize) -> Int { size.width >= 1180 ? 2 : 1 }

    /// Bigger than it opened, in either direction.
    public static func isRoomy(_ size: CGSize) -> Bool { size.width > base.width * 1.12 || size.height > base.height * 1.12 }
}

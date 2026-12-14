import CoreGraphics

/// How wide the closed Island's wings may be beside the notch without covering the front app's menus (left) or the
/// menu bar icons (right). macOS lays those out without knowing about the Island, and no app can move another app's
/// menus, so the Island makes room instead: full wings when there is space, narrower ones when it is tight, none at all
/// (the bare notch) when a menu or icon sits right against it.
public enum MenuBarRoom {
    /// Narrowest wing worth drawing: the ghost is 22 pt wide.
    public static let minimumWing: CGFloat = 24
    /// Space kept between the Island and the nearest menu title or icon.
    public static let gap: CGFloat = 4

    /// `leftRoom`: points from the end of the last menu title to the notch's left edge. `rightRoom`: from the notch's right
    /// edge to the first menu bar icon. nil means unknown (nothing found, or no permission to look): the wing keeps its size.
    /// `ear`: how far the Island's top corners flare out past the wing.
    public static func wing(wanted: CGFloat, leftRoom: CGFloat?, rightRoom: CGFloat?, ear: CGFloat = 5) -> CGFloat {
        let rooms = [leftRoom, rightRoom].compactMap { $0 }
        guard let tightest = rooms.min() else { return wanted }
        let fits = (tightest - ear - gap).rounded(.down)
        if fits >= wanted { return wanted }
        return fits >= minimumWing ? fits : 0
    }
}

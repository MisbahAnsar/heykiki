import AppKit
import ApplicationServices
import NudgeCore

/// Where the front app's menus end and the menu bar icons begin, beside the notch.
enum MenuBarScanner {
    /// What a scan needs, read on the main thread; the scan itself runs off it.
    struct Query: Sendable {
        var barTop: CGFloat, barBottom: CGFloat, minX: CGFloat, maxX: CGFloat
        var notchLeft: CGFloat, notchRight: CGFloat
        var frontPID: pid_t?
        /// Apps that can own menu bar icons (anything that isn't background-only).
        var iconPIDs: [pid_t]
    }

    @MainActor
    static func query(screen: NSRect, menuBarHeight: CGFloat, notchLeft: CGFloat, notchRight: CGFloat) -> Query {
        // Accessibility and the window list use top-left coordinates from the main display's top edge.
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.maxY
        let barTop = primaryTop - screen.maxY
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited && !$0.isTerminated }
        return Query(barTop: barTop, barBottom: barTop + menuBarHeight, minX: screen.minX, maxX: screen.maxX,
                     notchLeft: notchLeft, notchRight: notchRight,
                     frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier, iconPIDs: apps.map(\.processIdentifier))
    }

    /// Points free between the last menu title and the notch (`left`) and between the notch and the first menu title or
    /// icon right of it (`right`). nil when it can't be read: menus and, since macOS 26, icons need Accessibility.
    static func room(_ q: Query) -> (left: CGFloat?, right: CGFloat?) {
        func inBar(_ r: CGRect) -> Bool { r.width > 0 && r.midY >= q.barTop && r.midY <= q.barBottom && r.minX >= q.minX && r.maxX <= q.maxX }
        func rightOfNotch(_ r: CGRect) -> Bool { r.minX >= q.notchRight - 1 }

        var left: CGFloat?
        var starts: [CGFloat] = []
        if AXIsProcessTrusted() {
            if let pid = q.frontPID {
                let menus = frames(pid: pid, attribute: kAXMenuBarAttribute).filter(inBar)
                if let end = menus.filter({ $0.minX < q.notchLeft }).map(\.maxX).max() { left = q.notchLeft - end }
                // Menus that don't fit left of the notch carry on right of it.
                starts += menus.filter(rightOfNotch).map(\.minX)
            }
            for pid in q.iconPIDs { starts += frames(pid: pid, attribute: "AXExtrasMenuBar").filter { inBar($0) && rightOfNotch($0) }.map(\.minX) }
        }
        // Before macOS 26 each icon is its own window, which needs no permission to find.
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            starts += list.compactMap { info -> CGFloat? in
                guard (info[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.statusWindow)),
                      let b = info[kCGWindowBounds as String] as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: b), inBar(rect), rightOfNotch(rect) else { return nil }
                return rect.minX
            }
        }
        return (left, starts.min().map { $0 - q.notchRight })
    }

    private static func frames(pid: pid_t, attribute: String) -> [CGRect] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, attribute as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement] else { return [] }
        return items.compactMap { item in
            var pos: CFTypeRef?, size: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pos) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size) == .success,
                  let pos, let size else { return nil }
            var p = CGPoint.zero, s = CGSize.zero
            guard AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
            return CGRect(origin: p, size: s)
        }
    }
}

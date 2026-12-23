import AppKit
import ApplicationServices
import NudgeCore

/// Finds a control in the front app through Accessibility only (no Screen Recording): the front window's elements, then
/// its menu bar and the items inside its closed menus. Read-only: nothing is clicked or opened.
enum PointFinder {
    struct Scan: Sendable {
        var candidates: [PointCandidate] = []
        /// Elements read from the window itself (not the menu bar).
        var windowCandidates = 0
        var nodes = 0
        var ms = 0
    }

    enum Outcome: Sendable {
        /// `owner`: the app the control belongs to.
        case found(PointMatch, Scan?, owner: String?)
        case miss(PointAnswer.Miss, Scan?)
    }

    /// Developer diagnostics: what the last search read and found.
    @MainActor static var lastDebug: [String: Any] = [:]

    private static let maxNodes = 6_000
    private static let maxMenuItems = 1_500
    private static let budget: TimeInterval = 2.5

    @MainActor
    static func find(_ ask: PointRequest, app: ContextReader.FrontApp?) async -> Outcome {
        let outcome = await search(ask, app: app)
        var d: [String: Any] = ["target": ask.target ?? "(under the pointer)", "role": ask.role?.rawValue ?? "", "explain": ask.explain, "app": app?.name ?? ""]
        switch outcome {
        case .found(let m, let scan, let owner):
            d["owner"] = owner ?? ""
            d["found"] = ["role": m.candidate.role, "label": m.candidate.label ?? "", "help": m.candidate.help ?? "", "score": m.score,
                          "frame": [m.candidate.frame.minX, m.candidate.frame.minY, m.candidate.frame.width, m.candidate.frame.height],
                          "menuPath": m.candidate.menuPath]
            if let scan { d["nodes"] = scan.nodes; d["windowCandidates"] = scan.windowCandidates; d["candidates"] = scan.candidates.count; d["ms"] = scan.ms }
        case .miss(let why, let scan):
            d["miss"] = PointAnswer.miss(why)
            if let scan { d["nodes"] = scan.nodes; d["windowCandidates"] = scan.windowCandidates; d["candidates"] = scan.candidates.count; d["ms"] = scan.ms }
        }
        lastDebug = d
        return outcome
    }

    @MainActor
    private static func search(_ ask: PointRequest, app: ContextReader.FrontApp?) async -> Outcome {
        guard AXIsProcessTrusted() else { return .miss(.notTrusted, nil) }
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let screenArea = NSScreen.main?.frame ?? NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982)
        guard let target = ask.target else {
            let mouse = NSEvent.mouseLocation
            let at = CGPoint(x: mouse.x, y: mainHeight - mouse.y)
            let own = ProcessInfo.processInfo.processIdentifier
            guard let (c, pid) = await Task.detached(operation: { underPointer(at: at, ownPID: own, screen: screenArea) }).value else {
                return .miss(.nothingUnderPointer, nil)
            }
            return .found(PointMatch(candidate: c, score: 1), nil, owner: NSRunningApplication(processIdentifier: pid)?.localizedName)
        }
        guard let app else { return .miss(.noApp, nil) }
        let pid = app.pid
        var scan = await Task.detached { read(pid: pid, screen: screenArea) }.value
        // Chromium and Electron apps build their tree only once asked: give them a moment and read again.
        for _ in 0..<3 where scan.windowCandidates < 20 && PointMatcher.best(ask, in: scan.candidates) == nil {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let again = await Task.detached { read(pid: pid, screen: screenArea) }.value
            if again.windowCandidates > scan.windowCandidates { scan = again }
        }
        if let m = PointMatcher.best(ask, in: scan.candidates) { return .found(m, scan, owner: app.name) }
        return .miss(scan.windowCandidates == 0 ? .nothingExposed(app: app.name) : .notFound(target: target, app: app.name), scan)
    }

    private static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXValueAttribute,
        kAXPlaceholderValueAttribute, kAXIdentifierAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute,
        kAXChildrenAttribute,
    ] as [String] as CFArray

    /// One element's attributes and children, in one round trip.
    private static func element(_ el: AXUIElement) -> (PointCandidate, [AXUIElement])? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
              let list = values as? [AnyObject], list.count == 12 else { return nil }
        func text(_ i: Int) -> String? {
            guard let s = list[i] as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        var p = CGPoint.zero, sz = CGSize.zero
        if CFGetTypeID(list[8]) == AXValueGetTypeID() { _ = AXValueGetValue(list[8] as! AXValue, .cgPoint, &p) }
        if CFGetTypeID(list[9]) == AXValueGetTypeID() { _ = AXValueGetValue(list[9] as! AXValue, .cgSize, &sz) }
        let enabled = (list[10] as? NSNumber)?.boolValue ?? true
        let children = list[11] as? [AXUIElement] ?? []
        let c = PointCandidate(role: text(0) ?? "AXUnknown", subrole: text(1), title: text(2), description: text(3), help: text(4),
                               value: text(5).map { String($0.prefix(200)) }, placeholder: text(6), identifier: text(7),
                               frame: CGRect(origin: p, size: sz), enabled: enabled)
        return (c, children)
    }

    private static func read(pid: pid_t, screen: CGRect) -> Scan {
        let started = Date()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var scan = Scan()
        func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
        }
        func asElement(_ v: CFTypeRef?) -> AXUIElement? {
            guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
            return (v as! AXUIElement)
        }
        // The front window, top-down, so a toolbar button is met before the page under it.
        let window = asElement(attribute(app, kAXFocusedWindowAttribute)) ?? asElement(attribute(app, kAXMainWindowAttribute))
            ?? (attribute(app, kAXWindowsAttribute) as? [AXUIElement])?.first
        if let window {
            var queue: [(AXUIElement, CGRect)] = [(window, .infinite)]
            var i = 0
            while i < queue.count, scan.nodes < maxNodes, Date().timeIntervalSince(started) < budget {
                let (el, clip) = queue[i]; i += 1
                guard let (c, children) = element(el) else { continue }
                scan.nodes += 1
                var clipHere = clip
                let hasFrame = c.frame.width > 0 && c.frame.height > 0
                if hasFrame {
                    if !clip.isInfinite && !c.frame.intersects(clip) { continue }   // scrolled out of view
                    if c.role == "AXWindow" || c.role == "AXScrollArea" { clipHere = clip.isInfinite ? c.frame : clip.intersection(c.frame) }
                    var seen = c
                    seen.frame = clip.isInfinite ? c.frame : c.frame.intersection(clip)
                    if c.role != "AXWindow", PointGeometry.isPointable(seen.frame, screen: screen), seen.label != nil {
                        scan.candidates.append(seen)
                        scan.windowCandidates += 1
                    }
                }
                for child in children { queue.append((child, clipHere)) }
            }
        }
        // The menu bar: its titles are on screen; what's inside a closed menu is pointed at through its title.
        if let bar = asElement(attribute(app, kAXMenuBarAttribute)), let (_, items) = element(bar) {
            var menuItems = 0
            for item in items.dropFirst() {   // the first is the Apple menu
                guard Date().timeIntervalSince(started) < budget + 1, let (top, menus) = element(item), let title = top.title else { continue }
                scan.candidates.append(top)
                func walk(_ menu: AXUIElement, path: [String], depth: Int) {
                    guard let (_, entries) = element(menu) else { return }
                    for entry in entries where menuItems < maxMenuItems {
                        guard let (m, sub) = element(entry), let t = m.title, !t.isEmpty else { continue }
                        menuItems += 1
                        var shown = m
                        shown.frame = top.frame
                        shown.menuPath = path
                        scan.candidates.append(shown)
                        if depth < 2, let submenu = sub.first { walk(submenu, path: path + [t], depth: depth + 1) }
                    }
                }
                if let menu = menus.first { walk(menu, path: [title], depth: 1) }
            }
        }
        scan.ms = Int(Date().timeIntervalSince(started) * 1000)
        return scan
    }

    /// "What does this button do?": the control under the mouse pointer, in any app but HeyKiki.
    private static func underPointer(at point: CGPoint, ownPID: pid_t, screen: CGRect) -> (PointCandidate, pid_t)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, var current = hit else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(current, &pid)
        guard pid != ownPID else { return nil }
        for _ in 0..<5 {
            if let (c, _) = element(current), c.frame.width > 0, PointGeometry.isPointable(c.frame, screen: screen),
               PointMatcher.actionable.contains(c.role) || (c.label != nil && !PointMatcher.containers.contains(c.role)) {
                return (c, pid)
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success, let parent,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            current = parent as! AXUIElement
        }
        return nil
    }
}

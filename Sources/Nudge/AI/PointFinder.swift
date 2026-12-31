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
        /// On-screen windows the app has, and the one read first.
        var windows = 0
        var minimized = 0
        var firstWindow: CGRect?
    }

    enum Outcome: Sendable {
        /// `owner`: the app the control belongs to. `forward`: that app had to be brought to the front to show it.
        case found(PointMatch, Scan?, owner: String?, forward: Bool)
        case miss(PointAnswer.Miss, Scan?)
    }

    /// Developer diagnostics: what the last search read and found.
    @MainActor static var lastDebug: [String: Any] = [:]

    /// Running apps first, then the ones installed, so a request can name either ("in Notes", "… in Grok Build").
    @MainActor
    static func appsOnThisMac() -> [PointApp] {
        // Apps with a window on screen come first, front to back: "grok" is the Grok Build that's showing, not a Grok Bot without one.
        let visible = visibleApps(excluding: 0).map(\.name)
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { a in a.localizedName.map { PointApp(name: $0, bundleID: a.bundleIdentifier, running: true) } }
            .sorted { a, b in visible.firstIndex(of: a.name) ?? .max < visible.firstIndex(of: b.name) ?? .max }
        if installedAt.map({ Date().timeIntervalSince($0) > 300 }) ?? true {
            var found: [PointApp] = []
            let fm = FileManager.default
            let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
            for dir in dirs {
                for item in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where item.hasSuffix(".app") {
                    let url = URL(fileURLWithPath: dir).appendingPathComponent(item)
                    found.append(PointApp(name: String(item.dropLast(4)), bundleID: Bundle(url: url)?.bundleIdentifier, running: false))
                }
            }
            installed = found
            installedAt = Date()
        }
        let runningIDs = Set(running.compactMap(\.bundleID)), runningNames = Set(running.map(\.name))
        return running + installed.filter { !($0.bundleID.map(runningIDs.contains) ?? false) && !runningNames.contains($0.name) }
    }
    @MainActor private static var installed: [PointApp] = []
    @MainActor private static var installedAt: Date?

    private static let maxNodes = 6_000
    private static let maxMenuItems = 1_500
    private static let budget: TimeInterval = 2.5

    @MainActor
    static func find(_ ask: PointRequest, app: ContextReader.FrontApp?) async -> Outcome {
        let outcome = await search(ask, app: app)
        var d: [String: Any] = ["target": ask.target ?? "(under the pointer)", "role": ask.role?.rawValue ?? "", "explain": ask.explain, "app": app?.name ?? "",
                                "named": ask.app.map { ["name": $0.name, "running": $0.running, "bundle": $0.bundleID ?? ""] as [String: Any] } ?? NSNull()]
        switch outcome {
        case .found(let m, let scan, let owner, let forward):
            d["owner"] = owner ?? ""
            d["forward"] = forward
            if let scan { d["windows"] = scan.windows; d["firstWindow"] = scan.firstWindow.map { [$0.minX, $0.minY, $0.width, $0.height] } ?? [] }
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
        guard AccessibilityAccess.canControl(bundleID: app?.bundleID) else { return .miss(.notTrusted, nil) }
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let screenArea = NSScreen.main?.frame ?? NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982)
        guard let target = ask.target else {
            let mouse = NSEvent.mouseLocation
            let at = CGPoint(x: mouse.x, y: mainHeight - mouse.y)
            let own = ProcessInfo.processInfo.processIdentifier
            guard let (c, pid) = await Task.detached(operation: { underPointer(at: at, ownPID: own, screen: screenArea) }).value else {
                return .miss(.nothingUnderPointer, nil)
            }
            return .found(PointMatch(candidate: c, score: 1), nil, owner: NSRunningApplication(processIdentifier: pid)?.localizedName, forward: false)
        }
        var app = app
        // "In Notes, where's …": that app, even when another one is in front.
        if let named = ask.app {
            guard named.running, let running = NSWorkspace.shared.runningApplications.first(where: {
                !$0.isTerminated && ((named.bundleID != nil && $0.bundleIdentifier == named.bundleID) || $0.localizedName == named.name)
            }) else { return .miss(.appNotOpen(app: named.name, installed: named.bundleID != nil), nil) }
            app = ContextReader.FrontApp(name: running.localizedName ?? named.name, pid: running.processIdentifier, bundleID: running.bundleIdentifier)
        }
        guard let app else { return .miss(.noApp, nil) }
        let pid = app.pid
        let mouse = NSEvent.mouseLocation
        let cursor = CGPoint(x: mouse.x, y: mainHeight - mouse.y)
        let screens = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: mainHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        var scan = await Task.detached { read(pid: pid, screen: screenArea, screens: screens, cursor: cursor) }.value
        // Chromium and Electron apps build their tree only once asked: give them a moment and read again.
        for _ in 0..<3 where scan.windowCandidates < 20 && PointMatcher.best(ask, in: scan.candidates) == nil {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let again = await Task.detached { read(pid: pid, screen: screenArea, screens: screens, cursor: cursor) }.value
            if again.windowCandidates > scan.windowCandidates { scan = again }
        }
        // A Chromium or Electron window hidden behind other windows shows Accessibility next to nothing: bring the app
        // that was named forward and read it again.
        var forward = false
        if ask.app != nil, scan.windowCandidates < 20, PointMatcher.best(ask, in: scan.candidates) == nil,
           NSWorkspace.shared.frontmostApplication?.processIdentifier != pid, let window = scan.firstWindow, covered(window, pid: pid) {
            await bringForward(pid: pid)
            forward = true
            for _ in 0..<4 {
                let again = await Task.detached { read(pid: pid, screen: screenArea, screens: screens, cursor: cursor) }.value
                if again.windowCandidates >= scan.windowCandidates { scan = again }
                if PointMatcher.best(ask, in: scan.candidates) != nil { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        var found = PointMatcher.best(ask, in: scan.candidates).map { (match: $0, app: app, scan: scan) }
        // No app named and nothing in this one: look in the other apps with windows on screen, front to back, and take
        // only a clear match ("open Grok Build", then "where's the new chat button?" typed into Kiki).
        if found == nil, ask.app == nil {
            for other in visibleApps(excluding: pid).prefix(4) {
                let otherPID = other.pid
                var s = await Task.detached { read(pid: otherPID, screen: screenArea, screens: screens, cursor: cursor) }.value
                if s.windowCandidates < 20 {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    let again = await Task.detached { read(pid: otherPID, screen: screenArea, screens: screens, cursor: cursor) }.value
                    if again.windowCandidates > s.windowCandidates { s = again }
                }
                if let m = PointMatcher.best(ask, in: s.candidates), m.score >= 0.9, m.candidate.menuPath.isEmpty { found = (m, other, s); break }
            }
        }
        guard let hit = found else {
            if scan.windows == 0, scan.minimized > 0 { return .miss(.minimized(app: app.name), scan) }
            return .miss(scan.windowCandidates == 0 ? .nothingExposed(app: app.name) : .notFound(target: target, role: ask.role, app: app.name), scan)
        }
        let m = hit.match, owner = hit.app, ownerPID = hit.app.pid
        // A control in the menu bar, or one another app's window covers, can only be seen with its app in front.
        // Bringing it forward never moves a window.
        let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == ownerPID
        let inMenus = !m.candidate.menuPath.isEmpty || m.candidate.role == "AXMenuBarItem"
        guard !inFront, inMenus || covered(m.candidate.frame, pid: ownerPID) else { return .found(m, hit.scan, owner: owner.name, forward: forward) }
        await bringForward(pid: ownerPID)
        let again = await Task.detached { read(pid: ownerPID, screen: screenArea, screens: screens, cursor: cursor) }.value
        if let fresh = PointMatcher.best(ask, in: again.candidates) { return .found(fresh, again, owner: owner.name, forward: true) }
        return .found(m, hit.scan, owner: owner.name, forward: true)
    }

    /// Apps with a normal window on screen, front to back (window bounds and owners need no permission).
    @MainActor
    static func visibleApps(excluding pid: pid_t) -> [ContextReader.FrontApp] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        var seen = Set<pid_t>(), out: [ContextReader.FrontApp] = []
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0, let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != own, owner != pid,
                  seen.insert(owner).inserted, let app = NSRunningApplication(processIdentifier: owner), app.activationPolicy == .regular else { continue }
            out.append(ContextReader.FrontApp(name: app.localizedName ?? "App", pid: owner, bundleID: app.bundleIdentifier))
        }
        return out
    }

    /// Is the middle of `frame` under a window of another app (not HeyKiki)? Window bounds need no permission.
    @MainActor
    static func covered(_ frame: CGRect, pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        for info in list {   // front to back
            guard (info[kCGWindowLayer as String] as? Int) == 0, let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != own,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let b = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: b), rect.contains(middle) else { continue }
            return owner != pid
        }
        return false
    }

    /// Activates the app (its windows stay where they are) and waits until it is in front, or about a second.
    @MainActor
    private static func bringForward(pid: pid_t) async {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.activate()
        for i in 0..<8 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
            if i == 2, let url = app.bundleURL {
                // macOS may ignore a request from an app that isn't active; Launch Services always brings it forward.
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.addsToRecentItems = false
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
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

    private static func read(pid: pid_t, screen: CGRect, screens: [CGRect], cursor: CGPoint) -> Scan {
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
        // Its windows: the key one on the cursor's screen first (else the largest on screen), then the others. Each is read
        // top-down, so a toolbar button is met before the page under it.
        let focused = asElement(attribute(app, kAXFocusedWindowAttribute)) ?? asElement(attribute(app, kAXMainWindowAttribute))
        func frame(_ w: AXUIElement) -> CGRect? {
            guard let p = attribute(w, kAXPositionAttribute), let z = attribute(w, kAXSizeAttribute),
                  CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(z) == AXValueGetTypeID() else { return nil }
            var pt = CGPoint.zero, sz = CGSize.zero
            guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(z as! AXValue, .cgSize, &sz) else { return nil }
            return CGRect(origin: pt, size: sz)
        }
        let all = (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        scan.minimized = all.filter { (attribute($0, kAXMinimizedAttribute) as? Bool) == true }.count
        let onScreen: [(AXUIElement, CGRect)] = all.compactMap { w in
            guard (attribute(w, kAXMinimizedAttribute) as? Bool) != true, let f = frame(w), screens.contains(where: { $0.intersects(f) }) else { return nil }
            return (w, f)
        }
        let order = PointGeometry.windowOrder(onScreen.map(\.1), focused: onScreen.firstIndex { w in focused.map { CFEqual(w.0, $0) } ?? false },
                                              cursorScreen: screens.first { $0.contains(cursor) })
        var windows = order.map { onScreen[$0].0 }
        if windows.isEmpty, let focused { windows = [focused] }
        scan.windows = onScreen.count
        scan.firstWindow = order.first.map { onScreen[$0].1 }
        if !windows.isEmpty {
            var queue: [(AXUIElement, CGRect)] = windows.map { ($0, .infinite) }
            var i = 0
            while i < queue.count, scan.nodes < maxNodes, Date().timeIntervalSince(started) < budget {
                let (el, clip) = queue[i]; i += 1
                guard let (c, children) = element(el) else { continue }
                scan.nodes += 1
                var clipHere = clip
                let hasFrame = c.frame.width > 0 && c.frame.height > 0
                if hasFrame {
                    if !clip.isInfinite && !c.frame.intersects(clip) { continue }   // scrolled out of view
                    // Only a scroll area hides what's outside it. Brave and Chrome give the window the page's frame
                    // while its toolbar sits above, so a window isn't a clip.
                    if c.role == "AXScrollArea" { clipHere = clip.isInfinite ? c.frame : clip.intersection(c.frame) }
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

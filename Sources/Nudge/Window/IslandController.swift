import AppKit
import SwiftUI
import Combine
import NudgeCore

/// Owns the single Island panel: placement on the right screen, notch geometry,
/// click-through outside the Island, hover tracking, outside-click and keyboard handling.
@MainActor
final class IslandController {
    let model: IslandViewModel
    private let prefs: NudgePreferences
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()
    private let sticky = StickySpace()
    var isPinnedInOwnSpace: Bool { sticky.active }
    private var previousApp: NSRunningApplication?
    var aiSessionActive: () -> Bool = { false }
    var onAIEscape: (() -> Void)?
    var onKeyCommand: ((MediaCommand) -> Void)?

    init(model: IslandViewModel, prefs: NudgePreferences, actions: IslandActions) {
        self.model = model
        self.prefs = prefs
        panel = IslandPanel(size: IslandGeometry.windowSize)
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model, actions: actions))
        host.frame = NSRect(origin: .zero, size: IslandGeometry.windowSize)
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host

        model.onExpandedChange = { [weak self] expanded, wantsKey in self?.expandedChanged(expanded, wantsKey: wantsKey) }
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
        sticky.attach(panel)   // stays put during Space swipes / full-screen transitions
        installMonitors()
        let nc = NotificationCenter.default
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in
                // Re-pin (no animation) in case the Space change moved or hid the panel.
                guard let self else { return }
                self.reposition()
                self.panel.orderFrontRegardless()
            }.store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        // The Dock moved, resized or switched auto-hide: keep the above-Dock and side pills clear of it.
        DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.dock.prefchanged"))
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        prefs.objectWillChange
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
    }

    func teardown() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        cancellables.removeAll()
        sticky.detachAll()
        panel.orderOut(nil)
    }

    // MARK: Placement

    private func targetScreen() -> NSScreen? {
        switch prefs.display {
        case .builtIn:
            return NSScreen.screens.first { s in
                guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
                return CGDisplayIsBuiltin(id) != 0
            } ?? NSScreen.screens.first
        case .primary:
            return NSScreen.screens.first
        }
    }

    func reposition() {
        guard let screen = targetScreen() else { return }
        let frame = screen.frame
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        let notch = NotchInfo.detect(screenWidth: frame.width, safeAreaTop: screen.safeAreaInsets.top,
                                     auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
                                     auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width,
                                     menuBarHeight: menuBar)
        let style: IslandStyle
        switch prefs.style {
        case .automatic: style = notch.hasNotch ? .attached : .floating
        case .attached: style = .attached
        case .floating: style = .floating
        case .dock: style = .dock
        case .side: style = prefs.sideEdge == .left ? .sideLeft : .sideRight
        }
        let target: NSRect
        let offset: CGFloat
        switch style {
        case .attached, .floating:
            // Notch centre from the real auxiliary areas, falling back to the screen's mid-point.
            var centerX = frame.midX
            if notch.hasNotch, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
                centerX = frame.minX + (l.maxX + r.minX) / 2 - (l.minX)
                if !(frame.minX...frame.maxX).contains(centerX) { centerX = frame.midX }
            }
            if style == .floating || !notch.hasNotch { centerX += prefs.horizontalOffset }
            let size = IslandGeometry.windowSize
            target = NSRect(origin: NSPoint(x: (centerX - size.width / 2).rounded(), y: frame.maxY - size.height), size: size)
            offset = (notch.hasNotch ? notch.height : menuBar) + CGFloat(prefs.floatingGap)
        case .dock:
            target = IslandGeometry.dockWindowFrame(screen: frame, visible: screen.visibleFrame, dock: Self.readDock(),
                                                    horizontalOffset: prefs.horizontalOffset)
            offset = CGFloat(prefs.edgeGap)
        case .sideLeft, .sideRight:
            target = IslandGeometry.sideWindowFrame(style, screen: frame, visible: screen.visibleFrame, dock: Self.readDock(),
                                                    verticalOffset: prefs.sideVerticalOffset)
            offset = CGFloat(prefs.edgeGap)
        }
        if panel.frame != target { panel.setFrame(target, display: true, animate: false) }
        model.updateGeometry(notch: notch, style: style, floatingTopOffset: offset)
        Log.window.info("Island on \(screen.localizedName, privacy: .public) notch=\(notch.hasNotch) w=\(notch.width) h=\(notch.height)")
    }

    /// The Dock's settings, read from its own preferences (`visibleFrame` does not account for an auto-hidden Dock).
    private static func readDock() -> DockInfo {
        let d = UserDefaults(suiteName: "com.apple.dock")
        return DockInfo.parse(position: d?.string(forKey: "orientation"), autoHide: d?.object(forKey: "autohide") as? Bool,
                              tileSize: (d?.object(forKey: "tilesize") as? NSNumber)?.doubleValue)
    }

    /// The Island's current rect in screen coordinates (AppKit, y up).
    var islandScreenRect: NSRect {
        let r = IslandGeometry.islandRect(model.layout, style: model.style)
        let f = panel.frame
        return NSRect(x: f.minX + r.minX, y: f.maxY - r.minY - r.height, width: r.width, height: r.height)
    }

    var panelFrame: NSRect { panel.frame }
    var ignoresMouseEvents: Bool { panel.ignoresMouseEvents }

    // MARK: Mouse

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: moveMask.union([.mouseExited]), handler: { [weak self] e in
            MainActor.assumeIsolated { self?.trackMouse() }
            return e
        }) { monitors.append(l) }
        // Clicks elsewhere collapse an open Island (global monitors only see other apps' events).
        if let c = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.islandScreenRect.contains(NSEvent.mouseLocation) { self.model.outsideClick() }
            }
        }) { monitors.append(c) }
        if let k = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            MainActor.assumeIsolated { (self?.handleKey(e) ?? false) } ? nil : e
        }) { monitors.append(k) }
    }

    /// Developer hook: re-evaluate hover against the cursor where it is now (synthetic mouse moves don't reach the monitors).
    func devTrackMouse() { trackMouse() }

    private func trackMouse() {
        let p = NSEvent.mouseLocation
        // Slightly generous hit area so the Island is easy to reach from the very top edge.
        var hover = islandScreenRect.insetBy(dx: -4, dy: -4)
        let inside = hover.contains(p)
        // Flinging the mouse against the screen edge counts as reaching a side pill (clicks there still pass through).
        switch model.style {
        case .sideLeft: hover = NSRect(x: panel.frame.minX, y: hover.minY, width: hover.maxX - panel.frame.minX, height: hover.height)
        case .sideRight: hover = NSRect(x: hover.minX, y: hover.minY, width: panel.frame.maxX - hover.minX, height: hover.height)
        default: break
        }
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        model.setHovering(hover.contains(p))
    }

    // MARK: Keyboard focus

    private func expandedChanged(_ expanded: Bool, wantsKey: Bool) {
        if expanded {
            if prefs.hapticsEnabled && wantsKey {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
            if wantsKey {
                previousApp = NSWorkspace.shared.frontmostApplication
                panel.allowsKey = true
                panel.makeKey()
            }
        } else {
            let hadKey = panel.isKeyWindow
            panel.allowsKey = false
            if hadKey {
                panel.resignKey()
                if let prev = previousApp, prev.bundleIdentifier != Bundle.main.bundleIdentifier { prev.activate() }
            }
            previousApp = nil
        }
        // Mouse may now be outside the (smaller/larger) Island.
        trackMouse()
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        guard panel.isKeyWindow else { return false }
        // During an AI session keys belong to the session (typing field); Esc cancels / closes it.
        if aiSessionActive() {
            if e.keyCode == 53 { onAIEscape?(); return true }
            return false
        }
        switch e.keyCode {
        case 53: model.collapse(); return true                 // Esc
        case 49: onKeyCommand?(.togglePlayPause); return true  // Space
        case 123: onKeyCommand?(.previous); return true        // Left
        case 124: onKeyCommand?(.next); return true            // Right
        default: return false
        }
    }
}

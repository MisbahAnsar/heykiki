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
    /// Last display set seen (logged when it changes: connect/disconnect, clamshell, resolution).
    private var lastScreens = ""
    /// Displays that were already connected. A monitor that appears later is offered on the notch.
    private var knownDisplayIDs = Set<UInt32>()
    private var pendingMonitorID: UInt32?
    /// Screen Kiki was on when a monitor appeared. She stays there until the notch question is answered.
    private var holdScreenID: UInt32?
    private var placedScreenID: UInt32 = 0
    private var displayAskTimeout: DispatchWorkItem?
    private var settleWork: DispatchWorkItem?
    var isPinnedInOwnSpace: Bool { sticky.active }
    private var previousApp: NSRunningApplication?
    var aiSessionActive: () -> Bool = { false }
    var onAIEscape: (() -> Void)?
    var onKeyCommand: ((MediaCommand) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?
    private var lastDragChangeCount: Int = NSPasteboard(name: .drag).changeCount
    private var activeDragHasFiles = false

    init(model: IslandViewModel, prefs: NudgePreferences, actions: IslandActions) {
        self.model = model
        self.prefs = prefs
        panel = IslandPanel(size: IslandGeometry.windowSize)
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model, actions: actions))
        host.frame = NSRect(origin: .zero, size: IslandGeometry.windowSize)
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.onFileDragState = { [weak self] active in
            MainActor.assumeIsolated { self?.model.setFileDragActive(active) }
        }
        host.onFilesDropped = { [weak self] urls in
            MainActor.assumeIsolated { self?.onFilesDropped?(urls) }
        }
        panel.contentView = host

        model.onExpandedChange = { [weak self] expanded, wantsKey in self?.expandedChanged(expanded, wantsKey: wantsKey) }
    }

    /// Without a plan the whole Island is gone, not just the ghost. The panel stays ordered in (alpha 0, clicks
    /// pass through), so its pinned space survives and it comes back the moment a key is accepted.
    private func setPlanVisible(_ visible: Bool) {
        panel.alphaValue = visible ? 1 : 0
        panel.contentView?.setAccessibilityHidden(!visible)   // VoiceOver must not read a hidden notch
        if !visible { panel.ignoresMouseEvents = true }
    }

    func show() {
        model.$planActive.removeDuplicates()
            .sink { [weak self] on in self?.setPlanVisible(on) }.store(in: &cancellables)
        lastScreens = StabilityPolicy.signature(NSScreen.screens.map(Self.describe))
        knownDisplayIDs = Set(NSScreen.screens.map { Self.describe($0).id })
        reposition()
        panel.orderFrontRegardless()
        sticky.attach(panel)   // stays put during Space swipes / full-screen transitions
        installMonitors()
        let nc = NotificationCenter.default
        // Displays connected/disconnected, lid closed (clamshell), resolution or arrangement changed.
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screensChanged() }.store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in
                // Re-pin (no animation) in case the Space change moved or hid the panel.
                guard let self else { return }
                self.reposition()
                self.panel.orderFrontRegardless()
            }.store(in: &cancellables)
        // Wake from sleep and displays waking: displays may have changed while asleep, and the window server can
        // leave the panel ordered out.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .sink { [weak self] _ in self?.screensChanged() }.store(in: &cancellables)
        }
        // The Dock moved, resized or switched auto-hide: keep the above-Dock and side pills clear of it.
        DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.dock.prefchanged"))
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        prefs.objectWillChange
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        // Menus change with the front app; menu bar icons come and go on their own, so look again every few seconds.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .delay(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.updateMenuBarRoom() }.store(in: &cancellables)
        Timer.publish(every: 4, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.updateMenuBarRoom() }.store(in: &cancellables)
        updateMenuBarRoom()
    }

    /// Narrows (or hides) the closed Island's wings so they don't cover the menus left of the notch or the menus and icons
    /// right of it. Menu and icon frames come through Accessibility (when allowed), and icons also from the window list
    /// before macOS 26. The scan runs off the main thread, one at a time.
    func updateMenuBarRoom() {
        guard model.style == .attached, let screen = targetScreen(), let l = screen.auxiliaryTopLeftArea,
              let r = screen.auxiliaryTopRightArea else { model.setMenuBarWing(nil); return }
        guard !scanningMenuBar else { return }
        let frame = screen.frame
        let notchLeft = frame.minX + (l.maxX - l.minX), notchRight = frame.minX + (r.minX - l.minX)
        let query = MenuBarScanner.query(screen: frame, menuBarHeight: max(frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness),
                                         notchLeft: notchLeft, notchRight: notchRight)
        scanningMenuBar = true
        Task { [weak self] in
            let started = Date()
            let room = await Task.detached(priority: .utility) { MenuBarScanner.room(query) }.value
            guard let self else { return }
            self.scanningMenuBar = false
            self.menuBarScanMs = Int(Date().timeIntervalSince(started) * 1000)
            self.menuBarRoom = room
            guard self.model.style == .attached else { self.model.setMenuBarWing(nil); return }
            self.model.setMenuBarWing(room.left == nil && room.right == nil ? nil
                : MenuBarRoom.wing(wanted: IslandGeometry.wing, leftRoom: room.left, rightRoom: room.right))
        }
    }

    private var scanningMenuBar = false
    /// How long the last scan took (for the developer state file).
    private(set) var menuBarScanMs = 0

    /// The last room measured beside the notch (for the developer state file).
    private(set) var menuBarRoom: (left: CGFloat?, right: CGFloat?) = (nil, nil)

    func teardown() {
        settleWork?.cancel(); settleWork = nil
        displayAskTimeout?.cancel(); displayAskTimeout = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        cancellables.removeAll()
        sticky.detachAll()
        panel.orderOut(nil)
    }

    // MARK: Placement

    private static func describe(_ s: NSScreen) -> StabilityPolicy.Screen {
        let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        return StabilityPolicy.Screen(id: id, isBuiltIn: id != 0 && CGDisplayIsBuiltin(id) != 0, frame: s.frame)
    }

    /// This Mac, the chosen external monitor, or a fallback when that display is gone; nil while there is none.
    private func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if let hold = holdScreenID, let screen = screens.first(where: { Self.describe($0).id == hold }) {
            return screen
        }
        let pref = StabilityPolicy.preference(fromSaved: prefs.display.rawValue)
        guard let i = StabilityPolicy.targetScreenIndex(screens.map(Self.describe), preference: pref) else { return nil }
        return screens[i]
    }

    /// Display set or sleep state changed: place the Island now, then once more after macOS settles (safe-area
    /// insets and `visibleFrame` arrive late after a connect or lid change), and make sure it is still on screen.
    private func screensChanged() {
        let screens = NSScreen.screens.map(Self.describe)
        let sig = StabilityPolicy.signature(screens)
        if sig != lastScreens {
            if !lastScreens.isEmpty { ErrorLog.info("Displays changed: \(sig.isEmpty ? "none" : sig)", category: "window") }
            lastScreens = sig
        }
        noteDisplayChange(screens)
        reposition()
        settleWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reposition()
                if !NSScreen.screens.isEmpty { self.panel.orderFrontRegardless() }
            }
        }
        settleWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// A monitor plugged in while Kiki is running: ask on the notch. Unplugging it takes the question away.
    private func noteDisplayChange(_ screens: [StabilityPolicy.Screen]) {
        let ids = Set(screens.map(\.id))
        if let ask = model.displayAsk, !ids.contains(ask.monitorID) {
            pendingMonitorID = nil
            holdScreenID = nil
            displayAskTimeout?.cancel()
            model.clearDisplayAsk()
        }
        if pendingMonitorID.map({ !ids.contains($0) }) == true {
            pendingMonitorID = nil
            if model.displayAsk == nil { holdScreenID = nil }
        }
        if knownDisplayIDs.isEmpty {
            knownDisplayIDs = ids
            return
        }
        if let added = StabilityPolicy.newMonitor(known: knownDisplayIDs, screens: screens) {
            pendingMonitorID = added.id
            if holdScreenID == nil { holdScreenID = placedScreenID == 0 ? nil : placedScreenID }
        }
        knownDisplayIDs = ids
        offerPendingMonitor()
    }

    /// A voice session started while the monitor question was up: put the question back until she is free.
    func deferDisplayAsk() {
        guard let ask = model.displayAsk else { return }
        displayAskTimeout?.cancel()
        displayAskTimeout = nil
        pendingMonitorID = ask.monitorID
        model.clearDisplayAsk()
    }

    /// Ask once Kiki is free. A voice session keeps the question waiting.
    func offerPendingMonitor() {
        guard let id = pendingMonitorID, model.displayAsk == nil, model.planActive, !aiSessionActive() else { return }
        guard let screen = NSScreen.screens.first(where: { Self.describe($0).id == id }) else {
            pendingMonitorID = nil
            holdScreenID = nil
            return
        }
        pendingMonitorID = nil
        model.showDisplayAsk(DisplayAsk(monitorID: id, monitorTitle: screen.localizedName))
        displayAskTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.answerDisplayAsk(monitor: false, keepPlace: true) }
        }
        displayAskTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    /// `monitor` true moves Kiki to the new display. False puts her on this Mac.
    /// A timeout calls `keepPlace`, which leaves her on the screen she was already using.
    func answerDisplayAsk(monitor: Bool, keepPlace: Bool = false) {
        displayAskTimeout?.cancel()
        displayAskTimeout = nil
        guard let ask = model.displayAsk else { return }
        let held = holdScreenID
        holdScreenID = nil
        if monitor {
            prefs.display = NSScreen.screens.filter({ !Self.describe($0).isBuiltIn }).count > 1
                ? .external(id: ask.monitorID) : .external
        } else if keepPlace, let held {
            let builtIn = NSScreen.screens.contains { Self.describe($0).id == held && Self.describe($0).isBuiltIn }
            prefs.display = builtIn ? .builtIn : .external(id: held)
        } else {
            prefs.display = .builtIn
        }
        model.clearDisplayAsk()
        reposition()
    }

    func reposition() {
        guard let screen = targetScreen() else { return }
        placedScreenID = Self.describe(screen).id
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
            // R20: the offset is clamped to this screen's width (a big offset set on a wide display, then a smaller one),
            // which keeps the Island itself at least 12 pt inside; the 760-pt panel may run past the edge.
            if style == .floating || !notch.hasNotch {
                centerX += CGFloat(PlacementRange.clampOffset(prefs.horizontalOffset, screenWidth: Double(frame.width)))
            }
            let size = IslandGeometry.windowSize
            let x = (centerX - size.width / 2).rounded()
            target = NSRect(origin: NSPoint(x: x, y: frame.maxY - size.height), size: size)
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
        // Largest Island this screen allows (Session 3's 5.4 max size): long answers never cover too much of it.
        var bounds = IslandGeometry.maxExpandedSize(style: style, screen: frame.size, visible: screen.visibleFrame,
                                                    notch: notch, topOffset: style == .attached ? 0 : offset)
        // Near a screen edge the expanded Island is narrowed so it never spills off the screen (R20).
        if !style.isSide {
            bounds.width = min(bounds.width, CGFloat(PlacementRange.expandedWidthBound(islandCenterX: Double(target.midX),
                                                                                       screenMinX: Double(frame.minX),
                                                                                       screenMaxX: Double(frame.maxX))))
        }
        model.updateGeometry(notch: notch, style: style, floatingTopOffset: offset, bounds: bounds)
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
        // Click outside the Island closes it. Hover-leave does not. Clicks on the Island itself do not.
        // Global: other apps. Local: Settings, the menu extra, transparent panel chrome around the Island.
        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let c = NSEvent.addGlobalMonitorForEvents(matching: clickMask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismissIfClickOutside() }
        }) { monitors.append(c) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clickMask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.dismissIfClickOutside() }
            return e
        }) { monitors.append(local) }
        if let k = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            MainActor.assumeIsolated { (self?.handleKey(e) ?? false) } ? nil : e
        }) { monitors.append(k) }
    }

    /// Developer hook (`heykiki://dev/stability/...`): run the display-change path as if macOS had posted it.
    func devScreensChanged() { screensChanged() }

    /// Developer hook: where the panel and the Island are now, and the displays (for edge-case checks).
    var devPlacement: [String: Any] {
        let r = islandScreenRect, f = panel.frame
        return ["panel": [f.minX, f.minY, f.width, f.height], "island": [r.minX, r.minY, r.width, r.height],
                "visible": panel.isVisible, "alpha": panel.alphaValue, "onScreen": panel.occlusionState.contains(.visible),
                "screen": panel.screen?.localizedName ?? "none", "style": String(describing: model.style),
                "pinnedOwnSpace": sticky.active, "level": panel.level.rawValue,
                "displays": StabilityPolicy.signature(NSScreen.screens.map(Self.describe))]
    }

    /// Developer hook: re-evaluate hover against the cursor where it is now (synthetic mouse moves don't reach the monitors).
    func devTrackMouse() { trackMouse() }

    private func dismissIfClickOutside() {
        let hit = islandScreenRect.insetBy(dx: -4, dy: -4)
        if !hit.contains(NSEvent.mouseLocation) { model.outsideClick() }
    }

    private func trackMouse() {
        guard model.planActive else {
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            return
        }
        let p = NSEvent.mouseLocation
        let leftDown = (NSEvent.pressedMouseButtons & 1) != 0
        var draggingFiles = false
        if !leftDown {
            activeDragHasFiles = false
        } else {
            let dragZone = islandScreenRect.insetBy(dx: -48, dy: -36)
            if dragZone.contains(p) {
                let pb = NSPasteboard(name: .drag)
                if pb.changeCount != lastDragChangeCount {
                    lastDragChangeCount = pb.changeCount
                    activeDragHasFiles = pb.types?.contains(.fileURL) == true
                }
                draggingFiles = activeDragHasFiles
            }
        }
        // Slightly generous hit area so the Island is easy to reach from the very top edge;
        // wider while dragging files so the notch opens to welcome the drop.
        var hover = draggingFiles ? islandScreenRect.insetBy(dx: -48, dy: -36) : islandScreenRect.insetBy(dx: -4, dy: -4)
        let inside = hover.contains(p)
        // Flinging the mouse against the screen edge counts as reaching a side pill (clicks there still pass through).
        switch model.style {
        case .sideLeft: hover = NSRect(x: panel.frame.minX, y: hover.minY, width: hover.maxX - panel.frame.minX, height: hover.height)
        case .sideRight: hover = NSRect(x: hover.minX, y: hover.minY, width: panel.frame.maxX - hover.minX, height: hover.height)
        default: break
        }
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if draggingFiles && inside {
            model.setFileDragActive(true)
        } else if !draggingFiles && model.isFileDragOver {
            model.setFileDragActive(false)
        }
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
                // Becoming key mid-morph cancels SwiftUI's size spring. Wait until it is underway.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self, self.model.presentation == .expanded, self.panel.allowsKey else { return }
                    self.panel.makeKey()
                }
            }
        } else {
            let hadKey = panel.isKeyWindow
            panel.allowsKey = false
            if hadKey {
                // Resign after the close spring has started so the shrink is not dropped.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.panel.resignKey()
                    if let prev = self.previousApp, prev.bundleIdentifier != Bundle.main.bundleIdentifier {
                        prev.activate()
                    }
                    self.previousApp = nil
                }
            } else {
                previousApp = nil
            }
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
        // The command panel's text fields need space, arrows and Return. Esc still closes it.
        if model.opensPanel {
            if e.keyCode == 53 { model.collapse(); return true }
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

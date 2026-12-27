import AppKit
import SwiftUI

/// Borderless, transparent, non-activating panel that floats above normal windows and the menu bar.
/// It never takes key status unless the user explicitly opened the Island (click / hotkey).
final class IslandPanel: NSPanel {
    var allowsKey = false

    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        appearance = NSAppearance(named: .darkAqua)   // the Glass material is the dark one, whatever the theme
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        // Set again: `isFloatingPanel` drops the level to "floating" (below the menu bar), which hid the Island
        // behind the black menu bar strip over full-screen apps.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Never draggable, never moved by AppKit.
    override func performDrag(with event: NSEvent) {}

    /// AppKit normally pushes windows below the menu bar; the Island must sit flush with the
    /// top edge so it can wrap the notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosting view that accepts the first click even though the app is never active,
/// and accepts files dropped straight onto the notch.
final class FirstMouseHostingView<Content: SwiftUI.View>: NSHostingView<Content> {
    var onFileDragState: ((Bool) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerForDraggedTypes([.fileURL])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !Self.fileURLs(from: sender).isEmpty else { return [] }
        onFileDragState?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onFileDragState?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onFileDragState?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: sender)
        onFileDragState?(false)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
}


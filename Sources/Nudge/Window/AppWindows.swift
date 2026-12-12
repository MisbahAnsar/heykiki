import AppKit
import NudgeCore

enum WindowChrome {
    /// Height of the unified toolbar strip that holds the window controls.
    static let height: CGFloat = 52
}

extension NSWindow {
    /// The standard macOS window controls, all three working: close, minimize, and the green button for full
    /// screen (or zoom). The content must be able to grow; `minContent` is the smallest it may get.
    ///
    /// The empty unified toolbar is what gives a window the inset controls and rounder corners other current Mac
    /// apps have. Content runs underneath it, so views keep their top `WindowChrome.height` clear of controls.
    func useStandardControls(minContent: NSSize) {
        styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
        collectionBehavior.insert(.fullScreenPrimary)
        contentMinSize = minContent
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        let bar = NSToolbar(identifier: "HeyKikiWindow")
        bar.displayMode = .iconOnly
        toolbar = bar
        toolbarStyle = .unified
        hideToolbarInFullScreen()
    }

    /// Full screen draws a unified toolbar as a solid bar over the top of the content, so it goes away there.
    private func hideToolbarInFullScreen() {
        for (name, visible) in [(NSWindow.willEnterFullScreenNotification, false), (NSWindow.willExitFullScreenNotification, true)] {
            // These windows are made once and kept, so the observers live as long as they do.
            NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { note in
                MainActor.assumeIsolated { (note.object as? NSWindow)?.toolbar?.isVisible = visible }
            }
        }
    }

    /// Opens in the exact middle of the screen. `NSWindow.center()` sits a third of the way down, and runs before
    /// SwiftUI has given the window its size, which left windows off to one side.
    func centerOnScreen() {
        guard !styleMask.contains(.fullScreen), let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        contentViewController?.view.layoutSubtreeIfNeeded()
        setFrame(WindowPlacement.centered(size: frame.size, in: screen.visibleFrame), display: true)
    }
}

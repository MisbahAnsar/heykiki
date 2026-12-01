import AppKit
import SwiftUI
import NudgeCore

/// Owns the welcome window. Closing it (finish button or the red close button) marks the tour as seen.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let prefs: NudgePreferences
    let permissions = PermissionCenter()
    /// Called after the welcome window closes (Kiki introduces itself then).
    var onClosed: (() -> Void)?

    init(prefs: NudgePreferences) { self.prefs = prefs }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(page: OnboardingView.Page = .welcome) {
        window?.close()
        let view = OnboardingView(prefs: prefs, permissions: permissions, page: page) { [weak self] in self?.window?.close() }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: view)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isOpaque = false                           // Glass shows the desktop through the window
        w.backgroundColor = .clear
        w.title = "Welcome to HeyKiki"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        permissions.stopPolling(owner: "tour")
        prefs.onboardingCompletedVersion = max(prefs.onboardingCompletedVersion, OnboardingPlan.version)
        let closing = notification.object as? NSWindow
        DispatchQueue.main.async { [weak self] in
            if let self, self.window === closing { self.window = nil; self.onClosed?() }
        }
    }
}

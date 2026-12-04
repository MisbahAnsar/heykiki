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

    /// Kiki's hello from the notch, played before the tour on first launch (and from "Say hi again").
    let intro = NotchIntroController()

    init(prefs: NudgePreferences) { self.prefs = prefs }

    /// True while the tour window is open or Kiki's notch hello is playing.
    var isVisible: Bool { (window?.isVisible ?? false) || intro.isPlaying }

    /// First launch (tour never finished) plays the notch hello first. `-KikiIntro YES` forces it, `NO` skips it.
    private var wantsIntro: Bool {
        if UserDefaults.standard.object(forKey: "KikiIntro") != nil { return UserDefaults.standard.bool(forKey: "KikiIntro") }
        return prefs.onboardingCompletedVersion == 0
    }

    /// Developer mode only: `-TourPage handsFree` opens the tour on that step (for screenshots). Launch argument only.
    private var startPageOverride: OnboardingView.Page? {
        guard prefs.developerMode,
              let name = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["TourPage"] as? String else { return nil }
        return OnboardingStep.allCases.first { "\($0)".lowercased() == name.lowercased() }
    }

    func show(page requested: OnboardingView.Page = .welcome) {
        let page = requested == .welcome ? (startPageOverride ?? requested) : requested
        if page == .welcome, window == nil, !intro.isPlaying, wantsIntro {
            intro.play { [weak self] in self?.openWindow(page: page) }
            return
        }
        openWindow(page: page)
    }

    /// Replays the hello above the open tour (welcome page link).
    func replayIntro() {
        guard !intro.isPlaying else { return }
        intro.play {}
    }

    private func openWindow(page: OnboardingView.Page) {
        window?.close()
        let view = OnboardingView(prefs: prefs, permissions: permissions, page: page,
                                  replayIntro: { [weak self] in self?.replayIntro() }) { [weak self] in self?.window?.close() }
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

    func close() { intro.stop(runCompletion: false); window?.close() }

    func windowWillClose(_ notification: Notification) {
        permissions.stopPolling(owner: "tour")
        if intro.isPlaying { intro.stop(runCompletion: false) }
        prefs.onboardingCompletedVersion = max(prefs.onboardingCompletedVersion, OnboardingPlan.version)
        let closing = notification.object as? NSWindow
        DispatchQueue.main.async { [weak self] in
            if let self, self.window === closing { self.window = nil; self.onClosed?() }
        }
    }
}

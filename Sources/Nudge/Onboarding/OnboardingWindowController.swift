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
    /// After the tour, open Settings on General.
    var onFinished: (() -> Void)?

    /// Kiki's hello from the notch, played before the tour on first launch (and from "Say hi again").
    let intro = NotchIntroController()

    init(prefs: NudgePreferences) { self.prefs = prefs }
    weak var license: LicenseManager?
    weak var pro: ProController?

    /// True while the tour window is open or Kiki's notch hello is playing.
    var isVisible: Bool { (window?.isVisible ?? false) || intro.isPlaying }

    /// Developer mode only: `-TourPage meet` opens the tour on that step (for screenshots). Launch argument only.
    private var startPageOverride: OnboardingView.Page? {
        guard prefs.developerMode,
              let name = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["TourPage"] as? String else { return nil }
        return OnboardingStep.allCases.first { "\($0)".lowercased() == name.lowercased() }
    }

    func show(page requested: OnboardingView.Page = .meet) {
        let page = requested == .meet ? (startPageOverride ?? requested) : requested
        openWindow(page: page)
    }

    /// Replays the hello above the open tour (welcome page link).
    func replayIntro() {
        guard !intro.isPlaying else { return }
        intro.play {}
    }

    private func openWindow(page: OnboardingView.Page) {
        window?.close()
        var view = OnboardingView(prefs: prefs, permissions: permissions, page: page,
                                  replayIntro: { [weak self] in self?.replayIntro() }) { [weak self] in
            self?.window?.close()
        }
        view.license = license
        view.pro = pro
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: view)
        w.title = "Welcome to HeyKiki"
        w.titleVisibility = .visible
        w.titlebarAppearsTransparent = false
        w.titlebarSeparatorStyle = .none
        w.isMovableByWindowBackground = true
        w.isOpaque = true
        w.backgroundColor = NSColor.windowBackgroundColor
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.appearance = prefs.theme.appearance
        attachToTop(w)
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeMain()
    }

    /// Sit flush under the menu bar / notch, centered — the real Island is the notch above.
    private func attachToTop(_ w: NSWindow) {
        let size = OnboardingView.size
        w.setContentSize(size)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { w.center(); return }
        let vis = screen.visibleFrame
        let width = min(size.width, vis.width - 32)
        let height = min(size.height, vis.height - 12)
        if width != size.width || height != size.height { w.setContentSize(NSSize(width: width, height: height)) }
        let frame = w.frame
        let x = vis.midX - frame.width / 2
        let y = vis.maxY - frame.height
        w.setFrameOrigin(NSPoint(x: x, y: max(vis.minY, y)))
    }

    func close() { intro.stop(runCompletion: false); window?.close() }

    func windowWillClose(_ notification: Notification) {
        permissions.stopPolling(owner: "tour")
        if intro.isPlaying { intro.stop(runCompletion: false) }
        prefs.onboardingCompletedVersion = max(prefs.onboardingCompletedVersion, OnboardingPlan.version)
        let closing = notification.object as? NSWindow
        DispatchQueue.main.async { [weak self] in
            if let self, self.window === closing {
                self.window = nil
                self.onFinished?()
                self.onClosed?()
            }
        }
    }
}

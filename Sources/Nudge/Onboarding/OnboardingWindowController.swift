import AppKit
import SwiftUI
import NudgeCore

/// The welcome window keeps the website's light look whatever the app theme is (see ThemeApplier).
final class TourWindow: NSWindow {}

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

    /// Brings an open tour to the front, on the page it is on. False when no tour window is open.
    func bringForward() -> Bool {
        guard let w = window, w.isVisible || w.isMiniaturized else { return false }
        NSApp.activate(ignoringOtherApps: true)
        w.deminiaturize(nil)
        w.makeKeyAndOrderFront(nil)
        return true
    }

    /// Replays the hello above the open tour (welcome page link).
    func replayIntro() {
        guard !intro.isPlaying else { return }
        intro.play {}
    }

    private func openWindow(page: OnboardingView.Page) {
        guard let license, let pro else { return }
        window?.close()
        let view = OnboardingView(prefs: prefs, permissions: permissions, page: page,
                                  replayIntro: { [weak self] in self?.replayIntro() },
                                  license: license, pro: pro) { [weak self] in
            self?.window?.close()
        }
        let w = TourWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
                           styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: view)
        w.title = "Welcome to HeyKiki"
        w.isMovableByWindowBackground = true
        w.isOpaque = true
        w.backgroundColor = .white
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.appearance = NSAppearance(named: .aqua)
        w.useStandardControls(minContent: OnboardingView.size)
        w.setContentSize(OnboardingView.size)
        w.centerOnScreen()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeMain()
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

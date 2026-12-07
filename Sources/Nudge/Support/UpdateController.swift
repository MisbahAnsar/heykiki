import AppKit
import Combine
import Sparkle

/// Owns the one Sparkle updater for the process. Settings › About and the menu bar talk to this.
@MainActor
final class UpdateController: ObservableObject {
    static let shared = UpdateController()

    let controller: SPUStandardUpdaterController

    @Published var automaticallyChecksForUpdates: Bool {
        didSet {
            guard automaticallyChecksForUpdates != controller.updater.automaticallyChecksForUpdates else { return }
            controller.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
    }

    func checkForUpdates() {
        // Menu-bar apps (LSUIElement) need to come forward so Sparkle's window is visible.
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

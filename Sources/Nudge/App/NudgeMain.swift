import AppKit

@main
enum NudgeMain {
    @MainActor
    static func main() {
        // Never run two Islands: if another Nudge is already running, hand over and quit.
        let me = ProcessInfo.processInfo.processIdentifier
        if let bid = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).contains(where: { $0.processIdentifier != me }) {
            Log.app.notice("Nudge is already running; exiting duplicate instance")
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

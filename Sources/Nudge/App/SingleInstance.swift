import AppKit
import NudgeCore

/// One HeyKiki at a time. When two copies start together (Login Items plus a double-click, `open -n`, or a second
/// build with the same bundle id), the newer one quits and the older one keeps its Island. Unlike a plain "is another
/// copy running?" check, two copies started at the same moment can't both quit (`SingleInstancePolicy`).
@MainActor
enum SingleInstance {
    /// True when another, older HeyKiki is running and this one should exit before creating any window.
    static func shouldExit() -> Bool {
        guard let bid = Bundle.main.bundleIdentifier else { return false }
        let current = NSRunningApplication.current
        let me = SingleInstancePolicy.Instance(pid: current.processIdentifier, launched: current.launchDate)
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            .filter { $0.processIdentifier != me.pid && !$0.isTerminated }
            .map { SingleInstancePolicy.Instance(pid: $0.processIdentifier, launched: $0.launchDate) }
        return SingleInstancePolicy.shouldExit(me: me, others: others)
    }

    /// The running copy opens Settings when a second launch (Spotlight, Dock, Finder) is attempted.
    static let reopenNotification = Notification.Name("lol.heykiki.app.reopen")

    /// Call first thing in `main`: exits quietly when an older copy is running.
    static func exitIfAlreadyRunning() {
        guard shouldExit() else { return }
        Log.app.notice("HeyKiki is already running; exiting duplicate instance")
        ErrorLog.info("A second copy started and quit (one Island only)", category: "lifecycle")
        DistributedNotificationCenter.default().postNotificationName(
            reopenNotification, object: Bundle.main.bundleIdentifier, userInfo: nil, deliverImmediately: true)
        ErrorLog.flush()
        exit(0)
    }
}

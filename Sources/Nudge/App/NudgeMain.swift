import AppKit
import NudgeCore

@main
enum NudgeMain {
    @MainActor
    static func main() {
        // Never run two Islands: if another HeyKiki is already running, hand over and quit.
        let me = ProcessInfo.processInfo.processIdentifier
        if let bid = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).contains(where: { $0.processIdentifier != me }) {
            Log.app.notice("HeyKiki is already running; exiting duplicate instance")
            exit(0)
        }
        migrateFromLegacyIdentity()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    /// First launch as HeyKiki: copy settings and files from the pre-rename Nudge identity (once, non-destructive).
    /// Runs before AppDelegate exists, so preferences and config.json are read from the new place.
    @MainActor
    private static func migrateFromLegacyIdentity() {
        guard Bundle.main.bundleIdentifier == AppIdentity.bundleID else { return }
        let defaults = UserDefaults.standard
        let legacy = defaults.persistentDomain(forName: AppIdentity.legacyBundleID)
        if let r = LegacyMigration.run(defaults: defaults, newDomainName: AppIdentity.bundleID, legacyDomain: legacy,
                                       folders: LegacyMigration.standardFolders()) {
            Keychain.migrateLegacy()
            Log.app.notice("Legacy migration: \(r.defaultsCopied.count) settings, \(r.filesCopied) files copied")
        }
    }
}

import AppKit
import NudgeCore

@main
enum NudgeMain {
    @MainActor
    static func main() {
        // Never run two Islands: if an older HeyKiki is already running, this copy quits (SingleInstance.swift).
        SingleInstance.exitIfAlreadyRunning()
        // Local-only error log in Application Support (ErrorLog.swift): launch line, unclean-exit note, uncaught exceptions.
        ErrorLog.startSession()
        migrateFromLegacyIdentity()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        let showDock = UserDefaults.standard.object(forKey: SettingsKeys.showInDock) as? Bool ?? true
        app.setActivationPolicy(showDock ? .regular : .accessory)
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

import Foundation

/// The app's public identity. HeyKiki was called "Nudge" before launch; the legacy values are kept
/// only so `LegacyMigration` can carry a user's data over from the old identity.
public enum AppIdentity {
    public static let name = "HeyKiki"
    public static let assistantName = "Kiki"
    public static let bundleID = "lol.heykiki.app"
    public static let urlScheme = "heykiki"
    /// Folder under ~/Library/Application Support.
    public static let supportFolderName = "HeyKiki"

    public static let legacyBundleID = "com.misbah.nudge"
    public static let legacySupportFolderName = "Nudge"
}

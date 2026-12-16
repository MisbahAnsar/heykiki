import Foundation

/// The app's public identity. HeyKiki was called "Nudge" before launch; the legacy values are kept
/// only so `LegacyMigration` can carry a user's data over from the old identity.
public enum AppIdentity {
    public static let name = "HeyKiki"
    public static let bundleID = "lol.heykiki.app"
    public static let urlScheme = "heykiki"
    /// Folder under ~/Library/Application Support.
    public static let supportFolderName = "HeyKiki"

    public static let legacyBundleID = "com.misbah.nudge"
    public static let legacySupportFolderName = "Nudge"

    /// Info.plist key that `build-app.sh` adds to a local build and leaves out of a release.
    public static let developerURLsKey = "HKDeveloperURLs"

    /// Whether `heykiki://dev/…` addresses do anything. They can make requests and approve them, and any website or app can
    /// open an address, so developer mode alone isn't enough: a released copy never takes them.
    public static func takesDeveloperURLs(developerMode: Bool, info: [String: Any]?) -> Bool {
        developerMode && info?[developerURLsKey] as? Bool == true
    }

    /// File in the support folder with the key every developer link must carry. `scripts/dev.sh` makes it and adds it.
    public static let developerKeyFile = "dev-link-key"

    /// A website can open a heykiki:// address but can't read files on this Mac, so a link without the key does nothing,
    /// in a local build too. No key file means no developer links at all.
    public static func hasDeveloperKey(_ url: URL, key: String?) -> Bool {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), key.count >= 32,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        return items.contains { $0.name == "devkey" && $0.value == key }
    }
}

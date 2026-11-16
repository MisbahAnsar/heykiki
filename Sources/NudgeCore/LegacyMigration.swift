import Foundation

/// One-time, non-destructive copy of a user's data from the pre-launch "Nudge" identity
/// (`com.misbah.nudge`) to HeyKiki (`lol.heykiki.app`).
///
/// - UserDefaults: every key from the old domain that the new domain does not already have.
/// - Folders: files that do not already exist at the destination (nothing is overwritten).
/// - The old data is never modified or deleted.
/// - Guarded by `flagKey` in the new defaults, so it runs at most once.
public enum LegacyMigration {
    public static let flagKey = "MigratedFromLegacyNudge"

    /// Never copied: the old app's local code-signing keychain (a developer artefact, private key inside).
    public static let skippedNames: Set<String> = ["signing"]

    public struct Report: Equatable, Sendable {
        public var defaultsCopied: [String] = []
        public var filesCopied = 0
        public var hadLegacyData: Bool { !defaultsCopied.isEmpty || filesCopied > 0 }
    }

    /// Keys from `old` that should be written to the new domain (missing there; flag key excluded).
    public static func defaultsToCopy(old: [String: Any], new: [String: Any]) -> [String: Any] {
        old.filter { key, _ in key != flagKey && new[key] == nil }
    }

    /// Recursively copies `source` into `destination`, skipping anything that already exists there
    /// and any item named in `skipping`. Returns the number of files copied. Never touches `source`.
    @discardableResult
    public static func mergeCopy(from source: URL, to destination: URL, skipping: Set<String> = skippedNames,
                                 fileManager fm: FileManager = .default) -> Int {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            guard !fm.fileExists(atPath: destination.path) else { return 0 }
            try? fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            return (try? fm.copyItem(at: source, to: destination)) != nil ? 1 : 0
        }
        guard let items = try? fm.contentsOfDirectory(atPath: source.path) else { return 0 }
        try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var copied = 0
        for name in items where !skipping.contains(name) {
            copied += mergeCopy(from: source.appendingPathComponent(name), to: destination.appendingPathComponent(name),
                                skipping: skipping, fileManager: fm)
        }
        return copied
    }

    /// Runs the migration once. `legacyDomain` is the old app's persistent defaults (nil if none);
    /// `folders` are (old, new) folder pairs. Returns nil if it already ran.
    @discardableResult
    public static func run(defaults: UserDefaults, newDomainName: String, legacyDomain: [String: Any]?,
                           folders: [(from: URL, to: URL)], fileManager fm: FileManager = .default) -> Report? {
        guard !defaults.bool(forKey: flagKey) else { return nil }
        var report = Report()
        let current = defaults.persistentDomain(forName: newDomainName) ?? [:]
        for (k, v) in defaultsToCopy(old: legacyDomain ?? [:], new: current).sorted(by: { $0.key < $1.key }) {
            defaults.set(v, forKey: k); report.defaultsCopied.append(k)
        }
        for pair in folders { report.filesCopied += mergeCopy(from: pair.from, to: pair.to, fileManager: fm) }
        defaults.set(true, forKey: flagKey)
        return report
    }

    /// The real (old, new) folder pairs: Application Support and Caches.
    public static func standardFolders(fileManager fm: FileManager = .default) -> [(from: URL, to: URL)] {
        var out: [(from: URL, to: URL)] = []
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            out.append((support.appendingPathComponent(AppIdentity.legacySupportFolderName, isDirectory: true),
                        support.appendingPathComponent(AppIdentity.supportFolderName, isDirectory: true)))
        }
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            out.append((caches.appendingPathComponent(AppIdentity.legacyBundleID, isDirectory: true),
                        caches.appendingPathComponent(AppIdentity.bundleID, isDirectory: true)))
        }
        return out
    }
}

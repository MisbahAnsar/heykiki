import Foundation

/// Whether this launch should offer to move HeyKiki into /Applications (DMG, Downloads, Desktop).
public enum MoveOffer {
    public static func shouldOffer(bundlePath: String, destination: String = "/Applications") -> Bool {
        let path = (bundlePath as NSString).standardizingPath
        let apps = (destination as NSString).standardizingPath
        if path.hasPrefix(apps + "/") || path == apps { return false }
        let lower = path.lowercased()
        if lower.contains("/volumes/") { return true }
        if lower.contains("/downloads/") { return true }
        if lower.contains("/desktop/") { return true }
        return false
    }

    public static func destinationURL(appName: String = "HeyKiki.app", destination: String = "/Applications") -> URL {
        URL(fileURLWithPath: destination, isDirectory: true).appendingPathComponent(appName)
    }
}

/// A note or reminder Kiki saved, newest first on the Saved tab.
public struct SavedItem: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case note, reminder }
    public var id: String
    public var kind: Kind
    public var text: String
    public var createdAt: Date
    public var due: Date?

    public init(id: String, kind: Kind, text: String, createdAt: Date, due: Date? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.createdAt = createdAt; self.due = due
    }

    public var title: String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? (kind == .reminder ? "Reminder" : "Note") : t
    }
}

public enum SavedItems {
    public static func sorted(_ items: [SavedItem]) -> [SavedItem] {
        items.sorted { $0.createdAt > $1.createdAt }
    }

    public static func matching(_ items: [SavedItem], query: String) -> [SavedItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let list = sorted(items)
        if q.isEmpty { return list }
        return list.filter { $0.text.lowercased().contains(q) || $0.kind.rawValue.contains(q) }
    }
}

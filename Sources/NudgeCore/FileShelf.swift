import Foundation

/// What happened to a batch of files dropped on the notch shelf.
public struct ShelfDrop: Equatable, Sendable {
    public let added: Int
    public let alreadyThere: Int
    public let noRoom: Int

    public init(added: Int, alreadyThere: Int, noRoom: Int) {
        self.added = added
        self.alreadyThere = alreadyThere
        self.noRoom = noRoom
    }
}

/// Spoken or typed commands for the notch file shelf.
public enum ShelfRequest: Equatable, Sendable {
    case show
    case clear
    case hide

    public static func parse(_ raw: String) -> ShelfRequest? {
        let q = raw.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .joined(separator: " ")
        guard !q.isEmpty else { return nil }
        if q.range(of: #"^(hey kiki |kiki )?(please )?(clear|empty|clean|reset)( my| the)? (file )?shelf$"#, options: .regularExpression) != nil
            || q.range(of: #"^(hey kiki |kiki )?(please )?(clear|empty|remove all)( my| the)? (dropped |notch )?files$"#, options: .regularExpression) != nil {
            return .clear
        }
        if q.range(of: #"^(hey kiki |kiki )?(please )?(hide|close)( my| the)? (file )?shelf$"#, options: .regularExpression) != nil {
            return .hide
        }
        if q.range(of: #"^(hey kiki |kiki )?(please )?(show|open|view)( my| the)? (dropped |notch )?(files|file shelf|shelf)$"#, options: .regularExpression) != nil
            || q == "my shelf" || q == "my files" || q == "file shelf" {
            return .show
        }
        return nil
    }
}

/// Files kept in the notch until the user wants them. Remembers where each file is and never moves,
/// copies, or deletes the file itself. Images stay local-only (cloud vision is paused).
public struct FileShelf: Codable, Equatable, Sendable {
    public static let limit = 20

    /// Oldest first.
    public private(set) var paths: [String]

    public init(paths: [String] = []) {
        self.paths = []
        _ = add(paths)
    }

    public var count: Int { paths.count }
    public var isEmpty: Bool { paths.isEmpty }

    @discardableResult
    public mutating func add(_ dropped: [String]) -> ShelfDrop {
        var added = 0
        var known = 0
        var noRoom = 0
        for raw in dropped {
            let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else { continue }
            if paths.contains(where: { $0.caseInsensitiveCompare(path) == .orderedSame }) {
                known += 1
            } else if paths.count >= Self.limit {
                noRoom += 1
            } else {
                paths.append(path)
                added += 1
            }
        }
        return ShelfDrop(added: added, alreadyThere: known, noRoom: noRoom)
    }

    @discardableResult
    public mutating func remove(_ path: String) -> Bool {
        let before = paths.count
        paths.removeAll { $0.caseInsensitiveCompare(path) == .orderedSame }
        return paths.count < before
    }

    public mutating func clear() {
        paths.removeAll()
    }

    @discardableResult
    public mutating func forgetMissing(exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Int {
        let before = paths.count
        paths.removeAll { !exists($0) }
        return before - paths.count
    }

    /// "1 file", "3 files".
    public static func label(for count: Int) -> String {
        count == 1 ? "1 file" : "\(count) files"
    }

    /// What the shelf says after a drop.
    public static func describe(_ drop: ShelfDrop) -> String {
        if drop.noRoom > 0 && drop.added == 0 { return "Shelf is full (\(limit))" }
        if drop.noRoom > 0 { return "Kept \(drop.added), no room for \(drop.noRoom)" }
        if drop.added == 0 { return "Already here" }
        return "Kept " + label(for: drop.added)
    }

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp"]
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "swift", "ts", "tsx", "js", "jsx",
        "py", "rb", "go", "rs", "c", "cpp", "h", "csv", "log", "yml", "yaml", "xml", "html", "css", "sh",
    ]

    public static func isImagePath(_ path: String) -> Bool {
        imageExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    public static func isTextPreviewable(_ path: String) -> Bool {
        let name = URL(fileURLWithPath: path).lastPathComponent
        if FolderRules.isSecretLooking(name) { return false }
        return textExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    /// Short local-only text preview for plain text/code files (redacted; never sent to cloud).
    public static func localTextSnippet(at path: String, maxChars: Int = 140) -> String? {
        guard isTextPreviewable(path) else { return nil }
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 1024), !data.isEmpty,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let singleLine = Redactor.redact(text)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return nil }
        if singleLine.count <= maxChars { return singleLine }
        return String(singleLine.prefix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    public static func matching(_ paths: [String], query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return paths }
        return paths.filter {
            URL(fileURLWithPath: $0).lastPathComponent.lowercased().contains(q)
                || $0.lowercased().contains(q)
        }
    }
}

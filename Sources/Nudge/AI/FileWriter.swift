import Foundation

// MARK: - File writes (approval already given)

enum FileWriter {
    /// Writes atomically; if the file exists, the original is copied to `<name>.kiki-backup-<time>` first.
    @discardableResult
    static func write(_ content: String, to url: URL) throws -> URL? {
        let fm = FileManager.default
        var backup: URL?
        if fm.fileExists(atPath: url.path) {
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            let b = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).kiki-backup-\(f.string(from: Date()))")
            try fm.copyItem(at: url, to: b)
            backup = b
        }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url, options: .atomic)
        return backup
    }
}

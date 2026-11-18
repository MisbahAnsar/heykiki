import Foundation
import NudgeCore

/// Small local JSON files for Kiki's memory (focus log, clipboard memory, promises). Plain files in
/// ~/Library/Application Support/HeyKiki/pro. Nothing here is ever uploaded.
enum ProStore {
    static var folder: URL? {
        guard let base = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return nil }
        let d = base.appendingPathComponent("pro", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let url = folder?.appendingPathComponent(name), let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let url = folder?.appendingPathComponent(name) else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(value) else { return }
        try? data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func wipe(_ name: String) {
        if let url = folder?.appendingPathComponent(name) { try? FileManager.default.removeItem(at: url) }
    }
}

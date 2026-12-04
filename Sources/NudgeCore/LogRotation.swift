import Foundation

/// Pure rules for HeyKiki's local error log (`ErrorLog` in the app writes the files).
/// Files live in `~/Library/Application Support/HeyKiki/Logs`: `heykiki.log` (current), then `heykiki.1.log`,
/// `heykiki.2.log` (older). Nothing here touches the disk or the network.
public enum LogRotation {
    public static let baseName = "heykiki"
    /// Rotate once the current file would pass this size.
    public static let maxBytes = 512 * 1024
    /// Files kept in total, the current one included.
    public static let keep = 3
    /// Longest message kept per line (longer ones are cut with an ellipsis).
    public static let maxMessageLength = 600

    /// `heykiki.log` for index 0, `heykiki.<n>.log` after that.
    public static func fileName(index: Int, base: String = baseName) -> String {
        index <= 0 ? "\(base).log" : "\(base).\(index).log"
    }

    /// All file names the log may use, newest first.
    public static func fileNames(base: String = baseName, keep: Int = keep) -> [String] {
        (0..<max(1, keep)).map { fileName(index: $0, base: base) }
    }

    /// True when appending `incoming` bytes to a file of `currentSize` would pass `maxBytes`.
    /// An empty file never rotates (a single huge line is still written once).
    public static func needsRotation(currentSize: Int, incoming: Int, maxBytes: Int = maxBytes) -> Bool {
        currentSize > 0 && currentSize + incoming > maxBytes
    }

    public enum Step: Equatable, Sendable {
        case delete(String)
        case move(from: String, to: String)
    }

    /// The file operations for one rotation, in the order to run them: drop the oldest, shift the rest up by one.
    /// Missing files are simply skipped by the caller.
    public static func plan(base: String = baseName, keep: Int = keep) -> [Step] {
        let keep = max(1, keep)
        var steps: [Step] = [.delete(fileName(index: keep - 1, base: base))]
        if keep >= 2 {
            for i in stride(from: keep - 2, through: 0, by: -1) {
                steps.append(.move(from: fileName(index: i, base: base), to: fileName(index: i + 1, base: base)))
            }
        }
        return steps
    }

    /// One message on one line: newlines and tabs become spaces, control characters are dropped, runs of spaces are
    /// kept as they are, and the text is cut at `limit` characters.
    public static func sanitize(_ message: String, limit: Int = maxMessageLength) -> String {
        var out = ""
        out.reserveCapacity(min(message.count, limit + 1))
        var count = 0
        for ch in message {
            let c: Character
            if ch == "\n" || ch == "\r" || ch == "\t" || ch == "\r\n" { c = " " }
            else if ch.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .control }) { continue }
            else { c = ch }
            if count == limit { out.append("…"); break }
            out.append(c)
            count += 1
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// `2026-12-04T21:30:05.123+0530 ERROR [media] ScriptablePlayerSource.swift:120 message\n`
    public static func line(date: Date, level: String, category: String, file: String, line: Int, message: String,
                            timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        let shortFile = file.split(separator: "/").last.map(String.init) ?? file
        let cat = sanitize(category, limit: 24)
        return "\(f.string(from: date)) \(level.uppercased()) [\(cat.isEmpty ? "app" : cat)] \(shortFile):\(line) \(sanitize(message))\n"
    }

    /// "0 KB", "12 KB", "1.2 MB" for the Settings label.
    public static func sizeLabel(bytes: Int) -> String {
        if bytes < 1024 * 1024 { return "\(Int((Double(bytes) / 1024).rounded(.up))) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }
}

/// Keeps one repeating problem from filling the log: the same key is written at most `burst` times per `window`;
/// further repeats are counted and reported once with the next admitted line.
public struct LogThrottle: Sendable {
    public var burst: Int
    public var window: TimeInterval
    private var seen: [String: (start: Date, count: Int, suppressed: Int)] = [:]

    public init(burst: Int = 3, window: TimeInterval = 60) { self.burst = burst; self.window = window }

    /// nil: drop this line. Otherwise the number of identical lines dropped since the last admitted one (usually 0).
    public mutating func admit(_ key: String, now: Date) -> Int? {
        if seen.count > 200 { seen = seen.filter { now.timeIntervalSince($0.value.start) < window } }
        guard var e = seen[key], now.timeIntervalSince(e.start) < window else {
            let dropped = seen[key]?.suppressed ?? 0
            seen[key] = (now, 1, 0)
            return dropped
        }
        guard e.count < burst else { e.suppressed += 1; seen[key] = e; return nil }
        e.count += 1
        seen[key] = e
        return 0
    }
}

/// Finding macOS's own crash reports for HeyKiki (`~/Library/Logs/DiagnosticReports`). Names only: HeyKiki never
/// reads, copies or sends the reports.
public enum CrashReports {
    /// Report file names for `app` (e.g. "HeyKiki-2026-12-04-213005.ips"), optionally only those modified after `since`.
    public static func matching(_ files: [(name: String, modified: Date)], app: String, since: Date? = nil) -> [String] {
        files.filter { f in
            f.name.hasPrefix(app + "-") || f.name.hasPrefix(app + "_") || f.name.hasPrefix(app + ".")
        }
        .filter { $0.name.hasSuffix(".ips") || $0.name.hasSuffix(".crash") || $0.name.hasSuffix(".diag") }
        .filter { f in since.map { f.modified > $0 } ?? true }
        .sorted { $0.modified > $1.modified }
        .map(\.name)
    }
}

/// Unclean-exit detection: a marker file is written at launch and removed when HeyKiki quits normally.
public enum RunMarker {
    public static let fileName = "running.marker"

    /// What to log at launch given whether the previous run's marker was still there.
    public static func launchMessage(previousMarkerExisted: Bool, crashReports: [String]) -> String? {
        guard previousMarkerExisted else { return nil }
        var s = "The previous run did not quit normally (crash, force quit, logout timeout or power loss)."
        if let newest = crashReports.first { s += " macOS crash report: \(newest)" }
        return s
    }
}

/// Which copy of HeyKiki keeps running when two start at once (Login Items plus a double-click, or two builds of the
/// same app). The oldest one wins, so the Island never appears twice and two copies never both quit.
public enum SingleInstancePolicy {
    public struct Instance: Equatable, Sendable {
        public var pid: Int32
        public var launched: Date?
        public init(pid: Int32, launched: Date?) { self.pid = pid; self.launched = launched }
    }

    /// True when `me` should quit because `other` started first.
    public static func isOlder(_ other: Instance, than me: Instance) -> Bool {
        guard other.pid != me.pid else { return false }
        if let a = other.launched, let b = me.launched, abs(a.timeIntervalSince(b)) > 0.001 { return a < b }
        return other.pid < me.pid
    }

    /// True when another running copy is older than this one.
    public static func shouldExit(me: Instance, others: [Instance]) -> Bool {
        others.contains { isOlder($0, than: me) }
    }
}

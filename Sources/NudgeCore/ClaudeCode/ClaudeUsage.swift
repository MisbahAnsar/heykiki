import Foundation

/// What Claude Code has used over a stretch of time, read from its own session logs in `~/.claude/projects`.
/// Only counts are kept: no prompts, replies or file contents leave the reader.
public struct ClaudeUsageSummary: Equatable, Sendable {
    public var sessions = 0
    public var messages = 0
    public var inputTokens = 0
    public var outputTokens = 0
    /// Tokens read from or written to Claude's prompt cache.
    public var cacheTokens = 0
    public var topProject: String?

    public init() {}
    public var totalTokens: Int { inputTokens + outputTokens + cacheTokens }
    public var isEmpty: Bool { messages == 0 }

    /// "1.2M", "48k", "930".
    public static func short(_ n: Int) -> String {
        switch n {
        case 1_000_000...: return String(format: "%.1fM", Double(n) / 1_000_000)
        case 10_000...: return "\(n / 1000)k"
        case 1000...: return String(format: "%.1fk", Double(n) / 1000)
        default: return "\(n)"
        }
    }
}

public enum ClaudeUsageReader {
    /// One summary per cutoff in `since` (each counts messages at or after it). Logs not touched since the
    /// earliest cutoff are skipped without being opened. One-shot: reads every recent log from the start
    /// (the app keeps a `ClaudeUsageIndex` instead, which only reads what was appended since last time).
    public static func summarize(root: URL, since cutoffs: [Date]) -> [ClaudeUsageSummary] {
        ClaudeUsageIndex().summarize(root: root, since: cutoffs)
    }
}

/// Incremental reader of Claude Code's session logs. Remembers how far each `.jsonl` file was read and the
/// per-message counts found so far, so a refresh reads only the bytes appended since the previous one (the
/// logs are append-only). A file that shrank or was replaced is read again from the start. Files are read in
/// 4 MB chunks, never whole, so a large log does not spike memory. Only counts, times and the project folder
/// name are kept. Thread-safe (one lock), meant to be used from a background queue.
public final class ClaudeUsageIndex: @unchecked Sendable {
    struct Entry { var at: Date; var input: Int; var output: Int; var cache: Int; var project: String }
    struct FileState { var offset: UInt64 = 0; var identity: UInt64 = 0; var messages: [String: Entry] = [:] }

    private let lock = NSLock()
    private var files: [String: FileState] = [:]
    /// Bytes read by the last `summarize` call (tests and diagnostics).
    public private(set) var lastBytesRead: UInt64 = 0
    public static let chunkSize = 4 * 1024 * 1024

    public init() {}

    /// Number of log files currently remembered.
    public var trackedFiles: Int { lock.lock(); defer { lock.unlock() }; return files.count }

    public func summarize(root: URL, since cutoffs: [Date]) -> [ClaudeUsageSummary] {
        lock.lock(); defer { lock.unlock() }
        guard let earliest = cutoffs.min() else { return [] }
        lastBytesRead = 0
        var results = Array(repeating: ClaudeUsageSummary(), count: cutoffs.count)
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey]
        var seen = Set<String>()
        if let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for folder in folders {
                guard let list = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { continue }
                for file in list where file.pathExtension == "jsonl" {
                    let v = try? file.resourceValues(forKeys: Set(keys))
                    if let modified = v?.contentModificationDate, modified < earliest { continue }
                    let path = file.path
                    seen.insert(path)
                    let size = UInt64(max(0, v?.fileSize ?? 0))
                    let identity = UInt64(truncatingIfNeeded: (v?.fileResourceIdentifier as? NSObject)?.hash ?? 0)
                    var state = files[path] ?? FileState()
                    if size < state.offset || (state.identity != 0 && identity != 0 && identity != state.identity) {
                        state = FileState()   // rewritten or replaced: start over
                    }
                    state.identity = identity
                    if size > state.offset { read(file, into: &state) }
                    // Forget messages older than the earliest cutoff so memory stays bounded to about a week.
                    state.messages = state.messages.filter { $0.value.at >= earliest }
                    files[path] = state
                }
            }
        }
        files = files.filter { seen.contains($0.key) }

        var sessionSets = Array(repeating: Set<String>(), count: cutoffs.count)
        var projectCounts = Array(repeating: [String: Int](), count: cutoffs.count)
        for (path, state) in files {
            let session = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            for entry in state.messages.values {
                for (i, cutoff) in cutoffs.enumerated() where entry.at >= cutoff {
                    results[i].messages += 1
                    results[i].inputTokens += entry.input
                    results[i].outputTokens += entry.output
                    results[i].cacheTokens += entry.cache
                    sessionSets[i].insert(session)
                    if !entry.project.isEmpty { projectCounts[i][entry.project, default: 0] += 1 }
                }
            }
        }
        for i in results.indices {
            results[i].sessions = sessionSets[i].count
            // Ties resolve by name so the result never depends on dictionary order.
            results[i].topProject = projectCounts[i].max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        }
        return results
    }

    /// Reads from `state.offset` to the last complete line, in chunks.
    private func read(_ file: URL, into state: inout FileState) {
        guard let h = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? h.close() }
        do { try h.seek(toOffset: state.offset) } catch { return }
        var carry = Data()
        var done = false
        while !done {
            // Each chunk in its own pool: JSONSerialization's objects are autoreleased, and on a background queue
            // they would otherwise pile up until the whole read ends (about 1 GB for 400 MB of logs).
            autoreleasepool {
                guard let chunk = try? h.read(upToCount: Self.chunkSize), !chunk.isEmpty else { done = true; return }
                lastBytesRead += UInt64(chunk.count)
                var buffer = carry
                buffer.append(chunk)
                guard let lastNewline = buffer.lastIndex(of: UInt8(ascii: "\n")) else { carry = buffer; return }
                let complete = buffer[buffer.startIndex...lastNewline]
                for line in complete.split(separator: UInt8(ascii: "\n")) { Self.parse(line, into: &state.messages) }
                state.offset += UInt64(complete.count)
                carry = Data(buffer[buffer.index(after: lastNewline)...])
            }
        }
        // A trailing line without a newline may still be being written: it is read again next time.
    }

    private static let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let plain = ISO8601DateFormatter()

    private static func parse(_ line: Data.SubSequence, into messages: inout [String: Entry]) {
        // The log repeats a message once per content block: keep one entry per message id (the last one).
        guard line.count > 40, contains(line, "\"usage\"") else { return }
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
              o["type"] as? String == "assistant",
              let message = o["message"] as? [String: Any], let usage = message["usage"] as? [String: Any],
              let id = message["id"] as? String, let ts = o["timestamp"] as? String,
              let at = stamp.date(from: ts) ?? plain.date(from: ts) else { return }
        let cwd = o["cwd"] as? String ?? ""
        messages[id] = Entry(at: at,
                             input: usage["input_tokens"] as? Int ?? 0,
                             output: usage["output_tokens"] as? Int ?? 0,
                             cache: (usage["cache_read_input_tokens"] as? Int ?? 0) + (usage["cache_creation_input_tokens"] as? Int ?? 0),
                             project: cwd.isEmpty ? "" : URL(fileURLWithPath: cwd).lastPathComponent)
    }

    private static func contains(_ line: Data.SubSequence, _ needle: String) -> Bool {
        line.range(of: Data(needle.utf8)) != nil
    }
}

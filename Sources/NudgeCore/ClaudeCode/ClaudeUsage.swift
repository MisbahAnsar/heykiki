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
    /// earliest cutoff are skipped without being opened.
    public static func summarize(root: URL, since cutoffs: [Date]) -> [ClaudeUsageSummary] {
        guard let earliest = cutoffs.min() else { return [] }
        var results = Array(repeating: ClaudeUsageSummary(), count: cutoffs.count)
        var sessionSets = Array(repeating: Set<String>(), count: cutoffs.count)
        var projectCounts = Array(repeating: [String: Int](), count: cutoffs.count)
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()

        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return results }
        for folder in folders {
            guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for file in files where file.pathExtension == "jsonl" {
                if let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, modified < earliest { continue }
                guard let data = try? Data(contentsOf: file) else { continue }
                // The log repeats a message once per content block: keep one entry per message id.
                var perMessage: [String: (at: Date, usage: [String: Any], cwd: String)] = [:]
                for line in data.split(separator: UInt8(ascii: "\n")) {
                    guard line.count > 40, contains(line, "\"usage\"") else { continue }
                    guard let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                          o["type"] as? String == "assistant",
                          let message = o["message"] as? [String: Any], let usage = message["usage"] as? [String: Any],
                          let id = message["id"] as? String, let ts = o["timestamp"] as? String,
                          let at = stamp.date(from: ts) ?? plain.date(from: ts) else { continue }
                    perMessage[id] = (at, usage, o["cwd"] as? String ?? "")
                }
                let session = file.deletingPathExtension().lastPathComponent
                for entry in perMessage.values {
                    let project = entry.cwd.isEmpty ? "" : URL(fileURLWithPath: entry.cwd).lastPathComponent
                    for (i, cutoff) in cutoffs.enumerated() where entry.at >= cutoff {
                        results[i].messages += 1
                        results[i].inputTokens += entry.usage["input_tokens"] as? Int ?? 0
                        results[i].outputTokens += entry.usage["output_tokens"] as? Int ?? 0
                        results[i].cacheTokens += (entry.usage["cache_read_input_tokens"] as? Int ?? 0) + (entry.usage["cache_creation_input_tokens"] as? Int ?? 0)
                        sessionSets[i].insert(session)
                        if !project.isEmpty { projectCounts[i][project, default: 0] += 1 }
                    }
                }
            }
        }
        for i in results.indices {
            results[i].sessions = sessionSets[i].count
            results[i].topProject = projectCounts[i].max { $0.value < $1.value }?.key
        }
        return results
    }

    private static func contains(_ line: Data.SubSequence, _ needle: String) -> Bool {
        line.range(of: Data(needle.utf8)) != nil
    }
}

import Foundation

/// The on-device recogniser starts its transcript over after a long pause. This tells a fresh stretch apart from the
/// same sentence growing or being corrected, so earlier sentences are kept instead of vanishing.
public enum TranscriptStitcher {
    public static func startsNewStretch(previous: String, next: String) -> Bool {
        let p = previous.trimmingCharacters(in: .whitespacesAndNewlines), n = next.trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.count >= 10, !n.isEmpty else { return false }   // too short to tell: the same sentence being refined
        func first(_ s: String) -> String { s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map(String.init) ?? "" }
        if first(p) == first(n) { return n.count < p.count / 2 && !p.lowercased().hasPrefix(String(n.lowercased().prefix(8))) }
        return true
    }
}

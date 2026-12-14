import Foundation

/// The minutes typed into a custom timer box.
public enum TimerInput {
    public static let range = 1...180
    public static let rangeHint = "Timers can be 1 to 180 minutes."

    public enum Result: Equatable, Sendable { case minutes(Int), outOfRange, invalid }

    /// "25", "25m", "25 min", "1h", "1h 30m", "1:30" (hours and minutes).
    public static func parse(_ text: String) -> Result {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .invalid }
        var total: Int?
        func groups(_ pattern: String) -> [String?]? {
            guard let rx = try? NSRegularExpression(pattern: pattern),
                  let m = rx.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
            return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: t).map { String(t[$0]) } }
        }
        if let g = groups(#"^(\d{1,3}):(\d{2})$"#) {
            total = (Int(g[0] ?? "0") ?? 0) * 60 + (Int(g[1] ?? "0") ?? 0)
        } else if let g = groups(#"^(?:(\d{1,4})\s*(?:h|hr|hrs|hour|hours))?\s*(?:(\d{1,5})\s*(?:m|min|mins|minute|minutes)?)?$"#),
                  g[0] != nil || g[1] != nil {
            total = (Int(g[0] ?? "0") ?? 0) * 60 + (Int(g[1] ?? "0") ?? 0)
        }
        guard let total else { return .invalid }
        return range.contains(total) ? .minutes(total) : .outOfRange
    }
}

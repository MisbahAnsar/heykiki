import Foundation

/// A single validated local-first shortcut parsed without side effects.
public enum LocalShortcutAction: Equatable, Sendable {
    case identity(String)
    case shelf(ShelfRequest)
    case windowSnap(WindowSnapSide)
    case youtubePlay(String)
    case dailyInfo(DailyInfoQuery)
    case nearby(NearbyPlaceQuery)
}

/// Validates a single or compound local shortcut plan before anything executes.
public enum LocalShortcutPlan {
    public static func parseSingle(_ raw: String, allowShelf: Bool = true) -> LocalShortcutAction? {
        if let idLine = KikiIdentity.answer(for: raw) {
            return .identity(idLine)
        }
        if allowShelf, let shelfReq = ShelfRequest.parse(raw) {
            return .shelf(shelfReq)
        }
        if let side = WindowSnapCommand.parse(raw) {
            return .windowSnap(side)
        }
        if let ytQuery = YouTubePlay.parseDirectPlay(raw) {
            return .youtubePlay(ytQuery)
        }
        if let daily = DailyInfoQuery.parse(raw) {
            return .dailyInfo(daily)
        }
        if let nearby = NearbyPlaceQuery.parse(raw) {
            return .nearby(nearby)
        }
        return nil
    }

    /// Parses either a compound request (only when EVERY part is a valid local shortcut) or a single shortcut.
    /// Returns nil without executing anything if any part of a compound request is not a local shortcut.
    public static func parse(_ raw: String, allowShelf: Bool = true) -> [LocalShortcutAction]? {
        if let parts = CompoundCommand.split(raw) {
            var actions: [LocalShortcutAction] = []
            actions.reserveCapacity(parts.count)
            for part in parts {
                guard let one = parseSingle(part, allowShelf: allowShelf) else { return nil }
                actions.append(one)
            }
            return actions.isEmpty ? nil : actions
        }
        if let single = parseSingle(raw, allowShelf: allowShelf) {
            return [single]
        }
        return nil
    }
}

/// Splits a multi-part spoken/typed request into separate commands when clearly joined by "and then" / "and".
/// Never splits literal typing/dictation commands, single multi-target opens like "open brave and github",
/// or comparisons like "compare rust and go".
public enum CompoundCommand {
    private static let nonSplitPrefixes = ["compare ", "difference between ", "pros and cons", "between "]
    private static let literalTextVerbs = ["type ", "type:", "paste ", "paste:", "dictate ", "write ", "enter ", "insert "]

    public static func split(_ raw: String) -> [String]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard trimmed.count >= 8 else { return nil }
        if nonSplitPrefixes.contains(where: { lower.hasPrefix($0) || lower.contains($0) }) {
            return nil
        }

        // Never split literal dictated/typed text such as "type salt and pepper" or "type hello and then bye".
        let strippedLead = lower.replacingOccurrences(
            of: #"^(?:(?:hey\s+kiki|kiki|please|can\s+you|could\s+you)\s+)*"#,
            with: "",
            options: .regularExpression
        )
        if literalTextVerbs.contains(where: { strippedLead.hasPrefix($0) }) {
            return nil
        }

        let separators = [" and then ", " then ", " and "]
        for sep in separators {
            // Search the original text case-insensitively: indices from lower are not valid in trimmed
            // (lowercasing can change the string, e.g. the Turkish capital I with dot), which split words wrongly or crashed.
            if let range = trimmed.range(of: sep, options: [.caseInsensitive]) {
                let left = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard left.count >= 3, right.count >= 3 else { continue }
                // Avoid splitting "open brave and github" (right side has no verb/question starter).
                if sep == " and ", !looksStandalone(right.lowercased()) { continue }
                return [left, right]
            }
        }
        return nil
    }

    private static let starters = [
        "what", "how", "who", "when", "where", "snap", "maximize", "maximise", "center", "centre",
        "show", "open", "clear", "empty", "hide", "play", "watch", "convert", "weather", "find",
        "set ", "start ", "stop ", "pause", "mute", "unmute", "volume",
    ]

    private static func looksStandalone(_ lower: String) -> Bool {
        if DailyInfoQuery.parse(lower) != nil || WindowSnapCommand.parse(lower) != nil
            || ShelfRequest.parse(lower) != nil || YouTubePlay.parseDirectPlay(lower) != nil
            || NearbyPlaceQuery.parse(lower) != nil {
            return true
        }
        return starters.contains(where: { lower.hasPrefix($0) })
    }
}

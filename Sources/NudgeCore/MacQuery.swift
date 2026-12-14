import Foundation

/// Questions about this Mac that are answered from the Mac itself, never by guessing: the tabs open in a browser and
/// the apps that are running. Reading tabs needs the user's Automation permission for that browser.
public enum MacQuery: Equatable, Sendable {
    case openTabs(browser: String?)
    case openApps

    private static let asking = #"\b(what|which|whats|what's|list|show|tell me|name|read|how many|do i have|have i got|see|check)\b"#
    private static let commands = #"^(please |can you |could you )?(open|close|new|start|switch|go to|move|reopen|restore|bookmark|pin|mute|kill|quit)\b"#

    public static func parse(_ utterance: String) -> MacQuery? {
        let u = utterance.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !u.isEmpty, u.count <= 120, u.range(of: commands, options: .regularExpression) == nil,
              u.range(of: asking, options: .regularExpression) != nil else { return nil }
        if u.range(of: #"\btabs?\b"#, options: .regularExpression) != nil,
           u.range(of: #"\b(open|opened|have|got|my|all|current|right now)\b"#, options: .regularExpression) != nil {
            return .openTabs(browser: browser(in: u))
        }
        if u.range(of: #"\b(apps|applications|programs|app|application)\b"#, options: .regularExpression) != nil,
           u.range(of: #"\b(open|opened|running|have|got|launched|active)\b"#, options: .regularExpression) != nil,
           u.range(of: #"\b(should|best|recommend|good|install|download|which app (do|should|can))\b"#, options: .regularExpression) == nil {
            return .openApps
        }
        return nil
    }

    /// Browser names as they appear in requests, mapped to the app's name.
    public static let browserNames: [(said: String, app: String)] = [
        ("brave", "Brave Browser"), ("chrome", "Google Chrome"), ("safari", "Safari"), ("arc", "Arc"),
        ("edge", "Microsoft Edge"), ("vivaldi", "Vivaldi"), ("opera", "Opera"), ("chromium", "Chromium"), ("firefox", "Firefox"),
    ]

    static func browser(in u: String) -> String? {
        browserNames.first { u.range(of: "\\b\($0.said)\\b", options: .regularExpression) != nil }?.app
    }

    /// "You have 3 tabs open in Chrome:" and one line per tab, grouped by window when there are several.
    public static func tabsAnswer(browser: String, windows: [[String]]) -> String {
        let all = windows.flatMap { $0 }
        let name = browser.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: " Browser", with: "")
        guard !all.isEmpty else { return "\(name) has no tabs open right now." }
        let count = all.count == 1 ? "1 tab" : "\(all.count) tabs"
        var lines = ["You have \(count) open in \(name)" + (windows.filter { !$0.isEmpty }.count > 1 ? ", in \(windows.filter { !$0.isEmpty }.count) windows:" : ":")]
        let shown = all.prefix(30)
        for t in shown { lines.append("- " + clean(t)) }
        if all.count > shown.count { lines.append("- and \(all.count - shown.count) more") }
        return lines.joined(separator: "\n")
    }

    public static func tabsSpoken(browser: String, count: Int) -> String {
        let name = browser.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: " Browser", with: "")
        return count == 0 ? "\(name) has no tabs open." : "You have \(count) \(count == 1 ? "tab" : "tabs") open in \(name). They're on screen."
    }

    public static func appsAnswer(_ names: [String]) -> String {
        guard !names.isEmpty else { return "No other apps are open right now." }
        let count = names.count == 1 ? "1 app" : "\(names.count) apps"
        return (["You have \(count) open:"] + names.map { "- " + $0 }).joined(separator: "\n")
    }

    public static func appsSpoken(_ names: [String]) -> String {
        switch names.count {
        case 0: return "No other apps are open."
        case 1...4: return "You have " + ListFormatter.localizedString(byJoining: names) + " open."
        default: return "You have \(names.count) apps open, including " + ListFormatter.localizedString(byJoining: Array(names.prefix(3))) + "."
        }
    }

    private static func clean(_ title: String) -> String {
        let t = title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled" : String(t.prefix(120))
    }
}

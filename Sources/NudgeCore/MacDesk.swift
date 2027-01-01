import Foundation

/// Everyday Mac actions the Windows Kiki already answers locally: folders, lock, screenshot, appearance, and where Kiki sits.
public enum MacDesk {
    public enum Action: Equatable, Sendable {
        case openFolder(String)
        case findFile(String)
        case lock
        case screenshot
        case appearance(dark: Bool)
        case showKiki(onMonitor: Bool)
    }

    public static func parse(_ raw: String) -> Action? {
        var t = raw.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
        var stripped = true
        while stripped {
            stripped = false
            for lead in ["hey kiki", "kiki", "please", "can you", "could you", "would you"] {
                if t == lead { t = ""; stripped = true; break }
                if t.hasPrefix(lead + " ") || t.hasPrefix(lead + ",") {
                    t = String(t.dropFirst(lead.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
                    stripped = true
                    break
                }
            }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }

        if t.range(of: #"^(?:open|show)(?: me)?(?: my)? (?:the )?(downloads|documents|desktop)(?: folder)?$"#, options: .regularExpression) != nil {
            let name = t.contains("download") ? "Downloads" : t.contains("document") ? "Documents" : "Desktop"
            return .openFolder(name)
        }
        if let name = findName(t) { return .findFile(name) }
        if t.range(of: #"^(?:lock(?: my| the)? (?:mac|screen|computer)|lock it)$"#, options: .regularExpression) != nil {
            return .lock
        }
        if t.range(of: #"^(?:take a |take |capture (?:a |the )?)?screenshot$|^capture the screen$"#, options: .regularExpression) != nil {
            return .screenshot
        }
        if t.range(of: #"^(?:turn on |enable |switch to |use )?dark mode$"#, options: .regularExpression) != nil {
            return .appearance(dark: true)
        }
        if t.range(of: #"^(?:turn off dark mode|turn on |enable |switch to |use )?(?:light mode|light appearance)$"#, options: .regularExpression) != nil
            || t == "turn off dark mode" {
            return .appearance(dark: false)
        }
        if t.range(of: #"^(?:show|put|move) kiki on (?:the |my )?(?:monitor|external(?: monitor| display)?|other screen)$"#, options: .regularExpression) != nil {
            return .showKiki(onMonitor: true)
        }
        if t.range(of: #"^(?:show|put|move) kiki on (?:this |the |my )?(?:mac|laptop|built[- ]in(?: display| screen)?)$"#, options: .regularExpression) != nil {
            return .showKiki(onMonitor: false)
        }
        return nil
    }

    /// "find my resume" / "find resume in files". Ordinary questions stay with the model.
    private static func findName(_ text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"^(?:find|search for|look for) (?:my |the )?(.+?)(?: in (?:my )?files| on (?:my |this )?mac)?$"#),
              let match = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let name = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        let blocked = ["file", "files", "folder", "it", "this", "that", "them"]
        guard name.count >= 2, name.count <= 60, !blocked.contains(name), !name.contains("?") else { return nil }
        if name.range(of: #"\b(weather|news|near me|online)\b"#, options: .regularExpression) != nil { return nil }
        return name
    }
}

import Foundation

/// The address of a spoken web search. Google unless the user named YouTube.
public enum WebSearch {
    public static func url(_ query: String, site: String? = nil) -> URL? {
        // ASCII only: "&", "+", "#" and non-Latin scripts must all be escaped inside a query value.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let q = query.addingPercentEncoding(withAllowedCharacters: allowed), !q.isEmpty else { return nil }
        let base = site == "youtube" ? "https://www.youtube.com/results?search_query=" : "https://www.google.com/search?q="
        return URL(string: base + q)
    }
}

/// "Open a new tab and search for …", "google …", "open GitHub in a new tab".
/// Everything here opens a link or an empty tab: nothing is typed into another app, so nothing needs approval.
/// The sentence has to start with the command, so "whenever…" rules and questions are left alone.
public enum BrowserCommandParser {
    // Names that are also ordinary words only count as "the <name>" when "browser" follows ("living on the edge").
    private static let plainNames = "brave|google chrome|chrome|chromium|safari|firefox|microsoft edge|vivaldi"
    private static let wordNames = "arc|edge|opera gx|opera|dia|zen|orion|comet"
    private static let browser = "((?:\\b(?:\(plainNames)|\(wordNames))))(?: browser)?"
    private static let namedIn = "(?:(?:the |my )?(\(plainNames))(?: browser)?|(\(wordNames))(?: browser)?|(?:the |my )(\(wordNames)) browser)"
    private static let anyBrowser = "(?:my |the |a )?(?:default |web )?browser"
    private static let tab = "(?:browser )?(?:tab|tap)"   // "tap" is how "tab" is often heard
    private static let joiner = "(?:\\s*,)?\\s*(?:(?:and then|and|then|to)\\s+)?"

    /// Matches `pattern`; returns the capture groups and the text with the match taken out.
    private static func take(_ pattern: String, from text: String) -> (groups: [String], rest: String)? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let whole = Range(m.range, in: text) else { return nil }
        let groups = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        var rest = text
        rest.removeSubrange(whole)
        return (groups, rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,")))
    }

    private static func clean(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.,;:!?")) }

    public static func parse(_ utterance: String) -> [RuleAction]? {
        var t = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        while let m = take("^(?:hey,? kiki|kiki|okay|ok|please|can you|could you|would you|will you|i want you to|i need you to|just|now)\\b[,:]?\\s+", from: t) { t = m.rest }
        while let m = take("[,]?\\s+(?:please|for me)$", from: t) { t = m.rest }
        // "give me a fresh Brave tab", "I need a new tab in Brave", "Brave, new tab": all "open a new tab".
        t = t.replacingOccurrences(of: "^(?:i (?:need|want|would like)(?: to)?|i'd like(?: to)?|let's|lets)\\s+(?=(?:open|get|have|create|make|start|launch|a|an|one|another|new|fresh)\\b)", with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "\\b(?:fresh|blank|empty|another new)(?= (?:\\w+ )?(?:browser )?tab\\b)", with: "new", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "^(?:get|have) (?=(?:a|an|one|another) )", with: "open ", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "\\bnew (\(plainNames)) (?:browser )?tab\\b", with: "new tab in $1", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "^(\(plainNames))(?: browser)?[,:]? (?:a )?new tab$", with: "open a new tab in $1", options: [.regularExpression, .caseInsensitive])
        // "take me to GitHub", "pull up YouTube": a website you named.
        if let m = take("^(?:take me to|pull up|bring up|head (?:over )?to)(?: the| my)? (.+?)(?: in (?:the |my )?(\(plainNames))(?: browser)?)?$", from: t) {
            let name = clean(m.groups[1])
            if SiteDirectory.resolve(name) != nil { return [.openSite(name, browser: m.groups[2].isEmpty ? nil : ActionClauseParser.appName(m.groups[2]))] }
        }
        if take("\\b(?:whenever|every time|each time|from now on)\\b", from: t) != nil { return nil }

        var app: String?
        var newTab = false
        var site: String?   // "youtube" or "google" when the search has a named home
        var inAnyBrowser = false
        func use(_ name: String) { app = ActionClauseParser.appName(name) }

        // "open my browser and …"
        if let m = take("^(?:open|launch|start|switch to|go to)(?: up)? \(anyBrowser)(?=\\s|,)\(joiner)", from: t) { inAnyBrowser = true; t = m.rest }
        // "open Brave and …"
        if let m = take("^(?:open|launch|start|switch to|go to)(?: up)?(?: the)? \(browser)(?=\\s|,)\(joiner)", from: t) { use(m.groups[1]); t = m.rest }
        // "… in a new tab" / "… in Brave", in either order
        while true {
            if let m = take("\\s+(?:in|on) (?:a|another|the) (?:new )?\(tab)$", from: t) { newTab = true; t = m.rest }
            else if let m = take("\\s+(?:in|on|using) \(namedIn)$", from: t) { use(m.groups.dropFirst().first { !$0.isEmpty } ?? ""); t = m.rest }
            else if let m = take("\\s+(?:in|on|using) (?:my |the )(?:default |web )?browser$", from: t) { inAnyBrowser = true; t = m.rest }
            else { break }
        }
        // "in a new tab, …"
        if let m = take("^(?:in|on) (?:a|another) (?:new )?\(tab)\(joiner)", from: t) { newTab = true; t = m.rest }
        // "search in a new tab for …"
        if let m = take("\\s+(?:in|on) (?:a|another) new \(tab)(?=\\s+for\\b)", from: t) { newTab = true; t = m.rest }
        // "open a new tab (in Brave) and …"
        if let m = take("^(?:(?:open|create|make|start|launch|add|give me|get me)(?: up)? )?(?:(?:a |one |the )?new |another (?:new )?|a )\(tab)(?: (?:in|on) (?:the |my )?\(browser))?(?=$|\\s|,)\(joiner)", from: t) {
            newTab = true; t = m.rest
            if !m.groups[1].isEmpty { use(m.groups[1]) }
        }
        // "open YouTube and search …"
        if let m = take("^(?:open|go to|launch|visit)(?: up)? (youtube|google)\(joiner)(?=search|look)", from: t) { site = m.groups[1].lowercased(); t = m.rest }

        // "open a new tab and type cats (and search)"
        if newTab, let m = take("^type(?: in)? (.+?)(?:\\s*,)?(?:\\s+(?:and )?(?:search(?: for)?(?: it)?|press enter|hit enter|enter))?$", from: t) { t = "google " + m.groups[1] }
        // search
        var verb = "", query = ""
        if let m = take("^(?:search|check) (youtube|google|the web|the internet|online|web) for (.+)$", from: t) {
            verb = "search"; site = m.groups[1].lowercased(); query = m.groups[2]
        } else if let m = take("^(search|google|look up|look for|find)(?: me)?(?: (?:for|up|about))? (.+)$", from: t) {
            verb = m.groups[1].lowercased(); query = m.groups[2]
            if let w = take("\\s+(?:on|in) (youtube|google|the web|the internet)$|\\s+online$", from: query) { site = w.groups[1].isEmpty ? "online" : w.groups[1].lowercased(); query = w.rest }
        }
        if !verb.isEmpty {
            query = clean(query)
            let q = query.lowercased()
            guard !q.isEmpty, q.count <= 300, !["it", "that", "this", "them", "these", "those"].contains(q) else { return nil }
            let inBrowser = newTab || inAnyBrowser || app != nil || site != nil
            if verb == "google", !inBrowser {
                // "google docs" is the name of a thing, and "google is down" is a remark.
                if SiteDirectory.resolve("google " + q) != nil || ["chrome", "slides", "translate", "photos", "keep"].contains(q) { return nil }
                if ["is ", "was ", "has "].contains(where: q.hasPrefix) { return nil }
            } else if verb != "google", !inBrowser {
                return nil   // a bare "search for …" could mean files or the clipboard
            }
            return [.webSearch(query, site: site == "youtube" ? "youtube" : nil, browser: app)]
        }

        guard newTab else { return nil }   // "open my browser" alone stays an ordinary "open app"
        if t.isEmpty || t.lowercased() == "search" { return [.newTab(site: site, browser: app)] }
        // "open a new tab and go to GitHub", "open GitHub in a new tab"
        if let m = take("^(?:open|go to|visit|load|show|pull up|with)(?: up)? (.+)$", from: t) {
            let name = clean(m.groups[1])
            if SiteDirectory.resolve(name, guess: true) != nil { return [.newTab(site: name, browser: app)] }
        }
        return nil
    }
}

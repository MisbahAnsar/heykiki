import Foundation

/// One-off spoken commands that drive other apps: "open Spotify and play Blinding Lights",
/// "open Grok and type hello and send it", "ask ChatGPT what's the weather", "send", "search cats in Brave".
/// Parsed into the same safe action vocabulary as rules; typing and sending always ask first (unless "Always allow").
public enum AppCommandParser {
    private static func rx(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, in text: String) -> String? {
        guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound, let r = Range(m.range(at: i), in: text) else { return nil }
        return String(text[r])
    }
    private static func clean(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.,;:!?")) }

    static let chatApps = ["grok", "chatgpt", "chat gpt", "claude", "gemini", "perplexity", "copilot", "deepseek"]
    static let browsers = ["brave", "brave browser", "chrome", "google chrome", "safari", "firefox", "arc", "edge", "microsoft edge"]
    static let knownApps: Set<String> = Set(chatApps + browsers + ["notes", "messages", "mail", "slack", "discord", "whatsapp", "telegram", "textedit", "pages", "word",
        "notion", "obsidian", "terminal", "xcode", "vs code", "vscode", "cursor", "spotify", "teams", "zoom", "reminders", "calendar", "x", "twitter", "linkedin"])
    private static let genericMusic: Set<String> = ["music", "some music", "the music", "a song", "song", "songs", "something", "some songs", "it", "spotify", "playback", "anything",
                                                    "my music", "some tunes", "tunes", "music on spotify", "the song", "a track", "something good", "some good music"]

    /// "…, and send it" at the end of a request.
    static func splitSend(_ text: String) -> (text: String, send: Bool) {
        let p = "^(.*?)[,.]?\\s+(?:and|then|and then)\\s+(?:send(?: it| that| the message)?|submit(?: it)?|press (?:enter|return)|hit (?:enter|return|send)|post it)$"
        if let m = rx(p, in: text), let body = group(m, 1, in: text), !clean(body).isEmpty { return (clean(body), true) }
        return (clean(text), false)
    }

    /// "a, b and c" / "a and b then c" → ["a", "b", "c"]
    static func splitList(_ text: String) -> [String] {
        var t = text
        for sep in [", and ", " and also ", " and then ", " and ", " also ", " then ", ", ", " plus ", " along with "] { t = t.replacingOccurrences(of: sep, with: "|", options: .caseInsensitive) }
        return t.split(separator: "|").map { clean(String($0)) }.filter { !$0.isEmpty }.map { s in
            var x = s; for lead in ["the ", "my "] where x.lowercased().hasPrefix(lead) { x = String(x.dropFirst(lead.count)) }
            for tail in [" app", " apps"] where x.lowercased().hasSuffix(tail) { x = String(x.dropLast(tail.count)) }
            return x
        }
    }

    private static func musicTarget(_ s: String) -> (query: String, app: String?) {
        var q = clean(s); var app: String? = nil
        if let m = rx("^(.+?)\\s+(?:on|in|using|with|through)\\s+(spotify|apple music|the music app|music)$", in: q), let body = group(m, 1, in: q), let a = group(m, 2, in: q) {
            q = clean(body); app = a.lowercased().contains("spotify") ? "Spotify" : "Music"
        }
        for lead in ["the song ", "the track ", "the album ", "some ", "me "] where q.lowercased().hasPrefix(lead) { q = String(q.dropFirst(lead.count)) }
        return (q, app)
    }

    public static func parse(_ utterance: String) -> [RuleAction]? {
        let t = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        let u = t.lowercased()

        // open <website> in <browser>: switches to the tab if it's already open
        if let m = rx("^(?:please )?(?:open|go to|launch|show|pull up|bring up|switch to)(?: up)?(?: the)? (.+?)(?: (?:website|site|tab|page))?\\s+(?:on|in|using|with|via)\\s+(?:the )?(brave|chrome|google chrome|safari|firefox|arc|edge|microsoft edge)(?: browser)?$", in: t),
           let site = group(m, 1, in: t), let b = group(m, 2, in: t), SiteDirectory.resolve(site, guess: true) != nil {
            return [.openSite(clean(site), browser: ActionClauseParser.appName(clean(b)))]
        }
        // send alone: presses Return in the app you're using
        if rx("^(?:please )?(?:send|send it|send that|send the message|submit|submit it|press (?:enter|return)|hit (?:enter|return|send)|press send|hit send)$", in: u) != nil { return [.pressKey("return")] }

        // open several things at once: "open Spotify and Brave", "open Discord, Notes and Safari"
        if let m = rx("^(?:please )?(?:open|launch|start)(?: up)?\\s+(.+)$", in: t), let list = group(m, 1, in: t) {
            let items = splitList(list)
            let verbs = ["play", "type", "write", "ask", "search", "send", "set", "tell", "say", "put", "enter", "message", "go", "then", "remind", "start", "make", "create", "show", "turn", "volume", "timer"]
            if items.count >= 2, items.count <= 8,
               items.allSatisfy({ item in
                   let w = item.lowercased().split(separator: " ").map(String.init)
                   return !w.isEmpty && w.count <= 3 && !verbs.contains(w[0]) && !item.lowercased().contains(" on ") && !item.lowercased().contains(" in ")
               }) {
                return items.map { item -> RuleAction in
                    if let url = ActionClauseParser.urlFrom(item) { return .openURL(url) }
                    return .openApp(ActionClauseParser.appName(item))
                }
            }
        }
        // open <app> and play <song>
        if let m = rx("^(?:open|launch|start)(?: up)?(?: the)? (.+?)(?: app)?\\s*(?:,| and then| and| then)\\s+(?:play|put on|start playing|listen to)\\s+(.+)$", in: t),
           let app = group(m, 1, in: t), let rest = group(m, 2, in: t) {
            let name = ActionClauseParser.appName(clean(app))
            let (q, explicit) = musicTarget(rest)
            if genericMusic.contains(q.lowercased()) { return [.openApp(name), .media(.play)] }
            return [.openApp(name), .playMusic(q, app: explicit ?? (name.lowercased().contains("spotify") ? "Spotify" : (name == "Music" ? "Music" : nil)))]
        }
        // play <song> [on spotify]
        if let m = rx("^(?:please )?(?:play|put on|start playing|listen to)\\s+(.+)$", in: t), let rest = group(m, 1, in: t) {
            let (q, app) = musicTarget(rest)
            if !genericMusic.contains(q.lowercased()), !q.isEmpty, q.count <= 120 { return [.playMusic(q, app: app)] }
            return nil
        }
        // open <app> and type/write/ask … [and send]
        if let m = rx("^(?:open|launch|start)(?: up)?(?: the)? (.+?)(?: app)?\\s*(?:,| and then| and| then)\\s+(type|write|enter|put|ask|say|message|search for|search|tell it|chat)\\s+(.+)$", in: t),
           let app = group(m, 1, in: t), let verb = group(m, 2, in: t)?.lowercased(), let rest = group(m, 3, in: t) {
            let name = ActionClauseParser.appName(clean(app))
            let (body, send) = splitSend(rest)
            guard !body.isEmpty, body.count <= 600 else { return nil }
            if verb.hasPrefix("search") {
                return browsers.contains(clean(app).lowercased()) ? [.openApp(name), .pressKey("cmd+l"), .typeText(body), .pressKey("return")] : [.openApp(name), .typeText(body)] + (send ? [.pressKey("return")] : [])
            }
            let autoSend = send || verb == "ask"
            return [.openApp(name), .typeText(body)] + (autoSend ? [.pressKey("return")] : [])
        }
        // ask Grok <question>
        if let m = rx("^(?:please )?(?:ask|tell) (grok|chat ?gpt|claude|gemini|perplexity|copilot|deepseek)(?: to)?[,:]? (.+)$", in: t), let app = group(m, 1, in: t), let q = group(m, 2, in: t) {
            let body = clean(q)
            guard !body.isEmpty else { return nil }
            return [.openApp(ActionClauseParser.appName(app)), .typeText(body), .pressKey("return")]
        }
        // search <x> in <browser>
        if let m = rx("^(?:search|google|look up)(?: for)? (.+?) (?:in|on|using) (brave|chrome|google chrome|safari|firefox|arc|edge)(?: browser)?$", in: t), let q = group(m, 1, in: t), let b = group(m, 2, in: t) {
            return [.openApp(ActionClauseParser.appName(b)), .pressKey("cmd+l"), .typeText(clean(q)), .pressKey("return")]
        }
        // type <x> in <known app> [and send]
        if let m = rx("^(?:type|write|enter)\\s+(.+?)\\s+(?:in|into|on)\\s+(?:the )?(.+?)(?: app)?$", in: t), let body = group(m, 1, in: t), let app = group(m, 2, in: t),
           knownApps.contains(clean(app).lowercased()) {
            let (text, send) = splitSend(body)
            return [.openApp(ActionClauseParser.appName(clean(app))), .typeText(text)] + (send ? [.pressKey("return")] : [])
        }
        return nil
    }

    /// Does this plan press Return (send/submit/search)? Those ask first.
    public static func needsApproval(_ actions: [RuleAction]) -> Bool {
        actions.contains { if case .pressKey = $0 { return true }; return false }
    }
}

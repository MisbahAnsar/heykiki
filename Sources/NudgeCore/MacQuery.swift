import Foundation

/// Questions about this Mac that are answered from the Mac itself, never by guessing: the tab or app in front, the tabs
/// open in a browser and the apps that are running. Reading tabs needs the user's Automation permission for that browser.
public enum MacQuery: Equatable, Sendable {
    /// All of them: only when all of them are asked for.
    case openTabs(browser: String?)
    case openApps
    /// The one tab you're looking at, or the app when it isn't a browser: "what tab am I on", "what's on my screen".
    case activeTab(browser: String?)
    /// "What app am I in?"
    case frontApp
    /// "What was I watching?"
    case watching(browser: String?)

    private static let asking = #"\b(what|which|whats|what's|list|show|tell me|name|read|how many|do i have|have i got|see|check)\b"#
    private static let commands = #"^(please |can you |could you )?(open|close|new|start|switch|go to|move|reopen|restore|bookmark|pin|mute|kill|quit)\b"#

    /// - Parameter seesScreen: screen questions get a picture, so "what's on my screen" isn't answered with a tab's title.
    public static func parse(_ utterance: String, seesScreen: Bool = ScreenVision.isEnabled) -> MacQuery? {
        let u = utterance.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !u.isEmpty, u.count <= 120, !has(u, commands), has(u, asking) else { return nil }
        if let one = inFront(u, seesScreen: seesScreen) { return one }
        // "Tabs", or every single "tab". One tab is the one in front (above).
        if has(u, #"\btabs\b"#) && has(u, #"\b(open|opened|have|got|my|all|current|right now|list|how many)\b"#)
            || has(u, #"\b(all|every|each|how many)\b.*\btab\b"#) {
            return .openTabs(browser: browser(in: u))
        }
        if has(u, #"\b(apps|applications|programs|app|application)\b"#), has(u, #"\b(open|opened|running|have|got|launched|active)\b"#),
           !has(u, #"\b(should|best|recommend|good|install|download|which app (do|should|can))\b"#) {
            return .openApps
        }
        return nil
    }

    private static func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// Questions about the one thing in front. The whole sentence has to be one: "what's this page about" asks for more
    /// than its title, and goes to Kiki.
    private static func inFront(_ utterance: String, seesScreen: Bool) -> MacQuery? {
        let q = utterance
            .replacingOccurrences(of: #"^((please|just|so|and|then|can you|could you|do you know|tell me|say|check|see) )+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"( (right now|rn|now|currently|at the moment|atm|please|kiki|again|exactly))+$"#, with: "", options: .regularExpression)
        let what = "^(what|which|whats|what's)( is)? "
        let named = "(browser|chrome|brave|safari|arc|edge|vivaldi|opera|chromium|web)"
        let page = "(\(named) )?(tab|page|webpage|site|website)"
        let inBrowser = "( (in|on) (my |the )?(google )?\(named))?"
        let current = "(current|active|front|frontmost|open|selected)"
        if has(q, "\(what)(\(page)|tabs)\(inBrowser) (am i|i'm|im|i am|are we|is my screen|is the screen)( currently)?( on| in| at| looking at| viewing| reading| using)?\(inBrowser)$")
            || has(q, "\(what)\(page)\(inBrowser) (is (this|that|it|open|active|selected|in front|on my screen)|do i have open|have i got open)\(inBrowser)$")
            || has(q, "\(what)(this|that) \(page)( called)?$") || has(q, "^((what|which|whats|what's|name|read)( is)? )?(my|the) \(current) \(page)\(inBrowser)$") {
            return .activeTab(browser: browser(in: q))
        }
        if has(q, "\(what)(app|application|program|window) (am i|i'm|im|i am|is (this|that|open|active|in front|on my screen))( in| on| using)?$")
            || has(q, "\(what)((my|the) \(current) (app|application|program|window)|(this|that) (app|application|program|window)( called)?)$") {
            return .frontApp
        }
        if has(q, #"^(what|whats|what's|which)( is| was)?( (video|movie|film|show|series|episode|stream|youtube video|clip))? ?(am|was|were|is|did) (i|we) (just |last |currently )*(watch|watching)( just)?( (in|on) (my |the )?\w+)?( before| earlier)?$"#)
            || has(q, #"^(what|whats|what's|which)( is)? (the )?(youtube )?(video|movie|film|show|episode|stream) (is )?(this|that|playing|open)( (in|on) (my |the )?\w+)?$"#) {
            return .watching(browser: browser(in: q))
        }
        if !seesScreen, has(q, #"^(what|whats|what's)( is|'s)? (open |showing |up )?on (my|the) screen$"#)
            || has(q, #"^what (am i|are we) (looking at|seeing|on)$"#) || has(q, #"^what (do|can) you see( on (my|the) screen)?$"#) {
            return .activeTab(browser: nil)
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

    // MARK: The one in front

    /// A browser tab: what it is called and where it points.
    public struct Page: Equatable, Sendable {
        public var title: String
        public var url: String
        public init(title: String, url: String) { self.title = title; self.url = url }

        /// What `MacInspector`'s script returns: the address on the first line, the title on the next.
        public init?(scriptOutput: String) {
            let lines = scriptOutput.components(separatedBy: .newlines)
            guard lines.count >= 2 else { return nil }
            self.init(title: lines.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces), url: lines[0].trimmingCharacters(in: .whitespaces))
        }

        /// "youtube.com"; nothing for a browser's own pages, such as a new tab.
        var host: String {
            let h = url.lowercased().hasPrefix("http") ? URL(string: url)?.host?.lowercased() ?? "" : ""
            return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        }
    }

    /// The address and the title of the tab showing in the front window. Safari calls it the current tab, the others the
    /// active tab. Nothing comes back when no window is open.
    public static func activeTabScript(bundle: String, titleKey: String) -> String {
        """
        tell application id "\(bundle)"
            if (count of windows) is 0 then return ""
            set t to \(bundle == "com.apple.Safari" ? "current tab" : "active tab") of front window
            set u to URL of t
            if u is missing value then set u to ""
            return u & linefeed & (\(titleKey) of t)
        end tell
        """
    }

    /// The same two lines for every open tab.
    public static func allPagesScript(bundle: String, titleKey: String) -> String {
        """
        tell application id "\(bundle)"
            set out to ""
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u is missing value then set u to ""
                    set out to out & "@@TAB@@" & u & linefeed & (\(titleKey) of t) & linefeed
                end repeat
            end repeat
            return out
        end tell
        """
    }

    public static func pages(scriptOutput: String) -> [Page] {
        scriptOutput.components(separatedBy: "@@TAB@@").compactMap(Page.init(scriptOutput:))
    }

    /// "You're on Inbox (98) - iCloud Mail." One line, however long the title is.
    public static func activeTabAnswer(_ page: Page?, browser: String) -> String {
        guard let page else { return "\(short(browser)) has no tab open right now." }
        if ["", "new tab", "start page", "untitled", "about:blank"].contains(page.title.lowercased()) {
            return page.host.isEmpty ? "You're on a new tab in \(short(browser))." : "You're on \(page.host)."
        }
        return sentence("You're on \(oneLine(page.title))")
    }

    public static func frontAppAnswer(_ app: String?) -> String {
        app.map { "You're in \(short($0))." } ?? "I can't tell which app is in front right now."
    }

    /// Sites where an open page is a video, and what its address looks like.
    private static let videoSites: [(host: String, path: String, name: String)] = [
        ("youtube.com", "^/(watch|shorts/|live/)", "YouTube"), ("youtu.be", "^/.", "YouTube"), ("netflix.com", "^/watch", "Netflix"),
        ("primevideo.com", "/detail/", "Prime Video"), ("disneyplus.com", "/(play|video)/", "Disney+"), ("hotstar.com", "/watch", "Hotstar"),
        ("twitch.tv", "^/(?!directory|settings|subscriptions|$).", "Twitch"), ("vimeo.com", "^/(channels/[^/]+/)?[0-9]+", "Vimeo"), ("hulu.com", "^/watch", "Hulu"),
        ("max.com", "/watch", "Max"), ("hbomax.com", "/watch", "HBO Max"), ("crunchyroll.com", "/watch/", "Crunchyroll"),
        ("dailymotion.com", "^/video/", "Dailymotion"), ("tv.apple.com", "/(movie|episode|clip)/", "Apple TV"), ("ted.com", "^/talks/", "TED"),
    ]

    /// The video a tab is playing or about to play, and where; nil when it isn't one.
    static func video(_ page: Page) -> (title: String, site: String)? {
        guard let path = URL(string: page.url)?.path,
              let site = videoSites.first(where: { (page.host == $0.host || page.host.hasSuffix("." + $0.host)) && has(path, $0.path) }) else { return nil }
        // "(3) Lofi beats - YouTube" is "Lofi beats".
        let name = NSRegularExpression.escapedPattern(for: site.name)
        let title = oneLine(page.title)
            .replacingOccurrences(of: "( - |^)\(name)$|^\(name): |^Watch ", with: "", options: [.regularExpression, .caseInsensitive])
        return (title, site.name)
    }

    /// From the tab in front and the other open ones. macOS doesn't say which tab is playing, so it never claims to know.
    public static func watchingAnswer(front: Page?, others: [Page], browser: String) -> String {
        if let v = front.flatMap(video) { return sentence("You're watching \(v.title.isEmpty ? "a video" : v.title) on \(v.site)") }
        var seen = Set<String>()
        let open = others.compactMap(video).filter { seen.insert($0.title + $0.site).inserted }
        if open.count == 1 { return sentence("You have \(open[0].title.isEmpty ? "a video" : open[0].title) open on \(open[0].site)") }
        guard !open.isEmpty else { return "I don't see a video open in \(short(browser)). I can only see tabs that are open now, not your history." }
        let names = open.prefix(3).map { $0.title.isEmpty ? "one on \($0.site)" : $0.title }
        let rest = open.count - names.count
        return sentence("You have \(open.count) videos open: " + ListFormatter.localizedString(byJoining: names + (rest > 0 ? ["\(rest) more"] : [])))
    }

    /// A title the way it is said: one line, without the count of unread things in front, its parts joined with " - ", cut at a word.
    static func oneLine(_ title: String) -> String {
        let t = clean(title).replacingOccurrences(of: #"^\([0-9]+\+?\) "#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+[|·•—–]\s+"#, with: " - ", options: .regularExpression)
        guard t.count > 90 else { return t }
        return String(t.prefix(90)).split(separator: " ").dropLast().joined(separator: " ") + "…"
    }

    private static func sentence(_ s: String) -> String { s.last.map { ".?!…".contains($0) } ?? true ? s : s + "." }

    private static func short(_ app: String) -> String {
        app.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: " Browser", with: "")
    }

    private static func clean(_ title: String) -> String {
        let t = title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled" : String(t.prefix(120))
    }
}

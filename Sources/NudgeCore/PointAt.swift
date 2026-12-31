import CoreGraphics
import Foundation

/// "Where's the export button?", "what do I click to share?", "what does this button do?": Kiki finds the control in the
/// front window through Accessibility and rings it on screen. Nothing about the screen is sent anywhere.
public struct PointRequest: Equatable, Sendable {
    /// What to look for, in the user's words. nil: the control under the mouse pointer ("what does this button do").
    public var target: String?
    /// The kind of control they named ("button", "menu"), when they named one.
    public var role: PointRole?
    /// They asked what it does, not only where it is.
    public var explain: Bool
    /// The app they named ("in Notes, …", "… in Grok Build"); nil means the app in front.
    public var app: PointApp?

    public init(target: String?, role: PointRole? = nil, explain: Bool = false, app: PointApp? = nil) {
        self.target = target; self.role = role; self.explain = explain; self.app = app
    }

    private static let nouns: [(word: String, role: PointRole?)] = [
        ("menu item", .menu), ("menu bar item", .menu), ("search field", .field), ("search box", .field), ("search bar", .field),
        ("text field", .field), ("text box", .field), ("check box", .checkbox), ("drop down", .popup), ("dropdown", .popup),
        ("pop up", .popup), ("popup", .popup), ("buttons", .button), ("button", .button), ("icon", .button), ("menu", .menu),
        ("tab", .tab), ("field", .field), ("box", .field), ("checkbox", .checkbox), ("toggle", .checkbox), ("switch", .checkbox),
        ("link", .link), ("slider", .slider), ("option", nil), ("setting", nil), ("control", nil), ("toolbar item", .button),
    ]
    private static var nounPattern: String { nouns.map { NSRegularExpression.escapedPattern(for: $0.word) }.joined(separator: "|") }
    private static let place = #"( (on|in|at) (my |the |this |[a-z0-9]+'s )?(screen|window|app|page|toolbar|sidebar|menu bar|top|bottom|[a-z0-9]+))*"#

    /// - Parameter apps: the apps on this Mac (running ones, then installed ones), so "in Notes" or "Terminal, …" picks
    ///   that app. A name that isn't on the Mac comes back as an app that isn't running.
    public static func parse(_ utterance: String, apps: [PointApp] = []) -> PointRequest? {
        var u = utterance.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        u = u.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"^((please|so|ok|okay|um|uh|hey|can you|could you|tell me) )+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"( (please|for me|kiki|right now|now))+$"#, with: "", options: .regularExpression)
        guard !u.isEmpty, u.count <= 160,
              u.range(of: #"\b(where|wheres|click|press|tap|point|show me|find|highlight|what (does|do|will|would))\b"#, options: .regularExpression) != nil else { return nil }
        let (rest, app) = PointApp.extract(from: u, apps: apps)
        guard var r = parseRest(rest) else { return nil }
        r.app = app
        return r
    }

    private static func parseRest(_ u: String) -> PointRequest? {
        guard !u.isEmpty, u.count <= 120 else { return nil }
        let noun = "(\(nounPattern))"
        // "What does this button do?", "what does the export button do?"
        if let m = match(u, "^what (does|do|will|would) (this|that) \(noun) do\(place)$") {
            return PointRequest(target: nil, role: role(m[3]), explain: true)
        }
        if let m = match(u, "^what (does|do|will|would) (the )?(.+?) \(noun) do\(place)$"), let t = clean(m[3]) {
            return PointRequest(target: t, role: role(m[4]), explain: true)
        }
        // "Where's the export button?", "where is the share icon in safari's toolbar"
        if let m = match(u, "^(where|where's|wheres)( is| are|'s)?( the| my| a| an)? (.+?) \(noun)( is| are)?\(place)$"), let t = clean(m[4]) {
            return PointRequest(target: t, role: role(m[5]))
        }
        // "Where's export on my screen?"
        if let m = match(u, #"^(where|where's|wheres)( is| are|'s)?( the| my)? (.+?) (on|in) (my |the |this )(screen|window|app)$"#), let t = clean(m[4]) {
            return PointRequest(target: t)
        }
        // "What do I click to export?", "which button do I press to share this", "where do I click to save"
        if let m = match(u, "^(what|which|where)( \(noun)| thing| one)? (do|should|can|would|must) i (click|press|tap|hit|use|click on|press on)( on)?( to| for| if i want to| so i can| in order to)? (.+?)\(place)$"),
           let t = clean(m[8]) {
            return PointRequest(target: t, role: role(m[3]))
        }
        // "How do I find the export button?", "show me the export button", "point at the save button", "point to export"
        if let m = match(u, "^(how do i find|how can i find|help me find|find|show me|highlight) (where )?(the |my |a )?(.+?) \(noun)( is)?\(place)$"), let t = clean(m[4]) {
            return PointRequest(target: t, role: role(m[5]))
        }
        if let m = match(u, "^point (to|at|out) (where )?(the |my |a )?(.+?)( \(noun))?( is)?\(place)$"), let t = clean(m[4]) {
            return PointRequest(target: t, role: m[6].isEmpty ? nil : role(m[6]))
        }
        return nil
    }

    private static func role(_ word: String) -> PointRole? {
        let w = word.trimmingCharacters(in: .whitespaces)
        return nouns.first { $0.word == w }?.role
    }

    /// The thing's name without filler: "the export" -> "export", "save this" -> "save".
    static func clean(_ raw: String) -> String? {
        var t = raw.trimmingCharacters(in: .whitespaces)
        t = t.replacingOccurrences(of: #"^((the|a|an|my|this|that|on|to|for|the word|the one that says|the one called) )+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"( (this|it|that|here|there|them|button|icon|for me))+$"#, with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’ "))
        let words = t.split(separator: " ")
        guard !t.isEmpty, t.count <= 60, words.count <= 7 else { return nil }
        // Pronouns and vague words aren't a name to look for.
        if ["the", "a", "an", "my", "it", "this", "that", "thing", "something", "stuff", "here", "there", "one", "what", "where"].contains(t) { return nil }
        return t
    }

    private static func match(_ text: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }
}

/// An app on this Mac that a pointing request can name.
public struct PointApp: Equatable, Sendable {
    public var name: String
    public var bundleID: String?
    public var running: Bool

    public init(name: String, bundleID: String? = nil, running: Bool) {
        self.name = name; self.bundleID = bundleID; self.running = running
    }

    private static let known: [String: [String]] = [
        "visual studio code": ["vs code", "vscode"], "google chrome": ["chrome"], "brave browser": ["brave"], "microsoft teams": ["teams"],
        "microsoft word": ["word"], "microsoft excel": ["excel"], "microsoft powerpoint": ["powerpoint"], "microsoft outlook": ["outlook"],
        "microsoft edge": ["edge"], "zoom.us": ["zoom"], "system settings": ["system preferences"], "iterm2": ["iterm"],
        "firefox": ["firefox"], "whatsapp": ["whatsapp", "whats app"],
    ]
    /// First words that aren't a name on their own ("Visual Studio Code" isn't "visual").
    private static let vague: Set<String> = ["the", "visual", "google", "microsoft", "apple", "adobe", "new", "system", "activity", "font", "image",
                                             "quick", "disk", "screen", "text", "script", "photo", "digital", "audio", "voice", "mission", "my", "app"]

    static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: #"\.app$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^a-z0-9.+' -]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Ways people say it: "grok build" and "grok"; "google chrome" and "chrome".
    public var aliases: [String] {
        let full = Self.normalize(name)
        var out = [full]
        out += Self.known[full] ?? []
        let short = full.replacingOccurrences(of: #"^(google|microsoft|apple|adobe) | (browser|app)$"#, with: "", options: .regularExpression)
        if short != full, short.count >= 3 { out.append(short) }
        let words = full.split(separator: " ").map(String.init)
        if words.count >= 2, let first = words.first, first.count >= 4, !Self.vague.contains(first) { out.append(first) }
        var seen = Set<String>()
        return out.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Words after "in" that are a place, not an app: "in the toolbar", "in settings".
    private static let places: Set<String> = ["screen", "window", "windows", "app", "page", "toolbar", "sidebar", "menu bar", "menu", "menus", "top", "bottom",
                                              "left", "right", "corner", "dialog", "dialogue", "popup", "pop up", "sheet", "panel", "header", "footer", "settings",
                                              "preferences", "tab", "this app", "here", "there", "front", "background", "bar", "list", "box", "editor", "browser"]
    private static let tail = #"( app| window| windows|'s window|'s windows|'s toolbar| toolbar| sidebar|'s sidebar|'s menu bar| menu bar)?"#

    /// Takes the app's name out of the request, wherever it was said: "in Notes, …", "Terminal, …", "… in Grok Build",
    /// "… on grok's toolbar", "where's grok's new chat button".
    static func extract(from u: String, apps: [PointApp]) -> (String, PointApp?) {
        let named: [(alias: String, app: PointApp, order: Int)] = apps.enumerated().flatMap { i, a in a.aliases.map { (alias: $0, app: a, order: i) } }
        let ordered = named.sorted { x, y in
            if x.alias.count != y.alias.count { return x.alias.count > y.alias.count }
            if x.app.running != y.app.running { return x.app.running }
            return x.order < y.order
        }
        let asking = #"(where|what|which|how|show|point|find|highlight|help)\b"#
        for (alias, app, _) in ordered {
            let a = NSRegularExpression.escapedPattern(for: alias)
            let patterns = [
                #"^((in|on|inside|using|within) )?(the )?"# + a + #"( app)?\s*[,:]?\s+(?="# + asking + ")",
                #"\s+(in|on|inside|within|from) (the )?"# + a + tail + "$",
                #"\b(in |on )?"# + a + #"'s (?=\w)"#,
            ]
            for (i, p) in patterns.enumerated() {
                guard let r = u.range(of: p, options: .regularExpression) else { continue }
                var rest = u
                rest.replaceSubrange(r, with: i == 2 ? (u[..<r.lowerBound].hasSuffix("the ") ? "" : "the ") : (i == 1 ? "" : ""))
                rest = rest.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                return (rest, app)
            }
        }
        // "… in Figma" when no app by that name is on this Mac.
        if let m = u.range(of: #"\s+(in|on|inside|within) (the )?([a-z][a-z0-9.+-]*( [a-z][a-z0-9.+-]*)?)"# + tail + "$", options: .regularExpression) {
            let phrase = String(u[m]).replacingOccurrences(of: #"^\s+(in|on|inside|within) (the )?"#, with: "", options: .regularExpression)
            let said = phrase.replacingOccurrences(of: tail + "$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            let first = said.split(separator: " ").first.map(String.init) ?? ""
            if !places.contains(said), !places.contains(first), !["my", "your", "this", "that", "a", "an", "order", "two", "one", "to", "it", "them", "here", "there", "and", "or", "for", "time", "case"].contains(first) {
                var rest = u; rest.removeSubrange(m)
                let name = said.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
                return (rest, PointApp(name: name, running: false))
            }
        }
        return (u, nil)
    }
}

public enum PointRole: String, Equatable, Sendable {
    case button, menu, tab, field, checkbox, link, slider, popup

    /// Accessibility roles that are this kind of control.
    var axRoles: Set<String> {
        switch self {
        case .button: return ["AXButton", "AXMenuButton", "AXPopUpButton", "AXDisclosureTriangle", "AXImage"]
        case .menu: return ["AXMenuBarItem", "AXMenuItem", "AXMenuButton", "AXPopUpButton"]
        case .tab: return ["AXRadioButton", "AXTab", "AXButton"]
        case .field: return ["AXTextField", "AXSearchField", "AXTextArea", "AXComboBox"]
        case .checkbox: return ["AXCheckBox", "AXSwitch", "AXToggle"]
        case .link: return ["AXLink"]
        case .slider: return ["AXSlider", "AXIncrementor"]
        case .popup: return ["AXPopUpButton", "AXComboBox", "AXMenuButton"]
        }
    }
}

/// One element read from the front app's Accessibility tree.
public struct PointCandidate: Equatable, Sendable {
    public var role: String
    public var subrole: String?
    public var title: String?
    public var description: String?
    public var help: String?
    public var value: String?
    public var placeholder: String?
    public var identifier: String?
    /// Accessibility coordinates: points from the top-left of the main display.
    public var frame: CGRect
    /// Menus it sits in when it is inside a closed menu ("File"); empty when it is on screen.
    public var menuPath: [String]
    public var enabled: Bool

    public init(role: String, subrole: String? = nil, title: String? = nil, description: String? = nil, help: String? = nil,
                value: String? = nil, placeholder: String? = nil, identifier: String? = nil, frame: CGRect,
                menuPath: [String] = [], enabled: Bool = true) {
        self.role = role; self.subrole = subrole; self.title = title; self.description = description; self.help = help
        self.value = value; self.placeholder = placeholder; self.identifier = identifier; self.frame = frame
        self.menuPath = menuPath; self.enabled = enabled
    }

    /// The name it shows: its title, else its description, else its text, else what a window button is.
    public var label: String? {
        for s in [title, description, value, placeholder, help, standardName] { if let s, !PointMatcher.normalize(s).isEmpty { return s.trimmingCharacters(in: .whitespacesAndNewlines) } }
        return nil
    }

    /// Window buttons usually carry no title or description, only a subrole.
    var standardName: String? {
        switch subrole {
        case "AXCloseButton": return "Close"
        case "AXMinimizeButton": return "Minimize"
        case "AXZoomButton": return "Zoom"
        case "AXFullScreenButton": return "Full Screen"
        default: return nil
        }
    }
}

public struct PointMatch: Equatable, Sendable {
    public var candidate: PointCandidate
    public var score: Double
    public init(candidate: PointCandidate, score: Double) { self.candidate = candidate; self.score = score }
}

/// Fuzzy, case-insensitive matching of what the user said against an element's title, description, help, text,
/// placeholder and identifier.
public enum PointMatcher {
    /// Below this nothing is pointed at: better "I couldn't find it" than the wrong control.
    public static let threshold = 0.72
    /// Roles that only hold other elements: never pointed at.
    public static let containers: Set<String> = [
        "AXApplication", "AXWindow", "AXScrollArea", "AXSplitGroup", "AXSplitter", "AXWebArea", "AXLayoutArea", "AXLayoutItem",
        "AXMenuBar", "AXMenu", "AXList", "AXOutline", "AXTable", "AXBrowser", "AXGrid", "AXScrollBar", "AXValueIndicator", "AXUnknown",
        "AXTabGroup", "AXToolbar", "AXDrawer", "AXSheet", "AXGroup",
    ]
    public static let actionable: Set<String> = [
        "AXButton", "AXMenuItem", "AXMenuBarItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink",
        "AXTextField", "AXSearchField", "AXTextArea", "AXComboBox", "AXSlider", "AXDisclosureTriangle", "AXTab", "AXSwitch",
        "AXToggle", "AXIncrementor", "AXColorWell", "AXSegmentedControl", "AXCell", "AXRow",
    ]

    public static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func tokens(_ s: String) -> [String] {
        normalize(s.replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression))
            .split(separator: " ").map(String.init)
    }

    private static let filler: Set<String> = ["the", "a", "an", "my", "this", "that", "to", "of", "button", "icon", "menu", "item", "option", "setting", "settings", "control"]

    private static let verbs: Set<String> = ["open", "get", "make", "create", "start", "do", "go", "see", "use", "show", "turn", "switch", "change", "find", "view"]

    private static func stem(_ w: String) -> String {
        if w.count > 4, w.hasSuffix("ing") { return String(w.dropLast(3)) }
        if w.count > 3, w.hasSuffix("es"), !w.hasSuffix("ses") { return String(w.dropLast(2)) }
        if w.count > 3, w.hasSuffix("s") { return String(w.dropLast()) }
        if w.count > 3, w.hasSuffix("ed") { return String(w.dropLast(2)) }
        return w
    }

    static func sameWord(_ a: String, _ b: String) -> Bool {
        if a == b || stem(a) == stem(b) { return true }
        if a.count >= 4, b.hasPrefix(a) { return true }
        if b.count >= 4, a.hasPrefix(b), a.count - b.count <= 3 { return true }
        if a.count >= 5, b.count >= 5, abs(a.count - b.count) <= 1, editDistance(a, b) <= 1 { return true }
        return false
    }

    /// Edits between two words, a swapped pair of letters counting as one ("exprot").
    public static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in 1...x.count {
            for j in 1...y.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[x.count][y.count]
    }

    /// How well one label names what was asked for, 0...1.
    static func labelScore(query: [String], label: String) -> Double {
        let l = tokens(label)
        guard !query.isEmpty, !l.isEmpty, l.count <= 12 else { return 0 }
        if l == query { return 1 }
        let core = l.filter { !filler.contains($0) }
        if !core.isEmpty, core == query { return 0.97 }
        let matched = query.filter { q in l.contains { sameWord(q, $0) } }.count
        let f = Double(matched) / Double(query.count)
        let extra = Double(max(0, (core.isEmpty ? l : core).count - matched))
        if f == 1 { return max(0.75, 0.92 - 0.04 * extra) }
        return f >= 0.5 ? 0.45 + 0.3 * f - 0.03 * extra : 0
    }

    public static func score(_ request: PointRequest, _ c: PointCandidate) -> Double {
        guard let target = request.target, c.role != "AXWindow", c.role != "AXApplication" else { return 0 }
        var q = tokens(target).filter { !filler.contains($0) }
        if q.isEmpty { q = tokens(target) }
        guard !q.isEmpty else { return 0 }
        // "What do I click to open a new window?": the label says "New Window", without the verb.
        var queries: [([String], Double)] = [(q, 1)]
        if q.count > 1, verbs.contains(q[0]) { queries.append((Array(q.dropFirst()), 0.97)) }
        var best = 0.0
        let labels: [(String?, Double)] = [
            (c.title, 1), (c.description, 1), (c.help, 0.85), (c.placeholder, 0.9),
            (c.value.flatMap { $0.count <= 60 ? $0 : nil }, c.role == "AXStaticText" || c.role == "AXButton" || c.role == "AXMenuButton" ? 0.9 : 0.75),
            (c.identifier, 0.7), (c.standardName, 0.95),
        ]
        for (label, weight) in labels {
            guard let label, !label.isEmpty else { continue }
            for (words, factor) in queries { best = max(best, labelScore(query: words, label: label) * weight * factor) }
        }
        guard best > 0 else { return 0 }
        if let role = request.role { best += role.axRoles.contains(c.role) ? 0.06 : -0.08 }
        if actionable.contains(c.role) { best += 0.04 }
        if c.role == "AXStaticText" { best -= 0.04 }
        if containers.contains(c.role) { best -= 0.1 }
        if !c.enabled { best -= 0.02 }
        if !c.menuPath.isEmpty { best -= 0.05 }
        return min(1, best)
    }

    /// The best match at or above `threshold`. Ties go to the earlier element (the tree is read top-down, window first).
    public static func best(_ request: PointRequest, in candidates: [PointCandidate]) -> PointMatch? {
        var top: PointMatch?
        for c in candidates {
            let s = score(request, c)
            if s >= threshold, s > (top?.score ?? 0) + 0.0001 { top = PointMatch(candidate: c, score: s) }
        }
        return top
    }
}

/// What Kiki says about what she found, or why she isn't pointing.
public enum PointAnswer {
    public enum Miss: Equatable, Sendable {
        case notTrusted
        case noApp
        /// The app gave Accessibility nothing to read (some games, some Electron and Java apps).
        case nothingExposed(app: String)
        case notFound(target: String, role: PointRole?, app: String)
        /// They named an app that isn't running (`installed`: it is on this Mac).
        case appNotOpen(app: String, installed: Bool)
        /// "What does this button do?" with nothing usable under the pointer.
        case nothingUnderPointer
        /// Every window of the app is minimised to the Dock: there's nothing on screen to ring.
        case minimized(app: String)

        public var isNothingExposed: Bool { if case .nothingExposed = self { return true }; return false }
    }

    public static func kind(_ role: String, subrole: String? = nil) -> String? {
        switch role {
        case "AXButton", "AXMenuButton": return subrole == "AXTabButton" ? "tab" : "button"
        case "AXMenuBarItem": return "menu"
        case "AXMenuItem": return "menu item"
        case "AXCheckBox", "AXSwitch", "AXToggle": return subrole == "AXToggle" ? "toggle" : "checkbox"
        case "AXRadioButton", "AXTab": return "tab"
        case "AXPopUpButton", "AXComboBox": return "pop-up menu"
        case "AXTextField", "AXTextArea": return "field"
        case "AXSearchField": return "search field"
        case "AXLink": return "link"
        case "AXSlider": return "slider"
        default: return nil
        }
    }

    /// "the “Export” button"
    public static func name(_ c: PointCandidate) -> String {
        let label = c.label.map { "“\(shorten($0))”" } ?? "that control"
        return kind(c.role, subrole: c.subrole).map { "the \(label) \($0)" } ?? label
    }

    static func shorten(_ s: String) -> String {
        let one = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return one.count > 60 ? String(one.prefix(57)) + "…" : one
    }

    /// The card's line when she found it.
    public static func found(_ c: PointCandidate, explain: Bool, app: String?) -> String {
        if !c.menuPath.isEmpty {
            let path = (c.menuPath + [c.label.map(shorten) ?? ""]).filter { !$0.isEmpty }.joined(separator: " › ")
            return "It's in the \(c.menuPath[0]) menu: \(path). I've circled \(c.menuPath[0])."
        }
        let n = name(c)
        guard explain else { return "Here it is: \(n). I've circled it." }
        let label = c.label.map(normalizeForCompare)
        if let help = c.help.map(shorten), !help.isEmpty, normalizeForCompare(help) != label {
            return "That's \(n). It says: “\(help)”"
        }
        if let d = c.description.map(shorten), !d.isEmpty, normalizeForCompare(d) != label, c.title?.isEmpty == false {
            return "That's \(n): \(d)."
        }
        return "That's \(n), circled. \(app ?? "The app") doesn't describe what it does."
    }

    private static func normalizeForCompare(_ s: String) -> String { PointMatcher.normalize(s) }

    public static func miss(_ m: Miss) -> String {
        switch m {
        case .notTrusted:
            return "I need access to that app to point at things. Choose it for HeyKiki in System Settings. Override System Protections is not required."
        case .noApp: return "I couldn't tell which app you're in, so I can't point at anything."
        case .nothingExposed(let app): return "\(app) doesn't show its buttons to other apps, so I can't point at them."
        case .notFound(let target, let role, let app):
            let thing = role.map { "a “\(shorten(target))” \($0 == .popup ? "pop-up menu" : $0.rawValue)" } ?? "“\(shorten(target))”"
            return "I couldn't find \(thing) in \(app)'s windows, so I'm not pointing at anything."
        case .appNotOpen(let app, let installed):
            return installed ? "\(app) isn't open. Open it, then ask me again." : "I can't find an app called \(app) open on this Mac."
        case .nothingUnderPointer: return "Hold the mouse pointer over the button, then ask me again."
        case .minimized(let app): return "\(app)'s window is minimised to the Dock, so there's nothing on screen for me to circle. Click it in the Dock, then ask me again."
        }
    }
}

/// Where the ring goes, in AppKit coordinates.
public enum PointGeometry {
    /// Accessibility rect (top-left origin, main display) to AppKit (bottom-left origin).
    public static func appKitRect(_ ax: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: ax.minX, y: primaryScreenHeight - ax.maxY, width: ax.width, height: ax.height)
    }

    /// The ring around an element: a little outside it, never smaller than 30 pt across.
    public static func ring(around r: CGRect, padding: CGFloat = 6, minimum: CGFloat = 30) -> CGRect {
        var o = r.insetBy(dx: -padding, dy: -padding)
        if o.width < minimum { o = o.insetBy(dx: -(minimum - o.width) / 2, dy: 0) }
        if o.height < minimum { o = o.insetBy(dx: 0, dy: -(minimum - o.height) / 2) }
        return o.integral
    }

    /// Which of an app's on-screen windows to read first: the key window when it is on the cursor's screen, else the
    /// front-most one on that screen, else the key window, else the largest. The rest follow front to back.
    public static func windowOrder(_ frames: [CGRect], focused: Int?, cursorScreen: CGRect?) -> [Int] {
        guard !frames.isEmpty else { return [] }
        let first: Int
        if let f = focused, f < frames.count, cursorScreen.map({ frames[f].intersects($0) }) ?? true { first = f }
        else if let c = cursorScreen, let i = frames.firstIndex(where: { $0.intersects(c) }) { first = i }
        else if let f = focused, f < frames.count { first = f }
        else { first = frames.indices.max { frames[$0].width * frames[$0].height < frames[$1].width * frames[$1].height } ?? 0 }
        return [first] + frames.indices.filter { $0 != first }
    }

    /// Big areas (a whole sidebar, a web page) aren't pointed at as if they were a button.
    public static func isPointable(_ r: CGRect, screen: CGRect) -> Bool {
        r.width >= 2 && r.height >= 2 && r.width * r.height <= screen.width * screen.height * 0.25
    }
}

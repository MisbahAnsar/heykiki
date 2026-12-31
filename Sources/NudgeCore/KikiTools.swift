import Foundation

/// Fixed allowlist of things the cloud model may ask Kiki to do. Arguments are untrusted until `parse`.
public enum KikiTool {
    public static let names: Set<String> = [
        "browser_search", "open_url", "open_app", "spotify_play", "media_control", "set_timer", "save_note",
        "new_tab", "set_volume", "show_options", "offer_reminder", "get_active_tab",
    ]

    /// Names the model is not offered. If they still arrive, the app asks before doing anything.
    public static let riskyNames: Set<String> = [
        "delete_file", "run_shell", "quit_app", "close_app", "send_message", "type_text", "press_key", "run_shortcut",
    ]

    public static func requiresConfirmation(_ name: String) -> Bool { riskyNames.contains(name) }

    /// OpenAI `tools` array. The Mac sends this; the website forwards it.
    public static let catalogJSON = """
    [{"type":"function","function":{"name":"browser_search","description":"Open a new browser tab with a web or YouTube search, for the user to read. Never for finding out what is on their own Mac.","parameters":{"type":"object","properties":{"query":{"type":"string"},"site":{"type":"string","enum":["youtube","google"]},"browser":{"type":"string","description":"Browser name such as Brave, Chrome, Safari."}},"required":["query"]}}},{"type":"function","function":{"name":"open_url","description":"Open an http or https link.","parameters":{"type":"object","properties":{"url":{"type":"string"}},"required":["url"]}}},{"type":"function","function":{"name":"open_app","description":"Open a Mac app by name.","parameters":{"type":"object","properties":{"name":{"type":"string"}},"required":["name"]}}},{"type":"function","function":{"name":"spotify_play","description":"Play a song, artist, playlist search or mood on Spotify. Use mood for feelings (sad, happy, focus). Use query for a title or artist.","parameters":{"type":"object","properties":{"query":{"type":"string"},"mood":{"type":"string"}}}}},{"type":"function","function":{"name":"media_control","description":"Play, pause, skip or go back in the current music player.","parameters":{"type":"object","properties":{"action":{"type":"string","enum":["play","pause","next","previous"]}},"required":["action"]}}},{"type":"function","function":{"name":"set_timer","description":"Start a focus timer. 0 minutes stops it.","parameters":{"type":"object","properties":{"minutes":{"type":"integer"},"seconds":{"type":"integer"},"label":{"type":"string"}},"required":[]}}},{"type":"function","function":{"name":"save_note","description":"Save text. Use apple_notes only if the user said notes. Use kiki for Kiki's own reminders and promises. Omit destination to ask where.","parameters":{"type":"object","properties":{"text":{"type":"string"},"destination":{"type":"string","enum":["kiki","apple_notes"]}},"required":["text"]}}},{"type":"function","function":{"name":"new_tab","description":"Open a new empty browser tab, or a named website in a new tab.","parameters":{"type":"object","properties":{"browser":{"type":"string"},"site":{"type":"string"}}}}},{"type":"function","function":{"name":"set_volume","description":"Change the Mac volume.","parameters":{"type":"object","properties":{"level":{"type":"integer"},"direction":{"type":"string","enum":["up","down","mute","unmute"]}}}}},{"type":"function","function":{"name":"show_options","description":"The user wants to learn, watch, read or be recommended something. Show up to 4 real, well-known choices to pick from. Opens nothing.","parameters":{"type":"object","properties":{"title":{"type":"string","description":"The topic."},"options":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"where":{"type":"string","enum":["youtube","reddit","web","github"]},"search":{"type":"string"}},"required":["name","where","search"]}}},"required":["title","options"]}}},{"type":"function","function":{"name":"offer_reminder","description":"The user mentions a plan with a time but did not ask to save it. Ask whether to set a reminder.","parameters":{"type":"object","properties":{"task":{"type":"string"},"when":{"type":"string","description":"The time in the user's words, like tomorrow at 8 pm."}},"required":["task","when"]}}},{"type":"function","function":{"name":"get_active_tab","description":"The one tab the user is looking at, or the app in front when it is not a browser. For the current tab, this page, what is on their screen, and what they are looking at or watching. The app says the answer itself.","parameters":{"type":"object","properties":{}}}}]
    """

    public static func catalogObjects() -> [Any] {
        (try? JSONSerialization.jsonObject(with: Data(catalogJSON.utf8))) as? [Any] ?? []
    }

    public enum Verdict: Equatable, Sendable {
        case run(KikiValidated)
        case confirm(String)
        case reject(String)
    }

    public static func parse(name: String, argumentsJSON: String, now: Date = Date(), calendar: Calendar = .current) -> Verdict {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if requiresConfirmation(name) { return .confirm(name) }
        guard names.contains(name) else { return .reject("unknown tool") }
        let args = jsonObject(argumentsJSON) ?? [:]
        switch name {
        case "new_tab":
            var browser = string(args["browser"])
            if let b = browser { browser = ActionClauseParser.appName(b) }
            let site = string(args["site"])
            if let site, SiteDirectory.resolve(site, guess: true) == nil { return .reject("not a website") }
            return .run(.actions([.newTab(site: site, browser: browser)]))
        case "set_volume":
            switch string(args["direction"])?.lowercased() {
            case "up": return .run(.actions([.volume(ActionClauseParser.louder)]))
            case "down": return .run(.actions([.volume(ActionClauseParser.quieter)]))
            case "mute": return .run(.actions([.volume(nil)]))
            case "unmute": return .run(.actions([.volume(ActionClauseParser.unmute)]))
            default:
                guard let level = int(args["level"]), (0...100).contains(level) else { return .reject("volume is 0 to 100") }
                return .run(.actions([.volume(level)]))
            }
        case "show_options":
            // Small models sometimes send the list as a string, as plain names, or under other keys.
            var raw = args["options"] ?? args["choices"] ?? args["resources"]
            if let s = raw as? String { raw = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) ?? s }
            let choices = (raw as? [Any] ?? []).compactMap { item -> KikiChoice? in
                if let n = item as? String { return KikiChoices.make(name: n, place: "web", search: n) }
                guard let o = item as? [String: Any], let n = string(o["name"]) ?? string(o["title"]) else { return nil }
                return KikiChoices.make(name: n, place: string(o["where"]) ?? string(o["source"]) ?? string(o["platform"]) ?? "web",
                                        search: string(o["search"]) ?? string(o["query"]) ?? n)
            }
            var seen = Set<String>()
            let unique = Array(choices.filter { seen.insert($0.url).inserted }.prefix(KikiChoices.limit))
            guard !unique.isEmpty else { return .reject("no options to show") }
            return .run(.options(string(args["title"]) ?? "", unique))
        case "offer_reminder":
            guard let task = string(args["task"]), task.count <= 200 else { return .reject("nothing to remind about") }
            let when = string(args["when"]) ?? ""
            let (found, _) = NaturalDate.extract(from: when, now: now, calendar: calendar)
            guard let due = found, due > now else { return .run(.ask("When should I remind you to \(task.lowercased())?")) }
            // The model words the task to the user ("call your mom"); it is kept in their words.
            let mine = task.replacingOccurrences(of: "\\byour\\b", with: "my", options: [.regularExpression, .caseInsensitive])
            return .run(.offer(ReminderOffer(title: mine.capitalizedFirst, due: due)))
        case "get_active_tab":
            return .run(.activeTab)
        case "browser_search":
            guard let query = string(args["query"]), !query.isEmpty, query.count <= 300 else { return .reject("search needs a query") }
            let siteRaw = string(args["site"])?.lowercased()
            let site: String? = siteRaw == "youtube" ? "youtube" : nil
            var browser = string(args["browser"])
            if let b = browser, b.isEmpty { browser = nil }
            if let b = browser { browser = ActionClauseParser.appName(b) }
            return .run(.actions([.webSearch(query, site: site, browser: browser)]))
        case "open_url":
            guard let raw = string(args["url"]), let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https", url.host != nil else {
                return .reject("url must be http or https")
            }
            return .run(.actions([.openURL(raw)]))
        case "open_app":
            guard let n = string(args["name"]), !n.isEmpty else { return .reject("app needs a name") }
            return .run(.actions([.openApp(ActionClauseParser.appName(n))]))
        case "spotify_play":
            let query = string(args["query"])
            let mood = string(args["mood"])
            let q: String
            if let mood, !mood.isEmpty { q = SpotifyMood.searchQuery(mood) }
            else if let query, !query.isEmpty { q = query }
            else { return .reject("spotify needs a query or mood") }
            return .run(.actions([.playMusic(q, app: nil)]))
        case "media_control":
            guard let a = string(args["action"])?.lowercased(), let m = RuleMedia(rawValue: a) else {
                return .reject("media action must be play, pause, next or previous")
            }
            return .run(.actions([.media(m)]))
        case "set_timer":
            let minutes: Int
            if let m = int(args["minutes"]) { minutes = m }
            else if let s = int(args["seconds"]) { minutes = s <= 0 ? 0 : max(1, Int((Double(s) / 60.0).rounded())) }
            else { return .reject("timer needs minutes") }
            if minutes != 0 && (minutes < 1 || minutes > 180) { return .reject("timer is 1 to 180 minutes") }
            return .run(.timer(minutes: minutes))
        case "save_note":
            guard let text = string(args["text"]), !text.isEmpty else { return .reject("nothing to save") }
            let dest = string(args["destination"])?.lowercased()
            if dest == nil || dest == "" {
                return .run(.ask("Should I save that as a reminder, or as a note in Apple Notes?"))
            }
            if dest == "apple_notes" {
                return .run(.save(QuickCapture(kind: .note, title: text.capitalizedFirst)))
            }
            if dest == "kiki" {
                let (due, rest) = NaturalDate.extract(from: text, now: now, calendar: calendar)
                let title = rest.isEmpty ? text : rest
                if let due { return .run(.save(QuickCapture(kind: .reminder, title: title.capitalizedFirst, due: due))) }
                return .run(.save(QuickCapture(kind: .promise, title: title.capitalizedFirst)))
            }
            return .reject("destination must be kiki or apple_notes")
        default:
            return .reject("unknown tool")
        }
    }

    public static func spoken(_ v: KikiValidated) -> String {
        switch v {
        case .ask(let q): return q
        case .activeTab: return ""   // read from the Mac when it is asked for
        case .options(_, let c): return KikiChoices.spoken(c)
        case .offer(let o): return o.question()
        case .timer(let m): return m == 0 ? "Okay, timer stopped." : "Okay, \(m) minutes. Go."
        case .save(let c): return c.spokenConfirmation()
        case .actions(let acts):
            guard let a = acts.first else { return "Done." }
            switch a {
            case .webSearch(let q, let site, _):
                return "Opened a \(site == "youtube" ? "YouTube" : "Google") search for \(q)."
            case .openURL: return "Opened the link."
            case .newTab(let site, _): return site == nil ? "Opened a new tab." : "Opened it in a new tab."
            case .volume(let v):
                if v == ActionClauseParser.louder { return "Turned it up." }
                if v == ActionClauseParser.quieter { return "Turned it down." }
                if v == ActionClauseParser.unmute { return "Unmuted." }
                return v == nil ? "Muted." : "Volume set to \(v!) percent."
            case .openApp(let n): return "Opened \(n)."
            case .quitApp(let n): return "Closed \(n)."
            case .playMusic(let q, _):
                if q.lowercased().contains("upbeat") || q.lowercased().contains("happy") { return "Playing something cheerful." }
                return "Playing \(q)."
            case .media(.pause): return "Paused."
            case .media(.play): return "Playing."
            case .media(.next): return "Skipping."
            case .media(.previous): return "Going back."
            default: return "Done."
            }
        }
    }

    public static func jsonObject(_ s: String) -> [String: Any]? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let data = t.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return o
    }

    private static func string(_ v: Any?) -> String? {
        if let s = v as? String { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        return nil
    }
    private static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        if let d = v as? Double { return Int(d.rounded()) }
        return nil
    }
}

public enum KikiValidated: Equatable, Sendable {
    case actions([RuleAction])
    case timer(minutes: Int)
    case save(QuickCapture)
    case ask(String)
    case options(String, [KikiChoice])
    case offer(ReminderOffer)
    /// Look at the tab or app in front and say what it is.
    case activeTab
}

extension KikiValidated {
    /// The keyword-command intent this matches, so a cloud tool call gets the same Pro check as the command would.
    public var proIntent: ProIntent? {
        switch self {
        case .ask, .options, .offer, .activeTab: return nil
        case .timer(let m): return .timer(minutes: m)
        case .save(let c): return .capture(c)
        case .actions(let a): return .control(a)
        }
    }
}

/// Maps a feeling to a Spotify search query. Playback uses `spotify:search:`; no invented playlist URIs.
public enum SpotifyMood {
    public static func searchQuery(_ mood: String) -> String {
        let m = mood.lowercased()
        if ["sad", "down", "blue", "unhappy", "upset", "depressed", "lonely"].contains(where: { m.contains($0) }) {
            return "upbeat happy hits"
        }
        if ["calm", "chill", "sleep", "relax", "tired"].contains(where: { m.contains($0) }) { return "calm acoustic" }
        if ["focus", "study", "work", "concentrate"].contains(where: { m.contains($0) }) { return "focus lo-fi" }
        if ["energy", "energetic", "workout", "gym", "hype"].contains(where: { m.contains($0) }) { return "upbeat workout" }
        return "upbeat happy hits"
    }
}

/// One finished tool call from a streamed OpenAI response.
public struct KikiRawCall: Equatable, Sendable {
    public var name: String
    public var argumentsJSON: String
    public init(name: String, argumentsJSON: String) {
        self.name = name
        self.argumentsJSON = argumentsJSON
    }
}

public enum ChatStreamPiece: Equatable, Sendable {
    /// The server has taken the request; the first word is still to come.
    case thinking
    /// How the plan's web look-ups stand for this question. Before any word.
    case lookUps(LookUps)
    /// She is searching the web: the answer is still to come, and what she wrote before this wasn't it.
    case lookingUp
    /// The pages the answer came from.
    case sources([WebSource])
    case text(String)
    case tool(KikiRawCall)
}

/// Assembles streamed `delta.tool_calls` fragments into complete calls as soon as the arguments JSON is valid.
public final class ToolCallAssembler: @unchecked Sendable {
    private var slots: [Int: Slot] = [:]
    private struct Slot {
        var id = ""
        var name = ""
        var args = ""
        var emitted = false
    }

    public init() {}

    public func ingest(_ piece: ChatSSEPiece) -> [KikiRawCall] {
        switch piece {
        case .toolFragment(let index, let id, let name, let arguments):
            var s = slots[index] ?? Slot()
            if let id, !id.isEmpty { s.id = id }
            if let name, !name.isEmpty { s.name = name }
            s.args += arguments
            slots[index] = s
            return emitIfReady(index)
        case .finish, .done:
            return slots.keys.sorted().flatMap { emitIfReady($0, force: true) }
        default:
            return []
        }
    }

    private func emitIfReady(_ index: Int, force: Bool = false) -> [KikiRawCall] {
        guard var s = slots[index], !s.emitted, !s.name.isEmpty else { return [] }
        let ready = KikiTool.jsonObject(s.args) != nil
        if ready || (force && !s.args.isEmpty && KikiTool.jsonObject(s.args) != nil) {
            s.emitted = true
            slots[index] = s
            return [KikiRawCall(name: s.name, argumentsJSON: s.args)]
        }
        if force, !s.name.isEmpty, s.args.isEmpty {
            s.emitted = true
            slots[index] = s
            return [KikiRawCall(name: s.name, argumentsJSON: "{}")]
        }
        return []
    }
}

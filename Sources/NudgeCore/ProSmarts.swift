import Foundation

// MARK: - Drafting messages from what you say

public enum ReplyRequest {
    /// "draft a reply saying I'm free after 3", "can you draft me a message which says …", "text mom that I'll be late".
    public static func isDraftRequest(_ utterance: String) -> Bool {
        let u = utterance.lowercased()
        // Questions about messages, or the free "explain/summarize" actions, are not drafting requests.
        if ["explain", "what does", "what is", "what's", "mean", "summar", "diagnose", "how do", "how does", "tell me what", "read "].contains(where: u.contains) { return false }
        let nouns = ["reply", "response", "message", "email", "e-mail", "text message", "a text", "an sms"]
        let verbs = ["draft", "write", "compose", "create", "make", "prepare", "put together", "type"]
        if u.hasPrefix("reply") || u.hasPrefix("respond") { return true }
        if ["reply to ", "respond to ", "answer this", "write back", "write him back", "write her back", "help me reply", "help me respond"].contains(where: u.contains) { return true }
        if nouns.contains(where: u.contains) && verbs.contains(where: u.contains) { return true }
        // "send a message saying …", "text mom that I'll be late"
        if (u.contains("send ") && nouns.contains(where: u.contains) && (u.contains("saying") || u.contains(" says") || u.contains(" that "))) { return true }
        if u.hasPrefix("text ") && (u.contains(" that ") || u.contains(" saying ")) { return true }
        return false
    }

    /// What the message should say, taken from the request: the part after "saying", "that says", "telling her that"…
    public static func instruction(from utterance: String) -> String? {
        let patterns = [
            "(?:saying|that says|which says|who says|and says|that say|which say|telling (?:him|her|them|you)(?: that)?|tell (?:him|her|them)(?: that)?|to say|and say|with the message|with)\\s+(.+)$",
            "(?:reply|respond|answer|write back|text)\\s+(?:(?:to\\s+)?\\w+\\s+)?(?:that|with)\\s+(.+)$",
            ":\\s*(.+)$",
        ]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)),
                  m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: utterance) else { continue }
            let t = String(utterance[r]).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'?.!,"))
            if t.count >= 3 { return t }
        }
        return nil
    }

    /// The instruction written as a first-person sentence, used when the model's draft changes the facts.
    public static func literal(_ instruction: String) -> String {
        var t = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return t }
        t = t.capitalizedFirst
        if !".!?".contains(t.last!) { t += "." }
        return t
    }
}

public enum DraftGuard {
    /// Times and weekdays that must survive drafting ("3 p.m." must not become "3 a.m.").
    public static func facts(_ text: String) -> Set<String> {
        var out = Set<String>()
        let lower = text.lowercased()
        if let re = try? NSRegularExpression(pattern: "\\b(\\d{1,2})(?::(\\d{2}))?\\s?(a\\.?\\s?m\\.?|p\\.?\\s?m\\.?)", options: []) {
            for m in re.matches(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
                guard let h = Range(m.range(at: 1), in: lower), let ap = Range(m.range(at: 3), in: lower) else { continue }
                var mins = ""
                if m.range(at: 2).location != NSNotFound, let mr = Range(m.range(at: 2), in: lower) { mins = ":" + lower[mr] }
                out.insert("\(lower[h])\(mins)\(lower[ap].hasPrefix("a") ? "am" : "pm")")
            }
        }
        for d in ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "tomorrow", "tonight"] where lower.contains(d) { out.insert(d) }
        return out
    }

    /// True when every time/day mentioned in the instruction also appears in the draft.
    public static func preserves(instruction: String, draft: String) -> Bool {
        facts(instruction).isSubset(of: facts(draft))
    }
}

// MARK: - Understanding what you meant (model-assisted)

/// The on-device model classifies a request into one of a fixed set of intents. Its answer is untrusted JSON:
/// we validate it and build the typed `ProIntent` ourselves (dates come from our own parser, not the model).
public enum IntentClassifier {
    public static let instructions = """
    You route a spoken request for the assistant Kiki on a Mac. Reply with JSON only, no other text:
    {"intent": "<one of: remind, note, promise, recall_clipboard, draft_reply, paste, transform, timer, deep_work, wind_down, normal_mode, morning_brief, recap, streak, promises, open_app, open_site, volume, media, chat>",
     "task": "<remind/note/promise: the thing without the time; paste: the exact text to type (empty for \"that\"); transform: the instruction; open_app: the app's name; open_site: the website's name or address; volume: up, down, mute, unmute or a number from 0 to 100; media: play, pause, next or previous; else empty>",
     "when": "<remind or timer: the time or duration phrase exactly as said; else empty>",
     "say": "<for draft_reply: what the message should say, in the user's words; else empty>"}
    Meanings: remind = set a reminder or alarm for later (call someone, ring, ping, wake, don't forget); note = save a note; promise = the user promised someone something;
    recall_clipboard = find something the user copied earlier; draft_reply = write a message, reply or email for the user;
    paste = type or paste text into the field the user is working in; transform = rewrite, fix, shorten, translate or otherwise change the text the user selected;
    timer = start a countdown timer;
    deep_work = start a focus / concentrate / no-interruptions work session; wind_down = end the day quietly with a recap;
    normal_mode = leave deep work or wind down; morning_brief = brief or rundown of today; recap = how the day went;
    streak = focus streak or how focused the user has been; promises = list what the user promised;
    open_app = open or launch an app on this Mac; open_site = open a website; volume = make the sound louder, quieter, muted or set it;
    media = play, pause or skip the music that is already there;
    chat = questions, facts, advice, jokes, small talk. When unsure choose chat.
    Examples:
    "ring my mother in 2 minutes" -> {"intent":"remind","task":"ring my mother","when":"in 2 minutes","say":""}
    "wake me up at 7 tomorrow" -> {"intent":"remind","task":"wake up","when":"tomorrow at 7","say":""}
    "I need to concentrate for an hour, no interruptions" -> {"intent":"deep_work","task":"","when":"","say":""}
    "please don't disturb me for a while" -> {"intent":"deep_work","task":"","when":"","say":""}
    "I'm done for today" -> {"intent":"wind_down","task":"","when":"","say":""}
    "give me a rundown of my day" -> {"intent":"morning_brief","task":"","when":"","say":""}
    "tell Sam I'm running late" -> {"intent":"draft_reply","task":"","when":"","say":"I'm running late"}
    "put that in the box" -> {"intent":"paste","task":"","when":"","say":""}
    "make this sound friendlier" -> {"intent":"transform","task":"make this sound friendlier","when":"","say":""}
    "give me ten minutes of quiet timer" -> {"intent":"timer","task":"","when":"10 minutes","say":""}
    "could you fire up Safari for me" -> {"intent":"open_app","task":"Safari","when":"","say":""}
    "take me over to wikipedia" -> {"intent":"open_site","task":"wikipedia","when":"","say":""}
    "it is way too loud, bring the sound down" -> {"intent":"volume","task":"down","when":"","say":""}
    "what is the capital of Japan" -> {"intent":"chat","task":"","when":"","say":""}
    "tell me a joke" -> {"intent":"chat","task":"","when":"","say":""}
    """

    /// Cheap check so plain factual questions skip the extra model call. Statements and commands always go to the classifier.
    public static func mightBeCommand(_ utterance: String) -> Bool {
        let u = utterance.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = ["remind", "reminder", "note", "draft", "reply", "respond", "message", "email", "text ", "mode", "focus", "brief", "recap",
                     "streak", "promise", "promised", "copied", "clipboard", "schedule", "write", "paste", "type ", "box", "input", "timer", "translate", "rewrite", "shorter", "polite", "grammar", "wind down", "deep", "quiet", "forget", "ping me",
                     "alert me", "wake me", "later", "send", "answer", "heads down", "disturb", "how focused", "my day", "rundown", "concentrate",
                     "interrupt", "distract", "alarm", "tell sam", "tell him", "tell her", "tell them"]
        // Plain questions ("what is…", "how do…", "is it…") are chat. "can/could/would you …" stays a possible command.
        let starters = ["what ", "what's", "whats ", "who ", "who's", "when ", "where ", "why ", "how ", "which ", "whose ", "is ", "are ", "was ", "were ",
                        "do ", "does ", "did ", "will ", "should "]
        let isQuestion = starters.contains { u.hasPrefix($0) }, isCommand = words.contains { u.contains($0) }
        // "Will it rain later?": the web has the answer, so don't spend a second or more on the classifier first.
        if ChatPrompt.needsLiveData(u), !isCommand || isQuestion && !u.hasPrefix("will you") && !u.hasPrefix("do you") { return false }
        if isCommand { return true }
        // A time in the request ("ring my mother in 5 minutes", "tomorrow at 9") usually means a reminder.
        if NaturalDate.extract(from: utterance, now: Date()).date != nil { return true }
        return !isQuestion
    }

    public static func prompt(utterance: String, now: Date = Date()) -> String {
        "Now: " + now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()) + "\nRequest: " + utterance
    }

    public static func parse(_ reply: String, utterance: String, now: Date = Date(), calendar: Calendar = .current) -> ProIntent? {
        guard let o = JSONExtract.object(in: reply), let intent = (o["intent"] as? String)?.lowercased() else { return nil }
        func str(_ k: String) -> String { ((o[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        switch intent {
        case "remind", "reminder":
            let task = str("task")
            guard task.count >= 2, task.count <= 140 else { return nil }
            let whenText = str("when")
            var due = whenText.isEmpty ? nil : NaturalDate.extract(from: whenText, now: now, calendar: calendar).date
            if due == nil { due = NaturalDate.extract(from: utterance, now: now, calendar: calendar).date }
            return .capture(QuickCapture(kind: .reminder, title: (NaturalDate.extract(from: task, now: now, calendar: calendar).rest.isEmpty ? task : NaturalDate.extract(from: task, now: now, calendar: calendar).rest).capitalizedFirst, due: due))
        case "note":
            let task = str("task"); guard task.count >= 2, task.count <= 600 else { return nil }
            return .capture(QuickCapture(kind: .note, title: task.capitalizedFirst))
        case "promise":
            let task = str("task"); guard task.count >= 2, task.count <= 140 else { return nil }
            let due = NaturalDate.extract(from: str("when").isEmpty ? utterance : str("when"), now: now, calendar: calendar).date
            return .capture(QuickCapture(kind: .promise, title: task, due: due))
        case "recall_clipboard": return .recallClipboard(utterance)
        case "draft_reply":
            var say = str("say"); if say.isEmpty { say = str("task") }
            return .draftReply(say.isEmpty ? utterance : "draft a reply saying " + say)
        case "paste":
            let t = str("task"); return .paste(t.isEmpty ? .lastOutput : .literal(t))
        case "transform":
            let t = str("task")
            return .transform(TransformRequest(instruction: t.isEmpty ? utterance : t, replace: TransformParser.parse(utterance)?.replace ?? TransformParser.parse(t)?.replace ?? true))
        case "timer":
            guard let m = TimerParser.minutes("set a timer for " + str("when")) ?? TimerParser.minutes(utterance), m > 0 else { return nil }
            return .timer(minutes: m)
        case "deep_work": return .mode(.deepWork)
        case "wind_down": return .mode(.windDown)
        case "normal_mode": return .mode(.normal)
        case "morning_brief": return .brief(.morning)
        case "recap": return .brief(.recap)
        case "streak": return .streak
        case "promises": return .promises
        case "open_app":
            let name = str("task"); guard !name.isEmpty, name.count <= 40 else { return nil }
            return .control([.openApp(ActionClauseParser.appName(name))])
        case "open_site":
            let site = str("task"); guard site.count >= 2, site.count <= 100 else { return nil }
            return .control([.openSite(site, browser: nil)])
        case "volume":
            let level = str("task").lowercased()
            switch level {
            case "up": return .control([.volume(ActionClauseParser.louder)])
            case "down": return .control([.volume(ActionClauseParser.quieter)])
            case "mute": return .control([.volume(nil)])
            case "unmute": return .control([.volume(ActionClauseParser.unmute)])
            default:
                guard let n = Int(level.replacingOccurrences(of: "%", with: "")), (0...100).contains(n) else { return nil }
                return .control([.volume(n)])
            }
        case "media":
            guard let m = RuleMedia(rawValue: str("task").lowercased()) else { return nil }
            return .control([.media(m)])
        default: return nil
        }
    }
}

import CoreGraphics
import Foundation
import ImageIO

// What Kiki may look at when you ask about "this": your screen (one picture, only when you ask), the selected
// text and the app in front. Everything here is pure, so it can be tested without any permission.

// MARK: - Screen vision, paused

/// Screen questions are paused to keep costs down. While false nothing captures the screen, "See screen" and ⌃⌥S are
/// gone, and Screen Recording isn't asked for; selected text works as before. To bring them back, set this to true
/// and follow the note at SCREEN_VISION_ENABLED in website/lib/limits.ts.
public enum ScreenVision {
    public static let isEnabled = false
    public static let pausedMessage = "Screen questions are paused for now."
}

// MARK: - Does this request point at something?

public enum ScreenAsk {
    public enum Need: Equatable, Sendable {
        /// An ordinary question or command: nothing from your Mac goes with it.
        case none
        /// Asks about the screen itself: take a picture.
        case screen
        /// Points at "this": the selected text if there is any, else a picture of the screen.
        case pointed
    }

    private static let screenPhrases = [#"\b(my|the) screen\b"#, #"\bon[- ]?screen\b"#, #"\bon my display\b"#, #"\bwhat am i looking at\b"#,
                                        #"\bwhat do you see\b"#, #"\bcan you see (this|that|it)\b"#, #"\blook at my\b.*\b(window|page|code|email|design)\b"#]

    private static let nouns = "error|code|message|email|mail|text|line|function|paragraph|sentence|word|question|problem|page|window|tab|site|website|article|post|picture|image|photo|chart|graph|table|design|form|document|doc|bug|warning|popup|pop-up|dialog|thread|slide|recipe|contract|invoice"
    private static let verbs = "explain|fix|debug|solve|translate|rewrite|rephrase|reword|proofread|improve|polish|shorten|simplify|summari[sz]e|answer|check|review|read|describe|analy[sz]e|reply to|respond to|look at|see"
    /// "this week", "this morning": time, not something on screen.
    private static let timeWords = "week|weekend|morning|afternoon|evening|month|year|time|monday|tuesday|wednesday|thursday|friday|saturday|sunday"

    private static let pointedPhrases = [
        "\\b(\(verbs)) (this|these)\\b(?! (\(timeWords))\\b)",
        "\\b(this|these|that) (\(nouns))s?\\b",
        #"\bhelp( me)?( out)? with this\b"#, #"\bhelp me (reply|respond|answer)\b"#,
        #"\bwhat('s| is| are) (this|these)\b(?! (week|weekend|month|year))"#, #"\bwhat does (this|these|that)\b.*\bmean\b"#,
        #"\bwhat('s| is) wrong (here|with this)\b"#, #"\b(selected|highlighted)\b"#,
        #"\b(draft|write) (me )?(a )?(reply|response)$"#,
        "\\b(tell me|more) about (this|these)\\b(?! (\(timeWords))\\b)",
        #"\bwhat does (this|these|that) say\b"#, #"\bis this (right|correct|wrong|legit|safe|a scam)\b"#,
    ]

    /// Things "this" can mean that are not on the screen: the clipboard, a folder, the song, a rule or timer.
    private static let elsewhere = [#"\b(copied|clipboard|pasteboard)\b"#, #"\b(folder|project|repo|repository|directory|codebase)\b"#,
                                    #"\b(song|track|music|playlist|album|artist)\b"#, #"\b(rule|rules|timer)\b"#]

    static func normalized(_ utterance: String) -> String {
        utterance.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
    }

    private static func matches(_ text: String, _ patterns: [String]) -> Bool {
        patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    public static func need(_ utterance: String) -> Need {
        let u = normalized(utterance)
        // A setting of the Mac, not a question about what's on it.
        if matches(u, [#"\b(lock|turn off|sleep|brighten|dim|record|share) (my |the )?screen\b"#, #"\bscreen (saver|brightness|time)\b"#]) { return .none }
        // "close this tab", "bookmark this page": something to do, not something to read.
        if matches(u, [#"^(please |can you |could you )?(close|open|bookmark|reload|refresh|pin|mute|duplicate|quit|minimi[sz]e|print) (this|that|these|the)\b"#]) { return .none }
        if matches(u, screenPhrases) { return .screen }
        if matches(u, elsewhere) { return .none }
        return matches(u, pointedPhrases) ? .pointed : .none
    }
}

// MARK: - "… and copy the fix", "… and save a note"

public struct Followups: Equatable, Sendable {
    public var copy = false
    public var saveNote = false
    /// "copy the fix / command / code": only that part is wanted, not the explanation around it.
    public var copyFixOnly = false
    public var isEmpty: Bool { !copy && !saveNote }
    public init(copy: Bool = false, saveNote: Bool = false) { self.copy = copy; self.saveNote = saveNote }

    private static let thing = "(?:it|that|this|them|the (?:fix|answer|code|result|reply|summary|translation|command|text|corrected version))"
    private static let lead = "(?:\\s*,)?\\s+(?:and then|and also|and|then)\\s+(?:also )?"
    private static let note = lead + "(?:(?:save|add|put|make|write)(?: \(thing))?(?: down)?(?: (?:as|to|in|into))?(?: a| my| the)? ?notes?(?: of \(thing))?|note \(thing) down)$"
    private static let copyIt = lead + "copy(?: \(thing))?(?: (?:to|onto) (?:my |the )?clipboard)?(?: for me)?$"

    /// The request without its trailing steps, and the steps.
    public static func split(_ utterance: String) -> (question: String, followups: Followups) {
        var text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        var out = Followups()
        while true {
            if let r = text.range(of: note, options: [.regularExpression, .caseInsensitive]), r.lowerBound > text.startIndex {
                text.removeSubrange(r); out.saveNote = true
            } else if let r = text.range(of: copyIt, options: [.regularExpression, .caseInsensitive]), r.lowerBound > text.startIndex {
                if text[r].range(of: #"\b(fix|command|code)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { out.copyFixOnly = true }
                text.removeSubrange(r); out.copy = true
            } else { break }
        }
        return out.isEmpty ? (utterance, out) : (text, out)
    }

    /// What "copy the fix" copies: the code in the reply if there is some, else the whole reply.
    public static func copyable(_ reply: String, fixOnly: Bool = false) -> String {
        var blocks: [String] = []
        var rest = Substring(reply)
        while let open = rest.range(of: "```") {
            let after = rest[open.upperBound...]
            guard let close = after.range(of: "```") else { break }
            var block = after[..<close.lowerBound]
            // Drop the language name on the opening line.
            if let nl = block.firstIndex(of: "\n"), block[..<nl].count < 20, !block[..<nl].contains(" ") { block = block[block.index(after: nl)...] }
            let code = block.trimmingCharacters(in: .newlines)
            if !code.isEmpty { blocks.append(code) }
            rest = after[close.upperBound...]
        }
        if !blocks.isEmpty { return blocks.joined(separator: "\n\n") }
        // Models often write a command inline. One inline span with a space in it is the command.
        if fixOnly {
            let commands = reply.components(separatedBy: "`").enumerated()
                .filter { $0.offset % 2 == 1 && $0.element.contains(" ") && !$0.element.contains("\n") }
                .map(\.element)
            if commands.count == 1 { return commands[0] }
        }
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - The app in front

/// Sent with a question that points at something. Capped here and again on the server.
public struct AppContext: Equatable, Sendable {
    public static let maxSelection = 4_000

    public var app: String?
    public var window: String?
    public var url: String?
    public var title: String?
    public var selection: String?

    public init(app: String? = nil, window: String? = nil, url: String? = nil, title: String? = nil, selection: String? = nil) {
        self.app = app; self.window = window; self.url = url; self.title = title; self.selection = selection
    }

    /// The request fields: trimmed, capped, secrets redacted.
    public var fields: [String: String] {
        var out: [String: String] = [:]
        func put(_ key: String, _ value: String?, _ cap: Int) {
            guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
            out[key] = String(Redactor.redact(v).prefix(cap))
        }
        put("app", app, 80)
        put("window", window, 200)
        put("title", title, 200)
        put("url", url.flatMap(Self.safeURL), 500)
        put("selection", selection, Self.maxSelection)
        return out
    }

    public var hasSelection: Bool { fields["selection"] != nil }

    /// Web addresses only, without sign-in details, query or fragment (that's where tokens live).
    public static func safeURL(_ raw: String) -> String? {
        guard var c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https", c.host?.isEmpty == false else { return nil }
        c.user = nil; c.password = nil; c.query = nil; c.fragment = nil
        return c.string
    }
}

// MARK: - What goes with a request

public struct ScreenPlan: Equatable, Sendable {
    /// Take one picture and send it.
    public var capture: Bool
    /// The request needed a picture and macOS has not allowed it: answer from text and offer to turn it on.
    public var needsAccess: Bool
    /// The request needed a picture while screen questions are paused: answer from text and say so.
    public var paused: Bool

    public init(capture: Bool, needsAccess: Bool, paused: Bool = false) { self.capture = capture; self.needsAccess = needsAccess; self.paused = paused }

    /// `asked`: the "See screen" button or shortcut was used.
    public static func decide(need: ScreenAsk.Need, asked: Bool, permitted: Bool, hasSelection: Bool,
                              enabled: Bool = ScreenVision.isEnabled) -> ScreenPlan {
        let wants = asked || need == .screen || (need == .pointed && !hasSelection)
        guard enabled else { return ScreenPlan(capture: false, needsAccess: false, paused: wants) }
        return ScreenPlan(capture: wants && permitted, needsAccess: wants && !permitted)
    }

    /// Added to the question when the picture could not be taken, so Kiki doesn't pretend to see.
    public static let blindNote = "(There is no screenshot this time, so you cannot see my screen. Do not say or imply that you can; answer from the text you have, or say you need screen access.) "
    public static let enablePrompt = "Turn on Screen Recording so Kiki can see your screen when you ask."
    /// The same for a question about the screen while screen questions are paused.
    public static let pausedNote = "(Screen questions are paused, so you cannot see my screen. Do not say or imply that you can; answer from the text you have, or say screen questions are paused.) "

    /// Under an answer given without a picture: says what Kiki used instead, so an answer built from a window title
    /// never looks as if she saw the screen.
    public static func blindNotice(context fields: [String: String]) -> String {
        "I couldn't see your screen, so I answered from \(answeredFrom(fields)). Turn on Screen Recording so Kiki can see it."
    }

    /// The same while screen questions are paused.
    public static func pausedNotice(context fields: [String: String]) -> String {
        "\(ScreenVision.pausedMessage) I answered from \(answeredFrom(fields)); select text first to ask about it."
    }

    private static func answeredFrom(_ fields: [String: String]) -> String {
        var used: [String] = []
        if fields["selection"] != nil { used.append("the text you selected") }
        if fields["url"] != nil || fields["title"] != nil { used.append("the page's title and address") }
        else if fields["window"] != nil { used.append("the window's title") }
        return used.isEmpty ? "your question alone" : used.joined(separator: " and ")
    }
}

// MARK: - The picture

/// One frame, downscaled and compressed in memory. Never written to disk.
public enum ScreenImage {
    /// Wide enough that small text in a full Retina window (a chat header, a tab title) is still readable to the model.
    public static let maxWidth = 2048
    public static let maxHeight = 1600
    public static let quality = 0.70
    /// Base64 adds a third; the server refuses a data URL over 500 KB.
    public static let maxBytes = 340 * 1024

    public static func fitted(width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        let scale = min(1, Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    /// JPEG no wider than `maxWidth` and no bigger than `maxBytes`: quality drops first, then size.
    public static func jpeg(_ image: CGImage, maxBytes: Int = ScreenImage.maxBytes) -> Data? {
        let base = fitted(width: image.width, height: image.height)
        for scale in [1.0, 0.8, 0.65, 0.5, 0.35] {
            let w = max(1, Int(Double(base.width) * scale)), h = max(1, Int(Double(base.height) * scale))
            guard let small = resized(image, width: w, height: h) else { return nil }
            for q in [quality, 0.55, 0.42] {
                if let data = encode(small, quality: q), data.count <= maxBytes { return data }
            }
        }
        return nil
    }

    private static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return c.makeImage()
    }

    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    public static func dataURL(_ jpeg: Data) -> String { "data:image/jpeg;base64," + jpeg.base64EncodedString() }
}

// MARK: - When the server says no

/// A plain sentence for every refusal, so a raw error is never shown.
public enum ServerRefusal {
    /// The server has no model key yet (/api/chat answers 503).
    public static let chatNotConfigured = "Kiki's cloud chat isn't set up yet. Commands on your Mac still work."

    public static func message(status: Int, body: Data, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        if status == 429, o["code"] as? String == "limit_reached" {
            return limit(bucket: o["bucket"] as? String ?? "", period: o["period"] as? String ?? "day", plan: o["plan"] as? String ?? "",
                         resetAt: (o["resetAt"] as? String).flatMap(date), now: now, calendar: calendar, locale: locale)
        }
        if status == 502 || status == 503, (o["error"] as? String)?.hasPrefix("license check unavailable") == true {
            return LicenseAPI.checkUnavailable
        }
        if status == 503, o["error"] as? String == "chat is not configured" { return chatNotConfigured }
        switch status {
        case 429: return "Kiki is busy right now. Try again in a moment."
        case 402, 403: return "Your license key doesn't include this. Check it in Settings \u{203A} Pro."
        case 413: return "That was too big to send. Try selecting less."
        case 503: return "Kiki's server isn't set up for that right now."
        default: return "Kiki couldn't reach her server. Check your connection and press Retry."
        }
    }

    /// True for a message that a limit was hit (retrying won't help until it resets).
    public static func isLimit(_ message: String) -> Bool { message.contains("limit reached") }

    static func limit(bucket: String, period: String, plan: String, resetAt: Date?, now: Date, calendar: Calendar, locale: Locale) -> String {
        if bucket == "burst" { return "That's a lot at once. Try again in a minute." }
        let what = bucket == "vision" ? "screen vision" : bucket == "voice" ? "voice" : "AI chat"
        var line = "\(period == "month" ? "Monthly" : "Daily") \(what) limit reached"
        if let resetAt {
            let f = DateFormatter()
            f.locale = locale; f.timeZone = calendar.timeZone
            if period == "month" {
                f.setLocalizedDateFormatFromTemplate("d MMMM")
                line += " \u{2014} resets on \(f.string(from: resetAt))"
            } else {
                // The day is counted in UTC, so say when that is here.
                f.dateStyle = .none; f.timeStyle = .short
                let midnight = calendar.component(.hour, from: resetAt) == 0 && calendar.component(.minute, from: resetAt) == 0
                line += " \u{2014} resets at \(midnight ? "midnight" : f.string(from: resetAt))"
            }
        }
        line += "."
        if plan == "basic" { line += " Upgrade to Pro for more." }
        if plan == "trial" { line += " Full Pro limits start after your trial." }
        return line
    }

    static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
}

// MARK: - Usage, for Settings

public struct UsageReport: Equatable, Sendable {
    public struct Count: Equatable, Sendable {
        public var used: Int
        public var limit: Int
        public var fraction: Double { limit > 0 ? min(1, Double(used) / Double(limit)) : 0 }
    }
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var today: Count
        public var month: Count
    }

    public var plan: String
    public var trial: Bool
    public var unlimited: Bool
    public var rows: [Row]

    /// The /api/usage reply. Buckets the plan doesn't have (Basic voice) are left out.
    public static func parse(_ data: Data) -> UsageReport? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let plan = o["plan"] as? String,
              let buckets = o["buckets"] as? [String: Any] else { return nil }
        func count(_ v: Any?) -> Count? {
            guard let c = v as? [String: Any], let used = c["used"] as? Int, let limit = c["limit"] as? Int else { return nil }
            return Count(used: used, limit: limit)
        }
        let rows = [("chat", "AI chats"), ("search", "Web look-ups"), ("vision", "Screen vision"), ("voice", "Voice characters")].compactMap { id, title -> Row? in
            guard id != "vision" || ScreenVision.isEnabled,
                  let b = buckets[id] as? [String: Any], let day = count(b["day"]), let month = count(b["month"]), day.limit > 0 else { return nil }
            return Row(id: id, title: title, today: day, month: month)
        }
        return rows.isEmpty ? nil : UsageReport(plan: plan, trial: o["trial"] as? Bool ?? false, unlimited: o["unlimited"] as? Bool ?? false, rows: rows)
    }

    public static func endpoint(besideChat chat: URL) -> URL { chat.deletingLastPathComponent().appendingPathComponent("usage") }
}

extension AISnapshot {
    /// The step detail shown while a picture of the screen is being taken and read.
    public static let lookingDetail = "Looking at your screen\u{2026}"
    public var isLooking: Bool { stage == .running && currentStep?.detail == Self.lookingDetail }
}

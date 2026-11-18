import Foundation

// MARK: - Entitlement (trial now; licence checking plugs in later without touching callers)

public enum ProStatus: Equatable, Sendable {
    /// Trial over and no licence: Pro features are locked.
    case locked
    case trial(daysLeft: Int)
    case active

    public var isUnlocked: Bool { self != .locked }

    public var label: String {
        switch self {
        case .locked: return "Trial ended"
        case .trial(let d): return d == 1 ? "Trial · 1 day left" : "Trial · \(d) days left"
        case .active: return "Pro active"
        }
    }
}

public enum ProEntitlement {
    public static let trialDays = 7

    /// `trialStart == nil` means the trial has not started yet (it starts the first time Pro is touched).
    public static func status(trialStart: Date?, licenseActive: Bool, now: Date = Date()) -> ProStatus {
        if licenseActive { return .active }
        guard let trialStart else { return .trial(daysLeft: trialDays) }
        let end = trialStart.addingTimeInterval(TimeInterval(trialDays) * 86_400)
        let left = end.timeIntervalSince(now)
        if left <= 0 { return .locked }
        return .trial(daysLeft: max(1, Int((left / 86_400).rounded(.up))))
    }
}

/// Everything Pro adds. Used for Settings rows, gating messages and the website's feature list.
public enum ProFeature: String, CaseIterable, Sendable, Identifiable {
    case voice, spokenAlerts, briefs, clipboardMemory, capture, modes, coaching, meetingBriefs, replies

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .voice: return "Kiki's voice"
        case .spokenAlerts: return "Spoken alerts"
        case .briefs: return "Morning brief & daily recap"
        case .clipboardMemory: return "Clipboard memory"
        case .capture: return "Quick capture"
        case .modes: return "Voice modes"
        case .coaching: return "Focus coaching & streaks"
        case .meetingBriefs: return "Meeting briefs & promises"
        case .replies: return "Drafted replies"
        }
    }

    public var summary: String {
        switch self {
        case .voice: return "A natural voice for everything Kiki says, instead of the basic Mac voice."
        case .spokenAlerts: return "Kiki says out loud what matters: a meeting starting, a finished timer, a low battery."
        case .briefs: return "A 20-second spoken brief when your day starts, and a recap when it ends."
        case .clipboardMemory: return "Ask “what did I copy earlier?” and Kiki finds it. Passwords and keys are never kept."
        case .capture: return "Say “remind me to call Sam at 5pm” or “note that…” and it lands in Reminders or Notes."
        case .modes: return "“Deep work” starts a focus block and quiets alerts. “Wind down” gives your recap and goes quiet."
        case .coaching: return "Tracks completed focus sessions, your streak and what a good day looks like for you."
        case .meetingBriefs: return "A heads-up before each meeting, plus reminders for things you promised."
        case .replies: return "Say “draft a reply” and Kiki writes one. Nothing is sent: you approve it and paste it."
        }
    }

    public var symbol: String {
        switch self {
        case .voice: return "waveform"
        case .spokenAlerts: return "bell.badge.fill"
        case .briefs: return "sunrise.fill"
        case .clipboardMemory: return "doc.on.clipboard.fill"
        case .capture: return "checklist"
        case .modes: return "moon.stars.fill"
        case .coaching: return "flame.fill"
        case .meetingBriefs: return "calendar.badge.clock"
        case .replies: return "arrowshape.turn.up.left.fill"
        }
    }
}

// MARK: - Kiki's personality & memory

public enum KikiPersona {
    /// Prepended to the on-device model instructions so every answer sounds like the same character.
    public static let voiceStyle = """
    You are Kiki, a small friendly ghost who lives in the Mac's notch. You are warm, brief and a little playful, \
    never gushing. You speak in plain sentences, you say "I" and "you", and you never use emojis or markdown headings.
    """

    public static func intro(name: String?) -> String {
        let hi = (name?.isEmpty == false) ? "Hi \(name!)!" : "Hi there!"
        return "\(hi) I'm Kiki. I live in your notch. I'll keep an eye on your day and tell you what matters. "
            + "Press control, option, space whenever you want to talk to me."
    }

    public static func greeting(hour: Int) -> String {
        switch hour {
        case 4..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Hey, still up"
        }
    }

    /// Short personality-flavoured confirmations so Kiki doesn't sound like a log file.
    public static func confirm(_ what: String) -> String { "Done. \(what)" }
}

/// What Kiki remembers about you between launches (small, local, deletable).
public struct KikiMemory: Codable, Equatable, Sendable {
    public var firstName: String?
    public var introducedAt: Date?
    public var lastMorningBrief: String?   // yyyy-MM-dd
    public var lastRecap: String?
    public var launches: Int = 0

    public init() {}

    public static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - Voice requests (to HeyKiki's own voice server, never straight to Cartesia)

public enum VoiceRequest {
    public static let maxCharacters = 600

    /// Plain speakable text: no markdown, no raw URLs read out letter by letter, capped in length.
    public static func speakable(_ raw: String) -> String {
        var t = raw
        t = t.replacingOccurrences(of: "https?://[^\\s)]+", with: "a link", options: .regularExpression)
        for ch in ["**", "__", "`", "#", "*", "•"] { t = t.replacingOccurrences(of: ch, with: "") }
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count <= maxCharacters { return t }
        // Cut at a sentence end when possible.
        let cut = String(t.prefix(maxCharacters))
        if let r = cut.range(of: "[.!?] ", options: [.regularExpression, .backwards]), cut.distance(from: cut.startIndex, to: r.upperBound) > 120 {
            return String(cut[..<r.lowerBound]) + "."
        }
        return cut
    }

    public static func body(text: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["text": speakable(text)])) ?? Data()
    }

    /// https anywhere, or http to this Mac for development.
    public static func isAllowedEndpoint(_ url: URL) -> Bool { OpenAIWire.isAllowedEndpoint(url) }

    public static let defaultEndpoint = URL(string: "https://heykiki.lol/api/speak")!
}

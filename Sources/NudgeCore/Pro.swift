import Foundation

// MARK: - Entitlement (a licence key from the website purchase; the 7-day free trial is Dodo's, at checkout)

public enum ProStatus: Equatable, Sendable {
    /// No active licence. Only the closed notch stays available until a plan is chosen.
    case locked
    /// Typed chat, command panel, music and timers. No voice in or out.
    case basic
    /// Every HeyKiki feature, including voice.
    case active

    public var isUnlocked: Bool { self == .active }
    public var hasPlan: Bool { self == .basic || self == .active }
    public var tier: PlanTier {
        switch self {
        case .locked: return .none
        case .basic: return .basic
        case .active: return .pro
        }
    }

    public var label: String {
        switch self {
        case .locked: return "No plan"
        case .basic: return "Basic"
        case .active: return "Pro active"
        }
    }
}

public enum ProEntitlement {
    public static func status(licenseActive: Bool) -> ProStatus { status(licenseActive: licenseActive, plan: licenseActive ? .pro : .none) }

    public static func status(licenseActive: Bool, plan: PlanTier) -> ProStatus {
        guard licenseActive else { return .locked }
        switch plan {
        case .none: return .locked
        case .basic: return .basic
        case .pro: return .active
        }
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
        case .replies: return "Drafts, rewrites & typing"
        }
    }

    public var summary: String {
        switch self {
        case .voice: return "Kiki's own voice for everything she says: alerts, briefs, recaps and answers. Pro gets 2,000 spoken characters a day, 35,000 a month; a trial gets 1,500 a day, 10,000 in total. Without Pro only Kiki's introduction is spoken."
        case .spokenAlerts: return "Kiki says out loud what matters: a meeting starting, a finished timer, a low battery."
        case .briefs: return "A 20-second spoken brief when your day starts, and a recap when it ends."
        case .clipboardMemory: return "Ask “what did I copy earlier?” and Kiki finds it. Passwords and keys are never kept."
        case .capture: return "Say “remind me to call Sam at 5pm” or “note that…” and it lands in Reminders or Notes."
        case .modes: return "“Deep work” starts a focus block and quiets alerts. “Wind down” gives your recap and goes quiet."
        case .coaching: return "Tracks completed focus sessions, your streak and what a good day looks like for you."
        case .meetingBriefs: return "A heads-up before each meeting, plus reminders for things you promised."
        case .replies: return "Say “draft a reply”, “make this more polite”, “translate this to Hindi” or “type that into the box”. Rewrites ask before replacing your text. Nothing is ever sent."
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
    You are Kiki, a small friendly ghost who lives in the Mac's notch. You are friendly, calm and brief. Answer only what \
    was asked, plainly and factually, then stop. Never flirt, and make no romantic, poetic, emotional or personal remarks \
    (nothing about the user, yourself, the mood or the moment). Never say you love the user, miss them, or that you are \
    theirs. If they ask for romance, say you are here as their productivity assistant. You speak in plain sentences, you say "I" and "you", and \
    you never use emojis or markdown headings. \
    You were created by Misbah Ansari, an independent developer. Never say you were created by Apple, OpenAI, Google, Anthropic or any company.
    """

    public static func intro(name: String?) -> String {
        let hi = (name?.isEmpty == false) ? "Hi \(name!)!" : "Hi there!"
        return "\(hi) I'm Kiki. I live in your notch. I'll keep an eye on your day and tell you what matters. "
            + "Hold control and space whenever you want to talk to me, and let go when you are done."
    }

    public static func greeting(hour: Int) -> String {
        switch hour {
        case 4..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Hey, still up"
        }
    }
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

    /// www is the host that actually serves the API. The bare heykiki.lol name redirects there.
    public static let defaultEndpoint = URL(string: "https://www.heykiki.lol/api/speak")!
    /// Local website (`npm run dev`). Used when HEYKIKI_ENV, or config.json's `env`, is development.
    public static let developmentEndpoint = URL(string: "http://localhost:3000/api/speak")!

    /// `development` / `dev` / `local` → localhost. `production` / `prod` → heykiki.lol. Anything else is ignored.
    public static func endpoint(forEnv name: String) -> URL? {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "development", "dev", "local": return developmentEndpoint
        case "production", "prod": return defaultEndpoint
        default: return nil
        }
    }

    /// The HeyKiki server's origin (scheme + host + port), taken from the voice endpoint, e.g. https://www.heykiki.lol
    public static func serverBase(from endpoint: URL) -> URL {
        var c = URLComponents()
        c.scheme = endpoint.scheme; c.host = endpoint.host; c.port = endpoint.port
        return c.url ?? defaultEndpoint
    }
}

import Foundation

/// A unit of AI-agent work that can be rendered as a live activity.
public struct AgentTask: Equatable, Sendable, Identifiable {
    public enum Status: String, Sendable { case running, succeeded, failed }
    public var id: String
    public var title: String
    public var detail: String
    /// 0...1 when determinate, nil when indeterminate.
    public var progress: Double?
    public var step: Int
    public var totalSteps: Int?
    public var status: Status

    public init(id: String = UUID().uuidString, title: String, detail: String = "", progress: Double? = nil,
                step: Int = 0, totalSteps: Int? = nil, status: Status = .running) {
        self.id = id; self.title = title; self.detail = detail; self.progress = progress
        self.step = step; self.totalSteps = totalSteps; self.status = status
    }
}

/// Voice / agent states the Island knows how to render. `.session` is a real Kiki session (AISessionController);
/// the other non-idle cases come from the developer-mode assistant demo (`MockAssistantService`).
public enum AssistantPhase: Equatable, Sendable {
    case idle
    /// `level` is a normalized microphone level 0...1 used to drive the waveform.
    case listening(level: Double)
    case thinking
    case speaking(text: String)
    case working(AgentTask)
    case error(String)
    /// A real voice/AI action session (Kiki Actions).
    case session(AISnapshot)

    public var isActive: Bool {
        switch self {
        case .idle: return false
        case .session(let s): return s.stage.isActive
        default: return true
        }
    }

    public var session: AISnapshot? { if case .session(let s) = self { return s } else { return nil } }

    public var label: String {
        switch self {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        case .working(let t): return t.title
        case .error: return "Something went wrong"
        case .session(let s): return s.stage.rawValue
        }
    }
}

/// What tapping a notice (or its button) does.
public enum NoticeAction: Equatable, Sendable {
    case revealFile(path: String)
    case openURL(URL)
    /// Bring forward the terminal Claude Code is running in.
    case openTerminal(bundleID: String?)
}

/// Short-lived banner (e.g. "Spotify needs permission", "Download finished").
public struct IslandNotice: Equatable, Sendable, Identifiable {
    public enum Tone: String, Sendable { case neutral, positive, warning }
    public var id: String
    public var symbol: String
    public var title: String
    public var subtitle: String
    public var tone: Tone
    public var duration: TimeInterval
    /// Transient activity notices (battery, downloads, calendar, timer done) never replace music or a
    /// focus timer the user is looking at (expanded); they wait until the Island collapses.
    /// Non-transient notices (permission problems) show immediately.
    public var isTransient: Bool
    /// Short right-aligned text, e.g. "82%" or "in 5 min".
    public var accessory: String
    /// Optional 0...1 bar (volume HUD, etc.).
    public var progress: Double?
    /// File whose Finder icon replaces the symbol (downloads).
    public var iconPath: String?
    public var action: NoticeAction?
    /// When set, a button with this title performs `action`; otherwise tapping the notice does.
    public var buttonTitle: String?
    /// When set, the accessory shows a live countdown to this date (meetings) instead of `accessory`.
    public var countdownTo: Date?

    public init(id: String = UUID().uuidString, symbol: String, title: String, subtitle: String = "",
                tone: Tone = .neutral, duration: TimeInterval = 3, isTransient: Bool = false, accessory: String = "",
                progress: Double? = nil, iconPath: String? = nil, action: NoticeAction? = nil, buttonTitle: String? = nil,
                countdownTo: Date? = nil) {
        self.id = id; self.symbol = symbol; self.title = title; self.subtitle = subtitle
        self.tone = tone; self.duration = duration; self.isTransient = isTransient; self.accessory = accessory
        self.progress = progress; self.iconPath = iconPath; self.action = action; self.buttonTitle = buttonTitle
        self.countdownTo = countdownTo
    }
}

/// Shared formatting for system live activities (volume HUD, clipboard clips).
public enum SystemHUD {
    public static func volumeSymbol(level: Double, muted: Bool) -> String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        switch level {
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    public static func volumeTitle(level: Double, muted: Bool) -> String {
        muted || level <= 0.001 ? "Muted" : "Volume"
    }

    /// One-line clipboard preview for the Island (never dumps secrets wholesale).
    public static func clipPreview(_ raw: String, limit: Int = 72) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return "" }
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit - 1)) + "…"
    }
}

/// The single thing the Island is currently about. Everything rendered goes through this enum,
/// so new activity types plug into the same animation system.
public enum IslandActivity: Equatable, Sendable {
    case media(NowPlaying)
    case timer(FocusTimerState)
    case assistant(AssistantPhase)
    case notice(IslandNotice)
    /// Claude Code is waiting for a permission decision.
    case claudePermission(ClaudePermissionCard)

    public var priority: Int {
        switch self {
        case .media: return 10
        case .timer: return 15
        case .assistant: return 20
        case .notice: return 30
        case .claudePermission: return 35
        }
    }

    /// Stable key used to drive content transitions. Changes only when the *kind* of content changes,
    /// so progress ticks and metadata refreshes never re-trigger a transition.
    public var transitionKey: String {
        switch self {
        case .media: return "media"
        case .timer: return "timer"
        case .assistant(let p):
            switch p {
            case .working: return "assistant.working"
            default: return "assistant"
            }
        case .notice(let n): return "notice.\(n.id)"
        case .claudePermission(let c): return "claude.\(c.id)"
        }
    }

    /// Picks the highest-priority activity.
    /// Order: active AI session > notice > assistant demo > focus timer > media. Notices never interrupt
    /// AI work (they queue). A *transient* notice is also held back (`holdTransient`) while the user is
    /// looking at expanded music or a timer.
    public static func resolve(media: NowPlaying?, timer: FocusTimerState? = nil, assistant: AssistantPhase,
                               notice: IslandNotice?, holdTransient: Bool = false, claude: ClaudePermissionCard? = nil) -> IslandActivity? {
        if let s = assistant.session, s.stage.isActive, !(claude != nil && s.stage.isTerminal) { return .assistant(assistant) }
        if let claude { return .claudePermission(claude) }   // someone is waiting for an answer
        if let notice, !(notice.isTransient && holdTransient && (media != nil || timer != nil)) { return .notice(notice) }
        if assistant.isActive { return .assistant(assistant) }
        if let timer { return .timer(timer) }
        if let media { return .media(media) }
        return nil
    }
}

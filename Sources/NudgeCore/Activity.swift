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

/// Voice / agent states the Island knows how to render. The live AI is not wired up yet;
/// a future `AssistantService` implementation only needs to emit these.
public enum AssistantPhase: Equatable, Sendable {
    case idle
    /// `level` is a normalized microphone level 0...1 used to drive the waveform.
    case listening(level: Double)
    case thinking
    case speaking(text: String)
    case working(AgentTask)
    case error(String)

    public var isActive: Bool { if case .idle = self { return false } else { return true } }

    public var label: String {
        switch self {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        case .working(let t): return t.title
        case .error: return "Something went wrong"
        }
    }
}

/// Short-lived banner (e.g. "Browser connected", "Spotify needs permission").
public struct IslandNotice: Equatable, Sendable, Identifiable {
    public enum Tone: String, Sendable { case neutral, positive, warning }
    public var id: String
    public var symbol: String
    public var title: String
    public var subtitle: String
    public var tone: Tone
    public var duration: TimeInterval

    public init(id: String = UUID().uuidString, symbol: String, title: String, subtitle: String = "",
                tone: Tone = .neutral, duration: TimeInterval = 3) {
        self.id = id; self.symbol = symbol; self.title = title; self.subtitle = subtitle
        self.tone = tone; self.duration = duration
    }
}

/// The single thing the Island is currently about. Everything rendered goes through this enum,
/// so new activity types (timers, AI tasks, calls...) plug into the same animation system.
public enum IslandActivity: Equatable, Sendable {
    case media(NowPlaying)
    case assistant(AssistantPhase)
    case notice(IslandNotice)

    public var priority: Int {
        switch self {
        case .media: return 10
        case .assistant: return 20
        case .notice: return 30
        }
    }

    /// Stable key used to drive content transitions. Changes only when the *kind* of content changes,
    /// so progress ticks and metadata refreshes never re-trigger a transition.
    public var transitionKey: String {
        switch self {
        case .media: return "media"
        case .assistant(let p):
            switch p {
            case .working: return "assistant.working"
            default: return "assistant"
            }
        case .notice(let n): return "notice.\(n.id)"
        }
    }

    /// Picks the highest-priority activity. Notices interrupt briefly, an active assistant beats media.
    public static func resolve(media: NowPlaying?, assistant: AssistantPhase, notice: IslandNotice?) -> IslandActivity? {
        if let notice { return .notice(notice) }
        if assistant.isActive { return .assistant(assistant) }
        if let media { return .media(media) }
        return nil
    }
}

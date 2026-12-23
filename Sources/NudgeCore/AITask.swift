import Foundation

// MARK: - Task model rendered by the Island

public enum StepStatus: String, Sendable, Equatable {
    case pending, running, completed, failed, awaitingApproval, cancelled
}

public struct TaskStep: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var status: StepStatus
    public var detail: String
    public init(id: String, title: String, status: StepStatus = .pending, detail: String = "") {
        self.id = id; self.title = title; self.status = status; self.detail = detail
    }
}

public enum AIStage: String, Sendable, Equatable {
    case idle, listening, transcribing, thinking, planning, running, needsApproval, completed, failed, cancelled

    /// Stages where the Island should show AI work (outranks music, timer and passive notices).
    public var isActive: Bool { self != .idle }
    public var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
    /// Stages where work is in flight (a compact progress ring is shown when collapsed).
    public var isBusy: Bool { [.thinking, .planning, .running].contains(self) }
}

public struct DiffLine: Equatable, Sendable {
    public enum Kind: String, Sendable { case context, added, removed }
    public var kind: Kind
    public var text: String
    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
}

public struct ApprovalRequest: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// Write one file inside the selected project.
        case writeFile
        /// Send the shown context to a non-local provider.
        case sendContext
        /// Pro: add a reminder / note / promise Kiki understood from the request.
        case capture
        /// Pro: a drafted reply the user may copy (HeyKiki never sends messages).
        case copyReply
        /// Pro: replace the user's selected text in another app with a rewritten version (⌘Z undoes it).
        case replaceText
        /// Pro: save a standing rule ("when X, do Y"). Always asks: it keeps running by itself afterwards.
        case saveRule
        /// Pro: run one of the user's macOS Shortcuts.
        case runShortcut
        /// Pro: type into another app and/or press Return there (send), as asked by voice.
        case controlApp
        /// Pro: add an event to Calendar on this Mac.
        case addEvent
        /// Pro: send the email draft Kiki opened in Mail (only when the user asked to send).
        case sendMail
    }
    public var kind: Kind
    public var stepID: String
    public var title: String
    /// File name (writeFile) or provider host (sendContext).
    public var subject: String
    public var explanation: String
    public var diff: [DiffLine]
    /// Full path for writes; the preview text for sendContext.
    public var payload: String
    public init(kind: Kind, stepID: String, title: String, subject: String, explanation: String,
                diff: [DiffLine] = [], payload: String = "") {
        self.kind = kind; self.stepID = stepID; self.title = title; self.subject = subject
        self.explanation = explanation; self.diff = diff; self.payload = payload
    }
}

public struct AIResult: Equatable, Sendable {
    public var title: String
    public var body: String
    /// When set, "View result" reveals this file instead of opening the result panel.
    public var filePath: String?
    /// A reply from Kiki: the card offers Copy, Insert and Save as note.
    public var isAnswer = false
    /// The request wanted to see the screen and macOS hasn't allowed it: the card offers to turn it on.
    public var needsScreenAccess = false
    /// With `needsScreenAccess`: what Kiki answered from instead of a picture (`ScreenPlan.blindNotice`).
    public var screenAccessNote: String?
    /// Things to pick from: nothing is opened until one is chosen.
    public var choices: [KikiChoice] = []
    /// "Do you want me to set a reminder?": the card offers yes and no.
    public var offer: ReminderOffer?
    /// The pages an answer from the web came from: links under it.
    public var sources: [WebSource] = []
    public init(title: String, body: String, filePath: String? = nil) {
        self.title = title; self.body = body; self.filePath = filePath
    }
}

/// Immutable snapshot of a voice/AI session. The Island renders only this.
public struct AISnapshot: Equatable, Sendable {
    public var id: String = UUID().uuidString
    public var stage: AIStage = .idle
    public var level: Double = 0
    public var transcript: String = ""
    public var plan: String = ""
    public var steps: [TaskStep] = []
    public var approval: ApprovalRequest?
    public var result: AIResult?
    public var errorMessage: String?
    public var retryable = false
    public var provider: String = ""
    public var activeApp: String?
    /// Keyboard fallback: the user is typing the request instead of speaking.
    public var typing = false
    /// The list still on the table while she listens for which one you want.
    public var listed: [KikiChoice] = []

    public init() {}

    public var completedSteps: Int { steps.filter { $0.status == .completed }.count }
    public var progress: Double? {
        guard !steps.isEmpty else { return nil }
        return Double(completedSteps) / Double(steps.count)
    }
    public var currentStep: TaskStep? {
        steps.first { $0.status == .running || $0.status == .awaitingApproval || $0.status == .failed }
            ?? steps.last { $0.status == .completed }
    }
    public var failedStep: TaskStep? { steps.first { $0.status == .failed } }
}

public enum TaskEvent: Equatable, Sendable {
    case startListening(activeApp: String?)
    /// Switch to the keyboard fallback (mic stops, nothing is transcribed).
    case beginTyping(activeApp: String?)
    case level(Double)
    case partialTranscript(String)
    case finalTranscript(String)
    /// Text request (keyboard fallback) skips listening.
    case submitText(String, activeApp: String?)
    case plan(summary: String, steps: [TaskStep], provider: String)
    case stepStarted(String, detail: String)
    /// The step is still running, and now does this.
    case stepProgress(String, detail: String)
    case stepCompleted(String, detail: String)
    case stepFailed(String, message: String, recoverable: Bool)
    case requestApproval(ApprovalRequest)
    case approved
    case rejected
    case complete(AIResult)
    case fail(String, recoverable: Bool)
    case retry
    case cancel
    case reset
}

public struct TaskTransitionError: Error, Equatable, CustomStringConvertible {
    public var from: AIStage
    public var event: String
    public var description: String { "illegal \(event) in \(from.rawValue)" }
}

/// Pure state machine for one AI session. Every UI state comes from applying real events.
public struct TaskMachine: Sendable {
    public private(set) var snapshot = AISnapshot()
    public init() {}

    private func illegal(_ e: TaskEvent) -> TaskTransitionError {
        TaskTransitionError(from: snapshot.stage, event: String(describing: e).components(separatedBy: "(").first ?? "")
    }

    public mutating func apply(_ e: TaskEvent) throws {
        var s = snapshot
        let stage = s.stage
        switch e {
        case .startListening(let app):
            guard stage == .idle || stage.isTerminal else { throw illegal(e) }
            s = AISnapshot(); s.stage = .listening; s.activeApp = app
        case .beginTyping(let app):
            guard stage == .idle || stage.isTerminal || stage == .listening || stage == .transcribing else { throw illegal(e) }
            let keepApp = s.activeApp
            s = AISnapshot(); s.stage = .listening; s.typing = true; s.activeApp = app ?? keepApp
        case .submitText(let text, let app):
            guard stage == .idle || stage.isTerminal || stage == .listening || stage == .transcribing else { throw illegal(e) }
            let keepApp = s.activeApp
            s = AISnapshot(); s.stage = .thinking; s.transcript = text; s.activeApp = app ?? keepApp
        case .level(let l):
            guard stage == .listening || stage == .transcribing else { throw illegal(e) }
            s.level = max(0, min(1, l))
        case .partialTranscript(let t):
            guard stage == .listening || stage == .transcribing else { throw illegal(e) }
            s.transcript = t
            if !t.isEmpty { s.stage = .transcribing }
        case .finalTranscript(let t):
            guard stage == .listening || stage == .transcribing else { throw illegal(e) }
            s.transcript = t; s.level = 0; s.stage = .thinking
        case .plan(let summary, let steps, let provider):
            guard stage == .thinking else { throw illegal(e) }
            s.plan = summary; s.steps = steps; s.provider = provider; s.stage = .planning
        case .stepStarted(let id, let detail):
            guard stage == .planning || stage == .running, let i = s.steps.firstIndex(where: { $0.id == id }) else { throw illegal(e) }
            guard s.steps[i].status == .pending else { throw illegal(e) }
            s.steps[i].status = .running; s.steps[i].detail = detail; s.stage = .running
        case .stepProgress(let id, let detail):
            guard stage == .running, let i = s.steps.firstIndex(where: { $0.id == id }), s.steps[i].status == .running else { throw illegal(e) }
            s.steps[i].detail = detail
        case .stepCompleted(let id, let detail):
            guard stage == .running, let i = s.steps.firstIndex(where: { $0.id == id }), s.steps[i].status == .running else { throw illegal(e) }
            s.steps[i].status = .completed; if !detail.isEmpty { s.steps[i].detail = detail }
        case .stepFailed(let id, let message, let recoverable):
            guard stage == .running || stage == .planning, let i = s.steps.firstIndex(where: { $0.id == id }) else { throw illegal(e) }
            s.steps[i].status = .failed; s.steps[i].detail = message
            s.stage = .failed; s.errorMessage = message; s.retryable = recoverable
        case .requestApproval(let req):
            guard stage == .running, let i = s.steps.firstIndex(where: { $0.id == req.stepID }), s.steps[i].status == .running else { throw illegal(e) }
            s.steps[i].status = .awaitingApproval; s.approval = req; s.stage = .needsApproval
        case .approved:
            guard stage == .needsApproval, let req = s.approval, let i = s.steps.firstIndex(where: { $0.id == req.stepID }) else { throw illegal(e) }
            s.steps[i].status = .running; s.approval = nil; s.stage = .running
        case .rejected:
            guard stage == .needsApproval, let req = s.approval, let i = s.steps.firstIndex(where: { $0.id == req.stepID }) else { throw illegal(e) }
            s.steps[i].status = .cancelled; s.steps[i].detail = "Not approved"; s.approval = nil
            s.stage = .cancelled; s.errorMessage = "Cancelled. No changes were made."
        case .complete(let r):
            guard stage == .running || stage == .planning else { throw illegal(e) }
            guard !s.steps.contains(where: { $0.status == .running || $0.status == .awaitingApproval }) else { throw illegal(e) }
            s.result = r; s.stage = .completed
        case .fail(let message, let recoverable):
            guard stage.isActive && !stage.isTerminal else { throw illegal(e) }
            for i in s.steps.indices where s.steps[i].status == .running { s.steps[i].status = .failed; s.steps[i].detail = message }
            s.stage = .failed; s.errorMessage = message; s.retryable = recoverable
        case .retry:
            guard stage == .failed, s.retryable else { throw illegal(e) }
            // Only the failed step goes back to pending; completed steps keep their results.
            for i in s.steps.indices where s.steps[i].status == .failed { s.steps[i].status = .pending; s.steps[i].detail = "" }
            s.errorMessage = nil; s.retryable = false
            s.stage = s.steps.isEmpty ? .thinking : .running
        case .cancel:
            guard stage.isActive && !stage.isTerminal else { throw illegal(e) }
            for i in s.steps.indices where [.running, .pending, .awaitingApproval].contains(s.steps[i].status) { s.steps[i].status = .cancelled }
            s.approval = nil; s.level = 0; s.stage = .cancelled; s.errorMessage = "Cancelled"
        case .reset:
            s = AISnapshot()
        }
        snapshot = s
    }
}

// MARK: - Priority

public enum IslandPriority {
    /// Passive notices are queued (never shown) while an AI session is active.
    public static func noticeMayShow(aiStage: AIStage) -> Bool { !aiStage.isActive }
}

/// Which approval cards may offer "Always allow". Writing files and sending text to a cloud model are never skipped.
public enum ApprovalPolicy {
    public static func canAlwaysAllow(_ kind: ApprovalRequest.Kind) -> Bool {
        switch kind {
        case .capture, .copyReply, .replaceText, .runShortcut, .controlApp, .addEvent, .sendMail: return true
        case .writeFile, .sendContext, .saveRule: return false
        }
    }

    /// What "Always allow" means for each kind, in plain words (shown in Settings and on the card's tooltip).
    public static func explanation(_ kind: ApprovalRequest.Kind) -> String {
        switch kind {
        case .capture: return "Add reminders and notes without asking"
        case .copyReply: return "Copy drafted replies and results to the clipboard without asking"
        case .replaceText: return "Replace my selected text without asking (⌘Z undoes it)"
        case .runShortcut: return "Run my Shortcuts when I ask, without asking"
        case .controlApp: return "Type and press Return in apps when I ask, without asking"
        case .addEvent: return "Add events to my calendar when I ask, without asking"
        case .sendMail: return "Send emails I ask Kiki to send, without asking (drafts never send)"
        case .saveRule: return "Save rules (always asks)"
        case .writeFile: return "Write files (always asks)"
        case .sendContext: return "Send text to a cloud model (always asks)"
        }
    }
}

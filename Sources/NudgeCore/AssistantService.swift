import Foundation

/// Contract for the Island's scripted assistant demo (developer mode: `MockAssistantService`). Real Kiki sessions run in
/// `AISessionController` and reach the Island as `AssistantPhase.session`. The Island only observes `phase`.
@MainActor
public protocol AssistantService: AnyObject {
    var isAvailable: Bool { get }
    var phase: AssistantPhase { get }
    /// Called on the main actor whenever `phase` changes.
    var onPhaseChange: ((AssistantPhase) -> Void)? { get set }
    func startListening()
    func stopListening()
    func submit(prompt: String)
    func cancel()
}

/// Legacy configuration placeholders (HEYKIKI_AI_* and config.json "assistant"). Kiki's real provider settings live in
/// Settings › Kiki voice; nothing here makes network calls.
public struct AssistantConfiguration: Sendable, Equatable {
    public var provider: String      // e.g. "openai", "anthropic", "local" (placeholder)
    public var model: String         // placeholder
    public var apiKeyEnvVar: String  // name of the env var that will hold the key; the key itself is never stored in the repo
    public var endpoint: URL?

    public init(provider: String = "none", model: String = "", apiKeyEnvVar: String = "HEYKIKI_AI_API_KEY", endpoint: URL? = nil) {
        self.provider = provider; self.model = model; self.apiKeyEnvVar = apiKeyEnvVar; self.endpoint = endpoint
    }

    public var isConfigured: Bool { provider != "none" && !provider.isEmpty }
}

/// Outside developer mode: no demo assistant, so the Island never shows the demo states.
@MainActor
public final class NoopAssistantService: AssistantService {
    public init() {}
    public var isAvailable: Bool { false }
    public private(set) var phase: AssistantPhase = .idle
    public var onPhaseChange: ((AssistantPhase) -> Void)?
    public func startListening() {}
    public func stopListening() {}
    public func submit(prompt: String) {}
    public func cancel() {}
}

/// Scripted assistant used to design and test the Island's AI states without any AI service.
/// listening (animated level) -> thinking -> working (3 steps) -> speaking -> idle.
@MainActor
public final class MockAssistantService: AssistantService {
    public init() {}
    public var isAvailable: Bool { true }
    public private(set) var phase: AssistantPhase = .idle {
        didSet { if phase != oldValue { onPhaseChange?(phase) } }
    }
    public var onPhaseChange: ((AssistantPhase) -> Void)?
    private var script: Task<Void, Never>?

    public func startListening() {
        cancel()
        script = Task { @MainActor [weak self] in
            await self?.runScript(prompt: nil)
        }
    }

    public func stopListening() {
        if case .listening = phase { phase = .thinking }
    }

    public func submit(prompt: String) {
        cancel()
        script = Task { @MainActor [weak self] in
            await self?.runScript(prompt: prompt)
        }
    }

    public func cancel() {
        script?.cancel()
        script = nil
        phase = .idle
    }

    private func runScript(prompt: String?) async {
        func pause(_ s: Double) async -> Bool {
            try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
            return !Task.isCancelled
        }
        if prompt == nil {
            for i in 0..<24 {
                phase = .listening(level: 0.35 + 0.65 * abs(sin(Double(i) * 0.7)))
                guard await pause(0.1) else { return }
            }
        }
        phase = .thinking
        guard await pause(1.4) else { return }
        let steps = ["Reading your calendar", "Drafting a summary", "Checking for conflicts"]
        for (i, step) in steps.enumerated() {
            phase = .working(AgentTask(id: "mock-task", title: "Planning your afternoon", detail: step,
                                       progress: Double(i) / Double(steps.count), step: i + 1, totalSteps: steps.count))
            guard await pause(1.1) else { return }
        }
        phase = .working(AgentTask(id: "mock-task", title: "Planning your afternoon", detail: "Done",
                                   progress: 1, step: steps.count, totalSteps: steps.count, status: .succeeded))
        guard await pause(0.9) else { return }
        phase = .speaking(text: "You're free after 3 PM. I moved your review to 4:30.")
        guard await pause(3.2) else { return }
        phase = .idle
    }
}

import Foundation
import NudgeCore

// MARK: - Kiki answers questions

extension AISessionController {
    /// An answer HeyKiki already knows (who made Kiki, the time or date): shown and said as it is, no model involved.
    func runFixedAnswer(_ line: String, detail: String) async {
        let question = data.utterance
        plan = [PlannedStep(step: TaskStep(id: "about", title: "Answer"), startDetail: detail) { s in
            s.chat.add(question: question, answer: line)
            s.data.output = line
            s.data.result = AIResult(title: "Kiki", body: line)
            s.data.spoken = (s.requestWasSpoken || s.prefs.aiSpeakResponses) ? line : ""
            return "Done"
        }]
        send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    func runChat(provider: LLMProvider, availability: ProviderAvailability) async {
        // "Who made you?": a fixed answer, not the model's guess.
        if let line = KikiIdentity.answer(for: data.utterance) { await runFixedAnswer(line, detail: "About Kiki"); return }
        let question = data.utterance
        let prompt = Redactor.redact(chat.prompt(for: question))
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        plan = [PlannedStep(step: TaskStep(id: "answer", title: "Think it over"), startDetail: "Thinking…") { s in
            var reply = await s.cloudChat(prompt: prompt)
            if reply == nil {
                s.lastPlanSource = "chat-apple"
                let apple = AppleOnDeviceProvider()
                if (await apple.availability()).isAvailable {
                    reply = ChatPrompt.clean(try await apple.complete(instructions: ChatPrompt.instructions, prompt: prompt))
                } else if availability.isAvailable {
                    reply = ChatPrompt.clean(try await provider.complete(instructions: ChatPrompt.instructions, prompt: prompt))
                }
            }
            guard var reply, !reply.isEmpty else {
                throw StepFailure(message: "I couldn't come up with an answer. Press Retry.", recoverable: true)
            }
            if ChatPrompt.needsLiveData(question) && !reply.lowercased().contains("can't") && !reply.lowercased().contains("cannot") {
                reply += " I can't check live information, so double-check that."
            }
            s.chat.add(question: question, answer: reply)
            s.data.output = reply
            s.data.result = AIResult(title: "Kiki", body: reply)
            s.data.spoken = speakAloud ? ChatPrompt.spoken(reply) : ""
            return "Done"
        }]
        send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
        try? await Task.sleep(nanoseconds: 300_000_000)
        await runSteps()
    }

    /// Streams /api/chat. Nil means fall back (no token in time, error, rate limit, offline). Never shown to the user.
    /// Tokens are collected only; Kiki's voice starts after the answer card opens.
    private func cloudChat(prompt: String) async -> String? {
        let headers = chatHeaders()
        let endpoint = chatEndpoint
        let cloud = HeyKikiChatProvider(endpoint: endpoint, extraHeaders: { headers })
        guard (await cloud.availability()).isAvailable else { return nil }
        let flag = FirstToken()
        do {
            return try await withThrowingTaskGroup(of: String?.self) { group in
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(ChatRequest.firstTokenTimeout * 1_000_000_000))
                    if flag.expire() { throw ChatTimeout.firstToken }
                    return nil
                }
                group.addTask {
                    let cloud = HeyKikiChatProvider(endpoint: endpoint, extraHeaders: { headers })
                    var full = ""
                    do {
                        for try await part in cloud.stream(prompt: prompt) {
                            try Task.checkCancellation()
                            if !flag.mark() { throw ChatTimeout.firstToken }
                            full += part
                        }
                        let cleaned = ChatPrompt.clean(full)
                        return cleaned.isEmpty ? nil : cleaned
                    } catch {
                        if flag.seen {
                            let cleaned = ChatPrompt.clean(full)
                            return cleaned.isEmpty ? nil : cleaned
                        }
                        throw error
                    }
                }
                var reply: String?
                while let r = try await group.next() {
                    if let r { reply = r }
                }
                group.cancelAll()
                return reply
            }
        } catch {
            Log.app.info("cloud chat using on-device fallback")
            return nil
        }
    }
}

private final class FirstToken: @unchecked Sendable {
    private let lock = NSLock()
    private var seenFlag = false
    private var expired = false

    /// Cloud won. False if the first-token timeout already claimed the fallback.
    func mark() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if expired { return false }
        seenFlag = true
        return true
    }

    /// Timeout won. False if a token already arrived.
    func expire() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if seenFlag { return false }
        expired = true
        return true
    }

    var seen: Bool {
        lock.lock(); defer { lock.unlock() }
        return seenFlag
    }
}

private enum ChatTimeout: Error { case firstToken }

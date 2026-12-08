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
                    // Your own provider. One that isn't on this Mac still needs your OK first, as before.
                    if !provider.kind.isLocal { _ = try await s.confirmSend(prompt, to: provider, stepID: "answer") }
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
        let raw = await ChatRace.collect(firstTokenTimeout: ChatRequest.firstTokenTimeout) {
            cloud.stream(prompt: prompt)
        }
        guard let raw else {
            Log.app.info("cloud chat using on-device fallback")
            return nil
        }
        let cleaned = ChatPrompt.clean(raw)
        if cleaned.isEmpty { Log.app.info("cloud chat empty; using on-device fallback") }
        return cleaned.isEmpty ? nil : cleaned
    }
}

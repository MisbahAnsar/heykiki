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
        guard availability.isAvailable else { send(.fail(availability.reason ?? "The model is unavailable.", recoverable: true)); return }
        let question = data.utterance
        let remote = !provider.kind.isLocal
        let prompt: @MainActor (AISessionController) -> String = { s in Redactor.redact(s.chat.prompt(for: question)) }
        var steps: [PlannedStep] = []
        if remote {
            steps.append(PlannedStep(step: TaskStep(id: "review", title: "Review what will be sent"), startDetail: "To \(provider.destination)") { s in
                try await s.confirmSend(prompt(s), to: provider)
            })
        }
        steps.append(PlannedStep(step: TaskStep(id: "answer", title: "Think it over with \(provider.displayName)"), startDetail: "Thinking…") { s in
            var reply = ChatPrompt.clean(try await provider.complete(instructions: ChatPrompt.instructions, prompt: prompt(s)))
            guard !reply.isEmpty else { throw StepFailure(message: "I couldn't come up with an answer. Press Retry.", recoverable: true) }
            if ChatPrompt.needsLiveData(question) && !reply.lowercased().contains("can't") && !reply.lowercased().contains("cannot") {
                reply += " I can't check live information, so double-check that."
            }
            s.chat.add(question: question, answer: reply)
            s.data.output = reply
            s.data.result = AIResult(title: "Kiki", body: reply)
            // Spoken answers: always when you spoke the question; for typed questions only if "Speak responses aloud" is on.
            s.data.spoken = (s.requestWasSpoken || s.prefs.aiSpeakResponses) ? ChatPrompt.spoken(reply) : ""
            return "Done"
        })
        plan = steps
        send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: provider.displayName))
        try? await Task.sleep(nanoseconds: 300_000_000)
        await runSteps()
    }
}

import Foundation
import NudgeCore

// MARK: - "Where's the export button?": Kiki rings it on screen

extension AISessionController {
    /// Finds the control through Accessibility and rings it. When it can't be found, she says so plainly and the
    /// question goes on to the usual text answer, with nothing drawn.
    func runPoint(_ ask: PointRequest, provider: LLMProvider, availability: ProviderAvailability) async {
        let question = data.utterance
        let app = front ?? ContextReader.frontApp()
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        let outcome = await PointFinder.find(ask, app: app)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .found(let match, _, let owner, let forward):
            let lead = forward ? "I brought \(owner ?? "the app") forward. " : owner.map { $0 != app?.name ? "It's in \($0). " : "" } ?? ""
            let line = lead + PointAnswer.found(match.candidate, explain: ask.explain, app: owner ?? app?.name)
            plan = [PlannedStep(step: TaskStep(id: "point", title: "Point at it"), startDetail: app?.name ?? "This Mac") { s in
                PointerOverlay.shared.show(axFrame: match.candidate.frame)
                s.remember(question: question, answer: line)
                s.data.output = line
                var result = AIResult(title: "Kiki", body: line)
                result.isAnswer = true
                s.data.result = result
                s.answerApp = s.front
                s.data.spoken = speakAloud ? line : ""
                return "Done"
            }]
            send(.plan(summary: "Point at it", steps: plan.map(\.step), provider: "This Mac"))
            await runSteps()
        case .miss(let why, _) where why != .notTrusted && !why.isNothingExposed:
            // Say where she looked; never a chat reply like "Grok Build is open".
            await runFixedAnswer(PointAnswer.miss(why), detail: "This Mac")
        case .miss(let why, _):
            lastPlanSource = "point-miss"
            data.answerNote = PointAnswer.miss(why)
            await runChat(provider: provider, availability: availability)
        }
    }
}

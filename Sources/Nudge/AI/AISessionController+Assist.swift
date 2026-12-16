import AppKit
import NudgeCore

// MARK: - Lists to pick from, and offering a reminder

extension AISessionController {
    /// "Open the second one", "yes", "make it 9": the answer to a list or a question she asked. False leaves the
    /// request to the usual routing.
    func runPendingAnswer(provider: LLMProvider, availability: ProviderAvailability) async -> Bool {
        let text = data.utterance
        if let pending = pendingOffer {
            pendingOffer = nil
            if Date().timeIntervalSince(pending.at) < ReminderOffer.lifetime, let reply = OfferReply.parse(text, offer: pending.offer) {
                lastPlanSource = "offer-answer"
                await runOfferAnswer(pending.offer, reply)
                return true
            }
        }
        if let pending = pendingChoices, Date().timeIntervalSince(pending.at) < KikiChoices.lifetime,
           let pick = ChoicePick.parse(text, choices: pending.list) {
            // A bare "no" or "cancel" only means this list while it is fresh.
            if pick == .cancel, Date().timeIntervalSince(pending.at) > 90 { return false }
            lastPlanSource = "pick"
            await runPick(pick, from: pending.list)
            return true
        }
        if ChoicePick.isAboutAList(text) {
            lastPlanSource = "pick"
            await runFixedAnswer("I don't have a list open right now. Tell me what you're looking for.", detail: "Options")
            return true
        }
        return false
    }

    private func runPick(_ pick: ChoicePick, from list: [KikiChoice]) async {
        if pick == .cancel {
            pendingChoices = nil
            await runFixedAnswer("Okay, I won't open anything.", detail: "Options")
            return
        }
        var picked: [KikiChoice] = list
        var browser: String?
        if case .open(let i, let b) = pick { picked = [list[i]]; browser = b }
        let title = picked.count == 1 ? "Open \(picked[0].name)" : "Open all \(picked.count)"
        plan = [PlannedStep(step: TaskStep(id: "open", title: title), startDetail: "Your browser") { s in
            s.data.keepLast = true
            guard let runner = s.runner else { throw StepFailure(message: "Mac control isn't available in this build.", recoverable: false) }
            for c in picked {
                try Task.checkCancellation()
                guard let url = URL(string: c.url) else { continue }
                do { try await runner.open(url, browser: browser) }
                catch let e as MacControlError { throw StepFailure(message: e.description, recoverable: false) }
            }
            let line = picked.count == 1 ? "Opening \(picked[0].name)." : "Opening all \(picked.count)."
            s.data.result = AIResult(title: "Kiki", body: line)
            s.data.spoken = s.requestWasSpoken || s.prefs.aiSpeakResponses ? line : ""
            return "Opened"
        }]
        send(.plan(summary: title, steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    private func runOfferAnswer(_ offer: ReminderOffer, _ reply: OfferReply) async {
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        guard case .yes(let due) = reply else {
            await runFixedAnswer("Okay, no reminder.", detail: "Reminder")
            return
        }
        var set = offer
        set.due = due
        plan = [PlannedStep(step: TaskStep(id: "remind", title: "Set the reminder"), startDetail: "Reminders") { s in
            s.data.keepLast = true
            guard let pro = s.pro else { throw StepFailure(message: "Reminders aren't available in this build.", recoverable: false) }
            do {
                let done = try await pro.perform(QuickCapture(kind: .reminder, title: set.title, due: set.due))
                s.data.result = AIResult(title: done, body: "\(set.title)\nWhen: \(set.when())")
                s.data.spoken = speakAloud ? "Okay, I'll remind you \(set.when())." : ""
                return "Set"
            } catch let e as ProController.CaptureError {
                throw StepFailure(message: e.description, recoverable: true)
            }
        }]
        send(.plan(summary: "Set a reminder", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    /// "I'll call Mom tomorrow at 8": ask, don't assume.
    func runOffer(_ offer: ReminderOffer) async {
        let question = data.utterance
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        plan = [PlannedStep(step: TaskStep(id: "offer", title: "Check the time"), startDetail: "Reminders") { s in
            s.data.keepLast = true
            let line = offer.question()
            s.remember(question: question, answer: line)
            var result = AIResult(title: "Reminder?", body: line)
            result.offer = offer
            s.data.result = result
            s.data.spoken = speakAloud ? line : ""
            return "Asking you"
        }]
        send(.plan(summary: "Reminder", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    /// A note with a time in it: saved as asked, then she offers the reminder too.
    func runNoteThenOffer(_ note: QuickCapture, offer: ReminderOffer, provider: LLMProvider) async {
        guard let pro else { await runOffer(offer); return }
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        var steps = proSteps(.capture(note), pro: pro, provider: provider)
        steps.append(PlannedStep(step: TaskStep(id: "offer", title: "Check the time"), startDetail: "Reminders") { s in
            let line = "Saved the note. " + offer.question()
            var result = AIResult(title: "Reminder?", body: line)
            result.offer = offer
            s.data.result = result
            s.data.spoken = speakAloud ? line : ""
            return "Asking you"
        })
        plan = steps
        send(.plan(summary: "Save a note", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    /// "I want to see something about …": a short list to choose from. Nothing is opened.
    func runOptions(_ ask: ResourceAsk) async {
        let question = data.utterance
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        plan = [PlannedStep(step: TaskStep(id: "answer", title: "Find a few options"), startDetail: "Thinking…") { s in
            let suggested = await s.cloudOptions(prompt: Redactor.redact(s.chatPrompt(for: question)))
            try Task.checkCancellation()
            let choices = suggested ?? KikiChoices.fallback(ask)
            var result = AIResult(title: "Kiki", body: KikiChoices.intro(ask.topic))
            result.choices = choices
            s.remember(question: question, answer: "Options: " + choices.map { "\($0.name) (\($0.source))" }.joined(separator: "; "))
            s.data.result = result
            s.data.spoken = speakAloud ? KikiChoices.spoken(choices) : ""
            s.data.keepLast = true
            return "\(choices.count) to choose from"
        }]
        send(.plan(summary: "Find a few options", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    /// Named picks from the cloud model. Only its list is used here: any other tool it asks for is ignored, so
    /// asking to "see something" can never open anything. Nil means use the list built on this Mac.
    func cloudOptions(prompt: String) async -> [KikiChoice]? {
        let headers = chatHeaders()
        let cloud = HeyKikiChatProvider(endpoint: chatEndpoint, extraHeaders: { headers }, onRefusal: { _, _ in })
        guard (await cloud.availability()).isAvailable else { return nil }
        let turn = await ChatRace.collectTurn(firstTokenTimeout: ChatRequest.firstTokenTimeout, thinkingTimeout: ChatRequest.thinkingTimeout, onPiece: { _ in }) {
            cloud.streamTurn(prompt: prompt, tools: true)
        }
        for call in turn?.toolCalls ?? [] {
            if case .run(.options(_, let choices)) = KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON), choices.count >= 2 { return choices }
        }
        return nil
    }

    /// The user tapped a row, or a button under the reminder question.
    func pickChoice(_ index: Int) { submit(text: "open option \(index + 1)") }
    func answerOffer(_ yes: Bool) { submit(text: yes ? "yes" : "no") }

    /// She heard nothing after asking: put the list or question back on screen instead of closing.
    func restoreAskedCard() -> Bool {
        guard let card = askedCard, askedRecently else { return false }
        showDeveloperState(card)
        restartDismissTimer()
        return true
    }

    var askedRecently: Bool {
        if let p = pendingOffer, Date().timeIntervalSince(p.at) < ReminderOffer.lifetime { return true }
        if let p = pendingChoices, Date().timeIntervalSince(p.at) < 90 { return true }
        return false
    }

    /// Keeps what she asked about, so the next request can answer it.
    func rememberQuestion(_ result: AIResult, card: TaskMachine) {
        if !result.choices.isEmpty { pendingChoices = (result.choices, Date()) }
        if let offer = result.offer { pendingOffer = (offer, Date()) }
        if !result.choices.isEmpty || result.offer != nil { askedCard = card } else { askedCard = nil }
    }
}

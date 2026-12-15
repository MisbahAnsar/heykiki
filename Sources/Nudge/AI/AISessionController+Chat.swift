import Foundation
import NudgeCore

// MARK: - Kiki answers questions

extension AISessionController {
    /// An answer HeyKiki already knows (who made Kiki, the time or date): shown and said as it is, no model involved.
    func runFixedAnswer(_ line: String, detail: String) async {
        let question = data.utterance
        plan = [PlannedStep(step: TaskStep(id: "about", title: "Answer"), startDetail: detail) { s in
            s.remember(question: question, answer: line)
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
        let prompt = String(Redactor.redact(chatPrompt(for: question)).suffix(ConversationHistory.maxPromptChars))
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        plan = [PlannedStep(step: TaskStep(id: "answer", title: "Think it over"), startDetail: "Thinking…") { s in
            let refusal = RefusalBox()
            let turnTimedOut = FlagBox()
            var turn: CloudChatResult?
            var reply: String?
            var acted = false

            // Simple things stay on this Mac, where Apple Intelligence can take them: free, and never counted.
            let onDevice = await AppleOnDeviceProvider().availability().isAvailable
            let route = ChatRouting.route(question, hasHistory: !s.chat.recent().isEmpty, onDeviceAvailable: onDevice)
            if route.classify, let done = await s.deviceCommand(question) {
                reply = done
                acted = true
                s.lastPlanSource = "device-command"
            } else if route.answerOnDevice, let said = await s.onDeviceReply(instructions: ChatPrompt.instructions, prompt: prompt),
                      !ChatRouting.isNoAnswer(said) {
                reply = ChatPrompt.clean(said)
                s.lastPlanSource = "chat-device"
            }
            // Stopped by "Hey Kiki" while waiting: don't go on to ask the server.
            try Task.checkCancellation()

            if reply == nil {
                turn = await s.cloudTurn(prompt: prompt, refusal: refusal, timedOut: turnTimedOut)
                // Stopped by "Hey Kiki" while waiting: don't fall back to doing it on this Mac instead.
                try Task.checkCancellation()
                if let turn {
                    acted = turn.didAct
                    let cleaned = ChatPrompt.clean(turn.text)
                    if !cleaned.isEmpty { reply = cleaned }
                    else if let said = turn.toolSpoken, !said.isEmpty { reply = said }
                    // A list or a question is the answer: never talk over it with a second model.
                    if let list = turn.asked.choices { reply = KikiChoices.intro(list.title.lowercased()); acted = true }
                    else if let offer = turn.asked.offer { reply = offer.question(); acted = true }
                }
                if reply == nil || (reply?.isEmpty == true && !acted) {
                    if let local = await s.fallbackLocalAction(question) {
                        reply = local
                        acted = true
                    } else if !route.classify, let classified = await s.fallbackClassifiedAction(question) {
                        reply = classified
                        acted = true
                        s.lastPlanSource = "pro-model"
                    } else {
                        s.lastPlanSource = "chat-apple"
                        if onDevice {
                            reply = await s.onDeviceReply(instructions: ChatPrompt.instructions, prompt: prompt).map(ChatPrompt.clean)
                        } else if availability.isAvailable {
                            if !provider.kind.isLocal { _ = try await s.confirmSend(prompt, to: provider, stepID: "answer") }
                            reply = ChatPrompt.clean(try await provider.complete(instructions: ChatPrompt.instructions, prompt: prompt))
                        }
                    }
                }
            }
            try Task.checkCancellation()
            // Out of chats, or the server's chat isn't set up: commands and the on-device model still work, and the card says why.
            let limit = refusal.message.flatMap { ServerRefusal.isLimit($0) || $0 == ServerRefusal.chatNotConfigured ? $0 : nil }
            guard var reply, !reply.isEmpty else {
                if let limit { throw StepFailure(message: limit, recoverable: false) }
                // Say what the server said (busy, licence, too big) rather than a reason-less failure.
                if let why = refusal.message { throw StepFailure(message: why, recoverable: true) }
                throw StepFailure(message: turnTimedOut.value ? ChatRequest.slowMessage : "I couldn't come up with an answer. Press Retry.", recoverable: true)
            }
            if !acted, ChatPrompt.needsLiveData(question) && !reply.lowercased().contains("can't") && !reply.lowercased().contains("cannot") {
                reply += " I can't check live information, so double-check that."
            }
            s.remember(question: question, answer: reply)
            if !acted, MusicChoice.asksWhatToPlay(reply) { s.askedWhatToPlay() }
            s.data.output = reply
            s.data.result = AIResult(title: "Kiki", body: limit.map { acted ? reply : reply + "\n\n" + $0 } ?? reply)
            s.data.result?.isAnswer = !acted
            s.answerApp = s.front
            s.data.spoken = speakAloud ? ChatPrompt.spoken(reply) : ""
            // The model asked for a list or a reminder: show the rows or the buttons, not a paragraph.
            if let list = turn?.asked.choices, !list.choices.isEmpty {
                s.data.result?.body = KikiChoices.intro(list.title.lowercased())
                s.data.result?.choices = list.choices
                s.data.result?.isAnswer = false
                s.data.spoken = speakAloud ? KikiChoices.spoken(list.choices) : ""
            } else if let offer = turn?.asked.offer {
                s.data.result?.title = "Reminder?"
                s.data.result?.body = offer.question()
                s.data.result?.offer = offer
                s.data.result?.isAnswer = false
                s.data.spoken = speakAloud ? offer.question() : ""
            }
            return "Done"
        }]
        send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
        try? await Task.sleep(nanoseconds: 300_000_000)
        await runSteps()
    }

    /// Streams /api/chat. Nil means fall back. Tool calls run as they arrive, before she speaks.
    private func cloudTurn(prompt: String, refusal: RefusalBox, timedOut: FlagBox) async -> CloudChatResult? {
        let headers = chatHeaders()
        let endpoint = chatEndpoint
        let cloud = HeyKikiChatProvider(endpoint: endpoint, extraHeaders: { headers }, onRefusal: { refusal.set(status: $0, body: $1) })
        guard (await cloud.availability()).isAvailable else { return nil }
        let box = ToolRunBox()
        // Without Apple's on-device model there is nothing to fall back to, so a slow first word is worth waiting for.
        let onDevice = await AppleOnDeviceProvider().availability().isAvailable
        let wait = ChatRequest.firstTokenTimeout(onDeviceFallback: onDevice)
        let started = Date()
        let turn = await ChatRace.collectTurn(firstTokenTimeout: wait, onPiece: { piece in
            if case .tool(let call) = piece {
                let line = await self.applyToolCalls([call])
                await box.add(line)
            }
        }) {
            cloud.streamTurn(prompt: prompt, tools: true)
        }
        guard let turn else {
            if Date().timeIntervalSince(started) >= wait - 0.5 { timedOut.set() }
            Log.app.info("cloud chat using on-device fallback")
            return nil
        }
        if turn.text.isEmpty && turn.toolCalls.isEmpty {
            Log.app.info("cloud chat empty; using on-device fallback")
            return nil
        }
        var asked = CloudAsk()
        var didAct = false
        for call in turn.toolCalls {
            if case .reject = KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {} else { didAct = true }
            switch KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {
            case .run(.options(let title, let choices)): asked.choices = (title, choices)
            case .run(.offer(let offer)): asked.offer = offer
            default: break
            }
        }
        // A list or a question replaces whatever she said around it.
        let text = asked.choices != nil || asked.offer != nil ? "" : turn.text
        return CloudChatResult(text: text, toolSpoken: await box.joined(), didAct: didAct, asked: asked)
    }

    @MainActor
    fileprivate func applyToolCalls(_ calls: [KikiRawCall]) async -> String? {
        var lines: [String] = []
        for call in calls {
            switch KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {
            case .reject(let why):
                Log.app.info("tool rejected \(call.name, privacy: .public): \(why, privacy: .public)")
            case .confirm(let name):
                // Never offered to the model and never run. Don't show an "Allow this?" card that would do nothing.
                Log.app.info("tool refused \(name, privacy: .public)")
                lines.append("I won't delete, quit or send things on my own.")
            case .run(let validated):
                Log.app.notice("tool ran \(call.name, privacy: .public)")
                if let line = await performValidated(validated) { lines.append(line) }
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    @MainActor
    fileprivate func performValidated(_ v: KikiValidated) async -> String? {
        // Same Pro lock as the keyword commands (runPro): a cloud tool call is not a way around it.
        if let intent = v.proIntent, intent.requiresPro, let msg = pro?.lockedMessage(for: intent.feature, named: intent.lockName) { return msg }
        switch v {
        case .ask(let q): return q
        case .options, .offer: return KikiTool.spoken(v)
        case .timer(let minutes):
            guard let pro else { return nil }
            if minutes == 0 { pro.stopFocus() } else { pro.startFocus(minutes) }
            return KikiTool.spoken(v)
        case .save(let cap):
            guard let pro else { return nil }
            do {
                _ = try await pro.perform(cap)
                return KikiTool.spoken(v)
            } catch {
                Log.app.error("save failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
                return "I couldn't save that."
            }
        case .actions(let acts):
            guard let runner else { return nil }
            do {
                for a in acts {
                    try Task.checkCancellation()
                    _ = try await runner.perform(a)
                    try Task.checkCancellation()
                    if a.startsMusic { data.startedMusic = true }
                }
                return KikiTool.spoken(v)
            } catch is CancellationError {
                return nil
            } catch {
                Log.app.error("action failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
                return nil
            }
        }
    }

    /// Cloud missed: try the keyword parser again, then give up so Apple can answer.
    fileprivate func fallbackLocalAction(_ question: String) async -> String? {
        guard let intent = ProIntentRouter.route(question) else { return nil }
        return await performIntent(intent)
    }

    /// The on-device model's reply, or nil when it fails, trips a guardrail or takes too long: a request never hangs
    /// on it. Only call this where Apple Intelligence is available.
    fileprivate func onDeviceReply(instructions: String, prompt: String, within seconds: Double = 10) async -> String? {
        await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            let first = OnceFlag()
            let work = Task {
                let reply = try? await AppleOnDeviceProvider().complete(instructions: instructions, prompt: prompt)
                if first.claim() { done.resume(returning: reply) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if first.claim() {
                    work.cancel()
                    done.resume(returning: nil)
                }
            }
        }
    }

    /// What the on-device classifier makes of a rephrased command the keyword parser missed.
    private func classified(_ question: String) async -> ProIntent? {
        guard IntentClassifier.mightBeCommand(question), await AppleOnDeviceProvider().availability().isAvailable,
              let reply = await onDeviceReply(instructions: IntentClassifier.instructions, prompt: IntentClassifier.prompt(utterance: question)),
              let intent = IntentClassifier.parse(reply, utterance: question) else { return nil }
        lastClassifierReply = reply
        return intent
    }

    /// Before the server is asked: a command this Mac can do itself (timer, app, site, note, reminder, volume, music).
    /// Nil when it isn't one, or couldn't be done.
    fileprivate func deviceCommand(_ question: String) async -> String? {
        guard let intent = await classified(question), ChatRouting.classifierMayAct(intent, utterance: question) else { return nil }
        return await performIntent(intent)
    }

    /// The server missed and this wasn't classified already: the same classifier, as a last try.
    fileprivate func fallbackClassifiedAction(_ question: String) async -> String? {
        guard let intent = await classified(question) else { return nil }
        return await performIntent(intent)
    }

    fileprivate func performIntent(_ intent: ProIntent) async -> String? {
        switch intent {
        case .control(let acts):
            return await performValidated(.actions(acts))
        case .timer(let m):
            return await performValidated(.timer(minutes: m))
        case .capture(let c):
            return await performValidated(.save(c))
        default:
            return nil
        }
    }
}

private struct CloudChatResult {
    var text: String
    var toolSpoken: String?
    var didAct: Bool
    var asked = CloudAsk()
}

private struct CloudAsk {
    var choices: (title: String, choices: [KikiChoice])?
    var offer: ReminderOffer?
}

/// Lets the stream callback record spoken lines from tools without racing the MainActor step.
private actor ToolRunBox {
    var lines: [String] = []
    func add(_ line: String?) { if let line, !line.isEmpty { lines.append(line) } }
    func joined() -> String? { lines.isEmpty ? nil : lines.joined(separator: " ") }
}

/// The first caller gets true, every later one false: whichever of a reply and its timeout comes first wins.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

/// Set once from the stream task, read by the step.
final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    func set() { lock.lock(); on = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return on }
}

/// The server's reason for saying no, in plain words.
final class RefusalBox: @unchecked Sendable {
    private let lock = NSLock()
    private var text: String?
    func set(status: Int, body: Data) {
        let line = ServerRefusal.message(status: status, body: body)
        lock.lock(); defer { lock.unlock() }
        text = line
    }
    var message: String? {
        lock.lock(); defer { lock.unlock() }
        return text
    }
}

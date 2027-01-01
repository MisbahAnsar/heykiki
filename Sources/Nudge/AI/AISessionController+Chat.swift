import AppKit
import Foundation
import NudgeCore

// MARK: - Kiki answers questions

extension AISessionController {
    /// An answer HeyKiki already knows (who made Kiki, the time or date): shown and said as it is, no model involved.
    func runFixedAnswer(_ line: String, detail: String, speak: Bool = true) async {
        if speak, requestWasSpoken || prefs.aiSpeakResponses { pro?.prepareVoice(line) }
        let question = data.utterance
        plan = [PlannedStep(step: TaskStep(id: "about", title: "Answer"), startDetail: detail) { s in
            s.remember(question: question, answer: line)
            s.data.output = line
            s.data.result = AIResult(title: "Kiki", body: line)
            s.data.spoken = speak && (s.requestWasSpoken || s.prefs.aiSpeakResponses) ? line : ""
            return "Done"
        }]
        send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    func runChat(provider: LLMProvider, availability: ProviderAvailability) async {
        // "Who made you?": a fixed answer, not the model's guess.
        if let line = KikiIdentity.answer(for: data.utterance) { await runFixedAnswer(line, detail: "About Kiki"); return }
        if !screenAsked, data.pasted == nil, let local = await tryLocalShortcut(data.utterance) {
            await runFixedAnswer(local.line, detail: local.detail)
            return
        }
        // "What's on my calendar today", "what is my battery level", "what are my reminders", "list my recent notes":
        // read from this Mac. The model has no tool for these.
        if !screenAsked, data.pasted == nil, let query = PersonalQuery.parse(data.utterance) {
            lastPlanSource = "personal"
            await runFixedAnswer(personalAnswer(query), detail: "This Mac")
            return
        }
        let question = data.utterance
        let prompt = String(Redactor.redact(chatPrompt(for: question)).suffix(ConversationHistory.maxPromptChars))
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        streamSpeech.reset(speak: false)
        plan = [PlannedStep(step: TaskStep(id: "answer", title: "Think it over"), startDetail: "Thinking…") { s in
            let refusal = RefusalBox()
            let turnTimedOut = FlagBox()
            var turn: CloudChatResult?
            var reply: String?
            var acted = false
            /// The reply is what the server's model wrote, and whether it wrote that after a web search.
            var fromServer = false
            var fromWeb = false

            // Simple things stay on this Mac, where Apple Intelligence can take them: free, and never counted.
            let onDevice = await AppleOnDeviceProvider().availability().isAvailable
            let route = ChatRouting.route(question, hasHistory: !s.chat.recent().isEmpty, onDeviceAvailable: onDevice)
            if route.classify, let done = await s.deviceCommand(question) {
                reply = done
                acted = true
                s.lastPlanSource = "device-command"
            } else if route.answerOnDevice, let said = await s.onDeviceReply(instructions: ChatPrompt.instructions, prompt: prompt),
                      !ChatRouting.isNoAnswer(said) {
                reply = KikiBoundaries.sanitizedReply(ChatPrompt.clean(said))
                s.lastPlanSource = "chat-device"
            }
            // Stopped by "Hey Kiki" while waiting: don't go on to ask the server.
            try Task.checkCancellation()

            if reply == nil {
                turn = await s.cloudTurn(prompt: prompt, onDevice: onDevice, refusal: refusal, timedOut: turnTimedOut)
                // Stopped by "Hey Kiki" while waiting: don't fall back to doing it on this Mac instead.
                try Task.checkCancellation()
                if let turn {
                    acted = turn.didAct
                    let cleaned = KikiBoundaries.sanitizedReply(ChatPrompt.clean(turn.text))
                    if let said = turn.toolSpoken, !said.isEmpty, turn.toolIsReply || cleaned.isEmpty {
                        // "What's the weather, and what tab am I on?": two answers, from the web and from the Mac.
                        fromWeb = turn.lookedUp && !cleaned.isEmpty
                        reply = fromWeb ? said + " " + cleaned : said
                    }
                    // "Searching for that." with no tool call behind it: nothing is happening, so it isn't a reply.
                    else if !cleaned.isEmpty, turn.didAct || !ChatPrompt.claimsAction(cleaned) {
                        reply = cleaned
                        fromServer = true
                        fromWeb = turn.lookedUp
                    }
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
                            reply = await s.onDeviceReply(instructions: ChatPrompt.instructions, prompt: prompt).map { KikiBoundaries.sanitizedReply(ChatPrompt.clean($0)) }
                        } else if availability.isAvailable {
                            if !provider.kind.isLocal { _ = try await s.confirmSend(prompt, to: provider, stepID: "answer") }
                            reply = KikiBoundaries.sanitizedReply(ChatPrompt.clean(try await provider.complete(instructions: ChatPrompt.instructions, prompt: prompt)))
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
            // She could have looked it up and didn't need to: only true of an answer that is hers.
            let lookUps = fromServer || turn?.lookUps != .on ? turn?.lookUps : nil
            reply = KikiBoundaries.sanitizedReply(reply)
            if let more = LookUps.remark(question: question, reply: reply, lookUps: lookUps, acted: acted, openedSearch: turn?.openedSearch == true) {
                reply += " " + more
            }
            if let note = s.data.answerNote { reply = note + " " + reply }
            let sources = fromWeb ? turn?.sources ?? [] : []
            s.remember(question: question, answer: reply, sources: sources, fromWeb: fromWeb)
            if !acted, MusicChoice.asksWhatToPlay(reply) { s.askedWhatToPlay() }
            s.data.output = reply
            s.data.result = AIResult(title: "Kiki", body: limit.map { acted ? reply : reply + "\n\n" + $0 } ?? reply)
            s.data.result?.isAnswer = !acted
            s.data.result?.sources = sources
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
        await runSteps()
    }

    /// Streams /api/chat. Nil means fall back. Tool calls run as they arrive, before she speaks.
    private func cloudTurn(prompt: String, onDevice: Bool, refusal: RefusalBox, timedOut: FlagBox) async -> CloudChatResult? {
        let headers = chatHeaders()
        let endpoint = chatEndpoint
        let cloud = HeyKikiChatProvider(endpoint: endpoint, extraHeaders: { headers }, onRefusal: { refusal.set(status: $0, body: $1) })
        guard (await cloud.availability()).isAvailable else { return nil }
        let box = ToolRunBox()
        let streamPreview = StreamPreviewBox()
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        streamSpeech.reset(speak: speakAloud)
        // Without Apple's on-device model there is nothing to fall back to, so a slow first word is worth waiting for.
        let wait = ChatRequest.firstTokenTimeout(onDeviceFallback: onDevice)
        let started = Date()
        let turn = await ChatRace.collectTurn(firstTokenTimeout: wait, thinkingTimeout: ChatRequest.thinkingTimeout,
                                              lookUpTimeout: ChatRequest.lookUpTimeout, onPiece: { piece in
            switch piece {
            case .text(let chunk):
                if let preview = await streamPreview.append(chunk) {
                    await self.showStreamingPreview(preview)
                }
                await self.speakStreamedSentence(chunk)
            case .tool(let call):
                await self.stopStreamedSpeechForTool()
                await box.add(await self.applyToolCalls([call]))
            case .lookingUp:
                await self.stopStreamedSpeechForTool()
                await self.showLookingUp()
            default: break
            }
        }) {
            cloud.streamTurn(prompt: prompt, tools: true, search: true)
        }
        // How long you waited, in the Mac's log (Console, or `log show`): seconds only, never the words.
        let waited = Date().timeIntervalSince(started)
        guard let turn else {
            if waited >= wait - 0.5 { timedOut.set() }
            Log.app.notice("cloud chat: no answer after \(waited, format: .fixed(precision: 1), privacy: .public) s, using the on-device fallback")
            return nil
        }
        if turn.toolCalls.isEmpty { await speakStreamedSentence("", flush: true) }
        Log.app.notice("cloud chat\(turn.lookedUp ? ", looked up" : "", privacy: .public): first word after \(turn.firstWord ?? waited, format: .fixed(precision: 1), privacy: .public) s, all of it after \(waited, format: .fixed(precision: 1), privacy: .public) s")
        if turn.text.isEmpty && turn.toolCalls.isEmpty {
            Log.app.info("cloud chat empty; using on-device fallback")
            return nil
        }
        var asked = CloudAsk()
        var didAct = false
        var openedSearch = false
        for call in turn.toolCalls {
            if case .reject = KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {} else { didAct = true }
            switch KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {
            case .run(.options(let title, let choices)): asked.choices = (title, choices)
            case .run(.offer(let offer)): asked.offer = offer
            case .run(.actions(let acts)): openedSearch = openedSearch || acts.contains { if case .webSearch(_, site: nil, _) = $0 { true } else { false } }
            default: break
            }
        }
        // A list or a question replaces whatever she said around it.
        let text = asked.choices != nil || asked.offer != nil ? "" : turn.text
        return CloudChatResult(text: text, toolSpoken: await box.joined(), toolIsReply: await box.isReply, didAct: didAct, asked: asked,
                               lookedUp: turn.lookedUp, sources: text.isEmpty ? [] : turn.sources, lookUps: turn.lookUps, openedSearch: openedSearch)
    }

    /// She is searching the web: say so in the notch, since the question went there and the answer takes a moment longer.
    @MainActor
    private func showLookingUp() {
        guard let step = snapshot.currentStep, step.status == .running else { return }
        send(.stepProgress(step.id, detail: AISnapshot.lookingUpDetail))
    }

    /// The last words, and anything added after the stream (a look-up note), after the sentences already spoken.
    func speakStreamedRemainder(_ full: String) async {
        await speakStreamedSentence("", flush: true)
        let said = streamSpeech.said
        let spoken = ChatPrompt.spoken(full)
        guard spoken.hasPrefix(said), spoken.count > said.count else { return }
        let rest = String(spoken.dropFirst(said.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return }
        await MainActor.run { self.pro?.sayNext(rest) }
    }

    /// Say a finished sentence while the rest of the reply is still coming in.
    private func speakStreamedSentence(_ chunk: String, flush: Bool = false) async {
        let next = streamSpeech.take(chunk, flush: flush)
        guard !next.lines.isEmpty else { return }
        await MainActor.run {
            HandsFreeCoordinator.shared?.holdMicForReply()
            for (i, line) in next.lines.enumerated() {
                if next.first && i == 0 { self.pro?.say(line) }
                else { self.pro?.sayNext(line) }
            }
        }
    }

    /// A tool or a web look-up means the spoken line is not the streamed words. Stop if speech already started.
    private func stopStreamedSpeechForTool() async {
        let started = streamSpeech.didStart
        streamSpeech.block()
        guard started else { return }
        await MainActor.run { self.pro?.voice.stop() }
    }

    /// Shows streamed reply tokens in the notch as they arrive so they appear right away instead of "Thinking…".
    @MainActor
    private func showStreamingPreview(_ text: String) {
        guard let step = snapshot.currentStep, step.status == .running else { return }
        send(.stepProgress(step.id, detail: text))
    }

    @MainActor
    fileprivate func applyToolCalls(_ calls: [KikiRawCall]) async -> ToolOutcome {
        var lines: [String] = []
        var isReply = false
        for call in calls {
            switch KikiTool.parse(name: call.name, argumentsJSON: call.argumentsJSON) {
            case .reject(let why):
                Log.app.info("tool rejected \(call.name, privacy: .public): \(why, privacy: .public)")
            case .confirm(let name):
                // Never offered to the model and never run. Don't show an "Allow this?" card that would do nothing.
                Log.app.info("tool refused \(name, privacy: .public)")
                lines.append("I won't delete, quit or send things on my own.")
                isReply = true
            case .run(let validated):
                Log.app.notice("tool ran \(call.name, privacy: .public)")
                let outcome = await performValidated(validated)
                if let line = outcome.line { lines.append(line) }
                isReply = isReply || outcome.isReply
            }
        }
        return ToolOutcome(line: lines.isEmpty ? nil : lines.joined(separator: " "), isReply: isReply)
    }

    @MainActor
    fileprivate func performValidated(_ v: KikiValidated) async -> ToolOutcome {
        // Same Pro lock as the keyword commands (runPro): a cloud tool call is not a way around it.
        if let intent = v.proIntent, intent.requiresPro, let msg = pro?.lockedMessage(for: intent.feature, named: intent.lockName) {
            return ToolOutcome(line: msg, isReply: true)
        }
        switch v {
        case .ask(let q): return ToolOutcome(line: q)
        case .options, .offer: return ToolOutcome(line: KikiTool.spoken(v))
        case .activeTab: return ToolOutcome(line: await MacInspector.inFront(), isReply: true)
        case .timer(let minutes):
            guard let pro else { return ToolOutcome() }
            if minutes == 0 { pro.stopFocus() } else { pro.startFocus(minutes) }
            return ToolOutcome(line: KikiTool.spoken(v))
        case .save(let cap):
            guard let pro else { return ToolOutcome() }
            do {
                _ = try await pro.perform(cap)
                return ToolOutcome(line: KikiTool.spoken(v))
            } catch {
                Log.app.error("save failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
                return ToolOutcome(line: "I couldn't save that.", isReply: true)
            }
        case .actions(let acts):
            guard let runner else { return ToolOutcome() }
            do {
                let target = ActionTarget()
                var search: String?
                for a in acts {
                    try Task.checkCancellation()
                    let done = try await runner.perform(a, in: target)
                    try Task.checkCancellation()
                    if a.startsMusic { data.startedMusic = true }
                    if case .webSearch = a { search = done }
                }
                // The results are in the browser, not on this card: say which browser, whatever the model wrote.
                return ToolOutcome(line: search ?? KikiTool.spoken(v), isReply: search != nil)
            } catch is CancellationError {
                return ToolOutcome()
            } catch {
                Log.app.error("action failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
                // Never let the model's "Opened it" stand for something that didn't happen.
                return ToolOutcome(line: (error as? MacControlError)?.description ?? "I couldn't do that.", isReply: true, failed: true)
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
            let outcome = await performValidated(.actions(acts))
            return outcome.failed ? nil : outcome.line
        case .timer(let m):
            return await performValidated(.timer(minutes: m)).line
        case .capture(let c):
            return await performValidated(.save(c)).line
        default:
            return nil
        }
    }
}

/// What a tool call came to.
private struct ToolOutcome: Sendable {
    var line: String?
    /// The line is the reply, whatever the model wrote around the call: it was read from the Mac, or the call failed.
    var isReply = false
    var failed = false
}

private struct CloudChatResult {
    var text: String
    var toolSpoken: String?
    var toolIsReply = false
    var didAct: Bool
    var asked = CloudAsk()
    /// The text is from a web search, and these are its pages.
    var lookedUp = false
    var sources: [WebSource] = []
    var lookUps: LookUps?
    /// She opened a web search in the browser.
    var openedSearch = false
}

private struct CloudAsk {
    var choices: (title: String, choices: [KikiChoice])?
    var offer: ReminderOffer?
}

/// Lets the stream callback record spoken lines from tools without racing the MainActor step.
private actor ToolRunBox {
    var lines: [String] = []
    var isReply = false
    func add(_ outcome: ToolOutcome) {
        if let line = outcome.line, !line.isEmpty { lines.append(line) }
        isReply = isReply || outcome.isReply
    }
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

/// Speaks each finished sentence as soon as it arrives, so the voice does not wait for the whole reply.
final class StreamSpeech: @unchecked Sendable {
    private let lock = NSLock()
    private var speak = false
    private var blocked = false
    private var buffer = ""
    private(set) var started = false
    private(set) var spoken = ""

    func reset(speak: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.speak = speak
        blocked = false
        buffer = ""
        started = false
        spoken = ""
    }

    func block() {
        lock.lock(); defer { lock.unlock() }
        blocked = true
        buffer = ""
    }

    /// Next sentences ready to say, and whether this is the first of the reply.
    func take(_ chunk: String, flush: Bool) -> (lines: [String], first: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard speak, !blocked else { return ([], false) }
        buffer += chunk
        let lines = SentenceSplitter.pull(from: &buffer, flush: flush).map { ChatPrompt.spoken($0) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return ([], false) }
        let first = !started
        started = true
        spoken = spoken.isEmpty ? lines.joined(separator: " ") : spoken + " " + lines.joined(separator: " ")
        return (lines, first)
    }

    var didStart: Bool {
        lock.lock(); defer { lock.unlock() }
        return started
    }

    /// The streamed sentences are the start of the line she is about to finish saying.
    func canFinish(_ spoken: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard started, !blocked, !spoken.isEmpty else { return false }
        return spoken == self.spoken || spoken.hasPrefix(self.spoken)
    }

    var said: String {
        lock.lock(); defer { lock.unlock() }
        return spoken
    }
}

/// Accumulates streamed reply tokens and throttles UI preview updates (~60 ms) so SwiftUI stays smooth.
private actor StreamPreviewBox {
    private var buffer = ""
    private var lastPublished: TimeInterval = 0

    func append(_ chunk: String) -> String? {
        buffer += chunk
        let cleaned = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        if lastPublished == 0 || now - lastPublished >= 0.06 {
            lastPublished = now
            return cleaned
        }
        return nil
    }
}

extension AISessionController {
    /// Instant local-first shortcuts ported from KikiforWindows (shelf, window snap,
    /// direct top-result YouTube playback, free weather/currency, nearby places, and validated compound combinations).
    /// Respects existing licence gating and validates every part of a compound command before executing anything.
    /// Returns nil for everything else so OpenAI / Apple Intelligence handle it normally.
    func tryLocalShortcut(_ raw: String) async -> (line: String, detail: String)? {
        guard pro?.hasPlan == true else { return nil }
        guard let actions = LocalShortcutPlan.parse(raw, allowShelf: onShelfRequest != nil) else { return nil }

        if actions.count == 1 {
            return await executeSingleLocalShortcut(actions[0], allowFallback: true)
        }

        // Compound plan: every part was already validated above. Never fall through once execution begins.
        var lines: [String] = []
        for action in actions {
            if let outcome = await executeSingleLocalShortcut(action, allowFallback: false) {
                lines.append(outcome.line)
            }
        }
        guard !lines.isEmpty else { return nil }
        return (lines.joined(separator: " "), "Quick actions")
    }

    private func executeSingleLocalShortcut(_ action: LocalShortcutAction, allowFallback: Bool) async -> (line: String, detail: String)? {
        switch action {
        case .identity(let idLine):
            return (idLine, "About Kiki")
        case .shelf(let shelfReq):
            guard let line = onShelfRequest?(shelfReq) else {
                return allowFallback ? nil : ("Your shelf is empty.", "File shelf")
            }
            return (line, "File shelf")
        case .windowSnap(let side):
            return (WindowSnapper.snap(side, pid: front?.pid), "Window snap")
        case .youtubePlay(let ytQuery):
            if let resolved = await YouTubeResolver.resolveURL(query: ytQuery) {
                NSWorkspace.shared.open(resolved.url)
                let msg = resolved.directVideo
                    ? "Playing “\(ytQuery)” on YouTube."
                    : "Opened YouTube search for “\(ytQuery)”."
                return (msg, "YouTube")
            }
            if let searchURL = WebSearch.url(ytQuery, site: "youtube") {
                NSWorkspace.shared.open(searchURL)
                return ("Opened YouTube search for “\(ytQuery)”.", "YouTube")
            }
            return allowFallback ? nil : ("Couldn't open YouTube for “\(ytQuery)”.", "YouTube")
        case .dailyInfo(let daily):
            if let answer = await DailyInfoService.shared.answer(daily) {
                return (answer, "Quick info")
            }
            return allowFallback ? nil : ("Couldn't fetch that right now.", "Quick info")
        case .nearby(let query):
            if let answer = await NearbyPlacesService.shared.answer(query) {
                return (answer, "Nearby")
            }
            return allowFallback ? nil : ("Couldn't look up nearby \(query.topic) right now.", "Nearby")
        }
    }
}

extension AISessionController {
    /// Answers a question about the person's battery, calendar, reminders or notes from this Mac.
    func personalAnswer(_ query: PersonalQuery) -> String {
        let noCalendar = "Calendar access isn't allowed for HeyKiki. Turn it on in Settings, Permissions, or in System Settings, Privacy & Security, Calendars."
        switch query {
        case .battery:
            return PersonalQuery.batteryAnswer(BatteryMonitor.read())
        case .charging:
            return PersonalQuery.chargingAnswer(BatteryMonitor.read())
        case .calendar(let offset):
            guard CalendarAccess.isGranted else { return noCalendar }
            let now = Date()
            let day = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
            return PersonalQuery.calendarAnswer(meetingsProvider?(day) ?? [], dayOffset: offset, now: now)
        case .nextMeeting:
            guard CalendarAccess.isGranted else { return noCalendar }
            return PersonalQuery.nextMeetingAnswer(meetingsProvider?(Date()) ?? [])
        case .reminders:
            return PersonalQuery.remindersAnswer(pro?.reminders ?? [])
        case .notes:
            let items = SavedNotes.combined(reminders: pro?.reminders ?? [], promises: pro?.promises ?? [])
            return PersonalQuery.notesAnswer(items)
        }
    }
}

import AppKit
import NudgeCore

/// Runs one voice/AI session: capture -> plan (model proposes a typed action) -> validate ->
/// run steps with real events -> approval for writes -> result. Owns cancellation (structured
/// concurrency: cancelling `work` cancels the provider request, folder scan and approval wait).
@MainActor
final class AISessionController: ObservableObject {
    @Published private(set) var snapshot = AISnapshot()
    var onChange: ((AISnapshot) -> Void)?
    /// Ask the Island to expand (approval needed / session started by shortcut).
    var onNeedsAttention: (() -> Void)?
    /// True while Esc should cancel globally (listening ... needs-approval).
    var onCancellableChange: ((Bool) -> Void)?
    var isIslandExpanded: () -> Bool = { false }
    /// Developer mode only: use this folder instead of showing the folder picker.
    var devProjectOverride: URL?

    private var machine = TaskMachine()
    let prefs: NudgePreferences
    private let voice = VoiceCapture()
    private var work: Task<Void, Never>?
    private var approval: CheckedContinuation<Bool, Never>?
    var openPanel: NSOpenPanel?
    var plan: [PlannedStep] = []
    var data = TaskData(utterance: "")
    var front: ContextReader.FrontApp?
    /// "See screen" was used for this request (the button or ⌃⌥S).
    var screenAsked = false
    /// The app the last answer was about, for its Insert button after the card has closed.
    var answerApp: ContextReader.FrontApp?
    private var resetTask: Task<Void, Never>?
    /// Kiki Pro (voice, memory, capture…). Set by the app; nil only in tools that build a bare controller.
    var pro: ProController?
    var rules: RuleEngine?
    var runner: ActionRunner?
    /// Short rolling memory so follow-up questions work. In memory only.
    var chat = ConversationHistory()
    /// Every chat, kept on this Mac for the history list and for "what did we talk about?".
    private(set) var chatLog = ProStore.load(ChatLog.self, AISessionController.chatLogFile) ?? ChatLog()
    static let chatLogFile = "chat-history.json"
    var onChatLogChange: (() -> Void)?
    var onShelfRequest: ((ShelfRequest) -> String)?
    /// Meetings on a day, from the Calendar watcher (set by the app). Nil when the app didn't connect it.
    var meetingsProvider: ((Date) -> [MeetingCandidate])?
    /// Current track, for "what's playing?".
    var nowPlaying: () -> NowPlaying? = { nil }
    private var reactionEngine = KikiReactionEngine()
    var onReaction: ((KikiReaction) -> Void)?
    /// True when the current request was spoken (not typed): chat answers are then spoken back.
    var requestWasSpoken = false
    /// The last thing Kiki produced (answer, draft, rewrite): what "paste that", "copy that" and "make that shorter" refer to.
    private var lastOutput: (text: String, at: Date)?
    /// Kiki's last output, if recent enough (30 minutes) for "that" to refer to it.
    var recentOutput: String? {
        guard let last = lastOutput, Date().timeIntervalSince(last.at) < 30 * 60 else { return nil }
        return last.text
    }
    private var lastCancellable = false
    var lastPlanSource = ""
    /// Developer diagnostics: what the intent classifier answered last.
    var lastClassifierReply = ""
    /// Conversational replies. Production is heykiki.lol; developer mode may point at localhost.
    var chatEndpoint: URL = ChatRequest.defaultEndpoint
    var chatHeaders: () -> [String: String] = { [:] }
    /// First finished sentence of a cloud reply, spoken while the rest is still arriving.
    let streamSpeech = StreamSpeech()

    struct PlannedStep {
        let step: TaskStep
        let startDetail: String
        let run: @MainActor (AISessionController) async throws -> String
    }

    struct StepFailure: Error { let message: String; let recoverable: Bool }
    struct Aborted: Error {}

    final class TaskData {
        var utterance: String
        var pasted: String?
        var context: ActionContext
        var action: ValidatedAction?
        var folder: FolderSummary?
        var diagnosis: DiagnosisReply?
        var result: AIResult?
        /// What Kiki says after a Pro request ("" = already spoken elsewhere). nil = normal behaviour.
        var spoken: String?
        var reply: String?
        var instruction: String?
        /// Text this request produced, remembered for "that" follow-ups.
        var output: String?
        var keepLast = false
        /// This request started or resumed music, so her reply ends the conversation.
        var startedMusic = false
        /// An app was opened or closed, so the audio route may still be settling.
        var changedApp = false
        /// The text to transform was selected in the front app (so it can be replaced in place).
        var fromSelection = false
        /// Said before the answer: why Kiki couldn't do the part of the request that needed this Mac.
        var answerNote: String?
        var provider: LLMProvider = AppleOnDeviceProvider()
        init(utterance: String, pasted: String? = nil) {
            self.utterance = utterance; self.pasted = pasted
            context = ActionContext(utterance: utterance, pastedText: pasted)
        }
    }

    init(prefs: NudgePreferences) {
        self.prefs = prefs
        voice.onLevel = { [weak self] l in self?.send(.level(l)) }
        voice.onPartial = { [weak self] t in self?.send(.partialTranscript(t)) }
        voice.onFinal = { [weak self] t in self?.voiceFinished(t) }
        voice.onError = { [weak self] f in
            guard let self, self.snapshot.stage == .listening || self.snapshot.stage == .transcribing else { return }
            self.send(.fail(f.description, recoverable: false))
        }
    }

    var isActive: Bool { snapshot.stage.isActive }

    /// Developer previews and transcripts: show a hand-built session state (cancels any pending auto-reset).
    func showDeveloperState(_ m: TaskMachine) {
        resetTask?.cancel()
        machine = m
        snapshot = m.snapshot
        onChange?(snapshot)
    }

    // MARK: Events

    func send(_ e: TaskEvent) {
        do { try machine.apply(e) } catch {
            if case .level = e { return }
            Log.app.debug("AI: ignored \(String(describing: error), privacy: .public)")
            return
        }
        snapshot = machine.snapshot
        // While she listens for which one you want, keep the list on screen.
        if snapshot.stage == .listening || snapshot.stage == .transcribing, askedRecently { snapshot.listed = askedCard?.snapshot.result?.choices ?? [] }
        if snapshot.stage == .needsApproval || snapshot.stage.isTerminal || snapshot.stage == .idle { ducker.scheduleResume() }
        onChange?(snapshot)
        // Say failures out loud when you spoke the request, after the error card opens.
        switch e {
        case .fail(let m, _), .stepFailed(_, let m, _):
            if requestWasSpoken {
                let line = Self.spokenFailure(m)
                followUpListenArmed = true
                followUpAsks = false
                HandsFreeCoordinator.shared?.holdMicForReply()
                pro?.prepareVoice(line)
                Task { @MainActor [weak self] in
                    if AIIslandFollow.speakAfterOpen > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(AIIslandFollow.speakAfterOpen * 1_000_000_000))
                    }
                    guard let self, self.snapshot.stage == .failed else { return }
                    self.pro?.say(line)
                }
            }
        default: break
        }
        let cancellable = snapshot.stage.isActive && !snapshot.stage.isTerminal
        if cancellable != lastCancellable { lastCancellable = cancellable; onCancellableChange?(cancellable) }
        if snapshot.stage.isTerminal { scheduleAutoReset() }
        if case .level = e {} else { Log.app.info("AI stage=\(self.snapshot.stage.rawValue, privacy: .public)") }
    }

    /// First sentence of an error message, short enough to say.
    static func spokenFailure(_ message: String) -> String {
        var t = message.components(separatedBy: " - ")[0].replacingOccurrences(of: "\\s*\\([^)]*\\)", with: "", options: .regularExpression)
        if let r = t.range(of: ". ") { t = String(t[..<r.lowerBound]) + "." }
        t = t.replacingOccurrences(of: ", then press Retry", with: "").replacingOccurrences(of: " and press Retry", with: "").replacingOccurrences(of: ", then try again", with: "")
        return String(t.prefix(160))
    }

    // MARK: Entry points

    /// Menu bar “Ask Kiki (voice)”: start listening, or finish if already listening.
    func toggleVoice() {
        switch snapshot.stage {
        case .listening where !snapshot.typing, .transcribing: finishListening()
        case .idle, .completed, .failed, .cancelled, .listening: startVoice()
        default: if !snapshot.stage.isBusy { onNeedsAttention?() }   // waiting on you: show it (working: stay closed)
        }
    }

    // MARK: Hands-free ("Hey Kiki"): the wake listener owns the microphone; its progress shows as a listening session.

    /// After this spoken reply finishes, listen for a follow-up without “Hey Kiki”.
    var followUpListenArmed = false
    /// The line she is about to say (or is saying) asks you something.
    private(set) var followUpAsks = false
    /// When she last asked what to play: the next request is read as the answer.
    private var musicChoiceAskedAt: Date?
    /// The list she last showed and the reminder she last offered, for "the second one" and "yes".
    var pendingChoices: (list: [KikiChoice], at: Date)?
    var pendingOffer: (offer: ReminderOffer, at: Date)?
    /// The card that asked, so it can come back if she hears nothing.
    var askedCard: TaskMachine?
    /// True while a "Hey Kiki" command is being spoken.
    private(set) var handsFreeActive = false
    /// That command was started with the shortcut or the mic button, not with "Hey Kiki".
    private var askedByHand = false
    /// Close the hands-free microphone (push-to-talk opens its own).
    var stopHandsFree: () -> Void = {}
    /// Forget the command being spoken; the microphone stays open.
    var cancelHandsFree: () -> Void = {}
    /// Take what is said from now on as the request, on the microphone hands-free already has open: opening another one
    /// loses the first words. False: it isn't open.
    var listenNow: (_ holding: Bool) -> Bool = { _ in false }
    /// The shortcut was only tapped: silence ends the request.
    var stopHolding: () -> Void = {}
    /// The "Done" button during a hands-free command.
    var finishHandsFree: () -> Void = {}

    func handsFreeBegan() {
        // "Hey Kiki" while she is still working on the last request: drop it and listen. Nothing more is said for it,
        // and there is no follow-up listen left over from it.
        followUpListenArmed = false
        followUpAsks = false
        ducker.dropAnswerHold()
        if snapshot.stage.isBusy { cancel() }
        resetTask?.cancel()
        work?.cancel()
        voice.cancel()
        pro?.voice.stop()
        front = ContextReader.frontApp() ?? front
        if snapshot.stage == .listening && snapshot.typing { try? machine.apply(.cancel) }
        handsFreeActive = true
        askedByHand = false
        send(.startListening(activeApp: front?.name))
        onNeedsAttention?()
        warmConnections()
        if let line = QuickAnswer.answer("what time is it") { pro?.prepareVoice(line) }
        if prefs.pauseMusicWhileTalking { ducker.pause() }
    }

    /// Prewarms the chat and voice endpoints while the user is speaking or typing (debounced 20 s).
    func warmConnections() {
        HeyKikiChatProvider.warm(endpoint: chatEndpoint)
        pro?.voice.warm()
        pro?.keepCannedVoiceReady()
    }

    func handsFreeHeard(_ text: String) {
        if handsFreeActive { send(.partialTranscript(text)) }
        prepareInstantVoice(text)
    }
    func handsFreeLevel(_ level: Double) { if handsFreeActive { send(.level(level)) } }

    func handsFreeFinished(_ text: String) {
        guard handsFreeActive else { return }
        handsFreeActive = false
        // Only "Hey Kiki" and then nothing: close quietly rather than showing an error.
        if text.isEmpty, !askedByHand {
            musicChoiceAskedAt = nil
            if restoreAskedCard() { return }
            dismiss(); onGaveUp?()
        } else { voiceFinished(text) }
    }
    var onGaveUp: (() -> Void)?

    /// You pressed the button, but she can't hear you: say why at once.
    func handsFreeFailed(_ why: String) {
        guard handsFreeActive else { return }
        handsFreeActive = false
        send(.fail(why, recoverable: false))
    }

    private func leaveHandsFree() {
        guard handsFreeActive else { return }
        handsFreeActive = false
        cancelHandsFree()
    }

    func startVoice() {
        guard pro?.isUnlocked != false else { return }
        leaveHandsFree()
        if listenNow(voice.holdToTalk) { askedByHand = true; return }   // (`handsFreeBegan` has shown it)
        stopHandsFree()
        ducker.dropAnswerHold()
        resetTask?.cancel()
        work?.cancel()
        front = ContextReader.frontApp() ?? front
        if snapshot.stage == .listening && snapshot.typing { try? machine.apply(.cancel) }
        send(.startListening(activeApp: front?.name))
        onNeedsAttention?()
        warmConnections()
        if prefs.pauseMusicWhileTalking { ducker.pause() }
        Task { await voice.start() }
    }

    func finishListening() {
        if handsFreeActive { finishHandsFree(); return }
        voice.holdToTalk = false; voice.stop()
    }

    private var holdStartedAt: Date?
    let ducker = MusicDucker()

    /// Shortcut pressed: start listening and keep listening while the keys are held. Pressed while already listening: finish.
    func shortcutDown() {
        if snapshot.stage == .listening && !snapshot.typing { holdStartedAt = nil; finishListening(); return }
        guard snapshot.stage == .idle || snapshot.stage.isTerminal else { if !snapshot.stage.isBusy { onNeedsAttention?() }; return }
        voice.holdToTalk = true
        holdStartedAt = Date()
        startVoice()
    }

    /// Shortcut released: after a real hold, stop and send. After a quick tap, carry on listening and finish on silence.
    func shortcutUp() {
        guard let t = holdStartedAt else { return }
        holdStartedAt = nil
        let tapped = Date().timeIntervalSince(t) < 0.4   // a tap: finish on silence
        if handsFreeActive {
            if tapped { stopHolding() } else { finishHandsFree() }
            return
        }
        if tapped { voice.holdToTalk = false; return }
        // Let go before the microphone was even ready: nothing was heard yet, so keep listening and finish on silence.
        if voice.isRunning { finishListening() } else { voice.holdToTalk = false }
    }

    func startTyping() {
        leaveHandsFree()
        // Typing is the answer now: no follow-up microphone over it.
        followUpListenArmed = false
        ducker.releaseAnswerHold()
        resetTask?.cancel()
        voice.cancel()
        if snapshot.stage == .idle || snapshot.stage.isTerminal { front = ContextReader.frontApp() ?? front }
        send(.beginTyping(activeApp: front?.name))
        onNeedsAttention?()
        warmConnections()
    }

    /// Text request (keyboard fallback, or developer tests). `pasted` is extra text such as an error log.
    func submit(text: String, pasted: String? = nil, spoken: Bool = false, seeScreen: Bool = false) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        leaveHandsFree()
        ducker.releaseAnswerHold()
        resetTask?.cancel()
        voice.cancel()
        // A new request looks at the app you're in now, not the one from the card still on screen.
        if front == nil || snapshot.stage == .idle || snapshot.stage.isTerminal { front = ContextReader.frontApp() ?? front }
        send(.submitText(t, activeApp: front?.name))
        warmConnections()
        requestWasSpoken = spoken
        screenAsked = seeScreen && ScreenVision.isEnabled
        if spoken || prefs.aiSpeakResponses { prepareInstantVoice(t) }
        begin(utterance: t, pasted: pasted)
    }

    /// Start fetching her voice as soon as the reply is known, including while the user is still talking.
    private func prepareInstantVoice(_ utterance: String) {
        if let line = InstantReply.spokenLine(for: utterance) {
            pro?.prepareVoice(line)
            return
        }
        if let query = PersonalQuery.parse(utterance), query == .battery || query == .charging {
            pro?.prepareVoice(personalAnswer(query))
        }
    }

    private func voiceFinished(_ text: String) {
        guard snapshot.stage == .listening || snapshot.stage == .transcribing else { return }
        guard !text.isEmpty else {
            send(.fail("I didn't catch that. Press the mic button (or your voice shortcut) and try again, or type your request.", recoverable: false))
            return
        }
        send(.finalTranscript(text))
        requestWasSpoken = true
        screenAsked = false
        prepareInstantVoice(text)
        begin(utterance: text, pasted: nil)
    }

    private func begin(utterance: String, pasted: String?) {
        data = TaskData(utterance: utterance, pasted: pasted)
        data.context.activeApp = front?.name
        plan = []
        work = Task { [weak self] in await self?.planAndRun() }
    }

    func cancel() {
        followUpListenArmed = false
        followUpAsks = false
        ducker.releaseAnswerHold()
        leaveHandsFree()
        voice.cancel()
        work?.cancel(); work = nil
        openPanel?.cancel(nil)
        resumeApproval(false)
        pro?.voice.stop()
        if snapshot.stage.isActive && !snapshot.stage.isTerminal { send(.cancel) }
    }

    func approve() {
        guard snapshot.stage == .needsApproval else { return }
        send(.approved)
        resumeApproval(true)
    }

    func reject() {
        guard snapshot.stage == .needsApproval else { return }
        send(.rejected)
        resumeApproval(false)
    }

    func retry() {
        guard snapshot.stage == .failed, snapshot.retryable else { return }
        resetTask?.cancel()
        send(.retry)
        if plan.isEmpty {
            work = Task { [weak self] in await self?.planAndRun() }
        } else {
            work = Task { [weak self] in await self?.runSteps() }
        }
    }

    func dismiss() {
        cancel()
        resetTask?.cancel()
        send(.reset)
        front = nil
    }

    /// Stop talking and close the listening card. Hands-free stays on, so "Hey Kiki" can start the next turn.
    private func hush() {
        lastPlanSource = "hush"
        followUpListenArmed = false
        followUpAsks = false
        pro?.voice.stop()
        HandsFreeCoordinator.shared?.endTurn()
        dismiss()
        onGaveUp?()
    }

    func viewResult() {
        guard let r = snapshot.result else { return }
        if let path = r.filePath, FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            ResultPanel.shared.show(title: r.title, body: r.body, sources: r.sources)
        }
    }

    /// The Island collapsed: a finished session goes away so music/timer come back. An answer stays for as long as it
    /// would have on screen, so clicking away to look at something doesn't lose it (it is also in the chat history).
    func islandCollapsed() {
        guard snapshot.stage.isTerminal else { return }
        scheduleAutoReset(after: snapshot.result?.isAnswer == true ? autoResetDelay : 0.5)
    }

    // MARK: Chat history

    /// Remembers one exchange: for follow-ups now, and in the history kept on this Mac.
    func remember(question: String, answer: String, sources: [WebSource] = [], fromWeb: Bool = false) {
        chat.add(question: question, answer: answer, fromWeb: fromWeb)
        chatLog.add(question: question, answer: answer, sources: sources)
        ProStore.save(chatLog, Self.chatLogFile)
        onChatLogChange?()
        let reaction = reactionEngine.resolve(heard: question, answer: answer)
        if reaction.mood != .neutral || reaction.secretID != nil {
            onReaction?(reaction)
        }
    }

    func clearChatHistory() {
        chat.reset()
        chatLog.clear()
        ProStore.wipe(Self.chatLogFile)
        onChatLogChange?()
    }

    /// The prompt for `question`: recent turns, plus earlier chats when the user asks Kiki to remember them.
    func chatPrompt(for question: String) -> String {
        let recall = ChatMemory.wantsRecall(question) ? chatLog.recallBlock(before: Date()) : ""
        let people = pro?.people.promptBlock(for: question) ?? ""
        return chat.prompt(for: question, recall: people.isEmpty ? recall : people + (recall.isEmpty ? "" : "\n" + recall))
    }

    /// When the finished card will go away by itself (nil: no timer running, e.g. while held).
    private var autoResetDeadline: Date?
    /// The card is hovered or being scrolled: it stays until released (contract 5.5).
    private var autoResetHeld = false
    private var heldRemaining: TimeInterval?

    /// How long this finished card stays: scaled to the answer's length (Session 3's `AnswerFormatting`).
    private var autoResetDelay: TimeInterval {
        // A list or a question is waiting for your answer: give it longer.
        if let r = snapshot.result, !r.choices.isEmpty || r.offer != nil { return 45 }
        return AnswerFormatting.dismissDelay(forAnswer: snapshot.result?.body ?? snapshot.errorMessage ?? "")
    }

    func restartDismissTimer() { if snapshot.stage.isTerminal { scheduleAutoReset() } }

    private func scheduleAutoReset(after delay: Double? = nil) {
        resetTask?.cancel()
        let delay = delay ?? autoResetDelay
        autoResetDeadline = Date().addingTimeInterval(delay)
        heldRemaining = nil
        if autoResetHeld { heldRemaining = delay; autoResetDeadline = nil; return }
        resetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.snapshot.stage.isTerminal else { return }
            self.autoResetDeadline = nil
            if self.isIslandExpanded() && delay > 1 { return }   // user is reading it; reset on collapse
            self.send(.reset)
            self.front = nil
        }
    }

    /// Hovering or scrolling a finished answer holds it open; letting go restarts the timer with what was left
    /// (never less than `AnswerFormatting.minimumResumeDelay`).
    func holdAutoDismiss(_ held: Bool) {
        guard held != autoResetHeld else { return }
        autoResetHeld = held
        guard snapshot.stage.isTerminal else { heldRemaining = nil; return }
        if held {
            if let d = autoResetDeadline { heldRemaining = max(0, d.timeIntervalSinceNow) }
            resetTask?.cancel(); resetTask = nil
            autoResetDeadline = nil
        } else if let left = heldRemaining {
            scheduleAutoReset(after: max(AnswerFormatting.minimumResumeDelay, left))
        }
    }

    // MARK: Provider

    func makeProvider() -> LLMProvider {
        switch prefs.aiProvider {
        case .appleOnDevice: return AppleOnDeviceProvider()
        case .ollama: return OllamaProvider(model: prefs.ollamaModel.isEmpty ? "llama3.2" : prefs.ollamaModel)
        case .openAICompatible:
            guard prefs.aiRemoteEnabled, let url = URL(string: prefs.aiBaseURL), !prefs.aiBaseURL.isEmpty else { return AppleOnDeviceProvider() }
            return OpenAICompatibleProvider(baseURL: url, model: prefs.aiModel)
        }
    }

    // MARK: Planning

    private func planAndRun() async {
        let provider = makeProvider()
        data.provider = provider
        // Local answers do not wait for the model. The card and the voice can start together.
        if await answerWithoutModel() { return }
        let availability = await provider.availability()
        guard !Task.isCancelled else { return }
        await planWithModel(provider: provider, availability: availability)
    }

    /// Answers that do not need the model, so the card and the voice are not held behind it.
    private func answerWithoutModel() async -> Bool {
        guard !Task.isCancelled else { return true }
        // A directed insult: stop talking, say nothing, and stay ready.
        if KikiBoundaries.isDirectedAbuse(data.utterance) {
            lastPlanSource = "abuse"
            pro?.voice.stop()
            send(.reset)
            return true
        }
        if case .say(let line) = KikiBoundaries.outcome(for: data.utterance) {
            lastPlanSource = "boundary"
            await runFixedAnswer(line, detail: "Kiki")
            return true
        }
        // "Shut up": stop talking, close this listen, and wait for "Hey Kiki" again.
        if BuiltInTalk.isHush(data.utterance) {
            hush()
            return true
        }
        // "What time is it?": straight from the clock, exact and instant (the model would only embellish it).
        if let line = QuickAnswer.answer(data.utterance) {
            lastPlanSource = "quick"
            await runFixedAnswer(line, detail: "Clock")
            return true
        }
        if let line = LocalCalc.answer(data.utterance) {
            lastPlanSource = "calc"
            await runFixedAnswer(line, detail: "Calculator")
            return true
        }
        if let line = KikiIdentity.answer(for: data.utterance) {
            lastPlanSource = "identity"
            await runFixedAnswer(line, detail: "About Kiki")
            return true
        }
        if !screenAsked, data.pasted == nil, let recalled = ChatRecall.answer(data.utterance, chats: chatLog.entries) {
            lastPlanSource = "recall"
            if ChatRecall.isClear(data.utterance) { clearChatHistory() }
            await runFixedAnswer(recalled, detail: "Earlier chats")
            return true
        }
        if !screenAsked, data.pasted == nil, let desk = MacDesk.parse(data.utterance) {
            lastPlanSource = "desk"
            await runFixedAnswer(await MacDeskActions.run(desk, prefs: prefs), detail: "This Mac")
            return true
        }
        if !screenAsked, data.pasted == nil, let query = PersonalQuery.parse(data.utterance) {
            lastPlanSource = "personal"
            await runFixedAnswer(personalAnswer(query), detail: "This Mac")
            return true
        }
        if !screenAsked, data.pasted == nil, let query = NowPlayingQuery.parse(data.utterance) {
            lastPlanSource = "now-playing"
            let track = nowPlaying()
            let line = NowPlayingQuery.answer(query, title: track?.title ?? "", artist: track?.artist ?? "", album: track?.album ?? "")
            await runFixedAnswer(line, detail: "Music")
            return true
        }
        if !screenAsked, data.pasted == nil, let query = DailyInfoQuery.parse(data.utterance) {
            lastPlanSource = "daily"
            if let line = await DailyInfoService.shared.answer(query) {
                await runFixedAnswer(line, detail: "Quick info")
            } else {
                let fail = query.isWeather ? "I couldn't check the weather right now." : "I couldn't check that rate right now."
                await runFixedAnswer(fail, detail: "Quick info")
            }
            return true
        }
        // Greetings, thanks, jokes and the other day-to-day lines: answered here, never by the model.
        if let builtIn = BuiltInTalk.reply(for: data.utterance) {
            switch builtIn {
            case .hush:
                hush()
                return true
            case .say(let line):
                lastPlanSource = "builtin"
                await runFixedAnswer(line, detail: "Kiki")
                return true
            case .brief:
                break
            }
        }
        // "What tabs do I have open?", "Which apps are open?": read from this Mac, never guessed by the model.
        if !screenAsked, data.pasted == nil, let query = MacQuery.parse(data.utterance) {
            lastPlanSource = "mac"
            await runMacQuery(query)
            return true
        }
        // "Close Grok Bot" and the other one-off Mac commands. These do not need the model.
        if case .control(let actions)? = ProIntentRouter.route(data.utterance) {
            lastPlanSource = "pro"
            await runPro(.control(actions), provider: data.provider, availability: .available)
            return true
        }
        return false
    }

    private func planWithModel(provider: LLMProvider, availability: ProviderAvailability) async {
        // "How old is she?" with her page open: answered from the words on screen, which are ringed.
        if !screenAsked, data.pasted == nil, AXIsProcessTrusted(), let app = front ?? ContextReader.frontApp(),
           let ask = FindRequest.parse(data.utterance, windowTitle: ScreenTextFinder.windowTitle(pid: app.pid)) {
            lastPlanSource = "find"
            if await runFind(ask, app: app, provider: provider, availability: availability) { return }
        }
        // "Where's the export button?": ring it on screen, found through Accessibility in the front window.
        if !screenAsked, data.pasted == nil, let ask = PointRequest.parse(data.utterance, apps: PointFinder.appsOnThisMac()) {
            lastPlanSource = "point"
            await runPoint(ask, provider: provider, availability: availability)
            return
        }
        // "Sam is my flatmate, he's on 07911 123456": kept on this Mac. "What's Sam's number?": answered from it.
        if !screenAsked, data.pasted == nil, let pro {
            if let statement = MemoryStatement.parse(data.utterance) {
                lastPlanSource = "remember"
                let entry = pro.remember(statement)
                Log.app.info("remembered a \(entry.kind.rawValue, privacy: .public)")
                await runFixedAnswer(statement.confirmation, detail: "Kiki's memory")
                return
            }
            if let line = pro.people.answer(data.utterance) {
                lastPlanSource = "remembered"
                await runFixedAnswer(line, detail: "Kiki's memory")
                return
            }
        }
        // "Put lunch with Sam on Thursday at 1", "draft an email to Sam saying …": Calendar and Mail on this Mac.
        if !screenAsked, data.pasted == nil, let event = EventRequest.parse(data.utterance) {
            lastPlanSource = "calendar"
            await runEvent(event)
            return
        }
        if !screenAsked, data.pasted == nil, let mail = MailRequest.parse(data.utterance) {
            lastPlanSource = "mail"
            await runMail(mail, provider: provider, availability: availability)
            return
        }
        // "Open the second one", "yes": the answer to a list or a reminder question.
        if await runPendingAnswer(provider: provider, availability: availability) { return }
        guard !Task.isCancelled else { return }
        // The answer to "What would you like to hear?".
        if let asked = musicChoiceAskedAt {
            musicChoiceAskedAt = nil
            if Date().timeIntervalSince(asked) < MusicChoice.answerLifetime {
                switch MusicChoice.answer(data.utterance) {
                case .play(let query):
                    lastPlanSource = "music-answer"
                    await runPro(.control([.playMusic(query, app: nil)]), provider: provider, availability: availability)
                    return
                case .next:
                    lastPlanSource = "music-answer"
                    await runPro(.control([.media(.next)]), provider: provider, availability: availability)
                    return
                case .keep:
                    lastPlanSource = "music-answer"
                    await runFixedAnswer(MusicChoice.keepReply, detail: "Music")
                    return
                case .unrelated: break
                }
            }
        }
        // "Play another song": ask which, rather than search for the words "another song".
        if MusicChoice.isVagueChange(data.utterance) {
            lastPlanSource = "music-ask"
            askedWhatToPlay()
            await runFixedAnswer(MusicChoice.question, detail: "Music")
            return
        }
        // A list to pick from, or a reminder to offer, when the sentence isn't already a command.
        if !screenAsked, data.pasted == nil {
            switch ProIntentRouter.route(data.utterance) {
            case nil:
                if let ask = ResourceAsk.parse(data.utterance) {
                    lastPlanSource = "options"
                    await runOptions(ask)
                    return
                }
                if let offer = PlanStatement.parse(data.utterance) {
                    lastPlanSource = "offer"
                    // "Write a note to …" isn't one of the capture phrases: save it here, then ask.
                    if let text = offer.note { await runNoteThenOffer(QuickCapture(kind: .note, title: text), offer: offer, provider: provider) }
                    else { await runOffer(offer) }
                    return
                }
            case .capture(let note)? where note.kind == .note:
                if let offer = PlanStatement.parse(data.utterance) {
                    lastPlanSource = "offer"
                    await runNoteThenOffer(note, offer: offer, provider: provider)
                    return
                }
            default: break
            }
        }
        // Questions about your screen or the text you selected, and "… and save a note".
        if await runAboutScreen(provider: provider, availability: availability) { return }
        guard !Task.isCancelled else { return }
        // Pro requests (capture, clipboard memory, briefs, modes, replies) are handled before the free actions.
        if let intent = ProIntentRouter.route(data.utterance) {
            lastPlanSource = "pro"
            await runPro(intent, provider: provider, availability: availability)
            return
        }
        let routed = IntentRouter.route(data.utterance)
        // Exact keyword commands already returned above. Everything else goes to /api/chat with tools.
        // Rephrased commands are classified only if the cloud is down (see runChat fallback).
        if routed == nil {
            guard !Task.isCancelled else { return }
            lastPlanSource = "chat"
            await runChat(provider: provider, availability: availability)
            return
        }
        var proposal: ActionProposal?
        // Planning with the model only when it's local: the request never leaves the Mac to pick an action.
        if availability.isAvailable && provider.kind.isLocal {
            do {
                let reply = try await provider.complete(instructions: Prompts.planner, prompt: Redactor.redact(Prompts.plannerPrompt(data.context)))
                proposal = ActionProposal.parse(reply)
                Log.app.info("AI planner proposed \(proposal?.action ?? "nothing", privacy: .public)")
            } catch is CancellationError { return } catch {
                Log.app.error("AI planner failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
            }
        }
        guard !Task.isCancelled else { return }
        // The model's proposal is untrusted. Unknown actions fall back to the keyword router, and when
        // the router has a clear match that disagrees, the router wins (predictable, safer).
        let modelKind = proposal.flatMap { ActionKind(rawValue: $0.action) }
        if modelKind == nil || (routed != nil && routed?.action != proposal?.action) {
            if let routed { proposal = ActionProposal(action: routed.action, summary: proposal?.summary ?? routed.summary, source: "keywords") }
            else if modelKind == nil { proposal = nil }
        }
        lastPlanSource = proposal?.source ?? "none"
        guard let proposal, let kind = ActionKind(rawValue: proposal.action) else {
            if !availability.isAvailable, let reason = availability.reason { send(.fail(reason, recoverable: true)); return }
            send(.fail("I can explain selected text, explain what you copied, summarize a project folder or diagnose an error. Try “summarize this folder”.", recoverable: false))
            return
        }
        guard kind.permission.isAllowed else {
            let msg: String
            if case .failure(let e) = ActionValidator.validate(proposal, context: data.context) { msg = e.message } else { msg = "Not allowed." }
            send(.fail(msg, recoverable: false))
            return
        }
        guard availability.isAvailable else { send(.fail(availability.reason ?? "The model is unavailable.", recoverable: true)); return }
        plan = steps(for: kind, provider: provider)
        let summary = proposal.summary.isEmpty || proposal.summary.count > 140 ? kind.title : proposal.summary
        send(.plan(summary: summary, steps: plan.map(\.step), provider: provider.displayName))
        try? await Task.sleep(nanoseconds: 120_000_000)   // brief pause so the plan appears cleanly without feeling sluggish
        await runSteps()
    }

    func runSteps() async {
        for p in plan {
            guard !Task.isCancelled else { return }
            guard let current = machine.snapshot.steps.first(where: { $0.id == p.step.id }), current.status == .pending else { continue }
            send(.stepStarted(p.step.id, detail: p.startDetail))
            do {
                let detail = try await p.run(self)
                guard !Task.isCancelled else { return }
                send(.stepCompleted(p.step.id, detail: detail))
            } catch is CancellationError { return } catch is Aborted { return } catch let f as StepFailure {
                send(.stepFailed(p.step.id, message: f.message, recoverable: f.recoverable)); return
            } catch let e as ProviderError {
                send(.stepFailed(p.step.id, message: e.description, recoverable: e.isRecoverable)); return
            } catch let e as ActionValidationError {
                send(.stepFailed(p.step.id, message: e.message, recoverable: e.isRecoverable)); return
            } catch {
                if Task.isCancelled { return }
                send(.stepFailed(p.step.id, message: Redactor.redact(error.localizedDescription), recoverable: true)); return
            }
        }
        guard !Task.isCancelled else { return }
        let result = data.result ?? AIResult(title: "Done", body: "")
        if !data.keepLast, let o = data.output ?? data.reply ?? data.result?.body, !o.isEmpty { lastOutput = (o, Date()) }
        send(.complete(result))
        rememberQuestion(result, card: machine)
        let toSay: String
        if let line = data.spoken, !line.isEmpty { toSay = line }
        else if prefs.aiSpeakResponses { toSay = result.body }
        else { toSay = "" }
        if !toSay.isEmpty {
            // Start the voice with the answer. A cached or already-fetched line plays at once.
            HandsFreeCoordinator.shared?.holdMicForReply()
            if streamSpeech.canFinish(ChatPrompt.spoken(toSay)) {
                await speakStreamedRemainder(toSay)
                followUpAsks = HandsFreePolicy.asksQuestion(toSay)
                followUpListenArmed = !data.startedMusic || followUpAsks
                maybeOfferFollowUp()
                return
            }
            if streamSpeech.didStart { pro?.voice.stop() }
            pro?.prepareVoice(toSay)
            if AIIslandFollow.speakAfterOpen > 0 {
                try? await Task.sleep(nanoseconds: UInt64(AIIslandFollow.speakAfterOpen * 1_000_000_000))
            }
            // Opening or closing an app can move the audio route. Let that settle so the whole line is heard.
            if data.changedApp {
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            guard !Task.isCancelled, snapshot.stage == .completed else { return }
            speak(toSay, thenListen: !data.startedMusic)
        }
    }

    private func speak(_ text: String, thenListen: Bool) {
        // Kiki's replies use her own voice and no other (limits are applied in ProController.say).
        followUpAsks = HandsFreePolicy.asksQuestion(text)
        followUpListenArmed = thenListen || followUpAsks
        // The line that confirms music she just started must not pause it again.
        if data.startedMusic { ducker.leaveMusicForNextLine() }
        pro?.say(text)
    }

    /// After she finishes talking, keep the mic open for a follow-up so you don't have to say “Hey Kiki” again.
    func maybeOfferFollowUp() {
        guard followUpListenArmed else { return }
        if pro?.voice.isSpeaking == true {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                self?.maybeOfferFollowUp()
            }
            return
        }
        followUpListenArmed = false
        let asking = followUpAsks
        followUpAsks = false
        guard prefs.handsFree, let coordinator = HandsFreeCoordinator.shared,
              HandsFreePolicy.offersFollowUp(pausedByKiki: ducker.isActive, musicPlaying: ducker.notchIsPlaying(), asking: asking)
        else { ducker.releaseAnswerHold(); return }
        coordinator.listenForFollowUp(timeout: asking ? HandsFreePolicy.answerWindow : HandsFreePolicy.followUpWindow)
    }

    /// She has asked what to play: read the next request as the answer.
    func askedWhatToPlay() { musicChoiceAskedAt = Date() }

    /// Her line is starting: a question keeps the music paused until you have answered it.
    func replyStarted() {
        if followUpListenArmed, followUpAsks, prefs.handsFree { ducker.holdForAnswer() }
    }

    // MARK: Approval

    /// Has the user chosen "Always allow" for this kind of approval?
    private func isAlwaysAllowed(_ kind: ApprovalRequest.Kind) -> Bool {
        switch kind {
        case .capture: return !prefs.proConfirmCapture
        case .copyReply: return prefs.autoAllowCopy
        case .replaceText: return prefs.autoAllowReplace
        case .runShortcut: return prefs.autoAllowShortcut
        case .controlApp: return prefs.autoAllowAppControl
        case .addEvent: return prefs.autoAllowEvent
        case .sendMail: return prefs.autoAllowMailSend
        case .writeFile, .sendContext, .saveRule: return false   // never skipped
        }
    }

    /// The card's "Always allow" button: remember the choice for this kind of approval, then allow this one.
    func alwaysAllow() {
        guard snapshot.stage == .needsApproval, let kind = snapshot.approval?.kind, ApprovalPolicy.canAlwaysAllow(kind) else { return }
        switch kind {
        case .capture: prefs.proConfirmCapture = false
        case .copyReply: prefs.autoAllowCopy = true
        case .replaceText: prefs.autoAllowReplace = true
        case .runShortcut: prefs.autoAllowShortcut = true
        case .controlApp: prefs.autoAllowAppControl = true
        case .addEvent: prefs.autoAllowEvent = true
        case .sendMail: prefs.autoAllowMailSend = true
        case .writeFile, .sendContext, .saveRule: return
        }
        approve()
    }

    func awaitApproval(_ req: ApprovalRequest) async throws -> Bool {
        if isAlwaysAllowed(req.kind) { return true }
        send(.requestApproval(req))
        onNeedsAttention?()
        let ok = await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled { c.resume(returning: false) } else { approval = c }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resumeApproval(false) }
        }
        try Task.checkCancellation()
        return ok
    }

    private func resumeApproval(_ ok: Bool) {
        let c = approval
        approval = nil
        c?.resume(returning: ok)
    }
}

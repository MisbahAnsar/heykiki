import AppKit
import AVFoundation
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
    private let prefs: NudgePreferences
    private let voice = VoiceCapture()
    private var work: Task<Void, Never>?
    private var approval: CheckedContinuation<Bool, Never>?
    private var openPanel: NSOpenPanel?
    private var plan: [PlannedStep] = []
    private var data = TaskData(utterance: "")
    private var front: ContextReader.FrontApp?
    private var resetTask: Task<Void, Never>?
    /// Kiki Pro (voice, memory, capture…). Set by the app; nil only in tools that build a bare controller.
    var pro: ProController?
    var rules: RuleEngine?
    var runner: ActionRunner?
    /// Short rolling memory so follow-up questions work. In memory only.
    private var chat = ConversationHistory()
    /// True when the current request was spoken (not typed): chat answers are then spoken back.
    private var requestWasSpoken = false
    /// The last thing Kiki produced (answer, draft, rewrite): what "paste that", "copy that" and "make that shorter" refer to.
    fileprivate var lastOutput: (text: String, at: Date)?
    private var lastCancellable = false
    private(set) var lastPlanSource = ""
    /// Developer diagnostics: what the intent classifier answered last.
    private(set) var lastClassifierReply = ""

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
        /// The text to transform was selected in the front app (so it can be replaced in place).
        var fromSelection = false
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

    // MARK: Events

    private func send(_ e: TaskEvent) {
        do { try machine.apply(e) } catch {
            if case .level = e { return }
            Log.app.debug("AI: ignored \(String(describing: error), privacy: .public)")
            return
        }
        snapshot = machine.snapshot
        if snapshot.stage == .needsApproval || snapshot.stage.isTerminal || snapshot.stage == .idle { ducker.scheduleResume() }
        onChange?(snapshot)
        // Say failures out loud when you spoke the request, so a silent card isn't mistaken for "she didn't reply".
        switch e {
        case .fail(let m, _), .stepFailed(_, let m, _): if requestWasSpoken { pro?.say(Self.spokenFailure(m)) }
        default: break
        }
        let cancellable = snapshot.stage.isActive && !snapshot.stage.isTerminal
        if cancellable != lastCancellable { lastCancellable = cancellable; onCancellableChange?(cancellable) }
        if snapshot.stage.isTerminal { scheduleAutoReset() }
        if case .level = e {} else { Log.app.info("AI stage=\(self.snapshot.stage.rawValue, privacy: .public)") }
    }

    /// First sentence of an error message, short enough to say.
    static func spokenFailure(_ message: String) -> String {
        var t = message.components(separatedBy: " — ")[0].replacingOccurrences(of: "\\s*\\([^)]*\\)", with: "", options: .regularExpression)
        if let r = t.range(of: ". ") { t = String(t[..<r.lowerBound]) + "." }
        t = t.replacingOccurrences(of: ", then press Retry", with: "").replacingOccurrences(of: " and press Retry", with: "").replacingOccurrences(of: ", then try again", with: "")
        return String(t.prefix(160))
    }

    // MARK: Entry points

    /// ⌃⌥Space / mic button: start listening, or finish if already listening.
    func toggleVoice() {
        switch snapshot.stage {
        case .listening where !snapshot.typing, .transcribing: voice.stop()
        case .idle, .completed, .failed, .cancelled, .listening: startVoice()
        default: onNeedsAttention?()   // busy: just show it
        }
    }

    // MARK: Hands-free ("Hey Kiki"): the wake listener owns the microphone; its progress shows as a listening session.

    /// True while a "Hey Kiki" command is being spoken.
    private(set) var handsFreeActive = false
    /// Stop the hands-free microphone (another way of talking to Kiki took over, or the session was cancelled).
    var stopHandsFree: () -> Void = {}
    /// The "Done" button during a hands-free command.
    var finishHandsFree: () -> Void = {}

    func handsFreeBegan() {
        resetTask?.cancel()
        work?.cancel()
        voice.cancel()
        pro?.voice.stop()
        front = ContextReader.frontApp() ?? front
        if snapshot.stage == .listening && snapshot.typing { try? machine.apply(.cancel) }
        handsFreeActive = true
        send(.startListening(activeApp: front?.name))
        onNeedsAttention?()
        if prefs.pauseMusicWhileTalking { ducker.pause() }
    }

    func handsFreeHeard(_ text: String) { if handsFreeActive { send(.partialTranscript(text)) } }
    func handsFreeLevel(_ level: Double) { if handsFreeActive { send(.level(level)) } }

    func handsFreeFinished(_ text: String) {
        guard handsFreeActive else { return }
        handsFreeActive = false
        // Only "Hey Kiki" and then nothing: close quietly rather than showing an error.
        if text.isEmpty { dismiss(); onGaveUp?() } else { voiceFinished(text) }
    }
    var onGaveUp: (() -> Void)?

    private func leaveHandsFree() {
        guard handsFreeActive else { return }
        handsFreeActive = false
        stopHandsFree()
    }

    func startVoice() {
        leaveHandsFree()
        stopHandsFree()
        resetTask?.cancel()
        work?.cancel()
        front = ContextReader.frontApp() ?? front
        if snapshot.stage == .listening && snapshot.typing { try? machine.apply(.cancel) }
        send(.startListening(activeApp: front?.name))
        onNeedsAttention?()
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
        guard snapshot.stage == .idle || snapshot.stage.isTerminal else { onNeedsAttention?(); return }
        voice.holdToTalk = true
        holdStartedAt = Date()
        startVoice()
    }

    /// Shortcut released: after a real hold, stop and send. After a quick tap, carry on listening and finish on silence.
    func shortcutUp() {
        guard let t = holdStartedAt else { return }
        holdStartedAt = nil
        if Date().timeIntervalSince(t) < 0.4 { voice.holdToTalk = false; return }   // a tap: finish on silence
        // Let go before the microphone was even ready: nothing was heard yet, so keep listening and finish on silence.
        if voice.isRunning { finishListening() } else { voice.holdToTalk = false }
    }

    func startTyping() {
        leaveHandsFree()
        resetTask?.cancel()
        voice.cancel()
        if snapshot.stage == .idle || snapshot.stage.isTerminal { front = ContextReader.frontApp() ?? front }
        send(.beginTyping(activeApp: front?.name))
        onNeedsAttention?()
    }

    /// Text request (keyboard fallback, or developer tests). `pasted` is extra text such as an error log.
    func submit(text: String, pasted: String? = nil, spoken: Bool = false) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        leaveHandsFree()
        resetTask?.cancel()
        voice.cancel()
        if front == nil { front = ContextReader.frontApp() }
        send(.submitText(t, activeApp: front?.name))
        requestWasSpoken = spoken
        begin(utterance: t, pasted: pasted)
    }

    private func voiceFinished(_ text: String) {
        guard snapshot.stage == .listening || snapshot.stage == .transcribing else { return }
        guard !text.isEmpty else {
            send(.fail("I didn't catch that. Press the mic button (or your voice shortcut) and try again, or type your request.", recoverable: false))
            return
        }
        send(.finalTranscript(text))
        requestWasSpoken = true
        begin(utterance: text, pasted: nil)
    }

    private func begin(utterance: String, pasted: String?) {
        data = TaskData(utterance: utterance, pasted: pasted)
        data.context.activeApp = front?.name
        plan = []
        work = Task { [weak self] in await self?.planAndRun() }
    }

    func cancel() {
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

    func viewResult() {
        guard let r = snapshot.result else { return }
        if let path = r.filePath, FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            ResultPanel.shared.show(title: r.title, body: r.body)
        }
    }

    /// The Island collapsed: a finished session goes away so music/timer come back.
    func islandCollapsed() {
        if snapshot.stage.isTerminal { scheduleAutoReset(after: 0.5) }
    }

    private func scheduleAutoReset(after delay: Double = 6) {
        resetTask?.cancel()
        resetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.snapshot.stage.isTerminal else { return }
            if self.isIslandExpanded() && delay > 1 { return }   // user is reading it; reset on collapse
            self.send(.reset)
            self.front = nil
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
        let availability = await provider.availability()
        guard !Task.isCancelled else { return }
        // Pro requests (capture, clipboard memory, briefs, modes, replies) are handled before the free actions.
        if let intent = ProIntentRouter.route(data.utterance) {
            lastPlanSource = "pro"
            await runPro(intent, provider: provider, availability: availability)
            return
        }
        let routed = IntentRouter.route(data.utterance)
        // Not one of the action requests: it's a question for Kiki to answer (and say out loud).
        if routed == nil {
            // Rephrased commands ("ring my mom in a minute", "could you put me in focus mode") the keyword rules don't catch:
            // let the on-device model classify them into a fixed set of intents (validated by us), otherwise just chat.
            lastClassifierReply = ""
            if IntentClassifier.mightBeCommand(data.utterance), provider.kind.isLocal, availability.isAvailable,
               let reply = try? await provider.complete(instructions: IntentClassifier.instructions, prompt: IntentClassifier.prompt(utterance: data.utterance)),
               { lastClassifierReply = reply; return true }(),
               let intent = IntentClassifier.parse(reply, utterance: data.utterance) {
                lastPlanSource = "pro-model"
                await runPro(intent, provider: provider, availability: availability)
                return
            }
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
        try? await Task.sleep(nanoseconds: 450_000_000)   // let the plan be readable before steps start
        await runSteps()
    }

    private func runSteps() async {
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
        if let line = data.spoken { if !line.isEmpty { speak(line) } }
        else if prefs.aiSpeakResponses { speak(result.body) }
    }

    private func speak(_ text: String) {
        // Kiki's replies use her own voice and no other (limits are applied in ProController.say).
        pro?.say(text)
    }

    // MARK: Steps per action

    private func steps(for kind: ActionKind, provider: LLMProvider) -> [PlannedStep] {
        let app = front?.name ?? "the front app"
        var out: [PlannedStep] = []
        let remote = !provider.kind.isLocal
        func review(_ prompt: @escaping @MainActor (AISessionController) -> String) -> PlannedStep {
            PlannedStep(step: TaskStep(id: "review", title: "Review what will be sent"), startDetail: "To \(provider.destination)") { s in
                try await s.confirmSend(prompt(s), to: provider)
            }
        }
        switch kind {
        case .explainSelection, .explainClipboard:
            let fromClipboard = kind == .explainClipboard
            out.append(PlannedStep(step: TaskStep(id: "read", title: fromClipboard ? "Read copied text" : "Read selected text"),
                                   startDetail: fromClipboard ? "Clipboard (you asked)" : "From \(app)") { s in try await s.readInput(kind) })
            let prompt: @MainActor (AISessionController) -> String = { s in "Text:\n" + Redactor.redact(s.data.action?.input ?? "") }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Explain with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.explain, prompt: prompt(s))
                s.data.result = AIResult(title: fromClipboard ? "Copied text, explained" : "Selection, explained",
                                         body: reply.trimmingCharacters(in: .whitespacesAndNewlines))
                return "Done"
            })
        case .summarizeFolder:
            out.append(PlannedStep(step: TaskStep(id: "pick", title: "Choose a folder"), startDetail: "Read-only access") { s in try await s.pickFolder() })
            out.append(PlannedStep(step: TaskStep(id: "scan", title: "Scan files (read-only)"), startDetail: "Skipping .git, node_modules, secrets") { s in
                try await s.scanFolder()
            })
            let prompt: @MainActor (AISessionController) -> String = { s in s.data.folder?.promptText() ?? "" }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Summarize with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.summarize, prompt: prompt(s))
                let f = s.data.folder
                var footer = ""
                if let f {
                    footer = "\n\n— Read \(f.fileCount) files in \(f.directoryCount) folders (read-only)."
                    if !f.skippedDirectories.isEmpty { footer += " Skipped \(f.skippedDirectories.sorted().joined(separator: ", "))." }
                    if f.skippedSecrets > 0 { footer += " Ignored \(f.skippedSecrets) secret-looking file\(f.skippedSecrets == 1 ? "" : "s")." }
                }
                s.data.result = AIResult(title: "\(f?.rootName ?? "Folder") summary", body: reply.trimmingCharacters(in: .whitespacesAndNewlines) + footer)
                return "Done"
            })
        case .diagnoseError:
            out.append(PlannedStep(step: TaskStep(id: "read", title: "Read the error"), startDetail: "Text you provided") { s in try await s.readInput(kind) })
            let prompt: @MainActor (AISessionController) -> String = { s in
                var p = "Error:\n" + Redactor.redact(s.data.action?.input ?? "")
                if let root = s.projectForDraft, let sum = try? FolderScanner.scan(root, maxDepth: 2) {
                    p += "\n\nProject outline:\n" + sum.promptText(maxChars: 1_500)
                }
                return p
            }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Diagnose with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.diagnose, prompt: prompt(s))
                let d = DiagnosisReply.parse(reply)
                s.data.diagnosis = d
                var body = d.diagnosis
                if !d.fix.isEmpty { body += "\n\nFix:\n" + d.fix }
                s.data.result = AIResult(title: "Diagnosis", body: body)
                return "Done"
            })
            // A fix note is only offered when asked for ("write up a fix", "save a note"); a plain "what does this error mean" just answers.
            if projectForDraft != nil, ["fix", "write", "save", "note", "draft", "kiki_fix"].contains(where: { data.utterance.lowercased().contains($0) }) {
                out.append(PlannedStep(step: TaskStep(id: "write", title: "Write a draft fix note (needs approval)"), startDetail: "Preparing diff") { s in
                    try await s.writeDraft()
                })
            }
        case .writeDraftFile, .deleteFile, .runShell:
            break
        }
        return out
    }

    /// Project the user already chose (folder picker) — the only place a draft may be written.
    var projectForDraft: URL? {
        if let o = devProjectOverride { return o }
        guard let p = prefs.aiLastProject, !p.isEmpty else { return nil }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue ? URL(fileURLWithPath: p) : nil
    }

    // MARK: Step bodies

    private func readInput(_ kind: ActionKind) async throws -> String {
        var ctx = data.context
        let app = front?.name ?? "the front app"
        if kind == .explainClipboard || (kind == .diagnoseError && ctx.clipboardConsent) {
            if ctx.clipboardConsent { ctx.clipboardText = ContextReader.clipboardText() }
        }
        if kind == .explainSelection || (kind == .diagnoseError && ctx.pastedText == nil && !ErrorText.looksLikeError(ctx.utterance) && ctx.clipboardText == nil) {
            if let pid = front?.pid {
                switch await ContextReader.selection(pid: pid, bundleID: front?.bundleID) {
                case .text(let t): ctx.selectedText = t
                case .notTrusted:
                    if kind == .explainSelection {
                        ContextReader.promptForAccessibility()
                        throw StepFailure(message: "HeyKiki needs Accessibility access to read selected text. Allow HeyKiki in System Settings › Privacy & Security › Accessibility, then press Retry — or copy the text and say “explain what I copied”.", recoverable: true)
                    }
                case .empty, .unsupported:
                    if kind == .explainSelection {
                        throw StepFailure(message: "No selected text found in \(app). Select some text and press Retry, or copy it and say “explain what I copied”.", recoverable: true)
                    }
                }
            } else if kind == .explainSelection {
                throw StepFailure(message: "Couldn't tell which app you were in. Select text in an app, then press Retry.", recoverable: true)
            }
        }
        data.context = ctx
        let action = try ActionValidator.validate(ActionProposal(action: kind.rawValue), context: ctx).get()
        data.action = action
        let n = action.input?.count ?? 0
        return "\(n) character\(n == 1 ? "" : "s")"
    }

    private func pickFolder() async throws -> String {
        let url: URL?
        if let o = devProjectOverride { url = o } else { url = await chooseFolder() }
        try Task.checkCancellation()
        guard let url else { throw StepFailure(message: "No folder chosen. Press Retry to pick one.", recoverable: true) }
        data.context.projectRoot = url
        prefs.aiLastProject = url.path
        data.action = try ActionValidator.validate(ActionProposal(action: ActionKind.summarizeFolder.rawValue), context: data.context).get()
        return url.lastPathComponent
    }

    private func chooseFolder() async -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Summarize"
        p.message = "Choose a project folder. Kiki reads it read-only and skips .git, node_modules and secret files."
        if let last = prefs.aiLastProject { p.directoryURL = URL(fileURLWithPath: last) }
        openPanel = p
        NSApp.activate(ignoringOtherApps: true)
        let r = await withCheckedContinuation { (c: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            p.begin { c.resume(returning: $0) }
        }
        openPanel = nil
        return r == .OK ? p.url : nil
    }

    private func scanFolder() async throws -> String {
        guard let root = data.context.projectRoot else { throw ActionValidationError.needsProject }
        let job = Task.detached(priority: .userInitiated) { try FolderScanner.scan(root) }
        let summary = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        data.folder = summary
        var d = "\(summary.fileCount) files"
        if !summary.skippedDirectories.isEmpty { d += " · skipped \(summary.skippedDirectories.prefix(3).joined(separator: ", "))" }
        return d
    }

    private func confirmSend(_ prompt: String, to provider: LLMProvider) async throws -> String {
        let preview = String(prompt.prefix(1_800)) + (prompt.count > 1_800 ? "\n…" : "")
        let req = ApprovalRequest(kind: .sendContext, stepID: "review", title: "Send this to \(provider.destination)?",
                                  subject: provider.destination,
                                  explanation: "This provider is not on your Mac. Only the text below (secrets redacted) will be sent.",
                                  diff: preview.components(separatedBy: "\n").map { DiffLine(.context, $0) }, payload: preview)
        guard try await awaitApproval(req) else { throw Aborted() }
        return "Approved"
    }

    private func writeDraft() async throws -> String {
        guard let root = projectForDraft else { throw ActionValidationError.needsProject }
        let d = data.diagnosis ?? DiagnosisReply(diagnosis: data.result?.body ?? "", fix: "", draftPath: nil, draft: nil)
        // Draft notes are markdown only, at the project root — never source edits applied blindly,
        // and never an overwrite of one of the user's own notes (only our KIKI_FIX.md is updated, with a backup).
        var rel = (d.draftPath.map { ($0 as NSString).lastPathComponent } ?? "").trimmingCharacters(in: .whitespaces)
        if !rel.lowercased().hasSuffix(".md") || rel.hasPrefix(".") { rel = "KIKI_FIX.md" }
        if rel != "KIKI_FIX.md", FileManager.default.fileExists(atPath: root.appendingPathComponent(rel).path) { rel = "KIKI_FIX.md" }
        let content = d.draftNote(errorText: Redactor.redact(data.action?.input ?? ""))
        var ctx = data.context
        ctx.projectRoot = root
        let action = try ActionValidator.validate(ActionProposal(action: ActionKind.writeDraftFile.rawValue, arguments: ["path": rel, "content": content]),
                                                  context: ctx).get()
        guard let target = action.target, action.requiresApproval else { throw StepFailure(message: "Invalid draft target.", recoverable: false) }
        let existing = (try? String(contentsOf: target, encoding: .utf8)) ?? ""
        let exists = FileManager.default.fileExists(atPath: target.path)
        let diff = LineDiff.diff(old: existing, new: content)
        let relDisplay = String(target.path.dropFirst(root.standardizedFileURL.resolvingSymlinksInPath().path.count + 1))
        let st = LineDiff.stats(diff)
        let req = ApprovalRequest(kind: .writeFile, stepID: "write", title: exists ? "Update \(relDisplay)?" : "Create \(relDisplay)?",
                                  subject: relDisplay,
                                  explanation: (exists ? "Changes an existing file (a backup is kept). " : "New file in \(root.lastPathComponent). ") + "+\(st.added) −\(st.removed) lines.",
                                  diff: diff, payload: target.path)
        guard try await awaitApproval(req) else { throw Aborted() }
        try Task.checkCancellation()
        let backup = try FileWriter.write(content, to: target)
        data.result?.filePath = target.path
        if let b = backup { data.result?.body += "\n\nBackup of the original: \(b.lastPathComponent)" }
        data.result?.body += "\n\nWrote \(relDisplay)."
        return backup == nil ? "Created \(relDisplay)" : "Updated (backup kept)"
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
        case .writeFile, .sendContext, .saveRule: return
        }
        approve()
    }

    private func awaitApproval(_ req: ApprovalRequest) async throws -> Bool {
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

    /// Developer: show a transcript produced from an audio file (proves on-device recognition).
    func devShowTranscript(_ text: String) {
        cancel()
        var m = TaskMachine()
        try? m.apply(.startListening(activeApp: "audio file"))
        try? m.apply(.partialTranscript(text))
        machine = m
        snapshot = m.snapshot
        onChange?(snapshot)
    }

    // MARK: Developer previews (screenshots) — real events applied to a fresh machine.

    func devPreview(_ name: String) {
        cancel()
        resetTask?.cancel()
        var m = TaskMachine()
        let steps = [TaskStep(id: "pick", title: "Choose a folder"), TaskStep(id: "scan", title: "Scan files (read-only)"),
                     TaskStep(id: "ask", title: "Summarize with On-device model")]
        func go(_ e: TaskEvent) { try? m.apply(e) }
        go(.startListening(activeApp: "Xcode"))
        switch name {
        case "listening": go(.level(0.62))
        case "typing": go(.beginTyping(activeApp: "Xcode"))
        case "transcribing": go(.level(0.48)); go(.partialTranscript("Summarize the structure of this project"))
        default:
            go(.finalTranscript("Summarize the structure of this project"))
            if name == "thinking" { break }
            go(.plan(summary: "Read the folder you pick and summarize how it's organised", steps: steps, provider: "On-device model"))
            if name == "planning" { break }
            go(.stepStarted("pick", detail: "Read-only access")); go(.stepCompleted("pick", detail: "nudge-mac"))
            go(.stepStarted("scan", detail: "Skipping .git, node_modules, secrets"))
            if name == "running" || name == "background" { break }
            go(.stepCompleted("scan", detail: "58 files · skipped .build, .git"))
            go(.stepStarted("ask", detail: "Thinking…"))
            if name == "error" { go(.stepFailed("ask", message: "Apple Intelligence is off. Turn it on in System Settings › Apple Intelligence & Siri, then press Retry.", recoverable: true)); break }
            if name == "approval" {
                let old = "# Notes\n\nBuild with scripts/build-app.sh\n"
                let new = "# Notes\n\nBuild with scripts/build-app.sh\n\n## Fix: Cannot find 'SystemLanguageModel' in scope\nAdd `import FoundationModels` and guard with `if #available(macOS 26, *)`.\n"
                go(.requestApproval(ApprovalRequest(kind: .writeFile, stepID: "ask", title: "Update KIKI_FIX.md?", subject: "KIKI_FIX.md",
                                                    explanation: "Changes an existing file (a backup is kept). +3 −0 lines.",
                                                    diff: LineDiff.diff(old: old, new: new), payload: "/tmp/KIKI_FIX.md")))
                break
            }
            go(.stepCompleted("ask", detail: "Done"))
            go(.complete(AIResult(title: "nudge-mac summary", body: "• A native macOS Dynamic Island app (Swift 6, SwiftUI + AppKit), built with SwiftPM.\n• Sources/NudgeCore: pure logic — geometry, activities, AI actions and validation.\n• Sources/HeyKiki: the app — Island window, media sources, activities, AI session.\n• Sources/NudgeSelfTest: dependency-free test runner.\n• scripts/: build, run and smoke-test helpers. Start with README.md.")))
        }
        machine = m
        snapshot = m.snapshot
        onChange?(snapshot)
        if name != "background" { onNeedsAttention?() }
    }
}

// MARK: - File writes (approval already given)

enum FileWriter {
    /// Writes atomically; if the file exists, the original is copied to `<name>.kiki-backup-<time>` first.
    @discardableResult
    static func write(_ content: String, to url: URL) throws -> URL? {
        let fm = FileManager.default
        var backup: URL?
        if fm.fileExists(atPath: url.path) {
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            let b = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).kiki-backup-\(f.string(from: Date()))")
            try fm.copyItem(at: url, to: b)
            backup = b
        }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url, options: .atomic)
        return backup
    }
}


// MARK: - Pro requests

extension AISessionController {
    fileprivate func runPro(_ intent: ProIntent, provider: LLMProvider, availability: ProviderAvailability) async {
        guard let pro else { send(.fail("Pro isn't available in this build.", recoverable: false)); return }
        var intent = intent
        // A sentence that sounds like a rule but the keyword reader couldn't parse: let the on-device model read it.
        // If it isn't a rule after all (a question), answer it as chat instead.
        if case .ruleRequest(let text) = intent {
            if provider.kind.isLocal, availability.isAvailable,
               let reply = try? await provider.complete(instructions: RuleClassifier.instructions, prompt: RuleClassifier.prompt(text)),
               let parsed = RuleClassifier.parse(reply) {
                lastClassifierReply = reply
                intent = .createRule(parsed, source: text)
            } else {
                lastPlanSource = "chat"
                await runChat(provider: provider, availability: availability)
                return
            }
        }
        if intent.requiresPro, let msg = pro.lockedMessage(for: intent.feature) { send(.fail(msg, recoverable: false)); return }
        if case .draftReply = intent, !availability.isAvailable {
            send(.fail(availability.reason ?? "The model is unavailable.", recoverable: true)); return
        }
        plan = proSteps(intent, pro: pro, provider: provider)
        send(.plan(summary: intent.title, steps: plan.map(\.step), provider: provider.kind == .appleOnDevice ? "Kiki Pro" : provider.displayName))
        try? await Task.sleep(nanoseconds: 450_000_000)
        await runSteps()
    }

    fileprivate func proSteps(_ intent: ProIntent, pro: ProController, provider: LLMProvider) -> [PlannedStep] {
        func one(_ id: String, _ title: String, _ start: String, _ body: @escaping @MainActor (AISessionController) async throws -> String) -> PlannedStep {
            PlannedStep(step: TaskStep(id: id, title: title), startDetail: start, run: body)
        }
        switch intent {
        case .createRule(let parsed, let source):
            return [
                one("understand", "Understand the rule", "Trigger and actions") { s in
                    let rule = KikiRule(trigger: parsed.trigger, actions: parsed.actions, source: source)
                    if let p = RuleValidator.problem(rule) { throw StepFailure(message: p, recoverable: false) }
                    s.data.keepLast = true
                    return rule.description
                },
                one("approve", "Save the rule (needs approval)", "Waiting for you") { s in
                    guard let engine = s.rules else { throw StepFailure(message: "Rules aren't available in this build.", recoverable: false) }
                    let rule = KikiRule(trigger: parsed.trigger, actions: parsed.actions, source: source)
                    var diff = [DiffLine(.added, "When " + RuleDescriber.trigger(parsed.trigger)),
                                DiffLine(.added, "Then " + parsed.actions.map(RuleDescriber.action).joined(separator: ", "))]
                    if parsed.actions.contains(where: \.leavesHeyKiki) { diff.append(DiffLine(.context, "This rule can open apps, links or Shortcuts by itself.")) }
                    let req = ApprovalRequest(kind: .saveRule, stepID: "approve", title: "Save this rule?", subject: "Kiki rule",
                                              explanation: "Once saved it runs by itself every time. Turn it off or delete it any time: say “what rules do I have”, or open Settings › Rules.",
                                              diff: diff, payload: rule.description)
                    guard try await s.awaitApproval(req) else { throw Aborted() }
                    do { _ = try engine.add(parsed.trigger, parsed.actions, source: source) }
                    catch let e as RuleEngine.AddError { throw StepFailure(message: e.description, recoverable: false) }
                    s.data.result = AIResult(title: "Rule saved", body: rule.description)
                    s.data.spoken = "Okay. I'll do that every time."
                    return "Saved"
                },
            ]
        case .ruleRequest:
            return []
        case .listRules:
            return [one("list", "Read your rules", "On this Mac") { s in
                s.data.keepLast = true
                let all = s.rules?.rules ?? []
                if all.isEmpty {
                    s.data.result = AIResult(title: "No rules yet", body: "Say a rule once and I'll do it forever. For example: “when my battery hits 30%, tell me to plug in”, or “every weekday at 6pm remind me to stretch”.")
                    s.data.spoken = "You don't have any rules yet. Try: when my battery hits thirty percent, tell me to plug in."
                } else {
                    let lines = all.map { "• " + $0.description + ($0.enabled ? "" : "  (off)") + ($0.fireCount > 0 ? "  · ran \($0.fireCount)×" : "") }
                    s.data.result = AIResult(title: "Your rules", body: lines.joined(separator: "\n"))
                    s.data.spoken = "You have \(all.count) rule\(all.count == 1 ? "" : "s")."
                }
                return "\(all.count) rules"
            }]
        case .deleteRule(let query), .toggleRule(let query, _):
            var on: Bool?
            if case .toggleRule(_, let e) = intent { on = e }
            return [one("rule", on == nil ? "Remove the rule" : (on! ? "Turn the rule on" : "Turn the rule off"), "Your rules") { s in
                s.data.keepLast = true
                guard let engine = s.rules else { throw StepFailure(message: "Rules aren't available in this build.", recoverable: false) }
                if query == "*all" {
                    let ask = ApprovalRequest(kind: .saveRule, stepID: "rule", title: "Delete all your rules?", subject: "\(engine.rules.count) rules", explanation: "They stop running and can't be brought back.",
                                              diff: engine.rules.map { DiffLine(.removed, $0.description) }, payload: "")
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                    engine.removeAll()
                    s.data.result = AIResult(title: "Rules deleted", body: "All your rules are gone."); s.data.spoken = "Done. All your rules are gone."
                    return "Deleted"
                }
                let hits = engine.find(query)
                guard !hits.isEmpty else { throw StepFailure(message: "I don't have a rule like that. Say “what rules do I have” to hear them.", recoverable: false) }
                guard hits.count == 1, let r = hits.first else {
                    throw StepFailure(message: "That matches \(hits.count) rules. Say a bit more, like the trigger. " + hits.prefix(3).map(\.description).joined(separator: " "), recoverable: false)
                }
                if let on { engine.setEnabled(r.id, on) } else { engine.remove(r.id) }
                s.data.result = AIResult(title: on == nil ? "Rule removed" : (on! ? "Rule on" : "Rule off"), body: r.description)
                s.data.spoken = on == nil ? "Okay, I removed it." : (on! ? "Okay, it's on." : "Okay, it's off.")
                return "Done"
            }]
        case .control(let actions):
            return [one("do", actions.count == 1 ? RuleDescriber.action(actions[0]).prefix(1).uppercased() + RuleDescriber.action(actions[0]).dropFirst() : "Do it on your Mac", "On this Mac") { s in
                s.data.keepLast = true
                guard let runner = s.runner else { throw StepFailure(message: "Mac control isn't available in this build.", recoverable: false) }
                var results: [String] = []
                if AppCommandParser.needsApproval(actions) {
                    let lines = actions.map { DiffLine(.context, RuleDescriber.action($0).prefix(1).uppercased() + RuleDescriber.action($0).dropFirst()) }
                    let ask = ApprovalRequest(kind: .controlApp, stepID: "do", title: "Type and send this?", subject: "Another app",
                                              explanation: "Kiki will do this in the app, then press Return. Whatever you said is typed exactly.", diff: lines, payload: lines.map(\.text).joined(separator: "; "))
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                }
                var opened: [String] = [], missing: [String] = []
                for (i, a) in actions.enumerated() {
                    do {
                        if case .openApp(let name) = a {
                            // Several apps in a row: launch them one after another without waiting for each to settle.
                            let more = actions.dropFirst(i + 1).first.map { if case .openApp = $0 { return true } else { return false } } ?? false
                            do {
                                let r = try await runner.perform(a, settle: !more)
                                opened.append(r.hasPrefix("Opened ") ? String(r.dropFirst(7)).trimmingCharacters(in: CharacterSet(charactersIn: ".")) : r)
                            } catch let e as MacControlError {
                                if actions.count == 1 { throw e }
                                if case .appNotFound = e { missing.append(name) } else { throw e }
                            }
                        } else if case .runShortcut(let q) = a {
                            let exact = try await ActionRunner.resolveShortcut(q)
                            let ask = ApprovalRequest(kind: .runShortcut, stepID: "do", title: "Run “\(exact)”?", subject: "Shortcut",
                                                      explanation: "This runs your Shortcut. Shortcuts can do many things, so Kiki checks first.", diff: [DiffLine(.context, exact)], payload: exact)
                            guard try await s.awaitApproval(ask) else { throw Aborted() }
                            results.append(try await runner.perform(.runShortcut(exact)))
                        } else {
                            results.append(try await runner.perform(a))
                        }
                    } catch let e as MacControlError { throw StepFailure(message: e.description, recoverable: false) }
                }
                if !opened.isEmpty {
                    let list = opened.count <= 1 ? opened.joined() : opened.dropLast().joined(separator: ", ") + " and " + opened.last!
                    results.insert("Opened \(list).", at: 0)
                }
                if !missing.isEmpty { results.append("I couldn't find \(missing.joined(separator: " or ")).") }
                if opened.isEmpty && results.count == missing.count && !missing.isEmpty { throw StepFailure(message: results.joined(separator: " "), recoverable: false) }
                s.data.result = AIResult(title: "Done", body: results.joined(separator: " "))
                s.data.spoken = results.count == 1 ? results[0] : (opened.count > 1 && results.count == 1 + missing.count ? results.joined(separator: " ") : "Done.")
                return "Done"
            }]
        case .timer(let minutes):
            return [one("timer", minutes == 0 ? "Stop the timer" : "Start a \(minutes)-minute timer", "Focus timer") { s in
                s.data.keepLast = true
                if minutes == 0 {
                    pro.stopFocus(); s.data.result = AIResult(title: "Timer stopped", body: "The focus timer is off."); s.data.spoken = "Okay, timer stopped."
                } else {
                    pro.startFocus(minutes); s.data.result = AIResult(title: "Timer started", body: "\(minutes) minutes. You've got this.")
                    s.data.spoken = "Okay, \(minutes) minutes. Go."
                }
                return "Done"
            }]
        case .copyLast:
            return [one("copy", "Copy what I just made", "Clipboard") { s in
                s.data.keepLast = true
                guard let last = s.lastOutput, Date().timeIntervalSince(last.at) < 30 * 60 else { throw StepFailure(message: "There's nothing from me to copy yet.", recoverable: false) }
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(last.text, forType: .string)
                s.data.result = AIResult(title: "Copied", body: last.text)
                s.data.spoken = "Copied."
                return "Copied"
            }]
        case .repeatLast:
            return [one("repeat", "Say it again", "Kiki's voice") { s in
                s.data.keepLast = true
                // The last real answer (not a short "Done"/"Copied" acknowledgement).
                var line = pro.lastSpoken
                if let last = s.lastOutput, Date().timeIntervalSince(last.at) < 30 * 60 { line = ChatPrompt.spoken(last.text) }
                guard !line.isEmpty else { throw StepFailure(message: "I haven't said anything yet.", recoverable: false) }
                s.data.result = AIResult(title: "Kiki", body: line)
                s.data.spoken = line
                return "Done"
            }]
        case .paste(let source):
            return [one("paste", "Type it into the field", "In the app you were using") { s in
                s.data.keepLast = true
                var text: String
                switch source {
                case .literal(let t): text = t
                case .lastOutput:
                    if let last = s.lastOutput, Date().timeIntervalSince(last.at) < 30 * 60 { text = last.text } else { text = ContextReader.clipboardText() ?? "" }
                case .clipboard: text = ContextReader.clipboardText() ?? ""
                }
                text = text.trimmingCharacters(in: .newlines)
                guard !text.isEmpty else { throw StepFailure(message: "I don't have anything to type yet. Ask me something first, or tell me what to type (“type hello world”).", recoverable: false) }
                guard let front = s.front ?? ContextReader.frontApp() else { throw StepFailure(message: "I couldn't tell which app to type into. Click the field first, then ask again.", recoverable: true) }
                guard TextInjector.paste(text, intoApp: front.pid) else {
                    MediaKeys.requestPermissionOnce()
                    throw StepFailure(message: "HeyKiki needs Accessibility access to type for you. Allow it in System Settings › Privacy & Security › Accessibility, then try again.", recoverable: true)
                }
                s.data.result = AIResult(title: "Typed into \(front.name)", body: text)
                s.data.spoken = "Done."
                return "Typed into \(front.name)"
            }]
        case .transform(let req):
            let remote = !provider.kind.isLocal
            let lowered = req.instruction.lowercased()
            var out = [one("read", "Read your text", "Selected text, or what you copied") { s in
                var text = ""
                var fromSelection = false
                if let pid = s.front?.pid, case .text(let t) = await ContextReader.selection(pid: pid, bundleID: s.front?.bundleID) { text = t; fromSelection = true }
                if text.isEmpty, ActionContext.mentionsClipboard(req.instruction) { text = ContextReader.clipboardText() ?? "" }
                if text.isEmpty, ["that", " it", "your answer", "your reply", "the code"].contains(where: { lowered.contains($0) }), let last = s.lastOutput, Date().timeIntervalSince(last.at) < 30 * 60 { text = last.text }
                guard !text.isEmpty else {
                    throw StepFailure(message: "Select the text first (or copy it and say “…what I copied”), then ask again.", recoverable: true)
                }
                guard text.count <= ActionValidator.maxInputCharacters else { throw ActionValidationError.tooLarge(text.count) }
                s.data.context.selectedText = text
                s.data.fromSelection = fromSelection
                return "\(text.count) characters"
            }]
            let prompt: @MainActor (AISessionController) -> String = { s in
                "Instruction: " + Redactor.redact(req.instruction) + "\n" + TransformGuard.hints(for: req.instruction) + "\n\nText:\n" + Redactor.redact(s.data.context.selectedText ?? "")
            }
            if remote { out.append(one("review", "Review what will be sent", "To \(provider.destination)") { s in try await s.confirmSend(prompt(s), to: provider) }) }
            out.append(one("write", "Do it with \(provider.displayName)", "Thinking…") { s in
                let original = s.data.context.selectedText ?? ""
                var r = TransformOutput.clean(try await provider.complete(instructions: Prompts.transform, prompt: prompt(s)), original: original)
                // The small model sometimes hands the text back unchanged. Try once more, then say so honestly.
                if TransformGuard.isUnchanged(original: original, result: r) {
                    r = TransformOutput.clean(try await provider.complete(instructions: Prompts.transform, prompt: prompt(s) + "\n\n" + TransformGuard.retryNote), original: original)
                    if TransformGuard.isUnchanged(original: original, result: r) {
                        throw StepFailure(message: "I couldn't make that any different. Tell me what to change, like “add a hook and one hashtag”.", recoverable: false)
                    }
                }
                guard !r.isEmpty else { throw StepFailure(message: "I couldn't produce a result. Press Retry.", recoverable: true) }
                s.data.output = r; s.data.reply = r
                return "Done"
            })
            out.append(one("apply", req.replace ? "Replace your text (needs approval)" : "Copy the result (needs approval)", "Nothing changes until you say so") { s in
                let result = s.data.output ?? ""
                let original = s.data.context.selectedText ?? ""
                // Replace in place when the text was selected, or when you said to change it right there (the selection is usually still active).
                let replaceHint = ["replace", " there", "in place", "directly", "in the post", "in the box", "right here", "make the changes"].contains { lowered.contains($0) }
                if req.replace && (s.data.fromSelection || replaceHint) {
                    let appName = s.front?.name ?? "the app"
                    let diff = LineDiff.diff(old: original, new: result)
                    let ask = ApprovalRequest(kind: .replaceText, stepID: "apply", title: "Replace your text?", subject: appName,
                                              explanation: "This replaces the selected text in \(appName) with the version below. ⌘Z undoes it.", diff: diff, payload: result)
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                    guard let front = s.front ?? ContextReader.frontApp(), TextInjector.paste(result, intoApp: front.pid) else {
                        throw StepFailure(message: "HeyKiki needs Accessibility access to replace text. Allow it in System Settings › Privacy & Security › Accessibility, then try again.", recoverable: true)
                    }
                    s.data.result = AIResult(title: "Replaced in \(front.name)", body: result)
                    s.data.spoken = "Done. ⌘Z undoes it."
                    return "Replaced"
                } else {
                    let ask = ApprovalRequest(kind: .copyReply, stepID: "apply", title: "Copy this result?", subject: "Result",
                                              explanation: "Approve to copy it to your clipboard.", diff: result.components(separatedBy: "\n").map { DiffLine(.added, $0) }, payload: result)
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(result, forType: .string)
                    s.data.result = AIResult(title: "Result copied", body: result)
                    s.data.spoken = "Done. It's on your clipboard."
                    return "Copied"
                }
            })
            return out
        case .brief(let kind):
            return [one("brief", kind == .morning ? "Look at your day" : "Look back at your day", "Calendar, focus log, promises") { s in
                let b = pro.brief(kind)
                s.data.result = AIResult(title: b.title, body: b.body)
                s.data.spoken = b.spoken
                return "Done"
            }]
        case .streak:
            return [one("coach", "Check your focus log", "On this Mac") { s in
                let best = pro.focus.bestStreak()
                var body = pro.focus.coaching()
                body += "\n\nStreak: \(pro.focus.streak()) day\(pro.focus.streak() == 1 ? "" : "s") · best \(best) · today \(pro.focus.minutes(on: Date())) min"
                s.data.result = AIResult(title: "Focus check-in", body: body)
                s.data.spoken = pro.focus.coaching()
                return "Done"
            }]
        case .promises:
            return [one("promises", "Read your promises", "Kiki's promise list") { s in
                let open = PromiseBook.open(pro.promises)
                let body = open.isEmpty ? "Nothing open. Say “I promised Sam the report by Friday” and I'll remember it."
                    : open.map { "• \($0.text)" + ($0.due.map { " (by \($0.formatted(date: .abbreviated, time: .shortened)))" } ?? "") }.joined(separator: "\n")
                s.data.result = AIResult(title: "Your promises", body: body)
                s.data.spoken = open.isEmpty ? "You have no open promises." : "You have \(open.count) open promise\(open.count == 1 ? "" : "s"). The next one is: \(open[0].text)."
                return "\(open.count) open"
            }]
        case .mode(let m):
            return [one("mode", "Switch to \(m.title.lowercased())", "Kiki's voice modes") { s in
                pro.setMode(m)
                s.data.result = AIResult(title: m == .normal ? "Back to normal" : "\(m.title) mode", body: m.confirmation)
                s.data.spoken = ""   // setMode already spoke
                return "Done"
            }]
        case .recallClipboard(let q):
            return [one("recall", "Search clipboard memory", "Text you copied while HeyKiki was running") { s in
                let a = pro.clips.answer(for: q)
                s.data.result = AIResult(title: a.title, body: a.body)
                s.data.spoken = a.spoken
                return pro.clips.recall(q).isEmpty ? "No match" : "Found"
            }]
        case .capture(let c):
            // Do it, then tell the user. A reminder/note you asked for by voice is added right away unless you turned
            // on "Confirm before adding reminders and notes" in Settings › Pro.
            let save: @MainActor (AISessionController) async throws -> String = { s in
                do {
                    let done = try await pro.perform(c)
                    s.data.result = AIResult(title: done, body: c.title + (c.dueText.map { "\nWhen: \($0)" } ?? ""))
                    s.data.spoken = c.spokenConfirmation()
                    return done
                } catch let e as ProController.CaptureError {
                    throw StepFailure(message: e.description, recoverable: true)
                }
            }
            var steps = [one("understand", "Understand the request", "On this Mac") { _ in c.dueText.map { "\(c.kind.rawValue) · \($0)" } ?? c.kind.rawValue }]
            if prefs.proConfirmCapture {
                steps.append(one("approve", "Add to \(c.destination) (needs approval)", "Waiting for you") { s in
                    var diff = [DiffLine(.added, "\(c.kind == .note ? "Note" : (c.kind == .promise ? "Promise" : "Reminder")): \(c.title)")]
                    if let d = c.dueText { diff.append(DiffLine(.added, "When: \(d)")) }
                    let req = ApprovalRequest(kind: .capture, stepID: "approve", title: "Add to \(c.destination)?", subject: c.destination,
                                              explanation: "Kiki understood this. Nothing is saved until you approve.", diff: diff, payload: c.title)
                    guard try await s.awaitApproval(req) else { throw Aborted() }
                    return try await save(s)
                })
            } else {
                steps.append(one("approve", "Save to \(c.destination)", "On this Mac") { s in try await save(s) })
            }
            return steps
        case .draftReply(let utterance):
            let remote = !provider.kind.isLocal
            let instruction = ReplyRequest.instruction(from: utterance)
            let lowered = utterance.lowercased()
            // Read a message only when the request is about one ("reply to this", "what I copied"), or says nothing to write from.
            let wantsSource = instruction == nil || ["reply to", "respond to", "to this", "to that", "selected", "copied", "clipboard", "help me reply", "answer this"].contains { lowered.contains($0) }
            var out = [one("read", wantsSource ? "Read the message" : "Understand what to say", wantsSource ? "Selected text, or what you copied" : "From what you said") { s in
                s.data.instruction = instruction
                var message = ""
                if wantsSource {
                    message = s.data.pasted?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if message.isEmpty, let pid = s.front?.pid, case .text(let t) = await ContextReader.selection(pid: pid, bundleID: s.front?.bundleID) { message = t }
                    if message.isEmpty, ActionContext.mentionsClipboard(utterance) { message = ContextReader.clipboardText() ?? "" }
                    if message.isEmpty && instruction == nil {
                        throw StepFailure(message: "Tell me what to say (“draft a reply saying I'm free after 3”), or select the message you want to answer, then press Retry.", recoverable: true)
                    }
                }
                guard message.count <= ActionValidator.maxInputCharacters else { throw ActionValidationError.tooLarge(message.count) }
                s.data.context.selectedText = message.isEmpty ? nil : message
                return message.isEmpty ? (instruction ?? "") : "\(message.count) characters"
            }]
            let prompt: @MainActor (AISessionController, String) -> String = { s, extra in
                let want = Redactor.redact(s.data.instruction ?? utterance)
                var p: String
                if let msg = s.data.context.selectedText, !msg.isEmpty {
                    p = "Message to reply to:\n" + Redactor.redact(msg) + "\n\nWhat the reply should say / the user's request: " + want
                } else {
                    p = "Write a message for the user to send. What it should say: " + want
                }
                return p + extra
            }
            if remote {
                out.append(one("review", "Review what will be sent", "To \(provider.destination)") { s in try await s.confirmSend(prompt(s, ""), to: provider) })
            }
            out.append(one("write", "Write a reply with \(provider.displayName)", "Thinking…") { s in
                var r = try await provider.complete(instructions: Prompts.reply, prompt: prompt(s, "")).trimmingCharacters(in: .whitespacesAndNewlines)
                // The draft must keep your times and days ("3 p.m." never becomes "3 a.m."). One retry, then your own words.
                if let ins = s.data.instruction, !ins.isEmpty, !DraftGuard.preserves(instruction: ins, draft: r) {
                    let facts = DraftGuard.facts(ins).sorted().joined(separator: ", ")
                    r = try await provider.complete(instructions: Prompts.reply, prompt: prompt(s, "\n\nIMPORTANT: your last draft changed a time or day. The message must contain exactly: \(facts).")).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !DraftGuard.preserves(instruction: ins, draft: r) { r = ReplyRequest.literal(ins) }
                }
                guard !r.isEmpty else { throw StepFailure(message: "The model returned an empty reply. Press Retry.", recoverable: true) }
                s.data.reply = r
                return "Drafted"
            })
            out.append(one("approve", "Review the reply (needs approval)", "Nothing is sent") { s in
                let reply = s.data.reply ?? ""
                let req = ApprovalRequest(kind: .copyReply, stepID: "approve", title: "Copy this reply?", subject: "Draft reply",
                                          explanation: "HeyKiki never sends messages. Approve to copy it, then paste it where you want to send it.",
                                          diff: reply.components(separatedBy: "\n").map { DiffLine(.added, $0) }, payload: reply)
                guard try await s.awaitApproval(req) else { throw Aborted() }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(reply, forType: .string)
                s.data.result = AIResult(title: "Reply copied", body: reply + "\n\nCopied to your clipboard. Paste it where you want to send it.")
                s.data.spoken = "Done. The reply is on your clipboard."
                return "Copied"
            })
            return out
        }
    }
}


// MARK: - Kiki answers questions

extension AISessionController {
    fileprivate func runChat(provider: LLMProvider, availability: ProviderAvailability) async {
        // "Who made you?": a fixed answer, not the model's guess.
        if let line = KikiIdentity.answer(for: data.utterance) {
            let question = data.utterance
            plan = [PlannedStep(step: TaskStep(id: "about", title: "Answer"), startDetail: "About Kiki") { s in
                s.chat.add(question: question, answer: line)
                s.data.output = line
                s.data.result = AIResult(title: "Kiki", body: line)
                s.data.spoken = (s.requestWasSpoken || s.prefs.aiSpeakResponses) ? line : ""
                return "Done"
            }]
            send(.plan(summary: "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
            await runSteps()
            return
        }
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

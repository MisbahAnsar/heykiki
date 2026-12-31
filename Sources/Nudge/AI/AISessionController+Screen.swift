import AppKit
import NudgeCore

// MARK: - Screen, selected text and small multi-step requests

extension AISessionController {
    /// Handles requests about "this" (your screen, the selected text) and ones with a second step ("… and copy the
    /// fix"). False leaves the request to the usual routing, so every command works as before.
    func runAboutScreen(provider: LLMProvider, availability: ProviderAvailability) async -> Bool {
        let asked = screenAsked
        let split = Followups.split(data.utterance)
        let question = split.question
        let followups = split.followups
        let need = ScreenAsk.need(question)
        guard asked || need != .none || !followups.isEmpty, KikiIdentity.answer(for: question) == nil else { return false }

        let intent = ProIntentRouter.route(question)
        var transformNeedsText = false
        switch intent {
        case nil:
            break
        case .transform, .draftReply:
            if asked { break }
            // Reading ("summarize this") is an answer like any other. Rewriting and replying stay Pro, as before.
            let reading = ["summari", "tldr", "tl;dr"].contains { question.lowercased().contains($0) }
            if reading { break }
            if pro?.isUnlocked == false { return false }
            if !followups.isEmpty { break }
            transformNeedsText = true
        default:
            return false   // capture, timers, rules, music…: a command, not a question about the screen
        }

        // The selection is only read when the request points at it (or you used "See screen").
        var selection = data.pasted?.trimmingCharacters(in: .whitespacesAndNewlines)
        if selection?.isEmpty == true { selection = nil }
        if selection == nil, asked || need == .pointed, let front {
            if case .text(let t) = ContextReader.selectedText(pid: front.pid) { selection = t }
            // Browsers and Electron apps often hide the selection from Accessibility: a safe ⌘C, only for "this".
            if selection == nil, need == .pointed, case .text(let t) = await ContextReader.selection(pid: front.pid, bundleID: front.bundleID) { selection = t }
        }
        guard !Task.isCancelled else { return true }

        // "rewrite this" with the text in hand: the Pro flow that can replace it in place, unchanged.
        if transformNeedsText, selection != nil || ActionContext.mentionsClipboard(question) || need != .pointed || !(ScreenVision.isEnabled && ScreenGrabber.isAllowed) { return false }

        if intent == nil, !asked, followups.isEmpty, let routed = IntentRouter.route(question), let kind = ActionKind(rawValue: routed.action) {
            // The on-device explain / diagnose actions stay where they can work; without them the question goes to Kiki.
            switch kind {
            case .explainSelection, .diagnoseError:
                if need != .screen, availability.isAvailable, selection != nil || data.pasted != nil || ActionContext.mentionsClipboard(question) { return false }
            default:
                return false
            }
        }

        let plan = ScreenPlan.decide(need: need, asked: asked, permitted: ScreenVision.isEnabled && ScreenGrabber.isAllowed, hasSelection: selection != nil)
        lastPlanSource = plan.capture ? "screen" : "context"
        var context = asked || need != .none ? await ContextGatherer.gather(front: front) : AppContext()
        context.selection = selection
        guard !Task.isCancelled else { return true }
        await runAssist(question: question, followups: followups, context: context, plan: plan, provider: provider, availability: availability)
        return true
    }

    private func runAssist(question: String, followups: Followups, context: AppContext, plan screen: ScreenPlan,
                           provider: LLMProvider, availability: ProviderAvailability) async {
        let shot = ScreenShot()
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses || !followups.isEmpty
        var steps: [PlannedStep] = []

        if screen.capture {
            steps.append(PlannedStep(step: TaskStep(id: "look", title: "Look at your screen"), startDetail: AISnapshot.lookingDetail) { s in
                if let jpeg = await ScreenGrabber.capture(pid: s.front?.pid) { shot.dataURL = ScreenImage.dataURL(jpeg) }
                try Task.checkCancellation()
                return shot.dataURL == nil ? "Couldn't take a picture" : "One picture, not saved"
            })
        } else if context.hasSelection {
            steps.append(PlannedStep(step: TaskStep(id: "look", title: "Read your selection"), startDetail: "Reading…") { _ in
                "\(min(context.selection?.count ?? 0, AppContext.maxSelection)) characters"
            })
        }

        steps.append(PlannedStep(step: TaskStep(id: "answer", title: "Think it over"), startDetail: screen.capture ? AISnapshot.lookingDetail : "Thinking…") { s in
            // The server refuses more than 4,000 characters: the note about the missing picture counts too.
            let note = screen.paused ? ScreenPlan.pausedNote : screen.needsAccess || (screen.capture && shot.dataURL == nil) ? ScreenPlan.blindNote : ""
            let prompt = note + String(Redactor.redact(s.chatPrompt(for: question)).suffix(ConversationHistory.maxPromptChars - note.count))
            let answer = try await s.askAbout(prompt: prompt, context: context.fields, image: shot.dataURL, availability: availability)
            shot.dataURL = nil   // done with it
            s.remember(question: question, answer: answer.text)
            s.data.output = answer.text
            s.answerApp = s.front
            let paused = screen.paused ? ScreenPlan.pausedNotice(context: context.fields) : nil
            var result = AIResult(title: "Kiki", body: [answer.text, answer.notice, paused].compactMap { $0 }.joined(separator: "\n\n"))
            result.isAnswer = true
            result.needsScreenAccess = screen.needsAccess
            if screen.needsAccess { result.screenAccessNote = ScreenPlan.blindNotice(context: context.fields) }
            s.data.result = result
            s.data.spoken = speakAloud ? ChatPrompt.spoken(answer.text) : ""
            return "Done"
        })

        if followups.copy {
            steps.append(PlannedStep(step: TaskStep(id: "copy", title: "Copy it"), startDetail: "Clipboard") { s in
                NSPasteboard.general.replaceContents(with: Followups.copyable(s.data.output ?? "", fixOnly: followups.copyFixOnly))
                if speakAloud { s.data.spoken = "Done. It's on your clipboard." }
                return "Copied"
            })
        }
        if followups.saveNote {
            steps.append(PlannedStep(step: TaskStep(id: "note", title: "Save a note"), startDetail: "Notes") { s in
                try await s.saveNote(s.data.output ?? "")
                if speakAloud { s.data.spoken = followups.copy ? "Done. It's copied and saved as a note." : "Done. I saved it as a note." }
                return "Saved"
            })
        }

        plan = steps
        send(.plan(summary: screen.capture ? "Look and answer" : "Answer your question", steps: plan.map(\.step), provider: "Kiki"))
        await runSteps()
    }

    /// One reply about the screen or selection. No tools: words on a screen must never start anything on the Mac.
    private func askAbout(prompt: String, context: [String: String], image: String?, availability: ProviderAvailability) async throws -> (text: String, notice: String?) {
        let headers = chatHeaders()
        let refusal = RefusalBox()
        let cloud = HeyKikiChatProvider(endpoint: chatEndpoint, extraHeaders: { headers }, onRefusal: { refusal.set(status: $0, body: $1) })
        var reply = ""
        if (await cloud.availability()).isAvailable {
            do {
                for try await piece in cloud.streamTurn(prompt: prompt, tools: false, context: context, image: image) {
                    if case .text(let t) = piece { reply += t }
                }
            } catch {
                try Task.checkCancellation()
                Log.app.info("screen question failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
            }
        }
        try Task.checkCancellation()
        reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.isEmpty { return (reply, nil) }

        // Selected text can still be handled on this Mac. A picture can't.
        if image == nil, let selection = context["selection"] {
            let apple = AppleOnDeviceProvider()
            if (await apple.availability()).isAvailable,
               let local = try? await apple.complete(instructions: ChatPrompt.instructions, prompt: prompt + "\n\nSelected text:\n" + selection) {
                return (ChatPrompt.clean(local), refusal.message)
            }
        }
        let why = refusal.message ?? "Kiki couldn't reach her server. Check your connection and press Retry."
        throw StepFailure(message: why, recoverable: !ServerRefusal.isLimit(why))
    }

    private func saveNote(_ text: String) async throws {
        guard let pro else { throw StepFailure(message: "Notes aren't available in this build.", recoverable: false) }
        do { _ = try await pro.perform(QuickCapture(kind: .note, title: text)) }
        catch let e as ProController.CaptureError { throw StepFailure(message: e.description, recoverable: true) }
    }

    // MARK: Buttons under an answer

    private var shownAnswer: String? {
        guard let result = snapshot.result, result.isAnswer else { return nil }
        return recentOutput ?? result.body
    }

    /// "Copy result": the code if there is some, else the whole answer.
    func copyAnswer() {
        guard let text = shownAnswer else { return }
        NSPasteboard.general.replaceContents(with: Followups.copyable(text))
    }

    /// Types the answer into the app you asked from. Never presses Return.
    @discardableResult
    func insertAnswer() -> Bool {
        guard let text = shownAnswer, let app = answerApp ?? ContextReader.frontApp() else { return false }
        if TextInjector.paste(Followups.copyable(text), intoApp: app.pid) { return true }
        AccessibilityAccess.request(bundleID: app.bundleID)
        return false
    }

    func saveAnswerNote() async -> Bool {
        guard let text = shownAnswer else { return false }
        do { try await saveNote(text); return true } catch { return false }
    }
}

/// The picture travels from the "look" step to the "answer" step and nowhere else.
@MainActor
private final class ScreenShot {
    var dataURL: String?
}

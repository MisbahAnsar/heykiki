import AppKit
import NudgeCore

// MARK: - Pro requests

extension AISessionController {
    func runPro(_ intent: ProIntent, provider: LLMProvider, availability: ProviderAvailability) async {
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
        if intent.requiresPro, let msg = pro.lockedMessage(for: intent.feature, named: intent.lockName) { send(.fail(msg, recoverable: false)); return }
        if case .draftReply = intent, !availability.isAvailable {
            send(.fail(availability.reason ?? "The model is unavailable.", recoverable: true)); return
        }
        plan = proSteps(intent, pro: pro, provider: provider)
        send(.plan(summary: intent.title, steps: plan.map(\.step), provider: provider.kind == .appleOnDevice ? "Kiki Pro" : provider.displayName))
        if plan.count > 1 { try? await Task.sleep(nanoseconds: 120_000_000) }
        await runSteps()
    }

    func proSteps(_ intent: ProIntent, pro: ProController, provider: LLMProvider) -> [PlannedStep] {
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
            return [one("do", actions.count == 1 ? RuleDescriber.action(actions[0]).capitalizedFirst : "Do it on your Mac", "On this Mac") { s in
                s.data.keepLast = true
                guard let runner = s.runner else { throw StepFailure(message: "Mac control isn't available in this build.", recoverable: false) }
                var results: [String] = []
                if AppCommandParser.needsApproval(actions) {
                    let lines = actions.map { DiffLine(.context, RuleDescriber.action($0).capitalizedFirst) }
                    let ask = ApprovalRequest(kind: .controlApp, stepID: "do", title: "Type and send this?", subject: "Another app",
                                              explanation: "Kiki will do this in the app, then press Return. Whatever you said is typed exactly.", diff: lines, payload: lines.map(\.text).joined(separator: "; "))
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                }
                var opened: [String] = [], missing: [String] = []
                let target = ActionTarget()
                for (i, a) in actions.enumerated() {
                    try Task.checkCancellation()   // "Hey Kiki" stopped this request part way
                    do {
                        if case .openApp(let name) = a {
                            // Several apps in a row: launch them one after another without waiting for each to settle.
                            let more = actions.dropFirst(i + 1).first.map { if case .openApp = $0 { return true } else { return false } } ?? false
                            do {
                                let r = try await runner.perform(a, settle: !more, in: target)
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
                            results.append(try await runner.perform(a, in: target))
                        }
                    } catch let e as MacControlError { throw StepFailure(message: e.description, recoverable: false) }
                }
                if !opened.isEmpty {
                    let list = opened.count <= 1 ? opened.joined() : opened.dropLast().joined(separator: ", ") + " and " + opened.last!
                    results.insert("Opened \(list).", at: 0)
                }
                try Task.checkCancellation()
                if !missing.isEmpty { results.append("I couldn't find \(missing.joined(separator: " or ")).") }
                if opened.isEmpty && results.count == missing.count && !missing.isEmpty { throw StepFailure(message: results.joined(separator: " "), recoverable: false) }
                s.data.startedMusic = actions.contains(where: \.startsMusic)
                s.data.changedApp = actions.contains { if case .openApp = $0 { return true }; if case .quitApp = $0 { return true }; return false }
                s.data.result = AIResult(title: "Done", body: results.joined(separator: " "))
                let spoken = results.joined(separator: " ")
                s.data.spoken = spoken.isEmpty ? "Done." : spoken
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
                guard let text = s.recentOutput else { throw StepFailure(message: "There's nothing from me to copy yet.", recoverable: false) }
                NSPasteboard.general.replaceContents(with: text)
                s.data.result = AIResult(title: "Copied", body: text)
                s.data.spoken = "Copied."
                return "Copied"
            }]
        case .repeatLast:
            return [one("repeat", "Say it again", "Kiki's voice") { s in
                s.data.keepLast = true
                // The last real answer (not a short "Done"/"Copied" acknowledgement).
                var line = pro.lastSpoken
                if let text = s.recentOutput { line = ChatPrompt.spoken(text) }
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
                    text = s.recentOutput ?? ContextReader.clipboardText() ?? ""
                case .clipboard: text = ContextReader.clipboardText() ?? ""
                }
                text = text.trimmingCharacters(in: .newlines)
                guard !text.isEmpty else { throw StepFailure(message: "I don't have anything to type yet. Ask me something first, or tell me what to type (“type hello world”).", recoverable: false) }
                guard let front = s.front ?? ContextReader.frontApp() else { throw StepFailure(message: "I couldn't tell which app to type into. Click the field first, then ask again.", recoverable: true) }
                guard TextInjector.paste(text, intoApp: front.pid) else {
                    AccessibilityAccess.request(bundleID: front.bundleID)
                    throw StepFailure(message: "HeyKiki needs access to \(front.name) to type for you. Choose \(front.name) in System Settings, then try again.", recoverable: true)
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
                if text.isEmpty, ["that", " it", "your answer", "your reply", "the code"].contains(where: { lowered.contains($0) }), let recent = s.recentOutput { text = recent }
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
                    let target = s.front ?? ContextReader.frontApp()
                    guard let target, TextInjector.paste(result, intoApp: target.pid) else {
                        AccessibilityAccess.request(bundleID: target?.bundleID)
                        let name = target?.name ?? "that app"
                        throw StepFailure(message: "HeyKiki needs access to \(name) to replace text. Choose \(name) in System Settings, then try again.", recoverable: true)
                    }
                    s.data.result = AIResult(title: "Replaced in \(target.name)", body: result)
                    s.data.spoken = "Done. ⌘Z undoes it."
                    return "Replaced"
                } else {
                    let ask = ApprovalRequest(kind: .copyReply, stepID: "apply", title: "Copy this result?", subject: "Result",
                                              explanation: "Approve to copy it to your clipboard.", diff: result.components(separatedBy: "\n").map { DiffLine(.added, $0) }, payload: result)
                    guard try await s.awaitApproval(ask) else { throw Aborted() }
                    NSPasteboard.general.replaceContents(with: result)
                    s.data.result = AIResult(title: "Result copied", body: result)
                    s.data.spoken = "Done. It's on your clipboard."
                    return "Copied"
                }
            })
            return out
        case .brief(let kind):
            return [one("brief", kind == .morning ? "Look at your day" : "Look back at your day", "Calendar, focus log, promises") { s in
                let b = await pro.brief(kind)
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
                NSPasteboard.general.replaceContents(with: reply)
                s.data.result = AIResult(title: "Reply copied", body: reply + "\n\nCopied to your clipboard. Paste it where you want to send it.")
                s.data.spoken = "Done. The reply is on your clipboard."
                return "Copied"
            })
            return out
        }
    }
}

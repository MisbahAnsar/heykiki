import AppKit
import EventKit
import NudgeCore

// MARK: - Local hands: Calendar events and Mail drafts, on this Mac only

extension AISessionController {
    /// "Put lunch with Sam on Thursday at 1": shows the event on an Allow card, then adds it with EventKit.
    func runEvent(_ event: EventRequest) async {
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        plan = [
            PlannedStep(step: TaskStep(id: "understand", title: "Understand the event"), startDetail: "On this Mac") { _ in event.whenText() },
            PlannedStep(step: TaskStep(id: "approve", title: "Add to Calendar (needs approval)"), startDetail: "Waiting for you") { s in
                s.data.keepLast = true
                let store = EKEventStore()
                let status = EKEventStore.authorizationStatus(for: .event)
                var title = event.calendarName
                if status == .fullAccess {
                    do { title = try LocalCalendar.target(event.calendarName, in: store).title }
                    catch let f as LocalCalendar.Failure { throw StepFailure(message: f.message, recoverable: false) }
                }
                let asks = status == .notDetermined
                let req = ApprovalRequest(kind: .addEvent, stepID: "approve", title: "Add to your calendar?", subject: title ?? "Calendar",
                                          explanation: asks ? "Kiki understood this. To add it, HeyKiki needs Calendar access, so macOS asks next. Nothing leaves your Mac."
                                                            : "Kiki understood this. Nothing is added until you allow it.",
                                          diff: event.summaryLines(calendarTitle: title).map { DiffLine(.added, $0) }, payload: event.title)
                guard try await s.awaitApproval(req) else { throw Aborted() }
                do {
                    let added = try await LocalCalendar.add(event, store: store)
                    LocalCalendar.lastAddedID = added.id
                    s.data.result = AIResult(title: "Added to \(added.calendar)", body: ([event.title] + event.summaryLines(calendarTitle: added.calendar).dropFirst()).joined(separator: "\n"))
                    s.data.spoken = speakAloud ? event.spokenConfirmation() : ""
                    return "Added"
                } catch let f as LocalCalendar.Failure {
                    throw StepFailure(message: f.message, recoverable: f.retryable)
                }
            },
        ]
        send(.plan(summary: "Add to your calendar", steps: plan.map(\.step), provider: "This Mac"))
        try? await Task.sleep(nanoseconds: 300_000_000)
        await runSteps()
    }

    /// "Draft an email to sam@example.com saying I'll be late": a draft window in Mail, never sent by itself. When they
    /// asked to send, the Allow card comes first.
    func runMail(_ request: MailRequest, provider: LLMProvider, availability: ProviderAvailability) async {
        if let pro, let msg = pro.lockedMessage(for: .replies) { send(.fail(msg, recoverable: false)); return }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: LocalMail.bundleID) != nil else {
            send(.fail("Mail isn't on this Mac, so I can't draft an email.", recoverable: false)); return
        }
        let remote = !provider.kind.isLocal
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        let isReply = request.kind == .reply
        var to: [String] = [], unknown: [String] = []
        if case .new(let names) = request.kind {
            for n in names {
                if MailRequest.isAddress(n) { to.append(n) }
                else if let found = pro?.people.email(for: n) { to.append(found) }
                else { unknown.append(n) }
            }
        }
        func one(_ id: String, _ title: String, _ start: String, _ body: @escaping @MainActor (AISessionController) async throws -> String) -> PlannedStep {
            PlannedStep(step: TaskStep(id: id, title: title), startDetail: start, run: body)
        }
        var steps: [PlannedStep] = []
        if isReply {
            steps.append(one("read", "Read the email", "The message selected in Mail") { s in
                let text = try await LocalMail.run(MailRequest.selectedMessageScript)
                if let why = MailRequest.failure(text) { throw StepFailure(message: why, recoverable: true) }
                s.data.context.selectedText = String(text.prefix(ActionValidator.maxInputCharacters))
                return "\(min(text.count, ActionValidator.maxInputCharacters)) characters"
            })
        }
        let prompt: @MainActor (AISessionController, String) -> String? = { s, extra in
            let want = request.instruction.map(Redactor.redact)
            if isReply, let msg = s.data.context.selectedText, !msg.isEmpty {
                return "Message to reply to:\n" + Redactor.redact(msg) + "\n\nWhat the reply should say / the user's request: " + (want ?? "a short, friendly reply") + extra
            }
            if let want { return "Write an email for the user to send. What it should say: " + want + extra }
            if let subject = request.subject { return "Write a short email for the user to send, about: " + Redactor.redact(subject) + extra }
            return nil
        }
        if remote {
            steps.append(one("review", "Review what will be sent", "To \(provider.destination)") { s in
                guard let p = prompt(s, "") else { return "Nothing to send" }
                return try await s.confirmSend(p, to: provider)
            })
        }
        steps.append(one("write", "Write the email", availability.isAvailable ? "With \(provider.displayName)" : "From what you said") { s in
            var body = request.instruction.map(ReplyRequest.literal) ?? ""
            if availability.isAvailable, let p = prompt(s, "") {
                var r = try await provider.complete(instructions: Prompts.reply, prompt: p).trimmingCharacters(in: .whitespacesAndNewlines)
                // Your times and days must survive drafting; otherwise your own words are used.
                if let ins = request.instruction, !ins.isEmpty, !DraftGuard.preserves(instruction: ins, draft: r) { r = ReplyRequest.literal(ins) }
                if !r.isEmpty { body = r }
            }
            if body.isEmpty && isReply {
                throw StepFailure(message: "Tell me what to say (“reply to this email saying I'm free after 3”), then ask again.", recoverable: false)
            }
            s.data.reply = body
            return body.isEmpty ? "Empty draft" : "Drafted"
        })
        steps.append(one("draft", "Open the draft in Mail", "Nothing is sent") { s in
            let body = s.data.reply ?? ""
            let out = try await LocalMail.run(isReply ? MailRequest.replyDraftScript(body: body)
                                                      : MailRequest.newDraftScript(to: to, subject: request.subject ?? "", body: body))
            if let why = MailRequest.failure(out) { throw StepFailure(message: why, recoverable: true) }
            LocalMail.lastDraft = isReply ? nil : MailRequest.DraftMark(subject: request.subject ?? "", to: to, body: body)
            var lines: [String] = []
            if !isReply { lines.append("To: " + (to.isEmpty ? "(empty)" : to.joined(separator: ", "))) }
            if let subject = request.subject { lines.append("Subject: " + subject) }
            if !body.isEmpty { lines.append(""); lines.append(body) }
            if !unknown.isEmpty { lines.append(""); lines.append("I don't have an address for \(unknown.joined(separator: " or ")), so add it in Mail.") }
            s.data.output = body
            s.data.result = AIResult(title: isReply ? "Reply open in Mail" : "Draft open in Mail", body: lines.joined(separator: "\n") + "\n\nNot sent. Check it in Mail and send it when you're ready.")
            s.data.spoken = speakAloud ? "Your draft is open in Mail. I haven't sent it." : ""
            return "Draft open"
        })
        if request.send {
            steps.append(one("send", "Send it (needs approval)", "Sending can't be undone") { s in
                guard !isReply, let mark = LocalMail.lastDraft else {
                    throw StepFailure(message: "I left the reply open in Mail for you to check and send there.", recoverable: false)
                }
                guard !to.isEmpty else { throw StepFailure(message: "The draft has no address to send to, so I left it open in Mail.", recoverable: false) }
                let body = s.data.reply ?? ""
                var diff = [DiffLine(.context, isReply ? "Reply to the selected email" : "To: " + to.joined(separator: ", "))]
                if let subject = request.subject { diff.append(DiffLine(.context, "Subject: " + subject)) }
                diff += body.components(separatedBy: "\n").map { DiffLine(.added, $0) }
                let ask = ApprovalRequest(kind: .sendMail, stepID: "send", title: "Send this email?", subject: isReply ? "Reply" : to.joined(separator: ", "),
                                          explanation: "Mail sends it straight away. Sending can't be undone. Say no and the draft stays open in Mail.", diff: diff, payload: body)
                guard try await s.awaitApproval(ask) else { throw Aborted() }
                let out = try await LocalMail.run(MailRequest.sendDraftScript(mark))
                if let why = MailRequest.failure(out) { throw StepFailure(message: why, recoverable: false) }
                s.data.result = AIResult(title: "Sent from Mail", body: (isReply ? "" : "To: " + to.joined(separator: ", ") + "\n\n") + body)
                s.data.spoken = speakAloud ? "Sent." : ""
                return "Sent"
            })
        }
        plan = steps
        send(.plan(summary: isReply ? "Draft a reply in Mail" : (request.send ? "Write and send an email" : "Draft an email"), steps: plan.map(\.step),
                   provider: provider.kind == .appleOnDevice ? "Kiki Pro" : provider.displayName))
        try? await Task.sleep(nanoseconds: 300_000_000)
        await runSteps()
    }
}

/// Calendar on this Mac through EventKit. Access is asked for only when the user allows adding an event.
@MainActor
enum LocalCalendar {
    struct Failure: Error { let message: String; var retryable = false }
    /// Developer diagnostics and clean-up after a check: the last event Kiki added.
    static var lastAddedID: String?

    static let denied = "Calendar access is off, so I can't add events. Turn on HeyKiki in System Settings › Privacy & Security › Calendars, then ask again."

    static func target(_ name: String?, in store: EKEventStore) throws -> EKCalendar {
        let writable = store.calendars(for: .event).filter(\.allowsContentModifications)
        guard let name else {
            guard let c = store.defaultCalendarForNewEvents ?? writable.first else {
                throw Failure(message: "Calendar isn't set up on this Mac yet: there's no calendar to add to. Add one in the Calendar app, then ask again.")
            }
            return c
        }
        let n = name.lowercased()
        if let c = writable.first(where: { $0.title.lowercased() == n }) ?? writable.first(where: { $0.title.lowercased().contains(n) || n.contains($0.title.lowercased()) }) { return c }
        let names = writable.map(\.title)
        throw Failure(message: "I couldn't find a calendar called “\(name)”." + (names.isEmpty ? "" : " Yours are: \(names.joined(separator: ", "))."))
    }

    static func add(_ e: EventRequest, store: EKEventStore) async throws -> (id: String, calendar: String) {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .writeOnly: break
        case .notDetermined:
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            guard granted else { throw Failure(message: denied) }
        default: throw Failure(message: denied)
        }
        let calendar: EKCalendar
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendar = try target(e.calendarName, in: store) }
        else if let c = store.defaultCalendarForNewEvents { calendar = c }
        else { throw Failure(message: "Calendar isn't set up on this Mac yet: there's no calendar to add to.") }
        let event = EKEvent(eventStore: store)
        event.title = e.title
        event.startDate = e.start
        event.endDate = e.end
        event.isAllDay = e.allDay
        event.notes = e.notes
        event.calendar = calendar
        do { try store.save(event, span: .thisEvent, commit: true) }
        catch { throw Failure(message: "Calendar didn't take the event: \(error.localizedDescription)", retryable: true) }
        return (event.eventIdentifier ?? "", calendar.title)
    }

    /// Developer mode: removes an event Kiki added (used to clean up after checking).
    static func remove(id: String) -> Bool {
        let store = EKEventStore()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let e = store.event(withIdentifier: id) else { return false }
        return (try? store.remove(e, span: .thisEvent, commit: true)) != nil
    }
}

/// Mail on this Mac through AppleScript. macOS asks the user once before HeyKiki may control Mail.
@MainActor
enum LocalMail {
    static let bundleID = "com.apple.mail"
    /// The draft Kiki opened last, so "send" sends that one and no other.
    static var lastDraft: MailRequest.DraftMark?

    static func run(_ source: String) async throws -> String {
        let result: Result<String, AppleScriptFailure> = await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(source, target: bundleID, allowPrompt: true) { c.resume(returning: $0) }
        }
        switch result {
        case .success(let out): return out
        case .failure(let f) where f.isPermissionDenied || f.needsConsent:
            throw AISessionController.StepFailure(message: "I need your OK to use Mail. Allow HeyKiki to control Mail in System Settings › Privacy & Security › Automation, then ask again.", recoverable: true)
        case .failure(let f):
            throw AISessionController.StepFailure(message: "Mail didn't answer (\(Redactor.redact(f.message))). Try again in a moment.", recoverable: true)
        }
    }
}

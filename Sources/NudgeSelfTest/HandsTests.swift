import Foundation
import NudgeCore

/// Calendar events and Mail drafts read from what the user said.
func handsTests() {
    eventParseTests()
    eventTextTests()
    mailParseTests()
    mailScriptTests()
    approvalKindTests()
}

private var cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()
/// Tuesday 22 December 2026, 10:00 in Kolkata.
private let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }

private func eventParseTests() {
    func ev(_ s: String) -> EventRequest? { EventRequest.parse(s, now: now, calendar: cal) }
    let lunch = ev("put lunch with Sam on Thursday at 1")
    check(lunch == EventRequest(title: "Lunch with Sam", start: at(24, 13)), "event: lunch with Sam on Thursday at 1 pm (got \(String(describing: lunch)))")
    let meet = ev("Add a meeting with Ana tomorrow at 3pm for 30 minutes to my Work calendar")
    check(meet?.title == "Meeting with Ana" && meet?.start == at(23, 15) && meet?.duration == 1800 && meet?.calendarName == "Work", "event: length and calendar (got \(String(describing: meet)))")
    let dentist = ev("schedule dentist appointment on Friday at 10am for an hour and a half")
    check(dentist?.title == "Dentist appointment" && dentist?.start == at(25, 10) && dentist?.duration == 5400, "event: an hour and a half")
    let party = ev("put the office party in my calendar on Thursday")
    check(party?.title == "Office party" && party?.allDay == true && party?.start == at(24, 0) && party?.end == at(25, 0), "event: no time means all day (got \(String(describing: party)))")
    let notes = ev("add a call with the bank tomorrow at 11am, notes: bring the statement")
    check(notes?.title == "Call with the bank" && notes?.notes == "bring the statement" && notes?.start == at(23, 11), "event: notes (got \(String(describing: notes)))")
    let named = ev("create an event called Design review on Monday at 4 for 2 hours")
    check(named?.title == "Design review" && named?.start == at(28, 16) && named?.duration == 7200, "event: called … (got \(String(describing: named)))")
    check(ev("Hey Kiki, book coffee with Priya tomorrow at 9:30am")?.start == at(23, 9, 30), "event: minutes and wake word")
    check(ev("add a meeting tomorrow at 3")?.title == "Meeting", "event: a meeting with no name")
    for s in ["remind me to call Sam at 5pm", "add a reminder for lunch tomorrow at 1", "put milk on my shopping list", "add lunch with Sam",
              "every Monday at 9 add a standup", "set a timer for lunch at 1", "what's on my calendar tomorrow", "when is my next meeting",
              "add this tab to bookmarks tomorrow", "play lunch music at 1", "add Sam to the meeting", "make a note: dinner on friday at 8"] {
        check(ev(s) == nil, "event: not an event: “\(s)”")
    }
    for example in KikiExamples.groups.flatMap(\.items) {
        check(ev(example.text) == nil || example.text.lowercased().contains("calendar"), "event: example “\(example.text)” isn't read as an event")
    }
}

private func eventTextTests() {
    let en = Locale(identifier: "en_GB")
    let e = EventRequest(title: "Lunch with Sam", start: at(24, 13), duration: 5400, calendarName: "Home", notes: "Bring the deck")
    let lines = e.summaryLines(calendar: cal, locale: en)
    check(lines.first == "Event: Lunch with Sam" && lines.contains("Length: 1 hour 30 minutes") && lines.contains("Calendar: Home") && lines.contains("Notes: Bring the deck"),
          "event: card rows (got \(lines))")
    check(e.whenText(calendar: cal, locale: en).hasPrefix("Thursday 24 December, 13:00") && e.whenText(calendar: cal, locale: en).hasSuffix("14:30"), "event: when (got \(e.whenText(calendar: cal, locale: en)))")
    let day = EventRequest(title: "Party", start: at(24, 0), allDay: true)
    check(day.whenText(calendar: cal, locale: en) == "Thursday 24 December, all day" && !day.summaryLines(calendar: cal, locale: en).contains { $0.hasPrefix("Length") }, "event: all day")
    check(EventRequest.lengthText(1800) == "30 minutes" && EventRequest.lengthText(3600) == "1 hour" && EventRequest.lengthText(7200) == "2 hours", "event: lengths")
    check(e.spokenConfirmation(calendar: cal, locale: en).hasPrefix("Done. Lunch with Sam is in your calendar for Thursday 24 December, 13:00 to"), "event: spoken")
    check(EventRequest.takeDuration("lunch for 45 minutes")?.1 == 2700 && EventRequest.takeDuration("lunch for 30 hours") == nil && EventRequest.takeDuration("lunch for Sam") == nil, "event: durations")
}

private func mailParseTests() {
    let a = MailRequest.parse("draft an email to sam@example.com saying I'll be 10 minutes late")
    check(a == MailRequest(kind: .new(to: ["sam@example.com"]), instruction: "I'll be 10 minutes late"), "mail: draft to an address (got \(String(describing: a)))")
    let b = MailRequest.parse("Write an email to Sam about the Lisbon trip saying we land at 6pm")
    check(b == MailRequest(kind: .new(to: ["Sam"]), subject: "The Lisbon trip", instruction: "we land at 6pm"), "mail: name, subject and body (got \(String(describing: b)))")
    let c = MailRequest.parse("send an email to ana@example.com and raj@example.com saying the build is green")
    check(c?.send == true && c?.kind == .new(to: ["ana@example.com", "raj@example.com"]), "mail: send, two people (got \(String(describing: c)))")
    let d = MailRequest.parse("reply to this email saying I'm free after 3")
    check(d == MailRequest(kind: .reply, instruction: "I'm free after 3"), "mail: reply to the selected email (got \(String(describing: d)))")
    check(MailRequest.parse("draft a reply to this email")?.kind == .reply && MailRequest.parse("draft a reply to this email")?.send == false, "mail: reply without words")
    check(MailRequest.parse("email Sam saying thanks for today")?.kind == .new(to: ["Sam"]) && MailRequest.parse("email Sam saying thanks for today")?.send == false, "mail: “email Sam” drafts")
    check(MailRequest.parse("draft an email in Mail saying hello")?.kind == .new(to: []), "mail: Mail named, no one yet")
    check(MailRequest.parse("draft an email to sam@example.com saying hi, don't send it")?.send == false, "mail: don't send")
    check(MailRequest.parse("draft an email to my boss and send it")?.send == true, "mail: and send it")
    let leave = MailRequest.parse("draft an email to my boss to take leave tomorrow")
    check(leave?.kind == .new(to: ["boss"]) && leave?.subject?.localizedCaseInsensitiveContains("leave") == true,
          "mail: purpose after the name is the topic (got \(String(describing: leave)))")
    for s in ["draft a reply saying I'm free after 3", "write an email saying I'm late", "what's in my email", "how many unread emails do I have",
              "summarize this email", "check my voicemail", "open mail", "text mom that I'll be late", "what is the email address for support",
              "send a message saying hi", "make this email more polite"] {
        check(MailRequest.parse(s) == nil, "mail: not a Mail draft: “\(s)”")
    }
    check(MailRequest.isAddress("sam@example.com") && !MailRequest.isAddress("Sam") && !MailRequest.isAddress("sam@x"), "mail: addresses")
}

private func mailScriptTests() {
    let s = MailRequest.newDraftScript(to: ["sam@example.com", "Sam"], subject: "Plan \"B\"", body: "Hi\\there")
    check(s.contains("visible:true") && s.contains("sam@example.com") && !s.contains("address:\"Sam\""), "mail: draft window, real addresses only")
    check(s.contains("Plan \\\"B\\\"") && s.contains("Hi\\\\there"), "mail: quotes and backslashes escaped")
    check(!s.contains("send"), "mail: a draft script never sends")
    check(s.contains("repeat 40 times") && MailRequest.selectedMessageScript.contains("repeat 40 times"),
          "mail: waits for Mail to load its accounts after a cold start")
    check(!MailRequest.replyDraftScript(body: "ok").contains("send") && MailRequest.replyDraftScript(body: "ok").contains("with opening window"), "mail: a reply draft never sends")
    let mark = MailRequest.DraftMark(subject: "Plan", to: ["sam@example.com", "Sam"], body: "  Hi there, the build is green and the release notes are ready to go out today.")
    check(mark.to == ["sam@example.com"] && mark.bodyStart.count == 60 && mark.bodyStart.hasPrefix("Hi there"), "mail: draft mark")
    let send = MailRequest.sendDraftScript(mark)
    check(send.contains("send d") && send.contains("{\"sam@example.com\"}") && send.contains("AMBIGUOUS"), "mail: send only Kiki's own draft, and only if it is the one match")
    check(MailRequest.discardDraftScript(mark).contains("close d saving no") && !MailRequest.discardDraftScript(mark).contains("send"), "mail: discarding never sends")
    check(MailRequest.failure("AMBIGUOUS")?.contains("didn't send") == true, "mail: two lookalike drafts send nothing")
    check(MailRequest.failure("NOACCOUNT")?.contains("isn't set up") == true && MailRequest.failure("NOSELECTION") != nil && MailRequest.failure("OK") == nil, "mail: failures said plainly")
}

private func approvalKindTests() {
    check(ApprovalPolicy.canAlwaysAllow(.addEvent) && ApprovalPolicy.canAlwaysAllow(.sendMail), "approval: event and send offer Always allow")
    check(ApprovalPolicy.explanation(.sendMail).contains("drafts never send"), "approval: send explained")
    check(SettingsDefaults.values[SettingsKeys.autoAllowEvent] == .bool(false) && SettingsDefaults.values[SettingsKeys.autoAllowMailSend] == .bool(false), "approval: both ask by default")
}

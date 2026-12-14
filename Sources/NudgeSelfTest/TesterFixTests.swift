import CoreGraphics
import Foundation
import NudgeCore

/// The tester's reports and the review findings fixed with them, one function per fix.
func testerFixTests() {
    licenceTests()
    answerCardTests()
    chatPromptTests()
    chatHistoryTests()
    macQueryTests()
    timerTests()
    menuBarRoomTests()
}

/// Licence re-checks (M2) and the licence-server outage message.
func licenceTests() {
    let rejected = Data(#"{"error":"rejected"}"#.utf8)
    check(LicenseAPI.parseValidation(status: 404, data: rejected) == .failure(.notFound), "M2: the server's own 404 rejection counts")
    check(LicenseAPI.parseValidation(status: 403, data: rejected) == .failure(.inactive), "M2: the server's own 403 rejection counts")
    for (status, body) in [(404, "<html>Not Found</html>"), (403, "Forbidden by proxy"), (404, #"{"error":"DEPLOYMENT_NOT_FOUND"}"#), (403, "")] {
        let r = LicenseAPI.parseValidation(status: status, data: Data(body.utf8))
        check(r == .failure(.server(status)), "M2: a \(status) that isn't the server's rejection is not a verdict (\(body.prefix(20)))")
    }
    let now = Date()
    var rec = LicenseRecord(key: "pro-abcd-1234-3f9a", instanceID: "lki_1", activatedAt: now, lastValidAt: now)
    rec.rejectedAt = now
    check(!LicensePolicy.isActive(rec, now: now), "M2: a rejected key is inactive")
    check(!LicensePolicy.needsRevalidation(rec, now: now) && LicensePolicy.needsRevalidation(rec, now: now.addingTimeInterval(3601)), "M2: a rejected key is checked again within the hour")
    let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
    let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
    check((try? dec.decode(LicenseRecord.self, from: enc.encode(rec)))?.rejectedAt != nil, "M2: the key is kept, marked rejected")
    let oldFile = Data(#"{"key":"k-123456789","instanceID":"lki_1","activatedAt":"2026-01-01T00:00:00Z","lastValidAt":"2026-12-14T00:00:00Z"}"#.utf8)
    check((try? dec.decode(LicenseRecord.self, from: oldFile))?.rejectedAt == nil, "M2: licences saved by older builds still load")
    let unavailable = ServerRefusal.message(status: 502, body: Data(#"{"error":"license check unavailable"}"#.utf8))
    check(unavailable == LicenseAPI.checkUnavailable && !ServerRefusal.isLimit(unavailable), "licence outage: a friendly message, retryable")
    check(LicenseFailure.server(502).description.contains("Your key is fine"), "licence outage: Settings says the key is fine")
}

/// Image 1: a short answer's card was cut off.
func answerCardTests() {
    // A two-sentence answer was cut off at the top. Its card must hold every line macOS wraps it into.
    let clipped = "I would rather not get into naming the model underneath me. Want to do something fun?"
    let hint = AISizing.answer(clipped, showAll: false)
    let lines = TextMeasure.lines(clipped, width: hint.width - AISizing.cardPadding, fontSize: AISizing.shortAnswerFont, weight: TextMeasure.medium)
    check(hint.contentHeight >= CGFloat(lines) * (AISizing.shortAnswerFont * 1.25 + 2), "image 1: the card is tall enough for every wrapped line")
    for text in ["Hi.", clipped, String(repeating: "Naming the model underneath me is not something I do. ", count: 4)] {
        let h = AISizing.answer(text, showAll: false)
        let real = TextMeasure.lines(text, width: h.width - AISizing.cardPadding, fontSize: AnswerFormatting.isShort(text) ? AISizing.shortAnswerFont : AISizing.longAnswerFont,
                                     weight: AnswerFormatting.isShort(text) ? TextMeasure.medium : TextMeasure.regular)
        check(h.contentHeight + 1 >= CGFloat(real) * (AnswerFormatting.isShort(text) ? AISizing.shortAnswerFont : AISizing.longAnswerFont) * 1.25, "image 1: no cut-off (\(text.prefix(20)))")
    }
    check(TextMeasure.lines("a\nb\n\nc", width: 400, fontSize: 14) == 4, "measure: line breaks and blank lines count")
}

/// Image 2: long chats failed with a reason-less error.
func chatPromptTests() {
    // The prompt never goes over the server's 4,000 characters, however long the chat.
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var h = ConversationHistory()
    for i in 0..<4 { h.add(question: String(repeating: "tell me more \(i) ", count: 60), answer: String(repeating: "a long answer. ", count: 60), at: t0) }
    let long = h.prompt(for: "and then?", now: t0.addingTimeInterval(30))
    check(long.utf16.count <= ConversationHistory.maxPromptChars, "image 2: a long chat fits the server's limit (\(long.utf16.count))")
    check(long.hasSuffix("User: and then?") && long.contains("Earlier in this chat"), "image 2: the newest turns and the question are kept")
    let huge = h.prompt(for: String(repeating: "x", count: 6_000), now: t0.addingTimeInterval(30))
    check(huge.utf16.count <= ConversationHistory.maxPromptChars && huge.hasPrefix("Today is"), "image 2: a huge question is shortened, not refused")
    check(ChatRequest.firstTokenTimeout(onDeviceFallback: false) > ChatRequest.firstTokenTimeout(onDeviceFallback: true), "image 2: waits longer without an on-device model")
}

/// Chat history kept on this Mac, and recalling it when asked.
func chatHistoryTests() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var h = ConversationHistory()
    h.add(question: "tell me a joke", answer: "Why did the ghost...", at: t0)
    let recalled = h.prompt(for: "what did we talk about yesterday?", now: t0.addingTimeInterval(30), recall: "Earlier chats with this user (for context only):\nx\n")
    check(recalled.contains("Earlier chats with this user"), "memory: recalled chats go in the prompt")
    var log = ChatLog()
    log.add(question: "What's the capital of Peru?", answer: "Lima.", at: t0)
    log.add(question: " ", answer: "nothing", at: t0)
    check(log.entries.count == 1 && log.newestFirst.first?.answer == "Lima.", "history: keeps a real exchange, skips an empty one")
    for i in 0..<(ChatLog.maxEntries + 5) { log.add(question: "q\(i)", answer: "a\(i)", at: t0.addingTimeInterval(Double(i))) }
    check(log.entries.count == ChatLog.maxEntries && log.entries.last?.question == "q\(ChatLog.maxEntries + 4)", "history: capped, newest kept")
    let data = try? JSONEncoder().encode(log)
    check(data.flatMap { try? JSONDecoder().decode(ChatLog.self, from: $0) } == log, "history: survives a save and load")
    let block = log.recallBlock(before: t0.addingTimeInterval(10_000))
    check(block.hasPrefix("Earlier chats") && block.count < 1_300, "memory: recall block is short")
    check(ChatLog().recallBlock(before: t0).isEmpty, "memory: nothing to recall")
    log.clear(); check(log.entries.isEmpty, "history: clear")
    for q in ["what did we talk about earlier?", "Do you remember what I asked you before?", "what did you tell me last time", "show me our chat history"] {
        check(ChatMemory.wantsRecall(q), "memory: recall asked (\(q))")
    }
    for q in ["what is the capital of france", "play some music", "set a timer for 5 minutes"] { check(!ChatMemory.wantsRecall(q), "memory: not recall (\(q))") }
}

/// Images 8 and 10: "what tabs do I have open?" and "which apps are open?" were guessed by the model.
func macQueryTests() {
    // Tabs and apps are read from the Mac.
    let tabs: [(String, String?)] = [("what tabs do I have open?", nil), ("which tabs are open in chrome", "Google Chrome"),
                                     ("list my open tabs", nil), ("Hey Kiki, what tabs do i have open in brave", "Brave Browser"),
                                     ("how many tabs do I have open", nil), ("answer to what tabs do i have open", nil)]
    for (q, b) in tabs { check(MacQuery.parse(q) == .openTabs(browser: b), "image 8: tabs (\(q))") }
    for q in ["what apps are open?", "which apps do I have open", "list my running apps", "what applications are running right now"] {
        check(MacQuery.parse(q) == .openApps, "image 10: apps (\(q))")
    }
    for q in ["open a new tab", "close this tab", "open spotify", "what app should I use for notes", "what is a tab in a spreadsheet",
              "which app is best for editing video", "open youtube in a new tab", "what is the capital of France"] {
        check(MacQuery.parse(q) == nil, "mac query: not one (\(q))")
    }
    let answer = MacQuery.tabsAnswer(browser: "Google Chrome", windows: [["GitHub", "Docs"], ["YouTube"]])
    check(answer.hasPrefix("You have 3 tabs open in Chrome, in 2 windows:") && answer.contains("- YouTube"), "image 8: tab list")
    check(MacQuery.tabsAnswer(browser: "Safari", windows: []) == "Safari has no tabs open right now.", "image 8: no tabs")
    check(MacQuery.appsAnswer(["Safari", "Notes"]) == "You have 2 apps open:\n- Safari\n- Notes", "image 10: app list")
    check(MacQuery.appsSpoken(["A", "B", "C", "D", "E"]).hasPrefix("You have 5 apps open, including"), "image 10: spoken summary")
}

/// Image 11: the timer box ignored what it couldn't read; "stop the focus timer" started one.
func timerTests() {
    // The timer box says why it didn't start.
    check(TimerInput.parse("25") == .minutes(25) && TimerInput.parse(" 90 min ") == .minutes(90), "image 11: minutes")
    check(TimerInput.parse("1h 30m") == .minutes(90) && TimerInput.parse("1:30") == .minutes(90) && TimerInput.parse("2h") == .minutes(120), "image 11: hours")
    check(TimerInput.parse("1000") == .outOfRange && TimerInput.parse("0") == .outOfRange && TimerInput.parse("4h") == .outOfRange, "image 11: out of range is explained")
    check(TimerInput.parse("abc") == .invalid && TimerInput.parse("") == .invalid && TimerInput.parse("-5") == .invalid, "image 11: not a number")

    // Found in the production run: "stop the focus timer" started a 25-minute timer.
    for u in ["ok stop the focus timer", "cancel my pomodoro timer", "turn off the timer", "kill the focus timer", "turn the timer off", "stop the timer"] {
        check(TimerParser.minutes(u) == 0, "timer: \"\(u)\" stops it")
    }
    check(TimerParser.minutes("start a 25 minute focus timer") == 25, "timer: starting still works")
    check(TimerParser.minutes("start a focus timer") == 25, "timer: a plain focus timer is 25 minutes")
    check(TimerParser.minutes("set a timer for 10 minutes") == 10, "timer: set for 10 minutes")
}

/// Image 4: the closed Island covered menus and menu bar icons beside the notch.
func menuBarRoomTests() {
    check(MenuBarRoom.wing(wanted: 40, leftRoom: nil, rightRoom: nil) == 40, "image 4: unknown room keeps the wings")
    check(MenuBarRoom.wing(wanted: 40, leftRoom: 120, rightRoom: 300) == 40, "image 4: plenty of room keeps the wings")
    let tight = MenuBarRoom.wing(wanted: 40, leftRoom: 36, rightRoom: 300)
    check(tight < 40 && tight >= MenuBarRoom.minimumWing && tight + 5 + MenuBarRoom.gap <= 36, "image 4: a tight menu narrows the wings")
    check(MenuBarRoom.wing(wanted: 40, leftRoom: 3, rightRoom: 300) == 0, "image 4: a menu against the notch hides the wings")
    check(MenuBarRoom.wing(wanted: 40, leftRoom: 300, rightRoom: -5) == 0, "image 4: an icon against the notch hides the wings")
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
    let none = IslandGeometry.layout(presentation: .compact, content: .timer, notch: notch, style: .attached, floatingTopOffset: 0, compactWing: 0)
    check(none.bodyWidth == 185, "image 4: with no room the closed Island is just the notch")
}

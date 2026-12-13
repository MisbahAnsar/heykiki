import Foundation
import NudgeCore

/// Lists to pick from, reminder offers, and the many ways of saying a command.
func assistTests() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    // Sunday 13 December 2026, 3 pm.
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 15))!
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }

    // Plans she should offer a reminder for: (sentence, title, day, hour).
    let plans: [(String, String, Int, Int)] = [
        ("i will call my mom tomorrow at 8 p.m.", "Call my mom", 14, 20),
        ("I'll call my mom tomorrow at 8pm", "Call my mom", 14, 20),
        ("I'm going to call my mom tomorrow evening at 8", "Call my mom", 14, 20),
        ("I have to call mom tomorrow at 8 in the evening", "Call mom", 14, 20),
        ("call my mom tomorrow at 8 pm", "Call my mom", 14, 20),
        ("I'm meeting Priya tomorrow at 4pm", "Meeting Priya", 14, 16),
        ("I want to call the bank tomorrow at 11", "Call the bank", 14, 11),
        ("don't forget my mom's birthday is on friday", "My mom's birthday", 18, 9),
        ("tomorrow 8pm call mom", "Call mom", 14, 20),
        ("I need to submit the report by friday 5pm", "Submit the report", 18, 17),
        ("gotta pay rent on monday", "Pay rent", 14, 9),
        ("my flight is tomorrow at 6am", "Flight", 14, 6),
        ("meeting with Sam on friday at 3", "Meeting with Sam", 18, 15),
        ("I have a dentist appointment tomorrow at 10", "Dentist appointment", 14, 10),
        ("hey, so I should water the plants tonight at 9", "Water the plants", 13, 21),
        ("I need to send the invoice day after tomorrow", "Send the invoice", 15, 9),
        ("I'll call dad at 8", "Call dad", 13, 20),
    ]
    for (s, title, day, hour) in plans {
        let o = PlanStatement.parse(s, now: now, calendar: calendar)
        check(o?.title == title && o?.due == at(day, hour), "offer: “\(s)” → \(o?.title ?? "nil") \(o.map { "\($0.due)" } ?? "")")
    }
    let soon = PlanStatement.parse("I should drink water in 30 minutes", now: now, calendar: calendar)
    check(soon?.title == "Drink water" && soon?.due == now.addingTimeInterval(1800), "offer: in 30 minutes")
    let note = PlanStatement.parse("write a note to call my mom tomorrow at 8pm", now: now, calendar: calendar)
    check(note?.keepNote == true && note?.title == "Call my mom" && note?.due == at(14, 20), "offer: a note with a time still asks")
    check(note?.note == "Call my mom tomorrow at 8pm", "offer: the note keeps your words (\(note?.note ?? "nil"))")
    check(PlanStatement.parse("i will call my mom tomorrow at 8pm", now: now, calendar: calendar)?.keepNote == false, "offer: a plan is not a note")

    for s in ["what time is my flight tomorrow", "can you call my mom tomorrow at 8?", "i had a meeting yesterday at 3", "i usually wake up at 7",
              "remind me to call mom tomorrow at 8", "i love fridays", "play some music tonight", "i will call my mom", "every day at 9 i go for a run",
              "open youtube", "summarize this folder", "set a timer for 10 minutes", "what did i do on monday", "the battery is at 20 percent",
              "i'm feeling tired today", "i am so happy today", "i'm bored tonight", "i want to cry today", "i want to eat pizza tonight",
              "the meeting is going great today", "i need to talk to you in 5 minutes", "i will be back in 10 minutes",
              "suggest a recipe for dinner tonight", "help me prepare for my interview tomorrow", "today is friday", "see you tomorrow"] {
        check(PlanStatement.parse(s, now: now, calendar: calendar) == nil, "offer: not for “\(s)”")
    }

    let offer = ReminderOffer(title: "Call my mom", due: at(14, 20))
    check(offer.question(now: now, calendar: calendar).hasPrefix("Call your mom, tomorrow at"), "offer: the question says your")
    check(offer.question(now: now, calendar: calendar).hasSuffix("Do you want me to set a reminder?"), "offer: ends with a question")
    for s in ["yes", "Yes please.", "yeah sure", "ok do it", "go ahead", "please do", "set the reminder", "sure, set it"] {
        check(OfferReply.parse(s, offer: offer, now: now, calendar: calendar) == .yes(offer.due), "offer reply: yes “\(s)”")
    }
    for s in ["no", "No thanks.", "nope", "never mind", "not now", "don't", "no, just the note"] {
        check(OfferReply.parse(s, offer: offer, now: now, calendar: calendar) == .no, "offer reply: no “\(s)”")
    }
    check(OfferReply.parse("make it 9 pm", offer: offer, now: now, calendar: calendar) == .yes(at(14, 21)), "offer reply: another time")
    check(OfferReply.parse("yes but at 7", offer: offer, now: now, calendar: calendar) == .yes(at(14, 19)), "offer reply: keeps the evening")
    check(OfferReply.parse("tomorrow at 10 am instead", offer: offer, now: now, calendar: calendar) == .yes(at(14, 10)), "offer reply: another hour that day")
    check(OfferReply.parse("at 9 pm", offer: offer, now: now, calendar: calendar) == .yes(at(14, 21)), "offer reply: just a time")
    for s in ["open youtube", "what is a black hole", "play some music", "set a timer for 5 minutes", "can you remind me tomorrow at 8 to call dad",
              "i have to call mom tomorrow at 8", "meeting with sam at 3"] {
        check(OfferReply.parse(s, offer: offer, now: now, calendar: calendar) == nil, "offer reply: unrelated “\(s)”")
    }

    // Requests for something to watch, read or learn: a list, nothing opened.
    let asks: [(String, String, String?)] = [
        ("I want to see something about full stack developer course", "full stack developer", nil),
        ("show me some resources to learn full stack development", "full stack development", nil),
        ("i want to learn full stack development", "full stack development", nil),
        ("how do I become a full stack developer?", "full stack developer", nil),
        ("suggest some courses for web development", "web development", nil),
        ("find me a good tutorial on docker", "docker", nil),
        ("i'm looking for a python course", "python", nil),
        ("any good videos about system design?", "system design", "youtube"),
        ("what should i read to learn rust", "rust", nil),
        ("recommend me some youtube channels for dsa", "dsa", "youtube"),
        ("show me reddit posts about mechanical keyboards", "mechanical keyboards", "reddit"),
        ("i want to watch something about space", "space", "youtube"),
        ("give me options for learning guitar", "guitar", nil),
        ("hey kiki, can you help me learn spanish", "spanish", nil),
        ("where can i learn kubernetes", "kubernetes", nil),
        ("what are some nice places to read up on black holes", "black holes", nil),
        ("any good podcasts about startups", "startups", nil),
        ("give me a list of books about stoicism", "stoicism", nil),
        ("i'm trying to get into web dev, where do i start", "web dev", nil),
    ]
    for (s, topic, prefer) in asks {
        let a = ResourceAsk.parse(s)
        check(a?.topic == topic && a?.prefer == prefer, "options: “\(s)” → \(a?.topic ?? "nil") \(a?.prefer ?? "")")
        if let a {
            let list = KikiChoices.fallback(a)
            check((3...4).contains(list.count) && list.allSatisfy { $0.url.hasPrefix("https://") }, "options: a list for “\(topic)” (\(list.count))")
            check(Set(list.map(\.url)).count == list.count, "options: no repeats for “\(topic)”")
        }
    }
    for s in ["what is a black hole", "play some music", "open youtube", "show me my rules", "show me what i copied", "explain this error",
              "summarize this folder", "i want to learn what this means", "how do i become happier", "search youtube for lofi beats", "show me my screen", "set a timer for 10 minutes"] {
        check(ResourceAsk.parse(s) == nil, "options: not for “\(s)”")
    }
    check(KikiChoices.fallback(ResourceAsk(topic: "full stack development")).first?.url == "https://www.theodinproject.com", "options: full stack starts with The Odin Project")
    check(KikiChoices.make(name: "x", place: "web", search: "a&b c#")?.url == "https://www.google.com/search?q=a%26b%20c%23", "options: searches are escaped")
    check(KikiChoices.make(name: "Evil", place: "web", search: "https://evil.example/x")?.url.hasPrefix("https://www.google.com/search?q=") == true, "options: a model address is searched, never opened")

    check(KikiChoices.make(name: "Docker course (freeCodeCamp, YouTube)", place: "youtube", search: "docker")?.name == "Docker course (freeCodeCamp)", "options: the place isn't said twice")
    check(KikiChoices.make(name: "Khan Academy: Black Holes", place: "web", search: "Khan Academy black holes")?.source == "Google", "options: a page on a known site is searched for")
    check(KikiChoices.make(name: "freeCodeCamp", place: "web", search: "x")?.url == "https://www.freecodecamp.org/learn", "options: the site itself opens directly")
    if case .run(.offer(let o)) = KikiTool.parse(name: "offer_reminder", argumentsJSON: #"{"task":"call your mom","when":"saturday evening"}"#, now: now, calendar: calendar) {
        check(o.title == "Call my mom" && o.due == at(19, 19), "tools: saturday evening, in your words")
    } else { check(false, "tools: offer_reminder on saturday evening") }

    let list = [KikiChoice(name: "The Odin Project", source: "theodinproject.com", url: "https://www.theodinproject.com"),
                KikiChoice(name: "freeCodeCamp", source: "freecodecamp.org", url: "https://www.freecodecamp.org/learn"),
                KikiChoice(name: "Full stack full course", source: "YouTube", url: "https://www.youtube.com/results?search_query=a"),
                KikiChoice(name: "What people recommend", source: "Reddit", url: "https://www.reddit.com/search/?q=a")]
    let picks: [(String, Int)] = [("open the second one", 1), ("the first one please", 0), ("2", 1), ("number three", 2), ("open option 4", 3), ("the last one", 3),
                                  ("open the youtube one", 2), ("the reddit one", 3), ("the odin project", 0), ("open freecodecamp", 1), ("go with the third one", 2), ("one", 0), ("yes, open the first one", 0)]
    for (s, i) in picks { check(ChoicePick.parse(s, choices: list) == .open(i, browser: nil), "pick: “\(s)”") }
    check(ChoicePick.parse("open the second one in brave", choices: list) == .open(1, browser: "Brave Browser"), "pick: in a named browser")
    check(ChoicePick.parse("open all of them", choices: list) == .all, "pick: all, when asked")
    check(ChoicePick.parse("none of these", choices: list) == .cancel, "pick: none")
    for s in ["open youtube", "open notes", "what is a black hole", "play some music", "open a new tab", "set a timer for 2 minutes", "open the fifth one", "open reddit"] {
        check(ChoicePick.parse(s, choices: list) == nil, "pick: not “\(s)”")
    }
    check(ChoicePick.isAboutAList("open the second one") && !ChoicePick.isAboutAList("open the settings"), "pick: a list reference without a list")
    check(KikiChoices.spoken(list).hasSuffix("Which one should I open?") && KikiChoices.spoken(list).contains("Two, freeCodeCamp."), "options: spoken as a numbered question")
    check(HandsFreePolicy.asksQuestion(KikiChoices.intro("rust")), "options: she keeps listening")

    // One command, many wordings.
    for s in ["open a new tab on brave", "open new tab in brave", "can you open a fresh tab in brave", "give me a new brave tab", "brave, new tab",
              "make a new tab on my brave browser", "i need a new tab in brave", "i want to open a new tab in brave", "could you get me a new tab in brave please"] {
        check(ProIntentRouter.route(s) == .control([.newTab(site: nil, browser: "Brave Browser")]), "tab: “\(s)”")
    }
    check(ProIntentRouter.route("take me to github") == .control([.openSite("github", browser: nil)]), "site: take me to GitHub")
    for (s, v) in [("turn it up", ActionClauseParser.louder), ("louder", ActionClauseParser.louder), ("it's too quiet", ActionClauseParser.louder),
                   ("turn it down a bit", ActionClauseParser.quieter), ("it's too loud", ActionClauseParser.quieter), ("a little quieter please", ActionClauseParser.quieter)] {
        check(ProIntentRouter.route(s) == .control([.volume(v)]), "volume: “\(s)”")
    }
    check(ProIntentRouter.route("start a 25 minute focus") == .timer(minutes: 25), "timer: 25 minute focus")
    check(ProIntentRouter.route("time me for five minutes") == .timer(minutes: 5), "timer: time me")
    check(ProIntentRouter.route("translate good morning into hindi") == nil, "rewrite: translating a phrase is a question")
    if case .transform? = ProIntentRouter.route("translate this into hindi") {} else { check(false, "rewrite: translating a selection still works") }
    check(IntentRouter.route("i need to submit the report by friday") == nil, "router: a report is not a repo")
    check(IntentRouter.route("summarize this repo")?.action == ActionKind.summarizeFolder.rawValue, "router: a repo still is")
    check(ScreenAsk.need("close this tab") == .none, "screen: closing a tab takes no picture")
    check(ScreenAsk.need("explain this page") == .pointed, "screen: explaining a page still does")
    if case .capture(let c)? = ProIntentRouter.route("can you remind me tomorrow at 8 to call mom", now: now, calendar: calendar) {
        check(c.title == "Call mom", "reminder: no leading “to”")
    } else { check(false, "reminder: remind me tomorrow") }
    check(NaturalDate.extract(from: "call mom tomorrow evening", now: now, calendar: calendar).date == at(14, 19), "date: tomorrow evening")
    check(NaturalDate.extract(from: "stretch tomorrow morning at 6", now: now, calendar: calendar).date == at(14, 6), "date: tomorrow morning at 6")

    check(ErrorText.files(in: "Module not found in src/checkout.ts:14 (see Package.swift)") == ["src/checkout.ts", "Package.swift"], "errors: the files they name")

    // The model's new tools are checked like the old ones.
    func run(_ name: String, _ json: String) -> KikiTool.Verdict { KikiTool.parse(name: name, argumentsJSON: json, now: now, calendar: calendar) }
    check(run("new_tab", #"{"browser":"brave"}"#) == .run(.actions([.newTab(site: nil, browser: "Brave Browser")])), "tools: new tab")
    check(run("set_volume", #"{"direction":"down"}"#) == .run(.actions([.volume(ActionClauseParser.quieter)])), "tools: volume down")
    check(run("set_volume", #"{"level":400}"#) == .reject("volume is 0 to 100"), "tools: volume range")
    if case .run(.options(_, let c)) = run("show_options", #"{"title":"Rust","options":[{"name":"The Rust Book","where":"web","search":"rust book"},{"name":"Rust videos","where":"youtube","search":"rust tutorial"},{"name":"","where":"web","search":""}]}"#) {
        check(c.count == 2 && c[0].url == "https://doc.rust-lang.org/book/" && c[1].source == "YouTube", "tools: options become safe rows")
    } else { check(false, "tools: show_options") }
    check(run("show_options", #"{"title":"x","options":[]}"#) == .reject("no options to show"), "tools: an empty list is refused")
    if case .run(.options(_, let c)) = run("show_options", #"{"title":"Space","options":"[{\"title\":\"NASA\",\"source\":\"web\"},\"Kurzgesagt\"]"}"#) {
        check(c.count == 2 && c[0].name == "NASA", "tools: a list sent as text is still read")
    } else { check(false, "tools: options sent as a string") }
    if case .run(.offer(let o)) = run("offer_reminder", #"{"task":"call mom","when":"tomorrow at 8 p.m."}"#) {
        check(o.title == "Call mom" && o.due == at(14, 20), "tools: a reminder is offered, not set")
    } else { check(false, "tools: offer_reminder") }
    if case .run(.ask) = run("offer_reminder", #"{"task":"call mom","when":"later"}"#) {} else { check(false, "tools: asks when the time is unclear") }
    check((KikiTool.catalogJSON.utf8.count) < 7_500, "tools: the catalog fits the server's limit (\(KikiTool.catalogJSON.utf8.count))")
}

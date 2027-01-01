import Foundation
import CoreGraphics
import NudgeCore

func windowsFeaturesTests() {
    // Window snapping
    check(WindowSnapCommand.parse("snap left") == .left, "snap: left")
    check(WindowSnapCommand.parse("Hey Kiki, please snap window right") == .right, "snap: right polite")
    check(WindowSnapCommand.parse("maximize window") == .maximize, "snap: maximize")
    check(WindowSnapCommand.parse("center this window") == .center, "snap: center")
    check(WindowSnapCommand.parse("what is the weather") == nil, "snap: unrelated -> nil")
    let screen = CGRect(x: 0, y: 32, width: 1512, height: 950)
    let leftF = WindowSnapCommand.targetFrame(side: .left, visibleFrame: screen)
    let rightF = WindowSnapCommand.targetFrame(side: .right, visibleFrame: screen)
    check(leftF.width == 756 && leftF.origin.x == 0 && rightF.origin.x == 756 && rightF.width == 756, "snap: left+right halves")
    check(WindowSnapCommand.targetFrame(side: .maximize, visibleFrame: screen) == screen, "snap: maximize fills visibleFrame")

    // Local weather & currency
    check(DailyInfoQuery.parse("100 USD to INR") == .currency(amount: 100, from: "USD", to: "INR"), "daily: 100 USD to INR")
    check(DailyInfoQuery.parse("convert 50 euros to dollars") == .currency(amount: 50, from: "EUR", to: "USD"), "daily: euro alias")
    check(DailyInfoQuery.parse("dollar to rupee rate") == .currency(amount: 1, from: "USD", to: "INR"), "daily: rate without amount")
    check(DailyInfoQuery.parse("what's the weather") == .weather(city: nil, tomorrow: false), "daily: weather here")
    check(DailyInfoQuery.parse("weather in Mumbai") == .weather(city: "mumbai", tomorrow: false), "daily: weather in city")
    check(DailyInfoQuery.parse("weather tomorrow in Tokyo") == .weather(city: "tokyo", tomorrow: true), "daily: weather tomorrow in city")
    check(DailyInfoQuery.parse("compare weather in Rome and Oslo") == nil, "daily: comparison goes to OpenAI")
    check(DailyInfoQuery.formatCurrency(amount: 100, from: "USD", to: "INR", rate: 84.5).contains("8,450") || DailyInfoQuery.formatCurrency(amount: 100, from: "USD", to: "INR", rate: 84.5).contains("8450"), "daily: currency format")
    check(DailyInfoQuery.weatherDescription(wmoCode: 0) == "clear" && DailyInfoQuery.weatherDescription(wmoCode: 61) == "rainy", "daily: WMO codes")

    // Direct YouTube playback + no collision with Spotify AppCommands
    check(YouTubePlay.parseDirectPlay("play lofi hip hop on youtube") == "lofi hip hop", "yt: direct play")
    check(YouTubePlay.parseDirectPlay("Hey Kiki watch interstellar soundtrack on youtube") == "interstellar soundtrack", "yt: watch polite")
    check(YouTubePlay.parseDirectPlay("search youtube for swift") == nil, "yt: search stays search")
    check(AppCommandParser.parse("play lofi hip hop on youtube") == nil, "yt: AppCommands yields youtube play to YouTubePlay")
    check(AppCommandParser.parse("play lofi hip hop") == [.playMusic("lofi hip hop", app: nil)], "yt: AppCommands still handles normal music play")
    let sampleHtml = #"{"videoRenderer":{"videoId":"dQw4w9WgXcQ","title":"test"}}"#
    check(YouTubePlay.firstVideoID(in: sampleHtml) == "dQw4w9WgXcQ", "yt: extract first videoId")
    check(YouTubePlay.watchURL(videoID: "dQw4w9WgXcQ")?.absoluteString == "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "yt: watch URL")
    check(YouTubePlay.watchURL(videoID: "bad") == nil, "yt: rejects bad videoId")

    // Existing Mac PasteParser stays in charge of typing (no TypeCommand collision)
    check(PasteParser.parse("type hello world") == .literal("hello world"), "paste: existing PasteParser handles type")
    check(PasteParser.parse("type that") == .lastOutput, "paste: existing PasteParser handles type that")
    check(PasteParser.parse("type salt and pepper") == .literal("salt and pepper"), "paste: literal with 'and' stays intact")

    // Compound commands: never split literal typing, and validate all parts before executing
    check(CompoundCommand.split("snap left and 100 usd to inr") == ["snap left", "100 usd to inr"], "compound: splits two local commands")
    check(CompoundCommand.split("\u{0130}stanbul weather and snap left") == ["\u{0130}stanbul weather", "snap left"], "compound: split keeps words after a capital I with dot")
    check(CompoundCommand.split("\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130} and snap left") == ["\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}\u{0130}", "snap left"], "compound: no crash when lowercasing grows the text")
    check(CompoundCommand.split("open brave and github") == nil, "compound: keeps single multi-site open")
    check(CompoundCommand.split("compare rust and go") == nil, "compound: keeps comparisons intact")
    check(CompoundCommand.split("type salt and pepper") == nil, "compound: never splits literal typing")
    check(CompoundCommand.split("Hey Kiki please type open and then close") == nil, "compound: never splits polite literal typing")
    check(LocalShortcutPlan.parse("snap left and open brave") == nil, "compound plan: rejects mixed compound before any side effect")
    check(LocalShortcutPlan.parse("snap left and 100 usd to inr") == [.windowSnap(.left), .dailyInfo(.currency(amount: 100, from: "USD", to: "INR"))], "compound plan: accepts all-local compound")
    check(LocalShortcutPlan.parse("snap left and coffee shops near me") == [.windowSnap(.left), .nearby(NearbyPlaceQuery(topic: "coffee shops", searchTerm: "cafe"))], "compound plan: accepts snap + nearby")

    // Nearby places (no hardcoded city)
    check(NearbyPlaceQuery.parse("coffee shops near me") == NearbyPlaceQuery(topic: "coffee shops", searchTerm: "cafe"), "nearby: coffee shops near me")
    check(NearbyPlaceQuery.parse("Hey Kiki find nearby pharmacies") == NearbyPlaceQuery(topic: "pharmacies", searchTerm: "pharmacy"), "nearby: find nearby pharmacies")
    check(NearbyPlaceQuery.parse("closest gym") == NearbyPlaceQuery(topic: "gym", searchTerm: "gym"), "nearby: closest gym")
    check(NearbyPlaceQuery.parse("what's the news near me") == nil, "nearby: ignores abstract news query")
    let dist = NearbyPlaceQuery.distanceKm(lat1: 19.0760, lon1: 72.8777, lat2: 19.0860, lon2: 72.8777)
    check(dist > 1.0 && dist < 1.2, "nearby: haversine distance ~1.1 km")
    check(NearbyPlaceQuery.formatDistance(0.34) == "350 m", "nearby: formats meters")
    check(NearbyPlaceQuery.formatDistance(2.45) == "2.5 km", "nearby: formats km")
    check(NearbyPlaceQuery.formatAnswer(area: "Mumbai", hits: [("Blue Tokai", 0.4), ("Starbucks", 1.2)]) == "Near Mumbai: Blue Tokai (400 m), Starbucks (1.2 km).", "nearby: formats answer")

    // ShelfRequest punctuation regression
    check(ShelfRequest.parse("show my shelf!") == .show, "shelf: strips punctuation cleanly")

    // Barge-in detector
    var barge = BargeIn()
    var triggered = false
    for ms in stride(from: Int64(0), to: 400, by: 20) {
        if barge.feed(micLevel: 0.01, speakerLevel: 0.02, nowMs: ms) { triggered = true }
    }
    check(!triggered, "barge-in: silent during baseline window")
    for ms in stride(from: Int64(400), to: 700, by: 20) {
        if barge.feed(micLevel: 0.03, speakerLevel: 0.05, nowMs: ms) { triggered = true }
    }
    check(!triggered, "barge-in: ignores speaker echo below margin")
    for ms in stride(from: Int64(700), to: 1100, by: 20) {
        if barge.feed(micLevel: 0.25, speakerLevel: 0.05, nowMs: ms) { triggered = true }
    }
    check(triggered, "barge-in: triggers on sustained user speech over echo")

    // Expressive ghost reactions
    var reactions = KikiReactionEngine()
    let now = Date()
    let boo = reactions.resolve(heard: "boo", answer: "Haha", now: now)
    check(boo.mood == .surprised && boo.secretID == "boo", "reactions: secret fires")
    let booCooldown = reactions.resolve(heard: "boo", answer: "Haha", now: now.addingTimeInterval(30))
    check(booCooldown.secretID == nil, "reactions: secret respects cooldown")
    check(reactions.resolve(heard: "thanks Kiki!", answer: "You're welcome", now: now).mood == .happy, "reactions: happy on thanks")

    // Earlier chats, answered on this Mac
    let chats = [
        ChatLog.Entry(question: "why is the sky blue", answer: "Because air scatters blue light.", at: Date()),
        ChatLog.Entry(question: "weather in Mumbai", answer: "It is warm in Mumbai.", at: Date()),
    ]
    check(ChatRecall.answer("what did I just ask", chats: chats) == "You asked: weather in Mumbai", "recall: last question")
    check(ChatRecall.answer("what did you just say", chats: chats) == "I said: It is warm in Mumbai.", "recall: last answer")
    check(ChatRecall.answer("what did we talk about", chats: chats)?.contains("why is the sky blue") == true, "recall: recap")
    check(ChatRecall.answer("what did we say about Mumbai", chats: chats)?.contains("Mumbai") == true, "recall: topic")
    check(ChatRecall.answer("what is the weather", chats: chats) == nil, "recall: ordinary question stays ordinary")
    check(ChatRecall.isClear("clear the chat history"), "recall: clear")
    check(ChatRecall.answer("say that again", chats: chats) == nil, "recall: repeat stays with the last reply")
    check(ChatRecall.answer("Hey Kiki, what did I just ask?", chats: chats) == "You asked: weather in Mumbai", "recall: wake phrase is ignored")

    // Mac desk commands from the Windows list
    check(MacDesk.parse("open my downloads") == .openFolder("Downloads"), "desk: downloads")
    check(MacDesk.parse("Hey Kiki, open documents") == .openFolder("Documents"), "desk: documents")
    check(MacDesk.parse("lock my mac") == .lock, "desk: lock")
    check(MacDesk.parse("take a screenshot") == .screenshot, "desk: screenshot")
    check(MacDesk.parse("turn on dark mode") == .appearance(dark: true), "desk: dark mode")
    check(MacDesk.parse("turn off dark mode") == .appearance(dark: false), "desk: light mode")
    check(MacDesk.parse("show kiki on the monitor") == .showKiki(onMonitor: true), "desk: show on monitor")
    check(MacDesk.parse("show kiki on this mac") == .showKiki(onMonitor: false), "desk: show on this Mac")
    check(MacDesk.parse("what is the weather") == nil, "desk: unrelated stays nil")
    check(MacDesk.parse("find my resume") == .findFile("resume"), "desk: find file")
    check(MacDesk.parse("find coffee shops near me") == nil, "desk: nearby stays nearby")
    check(DisplayAsk(monitorID: 2, monitorTitle: " Studio ").monitorTitle == "Studio", "desk: monitor card title")
}

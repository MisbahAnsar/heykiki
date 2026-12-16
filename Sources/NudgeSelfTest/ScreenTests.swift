import CoreGraphics
import Foundation
import NudgeCore

func screenTests() {
    screenIntentTests()
    screenImageTests()
    screenContextTests()
    screenPermissionTests()
    screenLimitTests()
    screenBannerTests()
}

private func screenBannerTests() {
    var snap = AISnapshot(); snap.stage = .running
    snap.steps = [TaskStep(id: "look", title: "Look at your screen", status: .running, detail: AISnapshot.lookingDetail)]
    check(snap.isLooking, "banner: a running look step counts as looking")
    check(!ClosedNotch.usesLiveView(showKiki: true, presentation: .compact, content: .looking), "banner: replaces the ghost while looking")
    for style in IslandStyle.allCases {
        let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
        let banner = IslandGeometry.layout(presentation: .compact, content: .looking, notch: notch, style: style, floatingTopOffset: 40)
        let song = IslandGeometry.layout(presentation: .compact, content: .mediaBump, notch: notch, style: style, floatingTopOffset: 40)
        check(banner == song, "banner: same size as the song banner (\(style.rawValue))")
    }
}

private func screenIntentTests() {
    let screen = ["look at my screen", "What's on my screen?", "what am I looking at", "can you read what is on screen and explain it"]
    check(screen.allSatisfy { ScreenAsk.need($0) == .screen }, "screen: explicit requests take a picture")
    let pointed = ["what's this error", "what\u{2019}s this error?", "help me with this", "explain this", "rewrite this", "fix this", "translate this",
                   "draft a reply", "summarize this page", "what does this mean", "what is this", "make sense of the selected text", "what is that error",
                   "tell me about this", "what does this say", "is this correct?"]
    for u in pointed { check(ScreenAsk.need(u) == .pointed, "screen: \"\(u)\" points at something") }
    let ordinary = ["what is a black hole", "open youtube", "what's this week like", "play this song", "explain what I copied", "summarize this folder",
                    "remind me to call Sam this evening", "lock my screen", "set a timer for 10 minutes", "draft a reply saying I'm free at 3",
                    "what did i promise this week"]
    for u in ordinary { check(ScreenAsk.need(u) == .none, "screen: \"\(u)\" takes nothing from the Mac") }

    let both = Followups.split("explain this error and copy the fix")
    check(both.question == "explain this error" && both.followups.copy && !both.followups.saveNote, "followups: copy the fix")
    let note = Followups.split("Summarize this and save a note.")
    check(note.question == "Summarize this" && note.followups.saveNote, "followups: save a note")
    let two = Followups.split("summarize this, then save it as a note and copy it")
    check(two.question == "summarize this" && two.followups.copy && two.followups.saveNote, "followups: both")
    check(Followups.split("copy that").followups.isEmpty && Followups.split("save a note buy milk").followups.isEmpty, "followups: plain commands are left alone")
    check(Followups.copyable("Run this:\n```bash\ngit reset --soft HEAD~1\n```\nDone.") == "git reset --soft HEAD~1", "followups: copy takes the code")
    check(Followups.copyable("  No code here. ") == "No code here.", "followups: else the whole answer")
    let inline = "`src/a.ts` needs `lemon-kit`. Run `npm install lemon-kit` and rebuild."
    check(both.followups.copyFixOnly && Followups.copyable(inline, fixOnly: true) == "npm install lemon-kit", "followups: the fix is the inline command")
    check(Followups.copyable(inline) == inline && !Followups.split("summarize this and copy it").followups.copyFixOnly, "followups: \"copy it\" keeps the whole answer")
}

/// A busy picture (random blocks), like a full screen of text, which compresses badly.
private func noise(_ width: Int, _ height: Int, block: Int) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    var seed: UInt64 = 7
    for y in stride(from: 0, to: height, by: block) {
        for x in stride(from: 0, to: width, by: block) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            c.setFillColor(red: CGFloat((seed >> 24) & 255) / 255, green: CGFloat((seed >> 32) & 255) / 255,
                           blue: CGFloat((seed >> 40) & 255) / 255, alpha: 1)
            c.fill(CGRect(x: x, y: y, width: block, height: block))
        }
    }
    return c.makeImage()!
}

private func jpegSize(_ data: Data) -> (Int, Int) {
    let b = [UInt8](data)
    var i = 2
    while i + 9 < b.count {
        guard b[i] == 0xFF else { i += 1; continue }
        let marker = b[i + 1]
        if (0xC0...0xC3).contains(marker) { return (Int(b[i + 7]) << 8 | Int(b[i + 8]), Int(b[i + 5]) << 8 | Int(b[i + 6])) }
        i += 2 + (Int(b[i + 2]) << 8 | Int(b[i + 3]))
    }
    return (0, 0)
}

private func screenImageTests() {
    check(ScreenImage.fitted(width: 2560, height: 1600) == (2048, 1280), "image: retina window fits 2048 wide")
    check(ScreenImage.fitted(width: 3024, height: 1964).width >= 2000, "image: a full 14-inch Retina screen keeps small text readable")
    check(ScreenImage.fitted(width: 800, height: 600) == (800, 600), "image: a small window isn't enlarged")
    check(ScreenImage.fitted(width: 1000, height: 3200) == (500, 1600), "image: a tall window is capped by height")
    check(ScreenImage.maxBytes <= 350 * 1024 && ScreenImage.quality == 0.70, "image: size cap and quality")
    // The server refuses a data URL over 500 KB.
    check(ScreenImage.maxBytes * 4 / 3 + 40 < 500 * 1024, "image: the cap fits the server's limit once encoded")

    let easy = ScreenImage.jpeg(noise(2560, 1600, block: 64))
    check(easy != nil && jpegSize(easy!) == (2048, 1280), "image: downscaled to 2048x1280")
    let busy = ScreenImage.jpeg(noise(2560, 1600, block: 3))
    check(busy != nil && busy!.count <= ScreenImage.maxBytes, "image: a busy screen still fits (\((busy?.count ?? 0) / 1024) KB)")
    check(jpegSize(busy ?? Data()).0 <= 1280, "image: never wider than 1280")
    check(ScreenImage.jpeg(noise(640, 400, block: 2), maxBytes: 200) == nil, "image: gives up rather than break the cap")
    check(ScreenImage.dataURL(Data([1, 2, 3])) == "data:image/jpeg;base64,AQID", "image: data URL")
}

private func screenContextTests() {
    let long = String(repeating: "word ", count: 2_000)
    let context = AppContext(app: " Safari ", window: "Invoice \u{2014} March", url: "https://me:pw@example.com/pay?token=abc123#x",
                             title: "Pay", selection: long)
    let f = context.fields
    check(f["app"] == "Safari" && f["window"] == "Invoice \u{2014} March" && f["title"] == "Pay", "context: names are trimmed")
    check(f["url"] == "https://example.com/pay", "context: no sign-in, query or fragment in the address")
    check(f["selection"]?.count == 4_000, "context: selection capped at 4,000")
    check(AppContext(url: "file:///Users/x/secret.txt").fields.isEmpty, "context: only web addresses")
    check(AppContext(app: "  ", selection: "").fields.isEmpty && !AppContext(selection: " ").hasSelection, "context: empty fields are left out")
    let secret = AppContext(selection: "api_key = sk-abcdefghijklmnopqrstuvwx").fields["selection"] ?? ""
    check(secret.contains("REDACTED") && !secret.contains("sk-abcdefghij"), "context: secrets are redacted")

    let body = try? JSONSerialization.jsonObject(with: ChatRequest.body(prompt: "explain this", context: ["app": "Notes"], image: "data:image/jpeg;base64,AQID")) as? [String: Any]
    check(body?["prompt"] as? String == "explain this" && (body?["context"] as? [String: String])?["app"] == "Notes"
          && body?["image"] as? String == "data:image/jpeg;base64,AQID" && body?["tools"] == nil, "request: context and picture, no tools")
    let plain = try? JSONSerialization.jsonObject(with: ChatRequest.body(prompt: "hi")) as? [String: Any]
    check(plain.map { Set($0.keys) } == ["prompt", "waits"], "request: an ordinary question sends its words and how long the app waits, nothing else")
}

private func screenPermissionTests() {
    // Screen questions are paused: whatever macOS allows, nothing is captured and nothing asks to be turned on.
    check(!ScreenVision.isEnabled, "paused: screen vision is off")
    for need in [ScreenAsk.Need.screen, .pointed, .none] {
        for (asked, permitted, selected) in [(true, true, false), (false, true, false), (false, false, false), (false, true, true)] {
            let p = ScreenPlan.decide(need: need, asked: asked, permitted: permitted, hasSelection: selected)
            check(!p.capture && !p.needsAccess, "paused: no picture and no prompt (\(need), \(asked), \(permitted), \(selected))")
        }
    }
    check(ScreenPlan.decide(need: .screen, asked: false, permitted: true, hasSelection: true).paused, "paused: a question about the screen is told so")
    check(!ScreenPlan.decide(need: .pointed, asked: false, permitted: true, hasSelection: true).paused, "paused: selected text works as before")
    check(!ScreenPlan.decide(need: .none, asked: false, permitted: true, hasSelection: false).paused, "paused: an ordinary question says nothing about it")
    check(ScreenPlan.pausedNote.contains("cannot see my screen"), "paused: the model is told it can't see")
    check(ScreenPlan.pausedNotice(context: ["window": "notes.txt"]).hasPrefix("Screen questions are paused for now. I answered from the window's title"), "paused: the card says so")
    check(!PermissionKind.screenRecording.isOffered && !PermissionKind.setupOrder.contains(.screenRecording), "paused: Screen Recording isn't asked for")

    // The rules that apply again when it is switched back on.
    func on(_ need: ScreenAsk.Need, asked: Bool = false, permitted: Bool = true, selected: Bool = false) -> ScreenPlan {
        ScreenPlan.decide(need: need, asked: asked, permitted: permitted, hasSelection: selected, enabled: true)
    }
    check(on(.screen, selected: true) == ScreenPlan(capture: true, needsAccess: false), "permission: \"my screen\" captures")
    check(on(.pointed, selected: true) == ScreenPlan(capture: false, needsAccess: false), "permission: a selection is enough for \"this\"")
    check(on(.pointed).capture, "permission: \"this\" without a selection captures")
    check(on(.none, asked: true, selected: true).capture, "permission: the See screen button captures")
    check(!on(.none).capture, "permission: nothing else does")
    let denied = on(.screen, asked: true, permitted: false)
    check(!denied.capture && denied.needsAccess, "permission: denied means text only, with the prompt to turn it on")
    check(!on(.pointed, permitted: false, selected: true).needsAccess, "permission: no prompt when the selection answers it")
    check(!ScreenPlan.enablePrompt.isEmpty && PermissionKind.screenRecording.settingsURL.absoluteString.hasSuffix("Privacy_ScreenCapture"), "permission: opens the Screen Recording pane")
    check(PermissionKind.screenRecording.isOptional, "permission: optional")
    let fromPage = ScreenPlan.blindNotice(context: ["app": "Chrome", "window": "X", "title": "Inbox", "url": "https://x.com"])
    check(fromPage.hasPrefix("I couldn't see your screen, so I answered from the page's title and address."), "image 5: the card says what Kiki used instead")
    check(ScreenPlan.blindNotice(context: ["window": "notes.txt"]).contains("the window's title"), "image 5: window title")
    check(ScreenPlan.blindNotice(context: [:]).contains("your question alone"), "image 5: nothing but the question")
    var result = AIResult(title: "Kiki", body: "Text only.")
    result.needsScreenAccess = true
    var snap = AISnapshot(); snap.stage = .completed; snap.result = result
    var plain = snap; plain.result?.needsScreenAccess = false
    check(AISizing.cardHint(for: snap).contentHeight > AISizing.cardHint(for: plain).contentHeight, "permission: the card makes room for the prompt")
}

private func screenLimitTests() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    var utc = cal; utc.timeZone = TimeZone(identifier: "UTC")!
    let us = Locale(identifier: "en_US")
    func say(_ json: String, _ status: Int = 429, _ calendar: Calendar) -> String {
        ServerRefusal.message(status: status, body: Data(json.utf8), calendar: calendar, locale: us)
    }
    let vision = #"{"error":"Daily screen vision limit reached","code":"limit_reached","bucket":"vision","period":"day","plan":"pro","remaining":0,"resetAt":"2026-12-14T00:00:00.000Z"}"#
    check(say(vision, 429, utc) == "Daily screen vision limit reached \u{2014} resets at midnight.", "limit: friendly daily message")
    check(say(vision, 429, cal).contains("resets at 5:30"), "limit: the reset time is local")
    let basic = say(vision.replacingOccurrences(of: "\"pro\"", with: "\"basic\""), 429, utc)
    check(basic.hasSuffix("Upgrade to Pro for more.") && ServerRefusal.isLimit(basic), "limit: Basic is offered Pro")
    let month = say(#"{"code":"limit_reached","bucket":"chat","period":"month","plan":"trial","resetAt":"2027-01-01T00:00:00.000Z"}"#, 429, utc)
    check(month.hasPrefix("Monthly AI chat limit reached \u{2014} resets on") && month.contains("January") && month.contains("after your trial"), "limit: monthly, in a trial")
    check(say(#"{"code":"limit_reached","bucket":"burst"}"#, 429, utc) == "That's a lot at once. Try again in a minute.", "limit: burst")
    // Never a raw error, whatever comes back.
    for (status, body) in [(429, "<html>"), (500, "{\"error\":\"TypeError: x is undefined\"}"), (413, ""), (402, "{}"), (0, "")] {
        let m = say(body, status, utc)
        check(!m.isEmpty && !m.contains("TypeError") && !m.contains("<") && !m.contains(String(status)) && !ServerRefusal.isLimit(m), "limit: \(status) is said plainly")
    }

    let usage = UsageReport.parse(Data(#"{"plan":"basic","trial":false,"buckets":{"chat":{"day":{"used":3,"limit":80},"month":{"used":1500,"limit":1500}},"vision":{"day":{"used":0,"limit":0},"month":{"used":0,"limit":0}},"voice":{"day":{"used":0,"limit":0},"month":{"used":0,"limit":0}}}}"#.utf8))
    check(usage?.rows.map(\.id) == ["chat"], "usage: Basic shows chats only")
    check(usage?.rows.first?.today.used == 3 && usage?.rows.first?.today.limit == 80 && usage?.rows.first?.month.fraction == 1, "usage: day and month, counts and fill")
    let old = UsageReport.parse(Data(#"{"plan":"pro","trial":false,"buckets":{"chat":{"day":{"used":1,"limit":250},"month":{"used":2,"limit":3000}},"vision":{"day":{"used":1,"limit":50},"month":{"used":1,"limit":600}},"voice":{"day":{"used":10,"limit":2000},"month":{"used":10,"limit":35000}}}}"#.utf8))
    check(old?.rows.map(\.id) == ["chat", "voice"], "usage: no screen vision meter while it's paused")
    check(UsageReport.parse(Data("{\"error\":\"no\"}".utf8)) == nil, "usage: an error reply shows nothing")
    check(UsageReport.endpoint(besideChat: ChatRequest.defaultEndpoint).path == "/api/usage", "usage: endpoint")
    check([PlanCatalog.basicChatPerDay, PlanCatalog.basicChatPerMonth, PlanCatalog.proChatPerDay, PlanCatalog.proChatPerMonth] == [80, 1_500, 250, 3_000]
          && [PlanCatalog.trialChatPerDay, PlanCatalog.trialChatPerMonth] == [60, 420]
          && [PlanCatalog.proVoicePerDay, PlanCatalog.proVoicePerMonth, PlanCatalog.trialVoicePerDay, PlanCatalog.trialVoicePerMonth] == [2_000, 35_000, 1_500, 10_000]
          && PlanCatalog.basicVisionPerDay == 0 && PlanCatalog.proVisionPerDay == 0,
          "limits: the numbers match the server")
    let notSetUp = say(#"{"error":"chat is not configured"}"#, 503, utc)
    check(notSetUp == ServerRefusal.chatNotConfigured && !ServerRefusal.isLimit(notSetUp), "limit: a server without a model key says chat isn't set up")
}

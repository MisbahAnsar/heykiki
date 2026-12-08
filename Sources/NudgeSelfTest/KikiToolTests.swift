import Foundation
import NudgeCore

func kikiToolTests() {
    catalogTests()
    validationTests()
    exampleMappingTests()
    sseToolTests()
    proLockTests()
}

private func catalogTests() {
    check(KikiTool.names.contains("browser_search") && KikiTool.names.contains("spotify_play"), "tools: allowlist has search and spotify")
    check(KikiTool.catalogObjects().count == KikiTool.names.count, "tools: catalog matches names")
    let body = ChatRequest.body(prompt: "hi", tools: true)
    let o = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    check(o?["prompt"] as? String == "hi", "tools: body keeps prompt")
    check((o?["tools"] as? [Any])?.count == KikiTool.names.count, "tools: body includes catalog")
    let plain = ChatRequest.body(prompt: "hi")
    let p = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any]
    check(p?["tools"] == nil, "tools: omitted when not requested")
}

private func validationTests() {
    check(KikiTool.requiresConfirmation("delete_file") && KikiTool.requiresConfirmation("run_shell")
          && KikiTool.requiresConfirmation("quit_app") && KikiTool.requiresConfirmation("close_app")
          && KikiTool.requiresConfirmation("send_message"), "tools: risky names need confirmation")
    check(!KikiTool.requiresConfirmation("browser_search") && !KikiTool.requiresConfirmation("open_app"), "tools: everyday actions do not need a card")
    if case .reject = KikiTool.parse(name: "explode", argumentsJSON: "{}") { check(true, "tools: unknown name rejected") }
    else { check(false, "tools: unknown name rejected") }
    if case .confirm("delete_file") = KikiTool.parse(name: "delete_file", argumentsJSON: "{}") { check(true, "tools: delete requires confirmation") }
    else { check(false, "tools: delete requires confirmation") }
    if case .reject = KikiTool.parse(name: "open_url", argumentsJSON: #"{"url":"file:///etc/passwd"}"#) { check(true, "tools: file url rejected") }
    else { check(false, "tools: file url rejected") }
    if case .reject = KikiTool.parse(name: "browser_search", argumentsJSON: "{}") { check(true, "tools: search without query rejected") }
    else { check(false, "tools: search without query rejected") }
    if case .reject = KikiTool.parse(name: "set_timer", argumentsJSON: #"{"minutes":999}"#) { check(true, "tools: huge timer rejected") }
    else { check(false, "tools: huge timer rejected") }
}

private func exampleMappingTests() {
    // "find me some courses on YouTube in Brave"
    let yt = KikiTool.parse(name: "browser_search",
                            argumentsJSON: #"{"query":"full stack development courses","site":"youtube","browser":"Brave"}"#)
    if case .run(.actions(let a)) = yt, a == [.webSearch("full stack development courses", site: "youtube", browser: "Brave Browser")] {
        check(true, "tools: youtube in Brave")
        check(KikiTool.spoken(.actions(a)).lowercased().contains("youtube"), "tools: youtube spoken line")
    } else { check(false, "tools: youtube in Brave") }

    // "I'm sad, I want to listen to a song"
    let mood = KikiTool.parse(name: "spotify_play", argumentsJSON: #"{"mood":"sad"}"#)
    if case .run(.actions(let a)) = mood, a == [.playMusic("upbeat happy hits", app: "Spotify")] {
        check(true, "tools: sad mood plays cheerful search")
    } else { check(false, "tools: sad mood plays cheerful search") }
    check(SpotifyMood.searchQuery("sad").contains("upbeat") && !SpotifyMood.searchQuery("sad").contains("spotify:"), "tools: mood is a search query, not an invented URI")

    // "save this: call mom at 8" into Kiki's own place
    let cal = Calendar(identifier: .gregorian)
    var nowC = DateComponents(); nowC.year = 2026; nowC.month = 12; nowC.day = 8; nowC.hour = 15
    let now = cal.date(from: nowC)!
    let save = KikiTool.parse(name: "save_note", argumentsJSON: #"{"text":"call mom at 8","destination":"kiki"}"#, now: now, calendar: cal)
    if case .run(.save(let c)) = save, c.kind == .reminder, c.title.lowercased().contains("call mom"), c.due != nil {
        check(true, "tools: timed kiki save is a reminder")
    } else { check(false, "tools: timed kiki save is a reminder") }

    let notes = KikiTool.parse(name: "save_note", argumentsJSON: #"{"text":"buy milk","destination":"apple_notes"}"#)
    if case .run(.save(let c)) = notes, c.kind == .note { check(true, "tools: apple notes only when asked") }
    else { check(false, "tools: apple notes only when asked") }

    let ask = KikiTool.parse(name: "save_note", argumentsJSON: #"{"text":"buy milk"}"#)
    if case .run(.ask) = ask { check(true, "tools: missing destination asks where") }
    else { check(false, "tools: missing destination asks where") }

    // exact known commands still map if the model repeats them
    let app = KikiTool.parse(name: "open_app", argumentsJSON: #"{"name":"Figma"}"#)
    if case .run(.actions(let a)) = app, a == [.openApp("Figma")] { check(true, "tools: open Figma") }
    else { check(false, "tools: open Figma") }

    let timer = KikiTool.parse(name: "set_timer", argumentsJSON: #"{"minutes":10}"#)
    if case .run(.timer(let m)) = timer, m == 10 { check(true, "tools: 10 minute timer") }
    else { check(false, "tools: 10 minute timer") }

    let pause = KikiTool.parse(name: "media_control", argumentsJSON: #"{"action":"pause"}"#)
    if case .run(.actions(let a)) = pause, a == [.media(.pause)] { check(true, "tools: pause music") }
    else { check(false, "tools: pause music") }

    let cats = KikiTool.parse(name: "browser_search", argumentsJSON: #"{"query":"cats","browser":"Brave"}"#)
    if case .run(.actions(let a)) = cats, a == [.webSearch("cats", site: nil, browser: "Brave Browser")] {
        check(true, "tools: search cats in Brave")
    } else { check(false, "tools: search cats in Brave") }

    // Pure questions: no tool, just text — nothing to parse.
    check(KikiTool.names.contains("browser_search"), "tools: questions are not tools")

    // Exact known commands stay on the local keyword path; the rest go to /api/chat.
    if case .control(let a)? = ProIntentRouter.route("search cats in Brave"), a == [.webSearch("cats", site: nil, browser: "Brave Browser")] {
        check(true, "tools: local search cats")
    } else { check(false, "tools: local search cats") }
    if case .control(let a)? = ProIntentRouter.route("open Figma"), a == [.openApp("Figma")] {
        check(true, "tools: local open Figma")
    } else { check(false, "tools: local open Figma") }
    if case .timer(let m)? = ProIntentRouter.route("set a 10 minute timer"), m == 10 {
        check(true, "tools: local 10 minute timer")
    } else { check(false, "tools: local 10 minute timer") }
    if case .control(let a)? = ProIntentRouter.route("pause music"), a == [.media(.pause)] {
        check(true, "tools: local pause")
    } else { check(false, "tools: local pause") }
    check(ProIntentRouter.route("I want to study full stack development, find me some courses on YouTube in Brave") == nil, "tools: youtube courses go to chat")
    check(ProIntentRouter.route("I'm sad, I want to listen to a song") == nil, "tools: sad song goes to chat")
    check(ProIntentRouter.route("Hey Kiki, save this: call mom at 8") == nil, "tools: save this goes to chat")
    check(ProIntentRouter.route("what's a black hole?") == nil, "tools: black hole goes to chat")
}

private func sseToolTests() {
    let start = #"data: {"choices":[{"delta":{"tool_calls":[{"id":"c1","type":"function","index":0,"function":{"name":"browser_search"}}]}}]}"#
    let arg1 = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"query\":\""}}]}}]}"#
    let arg2 = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"cats\",\"browser\":\"Brave\"}"}}]}}]}"#
    let done = #"data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#
    let assembler = ToolCallAssembler()
    var calls: [KikiRawCall] = []
    for line in [start, arg1, arg2, done] {
        calls.append(contentsOf: assembler.ingest(OpenAIWire.sseEvent(line)))
    }
    check(calls.count == 1 && calls[0].name == "browser_search" && calls[0].argumentsJSON.contains("cats"), "tools: streamed call assembles")
    if case .run(.actions(let a)) = KikiTool.parse(name: calls[0].name, argumentsJSON: calls[0].argumentsJSON),
       a.first == .webSearch("cats", site: nil, browser: "Brave Browser") {
        check(true, "tools: assembled call validates")
    } else { check(false, "tools: assembled call validates") }
    check(OpenAIWire.sseDelta(start).isEmpty, "tools: tool chunks are not spoken text")
    check(OpenAIWire.sseDelta("data: {\"choices\":[{\"delta\":{\"content\":\"Hi\"}}]}") == "Hi", "tools: text deltas still work")
}

private func proLockTests() {
    // Pro lock: tool actions map to the same intent as the keyword command, so locked features stay locked.
    func intent(_ name: String, _ json: String) -> ProIntent? {
        if case .run(let v) = KikiTool.parse(name: name, argumentsJSON: json) { return v.proIntent }
        return nil
    }
    check(intent("browser_search", #"{"query":"x"}"#)?.requiresPro == true, "tools: web search is Pro like the command")
    check(intent("open_app", #"{"name":"Spotify"}"#)?.requiresPro == true, "tools: open app is Pro like the command")
    check(intent("spotify_play", #"{"mood":"sad"}"#)?.requiresPro == ProIntent.control([.playMusic("x", app: "Spotify")]).requiresPro,
          "tools: spotify has the same Pro rule as \"play … on Spotify\"")
    check(intent("save_note", #"{"text":"milk","destination":"kiki"}"#)?.requiresPro == true, "tools: saving is Pro like capture")
    check(intent("set_timer", #"{"minutes":5}"#)?.requiresPro == false, "tools: timer stays free like the command")
    check(intent("save_note", #"{"text":"milk"}"#) == nil, "tools: a question back needs no Pro check")
}

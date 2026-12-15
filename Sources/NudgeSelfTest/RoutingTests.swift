import Foundation
import NudgeCore

/// Which requests stay on this Mac (Apple's model) and which go to the server.
func routingTests() async {
    let small = ["hi", "Hey Kiki!", "hey kiki, thanks!", "Thanks Kiki.", "thank you so much", "good morning", "Good night!", "how are you doing today?",
                 "what's up", "bye", "see you later", "great job", "you're the best", "tell me a joke", "can you tell me another joke please",
                 "make me laugh", "I'm so bored", "ok", "that's awesome, thanks a lot"]
    for u in small { check(ChatRouting.isSimple(u, hasHistory: false), "routing: small talk stays on the Mac — \"\(u)\"") }

    let cloud = ["what is the capital of France?", "who invented the telephone", "tell me about the French revolution", "how do I center a div",
                 "explain photosynthesis", "write a poem about the sea", "write a python function to sort a list", "git command to undo the last commit",
                 "what's the weather today", "any news?", "what is 17 times 24", "thanks, and what is DNS?", "hi, can you help me with my homework",
                 "translate hello into French", "set a timer for 5 minutes", "open Safari", "remind me to call mom", "what did I copy earlier",
                 "tell me a joke about the history of the Roman empire and why it fell", "", "why"]
    for u in cloud { check(!ChatRouting.isSimple(u, hasHistory: false), "routing: the server takes \"\(u)\"") }

    check(ChatRouting.isSimple("thanks!", hasHistory: true) && ChatRouting.isSimple("good night", hasHistory: true), "routing: thanks and goodbyes need no history")
    for u in ["tell me another joke", "ok", "I'm fine", "no worries"] {
        check(!ChatRouting.isSimple(u, hasHistory: true), "routing: a follow-up goes to the server — \"\(u)\"")
    }
    check(!ChatRouting.isSimple("thanks " + String(repeating: "so much ", count: 12), hasHistory: false), "routing: a long line isn't small talk")

    // Without Apple's model (macOS 14 or 15, Intel, turned off, still downloading) everything goes to the server.
    for u in small + ["set a timer for 5 minutes", "could you fire up Safari for me"] {
        check(ChatRouting.route(u, hasHistory: false, onDeviceAvailable: false) == .cloud, "routing: no on-device model, so the server — \"\(u)\"")
    }
    check(ChatRouting.route("could you fire up Safari for me", hasHistory: false, onDeviceAvailable: true) == ChatRouting.Route(classify: true, answerOnDevice: false), "routing: a rephrased command is classified first")
    check(ChatRouting.route("what is the capital of France", hasHistory: false, onDeviceAvailable: true) == .cloud, "routing: a fact goes straight to the server")
    check(ChatRouting.route("hey kiki, thanks!", hasHistory: true, onDeviceAvailable: true).answerOnDevice, "routing: thanks is answered on the Mac")

    for reply in ["", "  ", "I can't help with that.", "I’m sorry, but I cannot do that.", "As an AI, I don't have jokes.", "I apologize, I'm unable to."] {
        check(ChatRouting.isNoAnswer(reply), "routing: a refusal goes to the server — \"\(reply)\"")
    }
    for reply in ["You're welcome!", "I'm sorry to hear that. Want some music?", "Why did the ghost cross the road? To get to the other side."] {
        check(!ChatRouting.isNoAnswer(reply), "routing: an answer is kept — \"\(reply)\"")
    }

    // The classifier's new intents: rephrased "open", volume and music commands done on this Mac.
    func intent(_ json: String, _ said: String) -> ProIntent? { IntentClassifier.parse(json, utterance: said) }
    check(intent(#"{"intent":"open_app","task":"safari"}"#, "fire up safari") == .control([.openApp("Safari")]), "classifier: open an app")
    check(intent(#"{"intent":"open_site","task":"wikipedia"}"#, "take me to wikipedia") == .control([.openSite("wikipedia", browser: nil)]), "classifier: open a site")
    check(intent(#"{"intent":"volume","task":"down"}"#, "too loud") == .control([.volume(ActionClauseParser.quieter)])
          && intent(#"{"intent":"volume","task":"40"}"#, "sound at 40") == .control([.volume(40)])
          && intent(#"{"intent":"volume","task":"mute"}"#, "hush the sound") == .control([.volume(nil)])
          && intent(#"{"intent":"volume","task":"900"}"#, "x") == nil, "classifier: volume")
    check(intent(#"{"intent":"media","task":"pause"}"#, "hold the music") == .control([.media(.pause)]) && intent(#"{"intent":"media","task":"eject"}"#, "x") == nil, "classifier: music")

    // And before the server sees a request, the classifier may only do what the words ask for.
    func may(_ i: ProIntent, _ said: String) -> Bool { ChatRouting.classifierMayAct(i, utterance: said) }
    check(may(.control([.openApp("Safari")]), "could you fire up Safari for me") && !may(.control([.openApp("Safari")]), "thanks!"), "classifier: an app must be named")
    check(may(.control([.volume(ActionClauseParser.quieter)]), "it's way too loud") && !may(.control([.volume(nil)]), "good night"), "classifier: volume words")
    check(may(.control([.media(.pause)]), "hold the music a moment") && !may(.control([.media(.next)]), "hello there"), "classifier: music words")
    check(may(.timer(minutes: 10), "give me ten minutes of quiet") && !may(.timer(minutes: 10), "thank you"), "classifier: timer words")
    check(may(.capture(QuickCapture(kind: .note, title: "Buy milk")), "jot down buy milk")
          && !may(.capture(QuickCapture(kind: .note, title: "A poem")), "write a poem about the sea"), "classifier: a poem isn't a note")
    check(may(.capture(QuickCapture(kind: .reminder, title: "Call mum")), "ring my mum later") && !may(.capture(QuickCapture(kind: .reminder, title: "x")), "nice one"), "classifier: reminder words")
    check(!may(.control([.typeText("hi")]), "type hi") && !may(.mode(.deepWork), "focus"), "classifier: nothing else acts before the server")
}

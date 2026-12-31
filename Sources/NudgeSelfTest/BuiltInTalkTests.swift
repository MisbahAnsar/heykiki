import Foundation
import NudgeCore

func builtInTalkTests() {
    let cal = Calendar(identifier: .gregorian)
    var parts = DateComponents(); parts.year = 2026; parts.month = 12; parts.day = 31; parts.hour = 8
    let morning = cal.date(from: parts)!

    func reply(_ q: String) -> BuiltInTalk.Reply? { BuiltInTalk.reply(for: q, now: morning, calendar: cal) }

    for q in ["good morning", "Kiki good morning", "morning good Kiki", "Good morning!", "hey kiki good morning"] {
        check(reply(q) == .say("Good morning. What do you need?"), "built-in: morning greeting — \"\(q)\"")
    }
    check(reply("good afternoon") == .say("Good afternoon. What do you need?"), "built-in: afternoon")
    check(reply("good evening") == .say("Good evening. What do you need?"), "built-in: evening")
    check(reply("hello") == .say("Good morning. What do you need?"), "built-in: hello uses the hour")
    check(reply("how are you") == .say("I'm good. What do you need?"), "built-in: how are you")
    check(reply("Kiki how are you doing today?") == .say("I'm good. What do you need?"), "built-in: how are you, named")
    check(reply("what's up") == .say("I'm good. What do you need?"), "built-in: what's up")
    check(reply("thanks") == .say("You're welcome.") && reply("thank you so much") == .say("You're welcome."), "built-in: thanks")
    check(reply("shut up") == .hush && reply("Kiki shut up") == .hush && reply("be quiet") == .hush
          && reply("stop talking") == .hush, "built-in: hush stops her")
    check(BuiltInTalk.isHush("shut up") && BuiltInTalk.isHush("hey kiki shut up"), "built-in: shut up closes the turn")
    check(reply("stop the music") == nil && reply("stop") == nil, "built-in: music stop is not hush")
    check(reply("tell me a joke") != nil && reply("make me laugh") != nil, "built-in: joke")
    check(reply("I'm tired") == .say("Rest if you can. I can set a short timer if that helps."), "built-in: tired")
    check(reply("are you there") == .say("I'm here."), "built-in: are you there")
    check(reply("give me morning brief") == .brief(.morning) && reply("morning brief") == .brief(.morning)
          && reply("Kiki give me my morning brief") == .brief(.morning), "built-in: morning brief")
    check(reply("recap my day") == .brief(.recap), "built-in: recap")

    for q in ["what is the capital of France", "what's the weather today", "open Safari", "set a timer for 5 minutes",
              "remind me to call mom", "good morning, what's the weather", "how am I doing", "who made you",
              "what time is it", "what is the date today"] {
        check(reply(q) == nil, "built-in: leaves \"\(q)\" to the usual path")
    }

    check(QuickAnswer.kind("what is the date today") == .date, "quick answer: date today")
    check(QuickAnswer.kind("today date what is") == .date, "quick answer: date words in another order")
    check(QuickAnswer.kind("date today") == .date, "quick answer: date today short")
    check(ProIntentRouter.route("give me morning brief", now: morning, calendar: cal) == .brief(.morning), "intent: morning brief without my")
    check(KikiBoundaries.affectionPool.contains(InstantReply.spokenLine(for: "I love you", now: morning, calendar: cal) ?? ""),
          "instant reply: love you is ready to speak")
    check(InstantReply.spokenLine(for: "what time is it", now: morning, calendar: cal)?.hasPrefix("It's ") == true, "instant reply: clock line is ready to speak")
    check(InstantReply.spokenLine(for: "shut up", now: morning, calendar: cal) == nil, "instant reply: hush has no spoken line")
    check(BuiltInTalk.spokenLines.contains("Thank you.") && BuiltInTalk.spokenLines.contains("You're welcome."),
          "instant reply: canned lines include the short answers")
}

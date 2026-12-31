import Foundation
import NudgeCore

func masterPromptTests() {
    let cal = Calendar(identifier: .gregorian)
    var parts = DateComponents(); parts.year = 2026; parts.month = 12; parts.day = 31; parts.hour = 8
    let morning = cal.date(from: parts)!

    check(BuiltInTalk.reply(for: "good morning", now: morning, calendar: cal) == .say("Good morning. What do you need?"),
          "master: good morning is a greeting, not a brief")
    check(ProIntentRouter.route("morning brief", now: morning, calendar: cal) == .brief(.morning), "master: morning brief")
    check(ProIntentRouter.route("Hey Kiki, can you please give me my morning brief?", now: morning, calendar: cal) == .brief(.morning),
          "master: polite morning brief")
    check(PersonalQuery.parse("what do I have today?") == .calendar(dayOffset: 0), "master: what do I have today")
    check(BuiltInTalk.reply(for: "how are you doing?") == .say("I'm good. What do you need?"), "master: how are you doing")
    check(BuiltInTalk.reply(for: "hey what's up how are you doing?") == .say("I'm good. What do you need?"), "master: how are you, rephrased")
    check(BuiltInTalk.reply(for: "how am I doing") == nil, "master: how am I doing is not how are you")

    if case .say(let line) = KikiBoundaries.outcome(for: "I love you Kiki") {
        check(KikiBoundaries.affectionPool.contains(line), "master: love you uses the approved pool")
        check(!line.lowercased().contains("love you"), "master: love you is not reciprocated")
    } else {
        check(false, "master: I love you Kiki stays local")
    }
    if case .say(let line) = KikiBoundaries.outcome(for: "do you love me?") {
        check(KikiBoundaries.romanceLines.contains(line), "master: do you love me is a boundary")
    } else {
        check(false, "master: do you love me stays local")
    }
    check(KikiBoundaries.outcome(for: "fuck you") == .silent, "master: fuck you is silent")
    check(KikiBoundaries.outcome(for: "you bitch") == .silent, "master: you bitch is silent")
    check(KikiBoundaries.isDirectedAbuse("shut up bitch"), "master: shut up bitch is silent abuse")
    check(KikiBoundaries.outcome(for: "I love this song") == nil, "master: I love this song is not affection")
    check(!KikiBoundaries.isDirectedAbuse("this fucking build failed"), "master: a failed build is not abuse")
    check(!KikiBoundaries.isDirectedAbuse("note this down: he said fuck you"), "master: a note payload is not abuse")
    check(KikiBoundaries.sanitizedReply("I love you too") == KikiBoundaries.romanceLines[0], "master: romantic model reply is replaced")

    check(QuickAnswer.answer("what time is it in Tokyo", now: morning, timeZone: TimeZone(secondsFromGMT: 0)!)?.contains("Tokyo") == true,
          "master: time in Tokyo is local")
    check(QuickAnswer.kind("what day is tomorrow") == .tomorrowDay, "master: tomorrow's day")
    check(LocalCalc.answer("what's 15 times 3") == "45.", "master: times")
    check(LocalCalc.answer("calculate 7 percent of 5000") == "7% of 5000 is 350.", "master: percent of")
    check(LocalCalc.answer("10 km to miles")?.contains("6.21") == true, "master: km to miles")
    check(LocalCalc.answer("open Spotify") == nil, "master: calc ignores commands")

    check(PersonalQuery.parse("battery percentage") == .battery, "master: battery percentage")
    check(PersonalQuery.parse("what's the battery percentage of my laptop?") == .battery, "master: battery of my laptop")
    check(PersonalQuery.parse("What's the percentage of my laptop?") == .battery, "master: percentage of laptop")
    check(PersonalQuery.parse("what's the percentage of my MacBook") == .battery, "master: percentage of MacBook")
    check(PersonalQuery.parse("how's my battery") == .battery, "master: how's my battery")
    check(PersonalQuery.parse("am I charging") == .charging, "master: charging")
    check(PersonalQuery.parse("what percentage of 50 is 10") == nil, "master: a percent question is not the battery")
    check(DailyInfoQuery.parse("weather tomorrow") == .weather(city: nil, tomorrow: true), "master: weather tomorrow")
    check(NowPlayingQuery.parse("what's playing?") == .title, "master: what's playing")
    check(NowPlayingQuery.parse("who's the artist") == .artist, "master: artist")
    check(BuiltInTalk.reply(for: "sorry") == .say("No worries."), "master: apology")
    check(BuiltInTalk.reply(for: "gm", now: morning, calendar: cal) == .say("Good morning. What do you need?"), "master: gm")
    check(KikiIdentity.answer(for: "who are you") != nil, "master: identity")
    check(KikiIdentity.answer(for: "hey who are you")?.contains("Misbah Ansari") == true, "master: hey who are you")
    check(KikiIdentity.answer(for: "who made you")?.contains("Misbah Ansari") == true, "master: who made you")
    check(KikiIdentity.answer(for: "Kiki, who made you?")?.contains("Misbah Ansari") == true, "master: named who made you")
    let love = KikiBoundaries.romance(for: "do you love me?")
    check(love != nil && love == KikiBoundaries.romance(for: "do you love me?"), "master: romance line stays the same for the voice")
    check(RuleCommands.control("close Grokbot") == [.quitApp("Grok Bot")], "master: close Grokbot")
    check(RuleCommands.control("quit Grok Bot") == [.quitApp("Grok Bot")], "master: quit Grok Bot")
    check(RuleCommands.control("close the tab") == nil, "master: close the tab is not quit")
    check(RuleCommands.control("open Grokbot") == [.openApp("Grok Bot")], "master: open Grokbot")
}

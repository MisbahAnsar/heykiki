import Foundation
import NudgeCore

// Questions about the person's own battery, calendar, reminders and notes are answered from this Mac.
func personalQueryTests() {
    check(PersonalQuery.parse("what's on my calendar today") == .calendar(dayOffset: 0), "personal: what's on my calendar today")
    check(PersonalQuery.parse("what is on my calendar today") == .calendar(dayOffset: 0), "personal: what is on my calendar today")
    check(PersonalQuery.parse("What's on my schedule today?") == .calendar(dayOffset: 0), "personal: schedule today")
    check(PersonalQuery.parse("Kiki, do I have any meetings tomorrow?") == .calendar(dayOffset: 1), "personal: meetings tomorrow")
    check(PersonalQuery.parse("when is my next meeting") == .nextMeeting, "personal: next meeting")
    check(PersonalQuery.parse("what is my battery level") == .battery, "personal: battery level")
    check(PersonalQuery.parse("how's my battery") == .battery, "personal: how's my battery")
    check(PersonalQuery.parse("what's the battery percentage of my laptop") == .battery, "personal: laptop battery")
    check(PersonalQuery.parse("what's the percentage of my MacBook") == .battery, "personal: MacBook percentage")
    check(PersonalQuery.parse("what are my reminders") == .reminders, "personal: reminders")
    check(PersonalQuery.parse("show me my reminders") == .reminders, "personal: show reminders")
    check(PersonalQuery.parse("list my recent notes") == .notes, "personal: recent notes")
    check(PersonalQuery.parse("put lunch with Sam on Thursday at 1 in my calendar") == nil, "personal: adding an event is not a calendar question")
    check(PersonalQuery.parse("remind me to call mom at 5") == nil, "personal: setting a reminder is not listing")
    check(PersonalQuery.parse("cancel my reminders") == nil, "personal: cancelling reminders is not listing")
    check(PersonalQuery.parse("save a note buy milk") == nil, "personal: saving a note is not listing")
    check(PersonalQuery.parse("what is the capital of France?") == nil, "personal: general question untouched")
    check(PersonalQuery.parse("what's on my calendar on Friday") == nil, "personal: other days go to Kiki")
    check(PersonalQuery.batteryAnswer(BatterySnapshot(percent: 85, onAC: true, isCharging: false)) == "Your battery is at 85% and plugged in.", "personal: battery answer")

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 0, minute: 10))!
    let start = now.addingTimeInterval(20 * 60)
    let m = MeetingCandidate(id: "t", title: "HeyKikiCalFix Test Event", start: start, end: start.addingTimeInterval(3600))
    let a = PersonalQuery.calendarAnswer([m], dayOffset: 0, now: now, calendar: cal)
    check(a.hasPrefix("You have 1 thing on your calendar today: HeyKikiCalFix Test Event at "), "personal: calendar answer names the event (\(a))")
    check(PersonalQuery.calendarAnswer([], dayOffset: 0, now: now, calendar: cal) == "Nothing else is on your calendar today.", "personal: empty calendar")
    check(PersonalQuery.nextMeetingAnswer([m], now: now, calendar: cal).hasPrefix("Your next meeting is HeyKikiCalFix Test Event, today at "), "personal: next meeting answer")
    check(PersonalQuery.remindersAnswer([], now: now) == "You don't have any reminders coming up.", "personal: no reminders")
    check(PersonalQuery.notesAnswer([]) == "You don't have any saved notes yet.", "personal: no notes")
}

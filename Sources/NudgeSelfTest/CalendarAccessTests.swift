import EventKit
import Foundation
import NudgeCore

// The Permissions screen's reading of EventKit's answer, and the live "yes" that stands in for EventKit's cached one.
func calendarAccessTests() {
    check(CalendarAccess.state(.fullAccess) == .granted, "calendar: full access is granted")
    check(CalendarAccess.state(.notDetermined) == .notDetermined, "calendar: not asked yet")
    check(CalendarAccess.state(.denied) == .denied, "calendar: denied")
    check(CalendarAccess.state(.restricted) == .denied, "calendar: restricted counts as denied")
    check(CalendarAccess.state(.writeOnly) == .denied, "calendar: add-only is not the read access meetings need")
    check(CalendarAccess.state(.denied, live: true) == .granted, "calendar: a live yes replaces EventKit's cached no")
    check(CalendarAccess.state(.notDetermined, live: true) == .granted, "calendar: a live yes replaces EventKit's cached not-determined")
    check(CalendarAccess.state(.fullAccess, live: false) == .denied, "calendar: a live no replaces EventKit's cached grant")
    check(PermissionState.granted.action == .none && PermissionState.denied.action == .openSettings
          && PermissionState.notDetermined.action == .prompt, "calendar: the row's button follows the state")
}

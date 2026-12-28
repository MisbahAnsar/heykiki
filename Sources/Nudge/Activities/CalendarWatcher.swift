import AppKit
import EventKit
import NudgeCore

/// Calendar activity: keeps the next timed meeting (shown in the expanded Island) and posts a heads-up
/// `leadMinutes` before it starts, plus a "starting now" alert with Join. All-day, cancelled and declined
/// events are skipped (CalendarLogic). Starts only with full Calendar access; at launch HeyKiki never
/// prompts (the user taps Allow in Settings › Permissions). One one-shot timer; refreshes on
/// EKEventStoreChanged, wake from sleep, a lead-time change and after each fire. No polling loop.
@MainActor
final class CalendarWatcher {
    enum Status: Equatable { case off, waiting, active, denied }
    private(set) static var status: Status = .off

    var onMeeting: ((IslandNotice) -> Void)?
    /// After every refresh of the next meeting (Kiki Rules reschedule their meeting triggers).
    var onRefresh: (() -> Void)?
    /// The meeting the expanded Island shows (nil when nothing relevant in the next 12 hours).
    private(set) var next: MeetingCandidate?
    /// Meetings starting later today after `next`.
    private(set) var laterToday = 0
    var leadMinutes = CalendarLogic.defaultLead {
        didSet { if leadMinutes != oldValue { refresh() } }
    }
    /// Replaced with a fresh store each time watching begins: a store made before Calendar access was granted keeps
    /// failing its fetches until the app is relaunched.
    private var store = EKEventStore()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var shown: Set<String> = []

    /// `requestIfNeeded` is true only when the user just switched Calendar on; at launch HeyKiki never prompts.
    func start(requestIfNeeded: Bool = true) {
        guard observers.isEmpty else { return }
        Self.status = .waiting
        switch CalendarAccess.current {
        case .granted: begin()
        case .notDetermined:
            guard requestIfNeeded else { return }   // waits for Allow in Settings › Permissions
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let self, Self.status != .off else { return }
                    CalendarAccess.record(granted)
                    if granted { self.begin() } else { Self.status = .denied; ErrorLog.warning("Calendar access was not allowed", category: "calendar") }
                } }
            }
        default: Self.status = .denied
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        next = nil
        laterToday = 0
        Self.status = .off
    }

    private func begin() {
        Self.status = .active
        store = EKEventStore()
        observers.append(NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        // Midnight, a time-zone change (travel) or the clock being set: "next meeting" and alert times move.
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        guard Self.status == .active else { next = nil; return }
        // Access turned off in System Settings while running: show nothing rather than stale meetings.
        guard CalendarAccess.isGranted else {
            Self.status = .denied
            next = nil; laterToday = 0
            ErrorLog.warning("Calendar access was turned off; meetings hidden until it is allowed again", category: "calendar")
            onRefresh?()
            return
        }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-CalendarLogic.stillNextAfterStart),
                                            end: now.addingTimeInterval(12 * 3600), calendars: nil)
        let candidates = store.events(matching: pred).map(Self.candidate)
        next = CalendarLogic.next(candidates, now: now)
        laterToday = CalendarLogic.laterToday(candidates, after: next, now: now)
        if let m = next, let kind = CalendarLogic.dueAlert(m, leadMinutes: leadMinutes, now: now, shown: shown) {
            // Mark every alert at or before this one as shown, so a late start never replays the heads-up.
            for a in CalendarLogic.alertTimes(m, leadMinutes: leadMinutes) where a.at <= now { shown.insert(CalendarLogic.alertKey(m, a.kind)) }
            onMeeting?(Self.notice(for: m, kind: kind))
        }
        let fireAt = CalendarLogic.nextWake(next, leadMinutes: leadMinutes, now: now)
        let t = Timer(fire: fireAt, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        onRefresh?()
    }

    /// Timed meetings on `day` (empty unless Calendar access is allowed). Read on demand for the daily brief.
    func meetings(on day: Date) -> [MeetingCandidate] {
        guard CalendarAccess.isGranted else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 2, to: start) else { return [] }   // today + tomorrow (for the recap)
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map(Self.candidate)
    }

    private static func candidate(_ e: EKEvent) -> MeetingCandidate {
        let declined = e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined
        return MeetingCandidate(id: e.calendarItemIdentifier, title: e.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Meeting",
                                start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, isCanceled: e.status == .canceled,
                                isDeclined: declined, link: MeetingLinks.find(in: [e.url?.absoluteString, e.location, e.notes]))
    }

    static func notice(for m: MeetingCandidate, kind: CalendarLogic.AlertKind) -> IslandNotice {
        let time = m.start.formatted(date: .omitted, time: .shortened)
        switch kind {
        case .lead: return notice(title: m.title, start: m.start, time: time, link: m.link)
        case .start:
            let subtitle = m.service.map { "\($0) · starting now" } ?? "Starting now · \(time)"
            return IslandNotice(id: "calendar.\(Int(m.start.timeIntervalSince1970)).start", symbol: m.service == nil ? "calendar" : "video.fill",
                                title: m.title, subtitle: subtitle, tone: .positive, duration: 15, isTransient: true,
                                action: m.link.map { .openURL($0) }, buttonTitle: m.link == nil ? nil : "Join")
        }
    }

    static func notice(title: String, start: Date, time: String, link: URL?) -> IslandNotice {
        let service = MeetingLinks.service(for: link)
        let subtitle = service.map { "\($0) · \(time)" } ?? "Starts at \(time)"
        return IslandNotice(id: "calendar.\(Int(start.timeIntervalSince1970))", symbol: service == nil ? "calendar" : "video.fill", title: title, subtitle: subtitle,
                            tone: .neutral, duration: 12, isTransient: true,
                            action: link.map { .openURL($0) }, buttonTitle: link == nil ? nil : "Join",
                            countdownTo: start)
    }
}

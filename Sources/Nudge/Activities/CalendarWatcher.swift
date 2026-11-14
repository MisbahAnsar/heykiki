import AppKit
import EventKit
import NudgeCore

/// Shows the next timed meeting ~5 minutes before it starts. Full calendar access is requested only
/// when the user turns the Calendar activity on (default off). One one-shot timer; refreshes on
/// EKEventStoreChanged, wake from sleep, and after each fire. No polling loop.
@MainActor
final class CalendarWatcher {
    enum Status: Equatable { case off, waiting, active, denied }
    private(set) static var status: Status = .off

    var onMeeting: ((IslandNotice) -> Void)?
    private let store = EKEventStore()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var announced: Set<String> = []
    static let lead: TimeInterval = 5 * 60

    /// `requestIfNeeded` is true only when the user just switched Calendar on; at launch HeyKiki never prompts.
    func start(requestIfNeeded: Bool = true) {
        guard observers.isEmpty else { return }
        Self.status = .waiting
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: begin()
        case .notDetermined:
            guard requestIfNeeded else { return }   // waits for Allow in Settings › Permissions
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let self, Self.status != .off else { return }
                    if granted { self.begin() } else { Self.status = .denied }
                } }
            }
        default: Self.status = .denied
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        Self.status = .off
    }

    private func begin() {
        Self.status = .active
        observers.append(NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        refresh()
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        guard Self.status == .active else { return }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-60), end: now.addingTimeInterval(12 * 3600), calendars: nil)
        let next = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.startDate > now.addingTimeInterval(-30) && $0.status != .canceled && !announced.contains(key($0)) }
            .sorted { $0.startDate < $1.startDate }
            .first
        let fireAt: Date
        if let next {
            let at = next.startDate.addingTimeInterval(-Self.lead)
            if at <= now { announce(next); return }
            fireAt = at
        } else {
            fireAt = now.addingTimeInterval(3 * 3600)   // nothing soon: look again later
        }
        let t = Timer(fire: fireAt, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func key(_ e: EKEvent) -> String { "\(e.calendarItemIdentifier)@\(e.startDate.timeIntervalSince1970)" }

    private func announce(_ e: EKEvent) {
        announced.insert(key(e))
        let link = MeetingLinks.find(in: [e.url?.absoluteString, e.location, e.notes])
        let time = e.startDate.formatted(date: .omitted, time: .shortened)
        onMeeting?(Self.notice(title: e.title ?? "Meeting", start: e.startDate, time: time, link: link))
        refresh()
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

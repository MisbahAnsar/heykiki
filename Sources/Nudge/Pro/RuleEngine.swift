import AppKit
import NudgeCore

/// Runs Kiki Rules: listens for events the app already sees, wakes up at scheduled times, and does each rule's
/// actions. Rules are saved on this Mac. They only run while Pro is active, and a limiter stops runaway rules.
@MainActor
final class RuleEngine: ObservableObject {
    @Published private(set) var rules: [KikiRule] = []
    /// Pro unlocked? Rules pause without it.
    var isActive: () -> Bool = { true }
    var runner: ActionRunner?
    var nextMeeting: () -> MeetingCandidate? = { nil }
    /// Called after a rule ran (for the debug state / UI).
    var onFire: ((KikiRule) -> Void)?

    private static let file = "rules.json"
    private var recent: [String: [Date]] = [:]
    private var due: [String: (at: Date, meetingKey: String?)] = [:]
    private var firedMeetings: Set<String> = []
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private(set) var lastFiredSummary = ""

    init() {
        rules = ProStore.load([KikiRule].self, Self.file) ?? []
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handle(.wake); self?.due = [:]; self?.reschedule() }
        }
        reschedule()
    }

    deinit { if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) } }

    // MARK: Managing rules

    enum AddError: Error, CustomStringConvertible {
        case invalid(String), tooMany
        var description: String {
            switch self {
            case .invalid(let s): return s
            case .tooMany: return "You already have \(RuleValidator.maxRules) rules. Remove one first."
            }
        }
    }

    @discardableResult
    func add(_ trigger: RuleTrigger, _ actions: [RuleAction], source: String) throws -> KikiRule {
        let rule = KikiRule(trigger: trigger, actions: actions, source: source)
        if let p = RuleValidator.problem(rule) { throw AddError.invalid(p) }
        guard rules.count < RuleValidator.maxRules else { throw AddError.tooMany }
        rules.append(rule)
        persist(); reschedule()
        return rule
    }

    func remove(_ id: String) { rules.removeAll { $0.id == id }; due[id] = nil; persist(); reschedule() }
    func removeAll() { rules = []; due = [:]; persist(); reschedule() }

    func setEnabled(_ id: String, _ on: Bool) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[i].enabled = on
        if !on { due[id] = nil }
        persist(); reschedule()
    }

    /// Rules whose description mentions all the words in `query` ("airpods", "battery", "6 pm").
    func find(_ query: String) -> [KikiRule] {
        let words = query.lowercased().split(separator: " ").map(String.init).filter { !["the", "my", "a", "an", "rule", "rules"].contains($0) }
        guard !words.isEmpty else { return [] }
        return rules.filter { r in
            let hay = (r.description + " " + r.source).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
    }

    private func persist() { ProStore.save(rules, Self.file) }

    // MARK: Events

    func handle(_ event: RuleEvent) {
        guard isActive() else { return }
        for r in rules where r.enabled && RuleMatcher.matches(r.trigger, event) { execute(r) }
    }

    /// Runs a rule's actions now (also used by the "Try it" button). `force` skips the limiter.
    func execute(_ rule: KikiRule, force: Bool = false) {
        guard isActive() || force else { return }
        let now = Date()
        if !force, !RuleLimiter.allow(lastFired: rule.lastFired, recentFires: recent[rule.id] ?? [], now: now) {
            Log.app.notice("Rule skipped by the limiter")
            return
        }
        if let i = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[i].fireCount += 1; rules[i].lastFired = now
            persist()
        }
        recent[rule.id, default: []].append(now)
        recent[rule.id] = (recent[rule.id] ?? []).filter { now.timeIntervalSince($0) < 3600 }
        lastFiredSummary = rule.description
        onFire?(rule)
        Task { @MainActor [weak self] in
            for a in rule.actions {
                do {
                    try await self?.runner?.perform(a, ruleID: rule.id)
                } catch {
                    Log.app.error("Rule action failed: \(String(describing: error), privacy: .public)")
                    self?.runner?.post(IslandNotice(id: "rule-error", symbol: "exclamationmark.triangle.fill", title: "A Kiki rule couldn't finish", subtitle: String(describing: error), tone: .warning, duration: 6, isTransient: false))
                }
            }
        }
    }

    // MARK: Time and meetings (one timer for the next thing that is due)

    func reschedule() {
        timer?.invalidate(); timer = nil
        let now = Date()
        var live: Set<String> = []
        for r in rules where r.enabled {
            live.insert(r.id)
            switch r.trigger {
            case .time(let s):
                if let existing = due[r.id], existing.at > now { continue }
                if let d = s.nextFire(after: now) { due[r.id] = (d, nil) }
            case .calendar(let m):
                guard let mt = nextMeeting() else { due[r.id] = nil; continue }
                let key = "\(r.id)|\(mt.id)|\(Int(mt.start.timeIntervalSince1970))"
                let at = mt.start.addingTimeInterval(-Double(m) * 60)
                if firedMeetings.contains(key) || at < now.addingTimeInterval(-30) { due[r.id] = nil; continue }
                due[r.id] = (max(at, now), key)
            default: due[r.id] = nil
            }
        }
        due = due.filter { live.contains($0.key) }
        guard let next = due.values.map(\.at).min() else { return }
        let t = Timer(fire: max(next, now.addingTimeInterval(0.2)), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Date()
        for (id, d) in due where d.at <= now.addingTimeInterval(1) {
            due[id] = nil
            if let key = d.meetingKey { firedMeetings.insert(key) }
            if let r = rules.first(where: { $0.id == id }), r.enabled { execute(r) }
        }
        reschedule()
    }

    var debug: [[String: Any]] {
        rules.map { ["id": $0.id, "text": $0.description, "enabled": $0.enabled, "fired": $0.fireCount] }
    }
}

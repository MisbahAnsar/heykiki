import AppKit
import Combine
import EventKit
import NudgeCore

/// HeyKiki Pro: Kiki's voice, spoken alerts, briefs, clipboard memory, quick capture, voice modes,
/// focus coaching, meeting briefs/promises. This object owns the data and the behaviour; the Island
/// and Settings only observe it. Licence checking will plug into `licenseActive` later.
@MainActor
final class ProController: ObservableObject {
    @Published private(set) var status: ProStatus = .trial(daysLeft: ProEntitlement.trialDays)
    @Published private(set) var mode: VoiceMode = .normal
    @Published private(set) var focus = FocusLog()
    @Published private(set) var clips = ClipMemory()
    @Published private(set) var promises: [Promise] = []
    @Published private(set) var memory = KikiMemory()
    let voice: KikiVoice

    /// Posts a notice in the Island.
    var post: ((IslandNotice) -> Void)?
    /// Today/tomorrow meetings and the next meeting (from the Calendar watcher).
    var meetingsProvider: (Date) -> [MeetingCandidate] = { _ in [] }
    var nextMeeting: () -> MeetingCandidate? = { nil }
    /// Starts a focus timer (deep work mode).
    var startFocus: (Int) -> Void = { _ in }
    var isOnboardingVisible: () -> Bool = { false }

    private let prefs: NudgePreferences
    private let defaults = UserDefaults.standard
    private var promiseTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var autoBriefTask: Task<Void, Never>?
    /// Developer/testing override for the entitlement (nil = real).
    var devStatusOverride: ProStatus? { didSet { refreshStatus() } }
    private(set) var licenseActive = false { didSet { refreshStatus() } }
    private(set) var lastSpoken = ""
    private(set) var lastBrief: Brief?

    private enum Key { static let trialStart = "ProTrialStart" }
    private static let focusFile = "focus-log.json", clipsFile = "clips.json", promisesFile = "promises.json", memoryFile = "memory.json"

    init(prefs: NudgePreferences, voiceEndpoint: URL) {
        self.prefs = prefs
        self.voice = KikiVoice(endpoint: voiceEndpoint)
        focus = ProStore.load(FocusLog.self, Self.focusFile) ?? FocusLog()
        clips = ProStore.load(ClipMemory.self, Self.clipsFile) ?? ClipMemory()
        promises = ProStore.load([Promise].self, Self.promisesFile) ?? []
        memory = ProStore.load(KikiMemory.self, Self.memoryFile) ?? KikiMemory()
        memory.launches += 1
        if memory.firstName == nil { memory.firstName = Self.firstName() }
        clips.prune(now: Date())
        save()
        refreshStatus()
        scheduleNextPromise()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleAutoBrief(delay: 8) }
        }
    }

    deinit { if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) } }

    // MARK: Entitlement

    private var trialStart: Date? {
        get { defaults.object(forKey: Key.trialStart) as? Date }
        set { defaults.set(newValue, forKey: Key.trialStart) }
    }

    func refreshStatus() {
        if trialStart == nil { trialStart = Date() }   // the 7-day trial starts the first time Pro is available
        let s = devStatusOverride ?? ProEntitlement.status(trialStart: trialStart, licenseActive: licenseActive)
        if s != status { status = s }
    }

    var isUnlocked: Bool { status.isUnlocked }

    /// A friendly message when `feature` is locked, nil when it may run.
    func lockedMessage(for feature: ProFeature) -> String? {
        refreshStatus()
        guard !isUnlocked else { return nil }
        return "\(feature.title) is part of HeyKiki Pro. Your 7-day trial has ended. Get Pro at heykiki.lol to bring it back."
    }

    // MARK: Speaking

    /// Kiki speaks `text`: natural voice when Pro is unlocked, otherwise the Mac voice.
    func say(_ text: String) {
        lastSpoken = text
        voice.speak(text, cloud: isUnlocked && prefs.proVoice)
    }

    func hearKiki() {
        post?(IslandNotice(id: "kiki-voice", symbol: "waveform", title: "Kiki", subtitle: "Say hi", tone: .positive, duration: 4, isTransient: false))
        say(KikiPersona.intro(name: memory.firstName))
    }

    /// First time after the welcome tour: Kiki introduces itself once.
    func introduceIfNeeded() {
        guard memory.introducedAt == nil, prefs.onboardingCompletedVersion > 0, !isOnboardingVisible(), isUnlocked, prefs.proVoice else { return }
        memory.introducedAt = Date(); save()
        post?(IslandNotice(id: "kiki-intro", symbol: "hand.wave.fill", title: "Hi, I'm Kiki", subtitle: "I live in your notch", tone: .positive, duration: 8, isTransient: false))
        say(KikiPersona.intro(name: memory.firstName))
    }

    // MARK: Spoken alerts and meeting briefs

    /// Called for every notice the Island is about to show.
    func noticePosted(_ n: IslandNotice) {
        guard isUnlocked, prefs.proVoice, prefs.proSpokenAlerts else { return }
        let cat = SpokenAlert.category(of: n)
        guard SpokenAlert.shouldSpeak(cat, mode: mode, enabled: true) else { return }
        var phrase: String?
        if cat == .meeting, !n.id.hasSuffix(".start"), prefs.proMeetingBriefs, let m = nextMeeting() ?? Self.devMeeting {
            phrase = MeetingBrief.compose(m, now: Date(), openPromises: PromiseBook.open(promises).prefix(2).map(\.text))
        } else {
            phrase = SpokenAlert.phrase(for: n)
        }
        if let phrase { say(phrase) }
    }
    static var devMeeting: MeetingCandidate?

    // MARK: Focus coaching

    func focusFinished(_ t: FocusTimerState) {
        guard t.kind == .focus else { return }
        focus.record(FocusEntry(end: Date(), minutes: t.total / 60))
        save()
        guard isUnlocked, prefs.proCoaching else { return }
        let s = focus.streak()
        if s >= 2 || focus.sessions(on: Date()).count == 1 { post?(streakNotice(s)) }
    }

    func streakNotice(_ s: Int) -> IslandNotice {
        IslandNotice(id: "streak", symbol: "flame.fill", title: s > 0 ? "\(s)-day focus streak" : "Focus session logged",
                     subtitle: focus.coaching(), tone: .positive, duration: 6, isTransient: true)
    }

    // MARK: Briefs

    func briefInput(now: Date = Date()) -> BriefInput {
        BriefInput(now: now, name: memory.firstName, meetings: meetingsProvider(now),
                   focusMinutesToday: focus.minutes(on: now), focusSessionsToday: focus.sessions(on: now).count,
                   streak: focus.streak(now: now), openPromises: PromiseBook.open(promises).prefix(3).map(\.text),
                   clipsToday: clips.today(now: now), calendarKnown: CalendarWatcher.status == .active)
    }

    func brief(_ kind: BriefKind) -> Brief {
        let input = briefInput()
        let b = kind == .morning ? BriefComposer.morning(input) : BriefComposer.recap(input)
        lastBrief = b
        return b
    }

    /// Composes, shows and speaks a brief. `markDone` records it so the auto brief doesn't repeat today.
    func deliver(_ kind: BriefKind, markDone: Bool) {
        let b = brief(kind)
        let key = KikiMemory.dayKey(Date())
        if markDone { if kind == .morning { memory.lastMorningBrief = key } else { memory.lastRecap = key }; save() }
        post?(IslandNotice(id: "brief", symbol: kind == .morning ? "sunrise.fill" : "moon.stars.fill", title: b.title,
                           subtitle: b.bullets.first ?? "", tone: .positive, duration: 9, isTransient: false))
        say(b.spoken)
    }

    /// At launch and after waking: once a day, a morning brief (5am–noon) or recap (6pm onwards).
    func scheduleAutoBrief(delay: TimeInterval = 7) {
        autoBriefTask?.cancel()
        guard prefs.proBriefs else { return }
        autoBriefTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled, self.isUnlocked, self.mode != .deepWork, !self.isOnboardingVisible(),
                  let kind = BriefComposer.autoKind(now: Date(), memory: self.memory) else { return }
            self.deliver(kind, markDone: true)
        }
    }

    // MARK: Modes

    func setMode(_ m: VoiceMode) {
        mode = m
        post?(IslandNotice(id: "mode", symbol: m.symbol, title: m == .normal ? "Back to normal" : "\(m.title) mode", subtitle: m.confirmation,
                           tone: .positive, duration: 5, isTransient: false))
        if let mins = m.focusMinutes { startFocus(mins) }
        if m == .windDown {
            let b = brief(.recap)
            say(b.spoken)   // the recap is the last thing Kiki says before going quiet
        } else {
            say(m.confirmation)
        }
    }

    // MARK: Clipboard memory

    func noteCopied(_ text: String) {
        guard isUnlocked, prefs.proClipboardMemory else { return }
        if clips.add(text) { ProStore.save(clips, Self.clipsFile) }
    }

    func forgetClips() { clips.forget(); ProStore.wipe(Self.clipsFile) }

    // MARK: Promises

    func addPromise(_ text: String, due: Date?) {
        promises.append(Promise(text: text, due: due))
        save(); scheduleNextPromise()
    }

    func completePromise(_ id: String) {
        if let i = promises.firstIndex(where: { $0.id == id }) { promises[i].done = true }
        save(); scheduleNextPromise()
    }

    private func scheduleNextPromise() {
        promiseTimer?.invalidate(); promiseTimer = nil
        guard let next = PromiseBook.nextDue(promises, after: Date()), let due = next.due else { return }
        let t = Timer(fire: due, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.promiseDue(next.id) }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        promiseTimer = t
    }

    private func promiseDue(_ id: String) {
        defer { scheduleNextPromise() }
        guard let p = promises.first(where: { $0.id == id }), !p.done, isUnlocked else { return }
        post?(IslandNotice(id: "promise.\(id)", symbol: "hand.raised.fill", title: "You promised", subtitle: p.text, tone: .warning, duration: 10, isTransient: false))
        if prefs.proVoice, mode != .windDown { say("Reminder. You promised: \(p.text).") }
    }

    // MARK: Capture (Reminders / Notes)

    enum CaptureError: Error, CustomStringConvertible {
        case denied(String), failed(String)
        var description: String {
            switch self { case .denied(let s), .failed(let s): return s }
        }
    }

    func perform(_ c: QuickCapture) async throws -> String {
        switch c.kind {
        case .promise:
            addPromise(c.title, due: c.due)
            return "Saved to Kiki's promise list"
        case .reminder:
            let store = EKEventStore()
            let granted = (try? await store.requestFullAccessToReminders()) ?? false
            guard granted else { throw CaptureError.denied("Reminders access is off. Allow HeyKiki in System Settings › Privacy & Security › Reminders, then try again.") }
            guard let list = store.defaultCalendarForNewReminders() else { throw CaptureError.failed("No default Reminders list found.") }
            let r = EKReminder(eventStore: store)
            r.title = c.title
            r.calendar = list
            if let due = c.due {
                r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                r.addAlarm(EKAlarm(absoluteDate: due))
            }
            try store.save(r, commit: true)
            return "Added to Reminders" + (c.dueText.map { " for \($0)" } ?? "")
        case .note:
            let title = c.title.count > 60 ? String(c.title.prefix(57)) + "…" : c.title
            let src = """
            tell application "Notes"
                make new note with properties {name:"\(Self.esc(title))", body:"<div>\(Self.esc(Self.html(c.title)))</div>"}
            end tell
            """
            return try await withCheckedThrowingContinuation { cont in
                AppleScriptRunner.shared.run(src, target: "com.apple.Notes", allowPrompt: true) { r in
                    switch r {
                    case .success: cont.resume(returning: "Saved to Notes")
                    case .failure(let f) where f.isPermissionDenied || f.needsConsent:
                        cont.resume(throwing: CaptureError.denied("Notes automation is off. Allow HeyKiki to control Notes in System Settings › Privacy & Security › Automation, then try again."))
                    case .failure(let f): cont.resume(throwing: CaptureError.failed(f.message))
                    }
                }
            }
        }
    }

    private static func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    private static func html(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }

    // MARK: Housekeeping

    func eraseMemory() {
        clips.forget(); ProStore.wipe(Self.clipsFile)
        focus = FocusLog(); promises = []
        var m = KikiMemory(); m.introducedAt = memory.introducedAt; m.firstName = memory.firstName; memory = m
        save()
        scheduleNextPromise()
    }

    private func save() {
        ProStore.save(focus, Self.focusFile)
        ProStore.save(promises, Self.promisesFile)
        ProStore.save(memory, Self.memoryFile)
    }

    private static func firstName() -> String? {
        let n = NSFullUserName().split(separator: " ").first.map(String.init)
        return (n?.isEmpty == false) ? n : nil
    }

    var debug: [String: Any] {
        ["status": status.label, "unlocked": isUnlocked, "mode": mode.rawValue, "voiceEngine": voice.lastEngine.rawValue, "voiceStatus": voice.lastStatus,
         "voiceBytes": voice.lastBytes, "voiceSeconds": voice.lastDuration, "spokenCount": voice.spokenCount, "lastSpoken": lastSpoken,
         "clips": clips.entries.count, "promises": PromiseBook.open(promises).map(\.text), "streak": focus.streak(), "focusToday": focus.minutes(on: Date()),
         "name": memory.firstName ?? "", "introduced": memory.introducedAt != nil, "lastBrief": lastBrief?.spoken ?? ""]
    }
}

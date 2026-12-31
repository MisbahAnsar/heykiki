import AppKit
import Combine
import EventKit
import NudgeCore

/// HeyKiki Pro: Kiki's voice, spoken alerts, briefs, clipboard memory, quick capture, voice modes,
/// focus coaching, meeting briefs/promises. This object owns the data and the behaviour; the Island
/// and Settings only observe it. The licence manager sets `licenseActive`.
@MainActor
final class ProController: ObservableObject {
    @Published private(set) var status: ProStatus = .locked
    @Published private(set) var mode: VoiceMode = .normal
    @Published private(set) var focus = FocusLog()
    @Published private(set) var clips = ClipMemory()
    @Published private(set) var promises: [Promise] = []
    @Published private(set) var reminders: [ScheduledReminder] = []
    private var reminderTimer: Timer?
    @Published private(set) var memory = KikiMemory()
    /// People and projects the user told Kiki about (pro/people.json). Kept on this Mac only.
    @Published private(set) var people = ProStore.load(PeopleMemory.self, ProController.peopleFile) ?? PeopleMemory()
    static let peopleFile = "people.json"
    let voice: KikiVoice
    /// The activated licence (for trial limits). Set by the app.
    var licenseRecord: () -> LicenseRecord? = { nil }
    @Published private(set) var trialLedger = TrialLedger()
    @Published private(set) var freeVoice = FreeVoiceLedger()
    private var warnedVoiceLimit = false

    /// Posts a notice in the Island.
    var post: ((IslandNotice) -> Void)?
    /// Today/tomorrow meetings and the next meeting (from the Calendar watcher).
    var meetingsProvider: (Date) -> [MeetingCandidate] = { _ in [] }
    var nextMeeting: () -> MeetingCandidate? = { nil }
    /// Starts a focus timer (deep work mode).
    var startFocus: (Int) -> Void = { _ in }
    var stopFocus: () -> Void = {}
    var isOnboardingVisible: () -> Bool = { false }

    private let prefs: NudgePreferences
    private var promiseTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var autoBriefTask: Task<Void, Never>?
    /// Developer/testing override for the entitlement (nil = real).
    var devStatusOverride: ProStatus? { didSet { refreshStatus() } }
    /// Set by the licence manager (an activated Pro key).
    var licenseActive = false { didSet { refreshStatus() } }
    private(set) var lastSpoken = ""
    private(set) var lastBrief: Brief?

    private static let remindersFile = "reminders.json", freeVoiceFile = "free-voice.json", ledgerFile = "trial-ledger.json", focusFile = "focus-log.json", clipsFile = "clips.json", promisesFile = "promises.json", memoryFile = "memory.json"

    init(prefs: NudgePreferences, voiceEndpoint: URL) {
        self.prefs = prefs
        self.voice = KikiVoice(endpoint: voiceEndpoint)
        focus = ProStore.load(FocusLog.self, Self.focusFile) ?? FocusLog()
        clips = ProStore.load(ClipMemory.self, Self.clipsFile) ?? ClipMemory()
        promises = ProStore.load([Promise].self, Self.promisesFile) ?? []
        reminders = ProStore.load([ScheduledReminder].self, Self.remindersFile) ?? []
        memory = ProStore.load(KikiMemory.self, Self.memoryFile) ?? KikiMemory()
        trialLedger = ProStore.load(TrialLedger.self, Self.ledgerFile) ?? TrialLedger()
        freeVoice = ProStore.load(FreeVoiceLedger.self, Self.freeVoiceFile) ?? FreeVoiceLedger()
        voice.onFailure = { [weak self] why in self?.voiceFailed(why) }
        voice.onLimit = { [weak self] message in self?.voiceLimitReached(message) }
        voice.onCloudCharacters = { [weak self] n in self?.cloudCharactersUsed(n) }
        memory.launches += 1
        if memory.firstName == nil { memory.firstName = Self.firstName() }
        clips.prune(now: Date())
        save()
        refreshStatus()
        scheduleNextPromise()
        scheduleNextReminder(catchUp: true)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleAutoBrief(delay: 8) }
        }
    }

    deinit { if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) } }

    // MARK: Entitlement

    func refreshStatus() {
        let plan = licenseRecord()?.tier ?? (licenseActive ? .pro : .none)
        let s = devStatusOverride ?? ProEntitlement.status(licenseActive: licenseActive, plan: plan)
        if s != status { status = s }
    }

    var isUnlocked: Bool { status.isUnlocked }
    var hasPlan: Bool { status.hasPlan }
    var isBasic: Bool { status == .basic }
    var planTier: PlanTier { status.tier }

    func allows(_ gate: PlanGate) -> Bool { PlanGate.allows(gate, tier: planTier) }

    /// A friendly message when `feature` is locked, nil when it may run.
    func lockedMessage(for feature: ProFeature, named name: String? = nil) -> String? {
        refreshStatus()
        guard !isUnlocked else { return nil }
        return ProLock.message(name ?? feature.title, basic: status == .basic)
    }

    // MARK: Speaking

    /// Kiki speaks `text` in her own voice and no other. Limits: free app 5,000 characters a month; a trial key 10,000
    /// for the trial; a paid key has no cap on this Mac (the server enforces its limits). Over a limit (or with her voice switched off) she stays quiet; the text is still shown.
    /// Her voice is Pro. `sample` is the "Hear Kiki" button, where hearing it is how you decide.
    func say(_ text: String, sample: Bool = false) {
        lastSpoken = text
        guard prefs.proVoice, sample || allows(.voiceOut) else { return }
        let t = trialInfo()
        let allowed = VoiceAllowance.canSpeak(licensed: isUnlocked, inTrial: t?.inTrial ?? false, trialUsed: t?.used ?? 0,
                                              freeUsedThisMonth: freeVoice.usedThisMonth(), unlimited: licenseIsUnlimited)
        guard allowed else { announceVoiceLimit(licensed: isUnlocked); return }
        voice.speak(text)
    }

    /// Fetch this line now so it can play as soon as the answer is on screen.
    func prepareVoice(_ text: String) {
        guard prefs.proVoice, allows(.voiceOut) else { return }
        let t = trialInfo()
        let allowed = VoiceAllowance.canSpeak(licensed: isUnlocked, inTrial: t?.inTrial ?? false, trialUsed: t?.used ?? 0,
                                              freeUsedThisMonth: freeVoice.usedThisMonth(), unlimited: licenseIsUnlimited)
        guard allowed else { return }
        voice.prepare(text)
    }

    /// Keep the day-to-day replies in the voice cache so they can start with the answer.
    func keepCannedVoiceReady() {
        guard prefs.proVoice, allows(.voiceOut) else { return }
        let t = trialInfo()
        let allowed = VoiceAllowance.canSpeak(licensed: isUnlocked, inTrial: t?.inTrial ?? false, trialUsed: t?.used ?? 0,
                                              freeUsedThisMonth: freeVoice.usedThisMonth(), unlimited: licenseIsUnlimited)
        guard allowed else { return }
        voice.keepReady(BuiltInTalk.spokenLines + KikiBoundaries.spokenLines)
    }

    /// Queue another sentence of the same reply. Does not cut off the line that is already playing.
    func sayNext(_ text: String) {
        guard prefs.proVoice, allows(.voiceOut) else { return }
        let t = trialInfo()
        let allowed = VoiceAllowance.canSpeak(licensed: isUnlocked, inTrial: t?.inTrial ?? false, trialUsed: t?.used ?? 0,
                                              freeUsedThisMonth: freeVoice.usedThisMonth(), unlimited: licenseIsUnlimited)
        guard allowed else { return }
        lastSpoken = lastSpoken.isEmpty ? text : lastSpoken + " " + text
        voice.enqueue(text)
    }

    private func announceVoiceLimit(licensed: Bool) {
        guard !warnedVoiceLimit else { return }
        warnedVoiceLimit = true
        post?(IslandNotice(id: "voice-limit", symbol: "waveform.slash",
                           title: licensed ? "Trial voice limit reached" : "Kiki's voice allowance is used up",
                           subtitle: licensed ? "She'll be back after your free trial." : "It resets next month. Pro has a much bigger allowance.",
                           tone: .warning, duration: 7, isTransient: false))
    }

    private var lastVoiceLimitNotice = Date.distantPast
    private func voiceLimitReached(_ message: String) {
        guard Date().timeIntervalSince(lastVoiceLimitNotice) > 1_800 else { return }
        lastVoiceLimitNotice = Date()
        post?(IslandNotice(id: "voice-limit-server", symbol: "waveform", title: "Voice limit reached",
                           subtitle: message, tone: .neutral, duration: 7, isTransient: false))
    }

    private var lastVoiceOfflineNotice = Date.distantPast
    private func voiceFailed(_ why: String) {
        guard Date().timeIntervalSince(lastVoiceOfflineNotice) > 300 else { return }
        lastVoiceOfflineNotice = Date()
        post?(IslandNotice(id: "voice-offline", symbol: "wifi.slash", title: "Kiki's voice is offline",
                           subtitle: "I can't reach my voice. Check your connection.", tone: .warning, duration: 6, isTransient: false))
    }

    /// This Mac's activated key is the owner test licence: voice and AI have no cap.
    var licenseIsUnlimited: Bool {
        guard let r = licenseRecord() else { return false }
        return OwnerLicense.matches(r)
    }

    /// Trial state for the activated key: whether Dodo's 7-day trial is probably still running, how much natural voice is used.
    func trialInfo(now: Date = Date()) -> (inTrial: Bool, used: Int, endsAt: Date)? {
        guard isUnlocked, let r = licenseRecord() else { return nil }
        if OwnerLicense.matches(r) { return nil }
        let e = trialLedger.entries[r.keyID] ?? TrialLedger.Entry(firstSeen: r.activatedAt, used: 0)
        let start = min(e.firstSeen, r.activatedAt)
        return (TrialPolicy.isTrial(firstSeen: start, now: now), e.used, TrialPolicy.endsAt(firstSeen: start))
    }

    /// Counts natural-voice characters: against the key's trial when licensed, against the month's free allowance otherwise.
    private func cloudCharactersUsed(_ n: Int) {
        if isUnlocked, let r = licenseRecord() {
            trialLedger.record(keyID: r.keyID, characters: n, activatedAt: r.activatedAt)
            ProStore.save(trialLedger, Self.ledgerFile)
        } else {
            freeVoice.record(n)
            ProStore.save(freeVoice, Self.freeVoiceFile)
        }
    }

    /// Developer test hook: set this month's free-app usage.
    func devSetFreeUsed(_ n: Int) { freeVoice = FreeVoiceLedger(); freeVoice.record(n); warnedVoiceLimit = false; ProStore.save(freeVoice, Self.freeVoiceFile) }

    /// Developer test hook: pretend the trial started `daysAgo` days ago and `used` characters are spent.
    func devSetTrial(used: Int, daysAgo: Double) {
        guard let r = licenseRecord() else { return }
        trialLedger.set(keyID: r.keyID, firstSeen: Date().addingTimeInterval(-daysAgo * 86_400), used: used)
        warnedVoiceLimit = false
        ProStore.save(trialLedger, Self.ledgerFile)
    }

    func hearKiki() {
        post?(IslandNotice(id: "kiki-voice", symbol: "waveform", title: "Kiki", subtitle: "Say hi", tone: .positive, duration: 4, isTransient: false))
        say(KikiPersona.intro(name: userName), sample: true)
    }

    /// First time after the welcome tour: Kiki introduces itself once.
    func introduceIfNeeded() {
        // "I live in your notch" only once there is a notch to point at.
        guard hasPlan, memory.introducedAt == nil, prefs.onboardingCompletedVersion > 0, !isOnboardingVisible(), prefs.proVoice else { return }
        memory.introducedAt = Date(); save()
        post?(IslandNotice(id: "kiki-intro", symbol: "hand.wave.fill", title: "Hi, I'm Kiki", subtitle: "I live in your notch", tone: .positive, duration: 8, isTransient: false))
        say(KikiPersona.intro(name: userName))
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
        let openReminders = reminders.filter { !$0.fired && $0.due > now.addingTimeInterval(-ScheduledReminder.lateLimit) }
            .sorted { $0.due < $1.due }
            .prefix(3)
            .map(\.title)
        return BriefInput(now: now, name: userName, meetings: meetingsProvider(now),
                   focusMinutesToday: focus.minutes(on: now), focusSessionsToday: focus.sessions(on: now).count,
                   streak: focus.streak(now: now), openPromises: PromiseBook.open(promises).prefix(3).map(\.text),
                   clipsToday: clips.today(now: now), calendarKnown: CalendarWatcher.status == .active,
                   reminders: Array(openReminders), remindersKnown: true)
    }

    func brief(_ kind: BriefKind) async -> Brief {
        var input = briefInput()
        if kind == .morning {
            input.weather = await DailyInfoService.shared.answer(.weather(city: nil, tomorrow: false))
        }
        let b = kind == .morning ? BriefComposer.morning(input) : BriefComposer.recap(input)
        lastBrief = b
        return b
    }

    /// Composes, shows and speaks a brief. `markDone` records it so the auto brief doesn't repeat today.
    func deliver(_ kind: BriefKind, markDone: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let b = await self.brief(kind)
            let key = KikiMemory.dayKey(Date())
            if markDone { if kind == .morning { self.memory.lastMorningBrief = key } else { self.memory.lastRecap = key }; self.save() }
            self.post?(IslandNotice(id: "brief", symbol: kind == .morning ? "sunrise.fill" : "moon.stars.fill", title: b.title,
                               subtitle: b.bullets.first ?? "", tone: .positive, duration: 9, isTransient: false))
            self.say(b.spoken)
        }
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
            Task { @MainActor [weak self] in
                guard let self else { return }
                let b = await self.brief(.recap)
                self.say(b.spoken)   // the recap is the last thing Kiki says before going quiet
            }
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

    // MARK: People and projects

    @discardableResult
    func remember(_ statement: MemoryStatement) -> MemoryEntry {
        let e = people.add(statement)
        ProStore.save(people, Self.peopleFile)
        return e
    }

    func forgetPerson(id: String) {
        people.remove(id: id)
        if people.entries.isEmpty { ProStore.wipe(Self.peopleFile) } else { ProStore.save(people, Self.peopleFile) }
    }

    func forgetPeople() { people.clear(); ProStore.wipe(Self.peopleFile) }

    // MARK: Promises

    func addPromise(_ text: String, due: Date?) {
        promises.append(Promise(text: text, due: due))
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

    // MARK: Reminders (shown in the notch when due)

    func addReminder(_ title: String, due: Date) {
        reminders.append(ScheduledReminder(title: title, due: due))
        if reminders.count > 100 { reminders.removeFirst(reminders.count - 100) }
        ProStore.save(reminders, Self.remindersFile)
        scheduleNextReminder(catchUp: false)
    }

    /// One timer for the next reminder. `catchUp`: at launch, reminders that came due while the app was closed
    /// (up to 30 minutes ago) still fire; older ones are dropped quietly.
    private func scheduleNextReminder(catchUp: Bool) {
        reminderTimer?.invalidate(); reminderTimer = nil
        let now = Date()
        for i in reminders.indices where !reminders[i].fired && now.timeIntervalSince(reminders[i].due) > ScheduledReminder.lateLimit { reminders[i].fired = true }
        guard let next = ScheduledReminder.next(reminders) else { ProStore.save(reminders, Self.remindersFile); return }
        let fireAt = max(next.due, catchUp ? now.addingTimeInterval(4) : now.addingTimeInterval(0.2))
        let t = Timer(fire: fireAt, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.reminderDue(next.id) } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        reminderTimer = t
    }

    private func reminderDue(_ id: String) {
        defer { scheduleNextReminder(catchUp: false) }
        guard let i = reminders.firstIndex(where: { $0.id == id }), !reminders[i].fired else { return }
        reminders[i].fired = true
        ProStore.save(reminders, Self.remindersFile)
        let r = reminders[i]
        post?(IslandNotice(id: "reminder.\(id)", symbol: "bell.fill", title: "Reminder", subtitle: r.title, tone: .warning, duration: 20, isTransient: false))
        if mode != .windDown { say(r.spoken) }
        NSSound(named: "Glass")?.play()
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
            // Kiki's own reminder (shown in the notch and spoken when due) works without any macOS permission;
            // the Apple Reminders copy is added too when Reminders access is allowed.
            var note = ""
            do {
                let store = EKEventStore()
                let granted = (try? await store.requestFullAccessToReminders()) ?? false
                guard granted else { throw CaptureError.denied("Apple Reminders access is off") }
                guard let list = store.defaultCalendarForNewReminders() else { throw CaptureError.failed("No default Reminders list found.") }
                let r = EKReminder(eventStore: store)
                r.title = c.title
                r.calendar = list
                if let due = c.due {
                    r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
                    r.addAlarm(EKAlarm(absoluteDate: due))
                }
                try store.save(r, commit: true)
            } catch CaptureError.denied {
                note = " (Apple Reminders access is off, so it lives in Kiki only)"
            }
            if let due = c.due { addReminder(c.title, due: due) }
            SavedNotes.add(kind: .reminder, text: c.title, due: c.due)
            return (c.due == nil ? "Reminder added" : "Reminder set for \(c.dueText ?? "later")") + note
        case .note:
            let title = c.title.count > 60 ? String(c.title.prefix(57)) + "…" : c.title
            let src = """
            tell application "Notes"
                make new note with properties {name:"\(Self.esc(title))", body:"<div>\(Self.esc(Self.html(c.title)))</div>"}
            end tell
            """
            SavedNotes.add(kind: .note, text: c.title)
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

    /// Clears what the privacy page says it does: clips, focus log, promises, reminders, saved notes, chat history and
    /// your first name (left empty, so it isn't read from macOS again). Only the fact that Kiki introduced herself stays.
    func eraseMemory() {
        clips.forget(); ProStore.wipe(Self.clipsFile)
        focus = FocusLog(); promises = []; reminders = []; ProStore.wipe(Self.remindersFile)
        var m = KikiMemory(); m.introducedAt = memory.introducedAt; m.firstName = ""; memory = m
        SavedNotes.clear()
        forgetPeople()
        save()
        scheduleNextPromise()
        onEraseMemory?()
    }

    /// Erasing also clears what other parts of the app keep (Kiki's chat history).
    var onEraseMemory: (() -> Void)?

    /// The name Kiki uses; empty after "Erase Kiki's memory".
    var userName: String? { memory.firstName.flatMap { $0.isEmpty ? nil : $0 } }

    private func save() {
        ProStore.save(focus, Self.focusFile)
        ProStore.save(promises, Self.promisesFile)
        ProStore.save(memory, Self.memoryFile)
    }

    private static func firstName() -> String? {
        let n = NSFullUserName().split(separator: " ").first.map(String.init)
        return (n?.isEmpty == false) ? n : nil
    }

    func deleteReminder(id: String) {
        reminders.removeAll { $0.id == id }
        ProStore.save(reminders, Self.remindersFile)
    }

    func savedItems() -> [SavedItem] {
        SavedNotes.combined(reminders: reminders, promises: promises)
    }

    var debug: [String: Any] {
        ["status": status.label, "unlocked": isUnlocked, "mode": mode.rawValue, "voiceEngine": voice.lastEngine.rawValue, "voiceStatus": voice.lastStatus, "freeVoiceUsed": freeVoice.usedThisMonth(),
         "voiceBytes": voice.lastBytes, "voiceSeconds": voice.lastDuration, "spokenCount": voice.spokenCount, "lastSpoken": lastSpoken,
         "voiceSpeaking": voice.isSpeaking,
         "voiceMs": ["sent": voice.lastSentMs, "firstByte": voice.lastFirstByteMs, "play": voice.lastPlayMs, "lastByte": voice.lastByteMs, "finished": voice.lastFinishedMs],
         "clips": clips.entries.count, "promises": PromiseBook.open(promises).map(\.text), "reminders": reminders.filter { !$0.fired }.map { $0.title }, "streak": focus.streak(), "focusToday": focus.minutes(on: Date()),
         "inTrial": trialInfo()?.inTrial ?? false, "voiceUsed": trialInfo()?.used ?? 0, "name": userName ?? "", "introduced": memory.introducedAt != nil, "lastBrief": lastBrief?.spoken ?? ""]
    }
}

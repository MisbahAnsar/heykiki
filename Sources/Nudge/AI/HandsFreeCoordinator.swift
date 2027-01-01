import AppKit
import AVFoundation
import Combine
import CoreAudio
import Speech
import NudgeCore

/// What Settings shows about hands-free, live. Published by the coordinator; read by `HandsFreeSettingsSection`.
@MainActor
final class HandsFreeStatus: ObservableObject {
    static let shared = HandsFreeStatus()
    /// The microphone is open and waiting for "Hey Kiki" (or capturing a command).
    @Published fileprivate(set) var listening = false
    /// Why it isn't listening (nil while it is).
    @Published fileprivate(set) var pause: HandsFreePolicy.Pause? = .off
    /// The last time the microphone couldn't be opened, in plain words (cleared once it opens).
    @Published fileprivate(set) var problem: String?
    @Published fileprivate(set) var voice: VoiceState = .idle
    /// Bumped whenever permissions may have changed, so the section re-reads them.
    @Published fileprivate(set) var permissionsVersion = 0

    var micStatus: AVAuthorizationStatus { VoiceCapture.micStatus }
    var speechStatus: SFSpeechRecognizerAuthorizationStatus { VoiceCapture.speechStatus }
    var onDeviceAvailable: Bool { VoiceCapture.recognizer() != nil }

    /// The Settings "Allow" button (and turning the toggle on): asks macOS for microphone and speech recognition.
    func requestPermissions() {
        Task { @MainActor in
            _ = await VoiceCapture.requestPermissions()
            self.permissionsVersion += 1
            HandsFreeCoordinator.shared?.evaluate()
        }
    }

    func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
}

/// Owns hands-free "Hey Kiki": opens and closes the wake listener in response to events (never a polling timer),
/// asks for permission only when the user turns the toggle on, and tells the closed notch what Kiki's voice is doing.
///
/// Listens while: the toggle is on, access is granted, the screen is unlocked and awake, no other microphone or
/// approval is waiting on you, and no video meeting from the calendar is in progress. It stays open while Kiki works
/// or talks, so "Hey Kiki" interrupts her (except while her own line has the wake phrase in it).
/// After a spoken reply, listens for 3 seconds without “Hey Kiki” so a follow-up can be said in the same turn.
/// The shortcut and the mic button use the same open microphone, so their first words aren't lost while one opens.
/// Restarts after errors (backing off), sleep/wake, microphone changes and unlock.
@MainActor
final class HandsFreeCoordinator {
    private(set) static var shared: HandsFreeCoordinator?

    /// Creates the coordinator for the app and starts it. Call once, from `setUpWakeWord()`.
    @discardableResult
    static func install(app: AppDelegate) -> HandsFreeCoordinator {
        if let c = shared { return c }
        let c = HandsFreeCoordinator(app: app)
        shared = c
        c.start()
        return c
    }

    let listener = WakeListener()
    /// Says when music on the speakers has to be cancelled out of the microphone.
    private let echo = EchoMonitor()
    private let status = HandsFreeStatus.shared
    private weak var app: AppDelegate?
    private var cancellables = Set<AnyCancellable>()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private var screenLocked = false
    private var asleep = false
    private var cooldownUntil = Date.distantPast
    /// After a spoken reply, listen once more without the wake phrase.
    private var followUpPending = false
    private var followUpTimeout = HandsFreePolicy.followUpWindow
    /// What is said from this moment on answers her last line.
    private var followUpFrom = Date.distantPast
    private var bargeIn = BargeIn()
    private var failures = 0
    private var errorUntil = Date.distantPast
    /// One-shot timers: end of the speaking cooldown, a retry, the end of the error flash, the next meeting change.
    private var cooldownTimer: Timer?
    private var followUpTimer: Timer?
    private var retryTimer: Timer?
    private var errorTimer: Timer?
    private var meetingTimer: Timer?
    private var soundTimer: Timer?
    /// Developer mode only: hold the notch in one voice state for screenshots.
    private(set) var devVoice: VoiceState?

    private init(app: AppDelegate) { self.app = app }

    private func start() {
        guard let app else { return }
        let ai = app.ai!
        listener.onWake = { [weak self, weak ai] in
            ai?.handsFreeBegan()
            // Only "Hey Kiki" gets the beep. A follow-up, the shortcut, and the mic button already started the listen.
            if self?.listener.captureStart == .wakePhrase { self?.playWakeBeep() }
        }
        listener.onPartial = { [weak ai] t in ai?.handsFreeHeard(t) }
        listener.onLevel = { [weak ai] l in ai?.handsFreeLevel(l) }
        listener.onBargeInLevel = { [weak self] l in self?.handleBargeInLevel(l) }
        listener.onCommand = { [weak self, weak ai] t in ai?.handsFreeFinished(t); self?.evaluateSoon() }
        listener.onOpened = { [weak self] in self?.opened() }
        listener.onInterrupted = { [weak self] why in
            Log.app.error("Hands-free: the microphone stopped (\(why, privacy: .public))")
            self?.failedToStart("The microphone couldn't be opened (another app may be using it).")
        }
        listener.onTrouble = { [weak self, weak ai] why in ai?.handsFreeFailed(why); self?.evaluateSoon() }
        ai.stopHandsFree = { [weak self] in self?.listener.stop(); self?.evaluateSoon() }
        ai.cancelHandsFree = { [weak self] in self?.listener.cancelCapture(); self?.evaluateSoon() }
        ai.finishHandsFree = { [weak self] in self?.listener.finishNow() }
        ai.listenNow = { [weak self] holding in self?.listenNow(holding: holding) ?? false }
        ai.stopHolding = { [weak self] in self?.listener.stopHolding() }
        ai.onGaveUp = { [weak app] in app?.island.model.collapse() }
        app.closedNotch.outputLevel = { [weak app] in app?.pro.voice.outputLevel() }

        // Turning the toggle on is the only moment hands-free asks for access (not at launch: dropFirst).
        app.prefs.$handsFree.removeDuplicates().dropFirst()
            .sink { [weak self] on in
                guard let self else { return }
                self.failures = 0
                if on, VoiceCapture.micStatus == .notDetermined || VoiceCapture.speechStatus == .notDetermined {
                    self.status.requestPermissions()
                }
                self.evaluateSoon()
            }
            .store(in: &cancellables)
        app.prefs.$calendarEnabled.removeDuplicates().dropFirst().sink { [weak self] _ in self?.evaluateSoon() }.store(in: &cancellables)
        // Stage changes only (not the 15 Hz level updates).
        ai.$snapshot.map { [$0.stage.rawValue, $0.typing ? "t" : ""] }.removeDuplicates()
            .sink { [weak self] _ in self?.evaluateSoon() }.store(in: &cancellables)
        app.pro.voice.$isSpeaking.removeDuplicates().dropFirst()
            .sink { [weak self] speaking in
                guard let self else { return }
                self.bargeIn.reset()
                if !speaking { self.beginCooldown(after: HandsFreePolicy.followUpDelay(lineHasWakePhrase: self.lineHasWakePhrase)) }
                self.evaluateSoon()
            }
            .store(in: &cancellables)

        let ws = NSWorkspace.shared.notificationCenter
        watch(ws, NSWorkspace.willSleepNotification) { $0.asleep = true }
        watch(ws, NSWorkspace.screensDidSleepNotification) { $0.asleep = true }
        watch(ws, NSWorkspace.didWakeNotification) { $0.woke() }
        watch(ws, NSWorkspace.screensDidWakeNotification) { $0.woke() }
        watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.screenLocked = true }
        watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.screenLocked = false; $0.failures = 0 }
        let dist = DistributedNotificationCenter.default()
        watch(dist, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        watch(dist, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false; $0.failures = 0 }
        // Permissions granted in System Settings take effect when you come back to HeyKiki.
        watch(.default, NSApplication.didBecomeActiveNotification) { $0.status.permissionsVersion += 1 }
        watchDefaultInput()
        echo.onChange = { [weak self] in self?.evaluate() }
        echo.start()
        evaluate()
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (HandsFreeCoordinator) -> Void) {
        let o = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                self.evaluate()
            }
        }
        observers.append((center, o))
    }

    /// AirPods connecting (or any new default microphone): a failed start gets a fresh try straight away.
    private func watchDefaultInput() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.failures = 0
                    self.retryTimer?.invalidate(); self.retryTimer = nil
                    self.evaluate()
                }
            }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) == noErr {
            deviceListener = block
        }
    }

    private func woke() {
        asleep = false
        failures = 0
        // Give the audio hardware a moment after waking before opening the microphone again.
        retryTimer?.invalidate()
        retryTimer = oneShot(after: 1.0) { $0.retryTimer = nil; $0.evaluate() }
    }

    /// She has stopped speaking (or is about to start): no wake phrase for a moment, and no follow-up before `followUp`.
    private func beginCooldown(after followUp: TimeInterval) {
        cooldownUntil = Date().addingTimeInterval(HandsFreePolicy.speakingCooldown)
        followUpFrom = Date().addingTimeInterval(followUp)
        cooldownTimer?.invalidate()
        cooldownTimer = oneShot(after: HandsFreePolicy.speakingCooldown + 0.02) {
            $0.cooldownTimer = nil
            $0.evaluate()
            $0.startFollowUpIfNeeded()
        }
        followUpTimer?.invalidate()
        followUpTimer = oneShot(after: followUp + 0.02) { $0.followUpTimer = nil; $0.startFollowUpIfNeeded() }
    }

    private var lineHasWakePhrase: Bool { app.map { WakeWord.match($0.pro.lastSpoken) != nil } ?? false }

    /// A short beep so you can hear that "Hey Kiki" was heard and she is listening.
    private var wakeBeep: NSSound?
    private func playWakeBeep() {
        if wakeBeep == nil {
            if let url = Bundle.main.url(forResource: "wake-listen", withExtension: "wav") {
                wakeBeep = NSSound(contentsOf: url, byReference: true)
            } else {
                wakeBeep = NSSound(named: "Tink")
            }
        }
        listener.ignoreOwnBeep(for: 0.22)
        wakeBeep?.stop()
        wakeBeep?.volume = 0.45
        wakeBeep?.play()
    }

    /// "Shut up": drop the follow-up and the current command. Wake-word listening comes back on the next check.
    func endTurn() {
        dropFollowUp()
        followUpTimer?.invalidate()
        followUpTimer = nil
        if listener.isCapturing { listener.cancelCapture() }
        evaluateSoon()
    }

    /// Call after Kiki finishes a reply. As soon as the echo of her voice is gone, the mic listens for 3 seconds without
    /// “Hey Kiki”. An answer that came quicker than that counts too.
    func listenForFollowUp(timeout: TimeInterval = HandsFreePolicy.followUpWindow) {
        followUpPending = true
        followUpTimeout = timeout
        if Date() >= followUpFrom, app?.pro.voice.isSpeaking != true {
            evaluate()
            startFollowUpIfNeeded()
        }
    }

    /// She finishes the line on screen before the microphone listens again.
    private func handleBargeInLevel(_ level: Double) {
        _ = level
    }

    /// The shortcut or the mic button, while the microphone is open anyway.
    private func listenNow(holding: Bool) -> Bool {
        dropFollowUp()
        return listener.beginDirect(holding: holding)
    }

    /// Her voice is about to start: hold the follow-up back, and close the mic if her line has the wake phrase.
    func holdMicForReply() {
        beginCooldown(after: HandsFreePolicy.speakingCooldown)
        evaluate()
    }

    /// A request is about to start music: get the microphone ready for it first.
    func expectMusic() {
        if listener.isRunning { echo.expectSound() }
    }

    private func startFollowUpIfNeeded() {
        guard followUpPending, let app, app.prefs.handsFree else { dropFollowUp(); return }
        guard Date() >= followUpFrom else { return }
        if app.pro.voice.isSpeaking {
            followUpTimer?.invalidate()
            followUpTimer = oneShot(after: 0.15) { $0.startFollowUpIfNeeded() }
            return
        }
        guard HandsFreePolicy.allowsFollowUp(inputs(app.ai.snapshot)) else { dropFollowUp(); return }
        guard listener.start() else { dropFollowUp(); return }
        followUpPending = false
        guard !listener.isCapturing else { return }
        listener.beginFollowUp(timeout: followUpTimeout, since: followUpFrom.timeIntervalSinceReferenceDate)
        publish(snapshot: app.ai.snapshot)
    }

    private func dropFollowUp() {
        if followUpPending { app?.ai?.ducker.releaseAnswerHold() }
        followUpPending = false
    }

    private func oneShot(after seconds: TimeInterval, _ fire: @escaping @MainActor (HandsFreeCoordinator) -> Void) -> Timer {
        let t = Timer(timeInterval: max(0.01, seconds), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { fire(self) } }
        }
        t.tolerance = min(1, seconds * 0.1)
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    /// `@Published` sinks run before the new value is stored: look again on the next turn of the run loop.
    private func evaluateSoon() {
        DispatchQueue.main.async { [weak self] in self?.evaluate() }
    }

    // MARK: Deciding

    private func inMeeting() -> Bool {
        meetingTimer?.invalidate(); meetingTimer = nil
        guard let app, app.prefs.calendarEnabled, app.prefs.handsFree else { return false }
        let now = Date()
        let today = app.calendar.meetings(on: now)
        if let next = HandsFreePolicy.nextMeetingChange(today, now: now), next.timeIntervalSince(now) < 24 * 3600 {
            meetingTimer = oneShot(after: next.timeIntervalSince(now) + 1) { $0.meetingTimer = nil; $0.evaluate() }
        }
        return HandsFreePolicy.meetingInProgress(today, now: now)
    }

    private func inputs(_ snap: AISnapshot) -> HandsFreePolicy.Inputs {
        guard let app else { return .init() }
        return HandsFreePolicy.Inputs(
            enabled: app.prefs.handsFree && app.pro.isUnlocked,
            micAuthorized: VoiceCapture.micStatus == .authorized,
            speechAuthorized: VoiceCapture.speechStatus == .authorized,
            stage: snap.stage == .idle ? nil : snap.stage,
            capturing: listener.isCapturing,
            kikiSpeaking: app.pro.voice.isSpeaking,
            inCooldown: Date() < cooldownUntil,
            screenLocked: screenLocked,
            asleep: asleep,
            inMeeting: inMeeting(),
            backingOff: retryTimer != nil && failures > 0,
            lineHasWakePhrase: lineHasWakePhrase)
    }

    /// Opens or closes the microphone for the current situation and updates the notch and Settings. Opening happens in the
    /// background: `opened` or `failedToStart` follows.
    func evaluate() {
        guard let app, let ai = app.ai else { return }
        let snap = ai.snapshot
        let pause = HandsFreePolicy.pause(inputs(snap))
        listener.wantsEchoCancellation = echo.needed
        if pause == nil {
            // (A command being spoken ends by itself, then this runs again.)
            if listener.hasGoneSilent, !listener.isCapturing {
                listener.stop()
                failedToStart("The microphone isn't sending any sound.")
                return
            }
            if listener.isRunning {
                listener.matchEchoCancellation()   // music started or stopped
            } else if !listener.start() {
                failedToStart("Speech recognition isn't available right now.")
                return
            }
        } else if listener.isRunning {
            // (The policy keeps a command being spoken unless hands-free was turned off, access went, or the Mac slept.)
            // Then nothing more is coming: without this the session would wait for it for ever, and keep the microphone shut.
            if listener.isCapturing { ai.cancel() }
            listener.stop()
        }
        if pause == .off || pause == .needsPermission { failures = 0; retryTimer?.invalidate(); retryTimer = nil }
        publish(pause: pause, snapshot: snap)
    }

    private func opened() {
        status.problem = nil
        // A microphone can open and still send nothing. It only counts as working once there was sound.
        soundTimer?.invalidate()
        soundTimer = oneShot(after: 6) {
            $0.soundTimer = nil
            if $0.listener.hasGoneSilent { $0.evaluate() } else if $0.listener.isLive { $0.failures = 0 }
        }
        Log.app.info("Hands-free listening (start \(self.listener.starts)\(self.listener.cancelsEcho ? ", cancelling echo" : "", privacy: .public))")
        evaluate()
    }

    private func failedToStart(_ why: String) {
        failures += 1
        status.problem = why
        Log.app.error("Hands-free: \(why, privacy: .public) (failure \(self.failures))")
        retryTimer?.invalidate(); retryTimer = nil
        if let delay = HandsFreePolicy.retryDelay(afterFailures: failures) {
            retryTimer = oneShot(after: delay) { $0.retryTimer = nil; $0.evaluate() }
        }
        // Show it briefly in the closed notch; Settings keeps the details.
        errorUntil = Date().addingTimeInterval(4)
        errorTimer?.invalidate()
        errorTimer = oneShot(after: 4.05) { $0.errorTimer = nil; $0.publish() }
        let pause: HandsFreePolicy.Pause? = .retrying
        publish(pause: retryTimer != nil ? pause : .some(nil))
    }

    private func publish(pause: HandsFreePolicy.Pause?? = nil, snapshot: AISnapshot? = nil) {
        guard let app, let ai = app.ai else { return }
        let snap = snapshot ?? ai.snapshot
        if let pause { status.pause = pause }
        status.listening = listener.isLive
        let armed = listener.isLive && !listener.isCapturing
        var v = VoiceState.resolve(stage: snap.stage == .idle ? nil : snap.stage, handsFreeArmed: armed,
                                   speaking: app.pro.voice.isSpeaking, typing: snap.typing)
        if Date() < errorUntil, v == .idle || v == .wakeWordArmed { v = .error }
        v = devVoice ?? v
        status.voice = v
        app.closedNotch.setVoice(v)
    }

    // MARK: Developer mode

    /// Hold the closed notch in `v` (nil: back to live). Only reachable from `heykiki://dev/voice/...`.
    func devHold(_ v: VoiceState?) {
        devVoice = v
        publish()
    }

    var debug: [String: Any] {
        ["running": listener.isRunning, "capturing": listener.isCapturing, "live": listener.isLive, "starts": listener.starts, "changeovers": listener.changeovers, "reopens": listener.reopens, "cancellingEcho": listener.cancelsEcho,
         "pause": status.pause?.rawValue ?? "none", "voice": status.voice.rawValue, "failures": failures,
         "problem": status.problem ?? "", "locked": screenLocked, "asleep": asleep,
         "followUpPending": followUpPending]
    }
}

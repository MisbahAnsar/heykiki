import AppKit
import Carbon
import ApplicationServices
import SwiftUI
import Combine
import ServiceManagement
import EventKit
import NudgeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var config = NudgeConfig.load()
    private var prefs: NudgePreferences!
    private let media = MediaCenter()
    private var activities: ActivityCenter!
    private var island: IslandController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey?
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var assistant: AssistantService!
    private(set) var ai: AISessionController!
    private var voiceHotKey: HotKey?
    private var escHotKey: HotKey?
    let focusTimer = FocusTimerController()
    private let battery = BatteryMonitor()
    private let downloads = DownloadsWatcher()
    private let calendar = CalendarWatcher()
    private let volume = VolumeWatcher()
    private let clipboard = ClipboardWatcher()
    private let bluetooth = BluetoothWatcher()
    private var onboarding: OnboardingWindowController!
    private(set) var pro: ProController!
    private(set) var license: LicenseManager!
    private(set) var rules: RuleEngine!
    private(set) var runner: ActionRunner!
    private var claude: ClaudeCodeController!
    private let closedNotch = ClosedNotchModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs = NudgePreferences(config: config)
        ContextReader.startTracking()
        // AI: no live provider yet. Developer mode uses the scripted mock to exercise the UI states.
        assistant = prefs.developerMode ? MockAssistantService() : NoopAssistantService()
        activities = ActivityCenter(media: media, assistant: assistant, timer: focusTimer)
        ai = AISessionController(prefs: prefs)
        pro = ProController(prefs: prefs, voiceEndpoint: config.voiceEndpoint)
        ai.pro = pro
        license = LicenseManager(base: VoiceRequest.serverBase(from: config.voiceEndpoint))
        pro.licenseActive = license.isActive
        pro.licenseRecord = { [weak self] in self?.license.record }
        license.onChange = { [weak self] in self?.pro.licenseActive = self?.license.isActive ?? false }
        pro.voice.extraHeaders = { [weak self] in
            guard let r = self?.license.record, self?.license.isActive == true else { return [:] }
            return ["x-heykiki-license": r.key, "x-heykiki-instance": r.instanceID]
        }
        pro.post = { [weak self] n in
            guard let self else { return }
            // A reminder that comes due must be seen: clear a finished Kiki card that would otherwise hide it.
            if n.id.hasPrefix("reminder.") || n.id.hasPrefix("promise."), self.ai.snapshot.stage.isTerminal { self.ai.dismiss() }
            self.activities.post(n)
        }
        pro.meetingsProvider = { [weak self] day in self?.calendar.meetings(on: day) ?? [] }
        pro.nextMeeting = { [weak self] in self?.calendar.next }
        pro.startFocus = { [weak self] mins in self?.startTimer(.focus, minutes: mins) }
        pro.stopFocus = { [weak self] in self?.focusTimer.stop() }
        pro.isOnboardingVisible = { [weak self] in self?.onboarding.isVisible ?? false }
        activities.onNoticePosted = { [weak self] n in self?.pro.noticePosted(n) }
        // Kiki Rules + Mac control
        runner = ActionRunner()
        runner.pro = pro
        runner.post = { [weak self] n in self?.activities.post(n) }
        runner.media = { [weak self] c in self?.media.perform(c) }
        runner.ducker = ai.ducker
        ai.ducker.isSpeaking = { [weak self] in self?.pro.voice.isSpeaking ?? false }
        ai.ducker.notchIsPlaying = { [weak self] in self?.media.nowPlaying?.isPlaying ?? false }
        ai.ducker.notchCommand = { [weak self] c in self?.media.perform(c) }
        runner.startTimer = { [weak self] m in self?.startTimer(.focus, minutes: m) }
        rules = RuleEngine()
        rules.runner = runner
        rules.isActive = { [weak self] in self?.pro.isUnlocked ?? false }
        rules.nextMeeting = { [weak self] in self?.calendar.next }
        ai.rules = rules
        KikiTry.submit = { [weak self] text in
            guard let self else { return }
            self.island.model.expand(pinned: true, wantsKeyFocus: false)
            self.ai.submit(text: text)
        }
        ai.runner = runner
        calendar.onRefresh = { [weak self] in self?.rules.reschedule(); self?.updateClosedMeeting() }
        bluetooth.onBattery = { [weak self] device, percent in self?.closedNotch.setBattery(device: device, percent: percent) }
        battery.onSnapshot = { [weak self] prev, cur in
            self?.rules.handle(.battery(percent: cur.percent, previousPercent: prev?.percent, onAC: cur.onAC, previousOnAC: prev?.onAC))
        }
        bluetooth.onDevice = { [weak self] name, connected in self?.rules.handle(.bluetooth(name: name, connected: connected)) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  app.activationPolicy == .regular else { return }
            let name = app.localizedName ?? "", bundle = app.bundleIdentifier
            MainActor.assumeIsolated { self?.rules.handle(.appOpened(name: name, bundleID: bundle)) }
        }
        ai.onChange = { [weak self] snap in self?.activities.setSession(snap) }
        media.onNotice = { [weak self] n in self?.activities.post(n) }
        focusTimer.onFinish = { [weak self] t in self?.timerFinished(t) }
        battery.onEvent = { [weak self] e in self?.activities.post(Self.batteryNotice(e)) }
        downloads.onFile = { [weak self] url in
            self?.activities.post(Self.downloadNotice(url))
            self?.rules.handle(.download(filename: url.lastPathComponent))
        }
        calendar.onMeeting = { [weak self] n in self?.activities.post(n) }
        clipboard.onClip = { [weak self] n in self?.activities.post(n) }
        clipboard.onText = { [weak self] t in self?.pro.noteCopied(t) }
        bluetooth.onEvent = { [weak self] n in self?.activities.post(n) }
        volume.onChange = { [weak self] level, muted in self?.volumeChanged(level: level, muted: muted) }
        onboarding = OnboardingWindowController(prefs: prefs)
        onboarding.permissions.onRefresh = { [weak self] in self?.recheckPermissionGatedActivities() }
        onboarding.onClosed = { [weak self] in self?.pro.introduceIfNeeded() }

        let model = IslandViewModel(prefs: prefs, activities: activities, closed: closedNotch)
        pro.voice.$isSpeaking.removeDuplicates()
            .sink { [weak self] on in self?.closedNotch.setSpeaking(on) }.store(in: &cancellables)
        claude = ClaudeCodeController(developerMode: prefs.developerMode)
        var actions = IslandActions(
            perform: { [weak self] in self?.media.perform($0) },
            openPreferences: { [weak self] in self?.openPreferences() },
            cancelAssistant: { [weak self] in self?.assistant.cancel() },
            quit: { NSApp.terminate(nil) },
            noticeAction: { [weak self] n in self?.performNoticeAction(n) },
            timerAvailable: { [weak self] in self?.prefs.focusTimerEnabled ?? false },
            startTimer: { [weak self] kind, minutes in self?.startTimer(kind, minutes: minutes) },
            toggleTimer: { [weak self] in self?.focusTimer.togglePause() },
            stopTimer: { [weak self] in self?.focusTimer.stop() },
            extendTimer: { [weak self] minutes in self?.focusTimer.extend(minutes: Double(minutes)) },
            customMinutes: { [weak self] in self?.prefs.customTimerMinutes ?? 15 },
            nextMeeting: { [weak self] in
                guard let self, self.prefs.calendarEnabled else { return nil }
                return self.devMeeting ?? self.calendar.next
            },
            laterMeetings: { [weak self] in self?.prefs.calendarEnabled == true ? (self?.calendar.laterToday ?? 0) : 0 },
            openURL: { url in NSWorkspace.shared.open(url) },
            ai: AIControls(
                startVoice: { [weak self] in self?.ai.startVoice() },
                finishListening: { [weak self] in self?.ai.finishListening() },
                startTyping: { [weak self] in self?.ai.startTyping() },
                submit: { [weak self] t in self?.ai.submit(text: t) },
                cancel: { [weak self] in self?.ai.cancel() },
                approve: { [weak self] in self?.ai.approve() },
                alwaysAllow: { [weak self] in self?.ai.alwaysAllow() },
                reject: { [weak self] in self?.ai.reject() },
                retry: { [weak self] in self?.ai.retry() },
                dismiss: { [weak self] in self?.ai.dismiss() },
                viewResult: { [weak self] in self?.ai.viewResult() }))
        actions.claude = ClaudeActions(decide: { [weak self] id, d in self?.claude.decide(id, d) },
                                       openTerminal: { [weak self] id in self?.claude.openTerminal(id) })
        island = IslandController(model: model, prefs: prefs, actions: actions)
        island.onKeyCommand = { [weak self] in self?.media.perform($0) }
        island.aiSessionActive = { [weak self] in self?.ai.isActive ?? false }
        island.onAIEscape = { [weak self] in self?.aiEscape() }
        island.show()
        ai.isIslandExpanded = { [weak self] in self?.island.model.presentation == .expanded }
        ai.onNeedsAttention = { [weak self] in
            guard let self else { return }
            let typing = self.ai.snapshot.typing
            if self.island.model.presentation != .expanded || typing {
                self.island.model.expand(pinned: true, wantsKeyFocus: typing)
            }
        }
        // Esc is grabbed system-wide only while a session can be cancelled (listening … approval).
        ai.onCancellableChange = { [weak self] on in
            guard let self else { return }
            if on, self.escHotKey == nil {
                self.escHotKey = HotKey(keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in self?.aiEscape() }
            } else if !on {
                self.escHotKey?.invalidate(); self.escHotKey = nil
            }
        }
        // Transient notices wait while the user is looking at expanded music or a timer.
        model.$presentation.removeDuplicates()
            .sink { [weak self] p in
                self?.activities.setHoldTransient(p == .expanded)
                if p != .expanded { self?.ai.islandCollapsed() }
            }
            .store(in: &cancellables)

        // Claude Code: show its events and permission requests in the Island.
        claude.post = { [weak self] n in self?.activities.post(n) }
        claude.show = { [weak self] card in self?.activities.setClaudeRequest(card) }
        claude.expandIsland = { [weak self] in self?.island.model.expand(pinned: true, wantsKeyFocus: false) }
        claude.collapseIsland = { [weak self] in self?.island.model.collapse() }
        claude.dismissFinishedKiki = { [weak self] in if self?.ai.snapshot.stage.isTerminal == true { self?.ai.dismiss() } }
        claude.isKikiListening = { [weak self] in [.listening, .transcribing].contains(self?.ai.snapshot.stage ?? .idle) }
        claude.watch(activities: activities, island: model)
        claude.start()

        applySourcePreferences()
        prefs.objectWillChange.debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySourcePreferences() }.store(in: &cancellables)

        statusItem = StatusItemController(app: self, media: media, prefs: prefs)
        hotKey = HotKey { [weak self] in self?.island.model.toggleFromHotKey() }
        if hotKey == nil { Log.app.error("Could not register ⌃⌥N hotkey (in use by another app?)") }
        setUpWakeWord()
        applyVoiceShortcut()
        prefs.$aiVoiceShortcut.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyVoiceShortcut() } }.store(in: &cancellables)

        if CommandLine.arguments.contains("--preview") && prefs.developerMode { setMockMedia(true) }
        // First launch: a short welcome tour (also reachable from the menu bar and Settings).
        if OnboardingPlan.shouldShow(completedVersion: prefs.onboardingCompletedVersion,
                                     developerSkip: CommandLine.arguments.contains("--skip-onboarding")) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.openOnboarding() }
        }
        // Pro: Kiki introduces itself once after the tour, and gives the day's brief once a day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.pro.introduceIfNeeded() }
        pro.scheduleAutoBrief()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { VoiceCapture.warmUp() }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            await self?.license.revalidate(force: false)
        }
        Log.app.info("HeyKiki started (developer mode: \(self.prefs.developerMode))")
    }

    private var wake: WakeListener?
    private var wakeTimer: Timer?

    /// Hands-free "Hey Kiki": listen only while enabled and Kiki is free (idle, or showing a finished answer).
    private func setUpWakeWord() {
        let w = WakeListener()
        wake = w
        w.onWake = { [weak self] in self?.ai.handsFreeBegan() }
        w.onPartial = { [weak self] t in self?.ai.handsFreeHeard(t) }
        w.onLevel = { [weak self] l in self?.ai.handsFreeLevel(l) }
        w.onCommand = { [weak self] t in self?.ai.handsFreeFinished(t) }
        ai.stopHandsFree = { [weak w] in w?.stop() }
        ai.finishHandsFree = { [weak w] in w?.finishNow() }
        ai.onGaveUp = { [weak self] in self?.island.model.collapse() }
        wakeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let w = self.wake else { return }
                let stage = self.ai.snapshot.stage
                // Not while Kiki is talking: she mustn't wake herself.
                let free = w.isCapturing || ((stage == .idle || stage.isTerminal) && !self.pro.voice.isSpeaking)
                if self.prefs.handsFree && free { w.start() } else { w.stop() }
            }
        }
        wakeTimer?.tolerance = 0.3
        prefs.$handsFree.removeDuplicates().sink { on in
            guard on else { return }
            Task { @MainActor in _ = await VoiceCapture.requestPermissions() }
        }.store(in: &cancellables)
    }

    private func applyVoiceShortcut() {
        voiceHotKey?.invalidate(); voiceHotKey = nil
        guard prefs.aiVoiceShortcut else { prefs.voiceShortcutLabel = "mic button"; prefs.voiceShortcutNote = ""; return }
        // Hold to talk, let go to send. A quick tap works like a switch: it keeps listening and finishes on silence.
        func register(_ key: Int, _ mods: Int) -> HotKey? {
            HotKey(keyCode: UInt32(key), modifiers: UInt32(mods), onRelease: { [weak self] in self?.ai.shortcutUp() }) { [weak self] in self?.ai.shortcutDown() }
        }
        voiceHotKey = register(kVK_Space, controlKey)
        if voiceHotKey != nil { prefs.voiceShortcutLabel = "⌃Space"; prefs.voiceShortcutNote = ""; return }
        Log.app.error("Could not register ⌃Space (another app may own it); trying ⌃⌥Space")
        voiceHotKey = register(kVK_Space, controlKey | optionKey)
        if voiceHotKey != nil {
            prefs.voiceShortcutLabel = "⌃⌥Space"
            prefs.voiceShortcutNote = "⌃Space is used by another app on this Mac (often the input-source switcher), so HeyKiki uses ⌃⌥Space."
            return
        }
        voiceHotKey = register(kVK_ANSI_M, controlKey | optionKey)
        if voiceHotKey != nil {
            prefs.voiceShortcutLabel = "⌃⌥M"
            prefs.voiceShortcutNote = "⌃Space and ⌃⌥Space are used by other apps, so HeyKiki uses ⌃⌥M."
        } else {
            prefs.voiceShortcutLabel = "mic button"
            prefs.voiceShortcutNote = "The voice shortcuts are used by other apps. Use the mic button in the Island."
        }
    }

    /// Esc: cancel a running session immediately; on a finished one, close it.
    private func aiEscape() {
        guard ai.isActive else { island.model.collapse(); return }
        if ai.snapshot.stage.isTerminal { ai.dismiss(); island.model.collapse() } else { ai.cancel() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ai?.cancel()
        voiceHotKey?.invalidate()
        escHotKey?.invalidate()
        hotKey?.invalidate()
        claude?.stop()
        media.stopAll()
        island?.teardown()
    }

    private func applySourcePreferences() {
        toggle(prefs.spotifyEnabled, name: "Spotify") { SpotifySource() }
        let enhanced = prefs.spotifyWebEnhanced, lookup = prefs.artworkLookup
        toggle(prefs.spotifyWebEnabled, name: "Spotify Web") { SpotifyWebSource(enhanced: enhanced, artworkLookup: lookup) }
        if let web = media.source(named: "Spotify Web") as? SpotifyWebSource {
            web.enhanced = enhanced
            web.artworkLookup = lookup
        }
        applyActivityPreferences()
    }

    /// Last applied on/off for permission-gated activities (nil before the first apply at launch).
    private var appliedCalendar: Bool?
    /// Developer mode only: a sample "next meeting" for screenshots (heykiki://dev/calendar-next).
    private var devMeeting: MeetingCandidate?
    private var appliedBluetooth: Bool?

    /// The closed notch counts down to the next meeting (nothing while Calendar is off).
    private func updateClosedMeeting() {
        closedNotch.setMeeting(start: prefs.calendarEnabled ? (devMeeting ?? calendar.next)?.start : nil)
    }

    private func applyActivityPreferences() {
        // Only a fresh off→on switch by the user may show a macOS prompt; launch never does.
        let askCalendar = appliedCalendar == false && prefs.calendarEnabled
        let askBluetooth = appliedBluetooth == false && prefs.bluetoothEnabled
        appliedCalendar = prefs.calendarEnabled
        appliedBluetooth = prefs.bluetoothEnabled
        if !prefs.focusTimerEnabled && focusTimer.state != nil { focusTimer.stop() }
        if prefs.batteryEnabled { battery.start() } else { battery.stop() }
        if prefs.downloadsEnabled { downloads.start() } else { downloads.stop() }
        calendar.leadMinutes = prefs.calendarLeadMinutes
        if prefs.calendarEnabled { calendar.start(requestIfNeeded: askCalendar) } else { calendar.stop() }
        updateClosedMeeting()
        if !prefs.bluetoothEnabled { closedNotch.clearBatteries() }
        // Volume HUD: opt-in. CoreAudio listeners only while enabled (no polling); macOS still shows its own HUD.
        if prefs.volumeHUDEnabled { volume.start() } else { volume.stop() }
        if prefs.clipboardEnabled { clipboard.start() } else { clipboard.stop() }
        if prefs.bluetoothEnabled { bluetooth.start(requestIfNeeded: askBluetooth); bluetooth.recheck() } else { bluetooth.stop() }
    }

    private func volumeChanged(level: Double, muted: Bool) {
        guard VolumeHUDPolicy.shouldShow(enabled: prefs.volumeHUDEnabled,
                                         islandExpanded: island.model.presentation == .expanded,
                                         aiActive: ai.isActive) else { return }
        activities.post(Self.volumeNotice(level: level, muted: muted))
    }

    /// After the user answers a permission prompt (e.g. in the welcome tour), start what was waiting on it.
    private func recheckPermissionGatedActivities() {
        if prefs.bluetoothEnabled { bluetooth.recheck() }
        if prefs.calendarEnabled, CalendarWatcher.status == .denied || CalendarWatcher.status == .waiting,
           EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            calendar.stop(); calendar.start()
        }
    }

    func openOnboarding(page: OnboardingView.Page = .welcome) { onboarding.show(page: page) }

    // MARK: Activities

    func startTimer(_ kind: FocusTimerState.Kind, minutes: Int) {
        guard prefs.focusTimerEnabled else { return }
        if kind == .focus && minutes != 25 { prefs.customTimerMinutes = minutes }
        focusTimer.start(kind, minutes: Double(minutes))
        island.model.collapse()
    }

    private func timerFinished(_ t: FocusTimerState) {
        rules?.handle(.timerFinished)
        let length = t.total >= 60 ? "\(Int((t.total / 60).rounded())) min" : "\(Int(t.total.rounded())) s"
        activities.post(IslandNotice(symbol: t.kind == .focus ? "checkmark.circle.fill" : "cup.and.saucer.fill",
                                     title: t.kind == .focus ? "Focus session complete" : "Break's over",
                                     subtitle: t.kind == .focus ? "\(length) done · time for a break" : "Ready when you are",
                                     tone: .positive, duration: 6, isTransient: true))
        pro.focusFinished(t)
        if prefs.focusTimerSound, let s = NSSound(named: "Glass") { s.volume = 0.25; s.play() }
        if prefs.hapticsEnabled { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    static func batteryNotice(_ e: BatteryEvent) -> IslandNotice {
        switch e {
        case .connected(let p, let charging):
            return IslandNotice(id: "battery", symbol: BatteryLogic.symbol(percent: p, charging: true),
                                title: charging ? "Charging" : "Connected to power", subtitle: charging ? "" : "Not charging right now",
                                tone: .positive, duration: 3.5, isTransient: true, accessory: "\(p)%")
        case .disconnected(let p):
            return IslandNotice(id: "battery", symbol: BatteryLogic.symbol(percent: p, charging: false),
                                title: "On battery", tone: .neutral, duration: 3.5, isTransient: true, accessory: "\(p)%")
        case .low(let p, _):
            return IslandNotice(id: "battery", symbol: BatteryLogic.symbol(percent: p, charging: false),
                                title: "Low battery", subtitle: "Plug in your charger soon",
                                tone: .warning, duration: 5, isTransient: true, accessory: "\(p)%")
        }
    }

    static func downloadNotice(_ url: URL) -> IslandNotice {
        IslandNotice(symbol: "arrow.down.circle.fill", title: url.lastPathComponent, subtitle: "Downloaded · click to show in Finder",
                     tone: .neutral, duration: 5, isTransient: true, iconPath: url.path, action: .revealFile(path: url.path))
    }

    static func volumeNotice(level: Double, muted: Bool) -> IslandNotice {
        let pct = Int((level * 100).rounded())
        return IslandNotice(id: "volume", symbol: SystemHUD.volumeSymbol(level: level, muted: muted),
                            title: SystemHUD.volumeTitle(level: level, muted: muted),
                            tone: .neutral, duration: 1.6, isTransient: true,
                            accessory: muted ? "Mute" : "\(pct)%", progress: muted ? 0 : level)
    }

    private func performNoticeAction(_ n: IslandNotice) {
        switch n.action {
        case .revealFile(let path)?:
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case .openURL(let url)?:
            NSWorkspace.shared.open(url)
        case .openTerminal(let id)?:
            claude.openTerminal(id)
        case nil: break
        }
        activities.dismissNotice()
    }

    /// Developer-only triggers for screenshots/tests (heykiki://dev/... and the Developer menu).
    func devTrigger(_ name: String, _ arg: String? = nil) {
        guard prefs.developerMode else { return }
        switch name {
        case "timer":
            let seconds = arg.flatMap(Double.init) ?? 10
            focusTimer.start(.focus, minutes: seconds / 60)
        case "timer-pause": focusTimer.togglePause()
        case "timer-picker":
            island.model.expand(pinned: true, wantsKeyFocus: false)
            island.model.timerPicker = true
        case "timer-done":
            if focusTimer.state != nil { focusTimer.finishNow() } else { timerFinished(.start(.focus, duration: 25 * 60)) }
        case "battery":
            let e: BatteryEvent
            switch arg {
            case "unplugged": e = .disconnected(percent: 76)
            case "low": e = .low(percent: 20, threshold: 20)
            default: e = .connected(percent: 76, charging: true)
            }
            activities.post(Self.batteryNotice(e))
        case "download":
            // A sample file inside HeyKiki's own support folder (never the user's Downloads).
            guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("Quarterly-report-sample.pdf")
            if !FileManager.default.fileExists(atPath: f.path) { try? Data("%PDF-1.4\n% HeyKiki sample\n".utf8).write(to: f) }
            activities.post(Self.downloadNotice(f))
        case "calendar":
            let start = Date().addingTimeInterval(5 * 60)
            activities.post(CalendarWatcher.notice(title: "Design sync (sample)", start: start,
                                                   time: start.formatted(date: .omitted, time: .shortened),
                                                   link: URL(string: "https://meet.google.com/abc-defg-hij")))
        case "calendar-next":
            // Sample next meeting for the expanded Island ("off" clears it; a number sets minutes from now).
            defer { updateClosedMeeting() }
            if arg == "off" { devMeeting = nil; return }
            let start = Date().addingTimeInterval((arg.flatMap(Double.init) ?? 25) * 60)
            devMeeting = MeetingCandidate(id: "dev", title: "Design sync (sample)", start: start, end: start.addingTimeInterval(1800),
                                          link: URL(string: "https://meet.google.com/abc-defg-hij"))
        case "calendar-start":
            let start = Date()
            activities.post(CalendarWatcher.notice(for: MeetingCandidate(id: "dev", title: "Design sync (sample)", start: start,
                                                                         end: start.addingTimeInterval(1800),
                                                                         link: URL(string: "https://meet.google.com/abc-defg-hij")), kind: .start))
        case "volume":
            let pct = arg.flatMap(Double.init).map { min(100, max(0, $0)) } ?? 62
            activities.post(Self.volumeNotice(level: pct / 100, muted: arg == "mute"))
        case "clipboard":
            activities.post(IslandNotice(id: "clipboard", symbol: "doc.on.clipboard.fill",
                                         title: SystemHUD.clipPreview("Ship the notch polish tonight"),
                                         subtitle: "Copied", tone: .neutral, duration: 3.2, isTransient: true))
        case "bluetooth":
            let disconnect = arg == "off"
            activities.post(IslandNotice(id: "bluetooth",
                                         symbol: BluetoothLogic.symbol(name: "AirPods Pro", major: BluetoothLogic.majorAudio, minor: 0x06),
                                         title: BluetoothLogic.title(name: "AirPods Pro", connected: !disconnect),
                                         tone: disconnect ? .neutral : .positive, duration: 3.5, isTransient: true,
                                         accessory: disconnect ? "" : (BluetoothBattery.Levels(left: 80, right: 75).label ?? "")))
        default: break
        }
    }

    private func toggle(_ on: Bool, name: String, make: () -> MediaSource) {
        if on && !media.has(named: name) { media.add(make()) }
        if !on && media.has(named: name) { media.remove(named: name) }
    }

    // MARK: Public actions (menus, URL scheme)

    var developerMode: Bool { prefs.developerMode }
    var isMockMediaOn: Bool { media.has(named: "Preview") }

    func toggleIsland() { island.model.toggleFromHotKey() }
    func perform(_ c: MediaCommand) { media.perform(c) }

    func setMockMedia(_ on: Bool) {
        if on && !media.has(named: "Preview") { media.add(MockMediaSource()) }
        if !on { media.remove(named: "Preview") }
    }

    func runAssistantDemo() { assistant.startListening() }

    func showDemoNotice() {
        activities.post(IslandNotice(symbol: "bell.fill", title: "Design review in 5 minutes", subtitle: "Room 4 · HeyKiki demo"))
    }

    func openPreferences() {
        if preferencesWindow == nil {
            let view = PreferencesView(prefs: prefs, permissions: onboarding.permissions, pro: pro, license: license, rules: rules, claude: claude,
                                       showTour: { [weak self] in self?.openOnboarding() })
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: PreferencesView.size),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: view)
            w.title = "HeyKiki Settings"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .aqua)   // the sky design is light-only
            w.isReleasedWhenClosed = false
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onboarding.permissions.stopPolling(owner: "settings") }
            }
            preferencesWindow = w
        }
        if SettingsRouter.shared.tab == .permissions { onboarding.permissions.startPolling(owner: "settings") }
        NSApp.activate(ignoringOtherApps: true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    /// Developer diagnostics used by the test scripts (only in developer mode).
    func writeDebugState() {
        guard prefs.developerMode, let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = island.model
        let r = island.islandScreenRect, f = island.panelFrame
        var o: [String: Any] = [
            "presentation": "\(m.presentation)", "contentKind": "\(m.contentKind)", "style": m.style.rawValue,
            "notch": ["hasNotch": m.notch.hasNotch, "width": m.notch.width, "height": m.notch.height],
            "islandRect": [r.minX, r.minY, r.width, r.height], "panelFrame": [f.minX, f.minY, f.width, f.height],
            "ignoresMouseEvents": island.ignoresMouseEvents,
            "spotifyInstalled": SpotifySource.isInstalled, "spotifyRunning": SpotifySource.isRunningNow, "braveRunning": SpotifyWebSource.isBraveRunning, "braveAutomationDenied": SpotifyWebSource.lastAutomationDenied, "braveJavaScript": SpotifyWebSource.lastJSStatus.rawValue, "mediaKeysPermission": MediaKeys.hasPermission, "accessibilityTrustedNow": AXIsProcessTrusted(), "islandStickySpace": island?.isPinnedInOwnSpace ?? false, "islandFrame": island.map { NSStringFromRect($0.panelFrame) } ?? "", "spotifyWebControlPath": SpotifyWebSource.lastControlPath.rawValue, "spotifyWebControlHint": SpotifyWebSource.controlHint ?? "", "artworkLookupEnabled": prefs.artworkLookup, "artworkLookupLast": ArtworkLookup.shared.lastStatus,
            "timer": focusTimer.state.map { ["kind": $0.kind.rawValue, "remaining": $0.remaining(), "running": $0.isRunning] as [String: Any] } ?? NSNull(),
            "battery": BatteryMonitor.read().map { ["percent": $0.percent, "onAC": $0.onAC, "charging": $0.isCharging] as [String: Any] } ?? NSNull(),
            "downloads": "\(DownloadsWatcher.status)", "calendar": "\(CalendarWatcher.status)", "calendarNext": calendar.next.map { ["startsIn": Int($0.start.timeIntervalSinceNow), "hasJoinLink": $0.link != nil] as [String: Any] } ?? NSNull(), "bluetooth": "\(BluetoothWatcher.status)",
            "volumeHUD": prefs.volumeHUDEnabled, "onboardingVersion": prefs.onboardingCompletedVersion, "onboardingVisible": onboarding.isVisible,
            "permissions": Dictionary(uniqueKeysWithValues: onboarding.permissions.states.map { ($0.key.rawValue, $0.value.rawValue) }),
            "activity": activities.current?.transitionKey ?? "none", "screens": NSScreen.screens.map { $0.localizedName },
            "queuedNotices": activities.queuedNoticeCount,
            "ai": aiDebug(), "pro": pro.debug, "rules": rules.debug, "claudeCode": claude.debug, "wake": ["running": wake?.isRunning ?? false, "capturing": wake?.isCapturing ?? false, "heard": wake?.lastHeard ?? "", "starts": wake?.starts ?? 0], "license": ["active": license.isActive, "masked": license.record?.masked ?? "", "email": license.record?.email ?? "", "message": license.message ?? ""],
        ]
        if let np = media.nowPlaying {
            o["nowPlaying"] = ["title": np.title, "artist": np.artist, "source": np.source.rawValue,
                               "status": np.status.rawValue, "elapsed": np.currentElapsed() ?? -1, "instance": np.instanceID,
                               "statusKnown": np.statusKnown, "artwork": np.artworkURL?.absoluteString ?? ""]
        }
        if let data = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("debug-state.json"))
        }
    }

    private func aiDebug() -> [String: Any] {
        let sn = ai.snapshot
        return ["stage": sn.stage.rawValue, "typing": sn.typing, "transcript": sn.transcript, "plan": sn.plan, "provider": sn.provider,
                "planSource": ai.lastPlanSource, "classifier": ai.lastClassifierReply, "app": sn.activeApp ?? "",
                "steps": sn.steps.map { ["id": $0.id, "title": $0.title, "status": $0.status.rawValue, "detail": $0.detail] },
                "approval": sn.approval.map { ["title": $0.title, "subject": $0.subject, "kind": $0.kind.rawValue, "diffLines": $0.diff.count, "payload": String($0.payload.prefix(240))] as [String: Any] } ?? NSNull(),
                "result": sn.result.map { ["title": $0.title, "body": $0.body, "file": $0.filePath ?? ""] as [String: Any] } ?? NSNull(),
                "error": sn.errorMessage ?? "", "retryable": sn.retryable,
                "appleModel": AppleOnDeviceProvider.statusText, "escHotKey": escHotKey != nil, "voiceHotKey": voiceHotKey != nil, "voiceShortcut": prefs.voiceShortcutLabel,
                "micStatus": VoiceCapture.micStatus.rawValue, "speechStatus": VoiceCapture.speechStatus.rawValue,
                "accessibilityTrusted": ContextReader.accessibilityTrusted]
    }

    /// Developer-only AI hooks (heykiki://dev/ai/...): previews for screenshots, and real runs without the picker.
    private func devAI(_ parts: [String], _ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func arg(_ k: String) -> String? { q.first { $0.name == k }?.value }
        switch parts.first ?? "" {
        case "ask":
            ai.devProjectOverride = arg("project").map { URL(fileURLWithPath: $0) }
            var pasted: String?
            if let f = arg("pastefile") { pasted = try? String(contentsOfFile: f, encoding: .utf8) }
            if arg("expand") != "0" { island.model.expand(pinned: true, wantsKeyFocus: false) }
            ai.submit(text: arg("text") ?? "", pasted: pasted, spoken: arg("spoken") == "1")
        case "transcribe":
            guard let f = arg("file") else { return }
            ai.devProjectOverride = arg("project").map { URL(fileURLWithPath: $0) }
            Task { @MainActor in
                do {
                    let text = try await VoiceCapture.transcribeFile(URL(fileURLWithPath: f))
                    Log.app.info("AI dev transcript: \(text, privacy: .public)")
                    if arg("run") == "1" { self.ai.submit(text: text) } else { self.ai.devShowTranscript(text) }
                } catch {
                    Log.app.error("AI dev transcribe failed: \(String(describing: error), privacy: .public)")
                    self.ai.devShowTranscript("[transcription failed: \(error)]")
                }
                self.writeDebugState()
            }
        case "approve": ai.approve()
        case "always": ai.alwaysAllow()
        case "reject": ai.reject()
        case "cancel": ai.cancel()
        case "retry": ai.retry()
        case "dismiss": ai.dismiss()
        case "type": ai.startTyping()
        case "voice": ai.toggleVoice()
        case "hold": ai.shortcutDown()
        case "release": ai.shortcutUp()
        case "view": ai.viewResult()
        case "provider": if let p = arg("kind").flatMap(ProviderKind.init(rawValue:)) { prefs.aiProvider = p }
        case "preview":
            let name = parts.dropFirst().first ?? "listening"
            if name == "background" { island.model.collapse() } else { island.model.expand(pinned: true, wantsKeyFocus: false) }
            ai.devPreview(name)
        default: break
        }
    }

    /// Developer-only rule hooks (heykiki://dev/rules/...): feed events to the rules engine without the real hardware.
    private func devRules(_ parts: [String], _ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func arg(_ k: String) -> String? { q.first { $0.name == k }?.value }
        switch parts.first ?? "" {
        case "battery":
            let pct = Int(arg("percent") ?? "29") ?? 29, prev = Int(arg("prev") ?? "31") ?? 31
            rules.handle(.battery(percent: pct, previousPercent: prev, onAC: arg("ac") == "1", previousOnAC: arg("prevac").map { $0 == "1" } ?? (arg("ac") == "1")))
        case "bluetooth": rules.handle(.bluetooth(name: arg("name") ?? "AirPods Pro", connected: arg("connected") != "0"))
        case "download": rules.handle(.download(filename: arg("name") ?? "HeyKiki.dmg"))
        case "timer": rules.handle(.timerFinished)
        case "app": rules.handle(.appOpened(name: arg("name") ?? "Xcode", bundleID: nil))
        case "wake": rules.handle(.wake)
        case "clear": rules.removeAll()
        case "run": if let r = rules.rules.first(where: { $0.id.hasPrefix(arg("id") ?? "") || $0.description.lowercased().contains((arg("text") ?? "\u{0}").lowercased()) }) { rules.execute(r, force: true) }
        default: break
        }
        writeDebugState()
    }

    /// Developer-only Pro hooks (heykiki://dev/pro/...): trigger each Pro behaviour without waiting for its real moment.
    private func devPro(_ parts: [String], _ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func arg(_ k: String) -> String? { q.first { $0.name == k }?.value }
        switch parts.first ?? "" {
        case "brief": pro.deliver(parts.dropFirst().first == "recap" ? .recap : .morning, markDone: false)
        case "speak": pro.say(arg("text") ?? "Hi, I'm Kiki.")
        case "intro": pro.hearKiki()
        case "lock": pro.devStatusOverride = .locked
        case "free-used": pro.devSetFreeUsed(Int(arg("n") ?? "0") ?? 0)
        case "trial-set": pro.devSetTrial(used: Int(arg("used") ?? "0") ?? 0, daysAgo: Double(arg("daysAgo") ?? "1") ?? 1)
        case "license": if let k = arg("key") { Task { await license.activate(k); writeDebugState() } }
        case "license-revalidate": Task { await license.revalidate(force: true); writeDebugState() }
        case "license-clear": Task { await license.deactivate(); writeDebugState() }
        case "unlock": pro.devStatusOverride = nil
        case "force-pro": pro.devStatusOverride = .active   // testing only: behave as Pro without a licence
        case "clip": if let t = arg("text") { pro.noteCopied(t) }
        case "focus":
            // A finished focus session (minutes) so streaks/coaching can be exercised.
            pro.focusFinished(.start(.focus, duration: (Double(arg("minutes") ?? "25") ?? 25) * 60))
        case "mode": pro.setMode(["deepwork": .deepWork, "winddown": .windDown][parts.dropFirst().first ?? ""] ?? .normal)
        case "promise": pro.addPromise(arg("text") ?? "send the report", due: Double(arg("in") ?? "").map { Date().addingTimeInterval($0) })
        case "meeting":
            // A meeting 5 minutes away: posts the heads-up the way the Calendar watcher would, with Kiki's spoken brief.
            let start = Date().addingTimeInterval(5 * 60)
            ProController.devMeeting = MeetingCandidate(id: "dev-pro", title: "Design sync", start: start, end: start.addingTimeInterval(1800),
                                                        link: URL(string: "https://meet.google.com/abc-defg-hij"))
            devTrigger("calendar")
        case "battery-low": devTrigger("battery", "low")
        case "timer-done": devTrigger("timer-done")
        default: break
        }
        writeDebugState()
    }

    /// Developer mode only: draws each visible HeyKiki window into a PNG under Application Support/HeyKiki/snapshots
    /// (works while the screen is locked or asleep, when screencapture cannot). Our own windows only.
    private func snapshotWindows(name: String) {
        guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent().appendingPathComponent("snapshots", isDirectory: true) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, w) in NSApp.windows.enumerated() where w.isVisible {
            guard let v = w.contentView, v.bounds.width > 1, v.bounds.height > 1,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            let kind = w is NSPanel ? "island" : "window\(i)"
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(name)-\(kind).png"))
            }
        }
    }

    /// Developer mode only: opens a throwaway window of our own, takes it full screen (a Space
    /// transition) and back, then closes it. Used to check the Island stays pinned at the notch.
    private var fullScreenTestWindow: NSWindow?
    private func runFullScreenTest() {
        guard fullScreenTestWindow == nil else { return }
        let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 400),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "HeyKiki full-screen test"
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenPrimary]
        w.backgroundColor = .systemTeal
        fullScreenTestWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { w.toggleFullScreen(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { w.toggleFullScreen(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.5) { [weak self] in
            w.close(); self?.fullScreenTestWindow = nil
        }
    }

    // MARK: URL scheme  heykiki://toggle | expand | collapse | control/<toggle|next|previous> | preferences | dev/...

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == AppIdentity.urlScheme { handle(url) }
    }

    private func handle(_ url: URL) {
        let host = url.host ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "toggle": toggleIsland()
        case "expand": island.model.expand(pinned: true, wantsKeyFocus: false)
        case "collapse": island.model.collapse()
        case "preferences", "settings":
            if let t = parts.first.flatMap(SettingsRouter.Tab.init(rawValue:)) { SettingsRouter.shared.tab = t }
            SettingsRouter.shared.scrollTarget = parts.dropFirst().first
            openPreferences()
        case "welcome", "onboarding": openOnboarding()
        case "control": if let c = parts.first.flatMap(MediaCommand.init(urlName:)) { media.perform(c) }
        case "dev":
            guard prefs.developerMode else { return }
            switch parts.first {
            case "mock-media": setMockMedia(parts.dropFirst().first != "off")
            case "assistant-demo": runAssistantDemo()
            case "ai": devAI(Array(parts.dropFirst()), url)
            case "pro": devPro(Array(parts.dropFirst()), url)
            case "rules": devRules(Array(parts.dropFirst()), url)
            #if DEBUG
            case "claude": claude.debugDecide(parts.dropFirst().first ?? ""); writeDebugState()
            #endif
            case "media":   // heykiki://dev/media/pause|play|toggle: the same path as the notch buttons
                let w = parts.dropFirst().first
                media.perform(w == "pause" ? .pause : (w == "play" ? .play : .togglePlayPause))
            case "spotify":   // heykiki://dev/spotify?q=blinding%20lights&keys=tab,return
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                                let q = items.first(where: { $0.name == "q" })?.value ?? "blinding lights"
                Task { @MainActor in
                                        do { _ = try await self.runner.perform(.playMusic(q, app: "Spotify")) } catch { Log.app.error("spotify dev: \(String(describing: error))") }
                }
            case "notice": showDemoNotice()
            case "snapshot": snapshotWindows(name: parts.dropFirst().first ?? "snap")
            case "fullscreen-test": runFullScreenTest()
            case "webtrack":
                let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if let t = q.first(where: { $0.name == "title" })?.value, let a = q.first(where: { $0.name == "artist" })?.value {
                    (media.source(named: "Spotify Web") as? SpotifyWebSource)?.devInject(title: t, artist: a)
                }
            case "state": writeDebugState()
            case "skip-ax": ContextReader.devSkipAX = parts.dropFirst().first != "off"
            case "select-all": TextInjector.devSelectAll()
            case "onboarding":
                let names: [String: OnboardingView.Page] = ["welcome": .welcome, "activities": .activities, "permissions": .permissions, "done": .done]
                if parts.dropFirst().first == "close" { onboarding.close() } else { openOnboarding(page: names[parts.dropFirst().first ?? ""] ?? .welcome) }
            case "hover": island.model.setHovering(parts.dropFirst().first != "off")
            case "closed-battery":   // heykiki://dev/closed-battery/15|off: a sample low battery for the closed notch
                closedNotch.setBattery(device: "dev", percent: parts.dropFirst().first.flatMap(Int.init))
            case "timer", "timer-pause", "timer-done", "timer-picker", "battery", "download", "calendar",
                 "volume", "clipboard", "bluetooth", "calendar-next", "calendar-start":
                devTrigger(parts[0], parts.dropFirst().first)
            default: break
            }
        default: break
        }
    }
}

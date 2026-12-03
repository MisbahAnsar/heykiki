import AppKit
import Carbon
import SwiftUI
import Combine
import EventKit
import ServiceManagement
import NudgeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var config = NudgeConfig.load()
    var prefs: NudgePreferences!
    let media = MediaCenter()
    var activities: ActivityCenter!
    var island: IslandController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey?
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    var assistant: AssistantService!
    private(set) var ai: AISessionController!
    var voiceHotKey: HotKey?
    var escHotKey: HotKey?
    let focusTimer = FocusTimerController()
    private let battery = BatteryMonitor()
    private let downloads = DownloadsWatcher()
    let calendar = CalendarWatcher()
    private let volume = VolumeWatcher()
    private let clipboard = ClipboardWatcher()
    private let bluetooth = BluetoothWatcher()
    var onboarding: OnboardingWindowController!
    private(set) var pro: ProController!
    private(set) var license: LicenseManager!
    private(set) var rules: RuleEngine!
    private(set) var runner: ActionRunner!
    var claude: ClaudeCodeController!
    let closedNotch = ClosedNotchModel()
    /// Developer mode only: the window runFullScreenTest uses.
    var fullScreenTestWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before any microphone opens: a headset input puts the headphones in call mode.
        ListenMic.holdMacMicrophone()
        prefs = NudgePreferences(config: config)
        // Light / Dark / Match macOS / Glass for every HeyKiki window and menu.
        NSApp.appearance = prefs.theme.appearance
        prefs.$theme.removeDuplicates().sink { NSApp.appearance = $0.appearance }.store(in: &cancellables)
        ContextReader.startTracking()
        // The scripted demo assistant (developer mode only) exercises the Island's demo states; real Kiki sessions run in AISessionController.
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
        // While Kiki's reply plays, pause Spotify and YouTube. YouTube is paused with the system
        // media key (the same event as the keyboard play button), never by controlling Brave.
        pro.voice.onSpeakStarted = { [weak self] in
            guard let self, self.prefs.pauseMusicWhileTalking else { return }
            self.ai.ducker.pause()
            self.ai.ducker.pauseBrowser()
        }
        let voiceFailed = pro.voice.onFailure
        pro.voice.onFailure = { [weak self] why in
            voiceFailed?(why)
            self?.ai.ducker.resumeAfterReply()
        }
        pro.voice.onFinished = { [weak self] in self?.ai.ducker.resumeAfterReply() }
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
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
        if CommandLine.arguments.contains("--register-login") {
            do {
                try SMAppService.mainApp.register()
                Log.app.info("Launch at login enabled")
            } catch {
                Log.app.error("Launch at login failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        Log.app.info("HeyKiki started (developer mode: \(self.prefs.developerMode)); server \(self.config.voiceEndpoint.absoluteString, privacy: .public)")
    }

    var wake: WakeListener?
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
        wakeTimer?.invalidate()
        ai?.cancel()
        ListenMic.restoreHeadsetInput()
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
    var devMeeting: MeetingCandidate?
    private var appliedBluetooth: Bool?

    /// The closed notch counts down to the next meeting (nothing while Calendar is off).
    func updateClosedMeeting() {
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
        // Volume HUD: CoreAudio listeners only while enabled (no polling); macOS still shows its own HUD.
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

    func timerFinished(_ t: FocusTimerState) {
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

    private func toggle(_ on: Bool, name: String, make: () -> MediaSource) {
        if on && !media.has(named: name) { media.add(make()) }
        if !on && media.has(named: name) { media.remove(named: name) }
    }

    // MARK: Public actions (menus, URL scheme)

    var developerMode: Bool { prefs.developerMode }

    func toggleIsland() { island.model.toggleFromHotKey() }
    func perform(_ c: MediaCommand) { media.perform(c) }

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
            w.isOpaque = false                           // Glass shows the desktop through the window
            w.backgroundColor = .clear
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
            handleDeveloperURL(parts, url)
        default: break
        }
    }
}

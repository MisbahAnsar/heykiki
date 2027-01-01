import AppKit
import Carbon
import SwiftUI
import Combine
import EventKit
import ServiceManagement
import NudgeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var config = NudgeConfig.load(userDeveloperMode: UserDefaults.standard.bool(forKey: SettingsKeys.developerMode))
    var prefs: NudgePreferences!
    let media = MediaCenter()
    var activities: ActivityCenter!
    var island: IslandController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey?
    private var screenHotKey: HotKey?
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
    private let audioOutput = AudioOutputWatcher()
    private let clipboard = ClipboardWatcher()
    private let bluetooth = BluetoothWatcher()
    var onboarding: OnboardingWindowController!
    private(set) var pro: ProController!
    private(set) var license: LicenseManager!
    private(set) var rules: RuleEngine!
    private(set) var runner: ActionRunner!
    let closedNotch = ClosedNotchModel()
    private var fileShelf = FileShelf()
    /// The plan the notch was last set up for; nil before the first time (launching paid is not an unlock).
    private var shownPlanTier: PlanTier?
    /// Developer mode only: the window runFullScreenTest uses.
    var fullScreenTestWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory apps have no system Edit menu; without one, ⌘V/⌘C/⌘X/⌘A/⌘Z never reach text fields.
        AppMainMenu.install(settings: #selector(openSettingsFromMenu), target: self)
        // Before any microphone opens: a headset input puts the headphones in call mode.
        ListenMic.holdMacMicrophone()
        prefs = NudgePreferences(config: config)
        // Light / Dark / Match macOS / Glass for every HeyKiki window and menu. Island stays black.
        ThemeApplier.apply(prefs.theme)
        prefs.$theme.removeDuplicates().sink { ThemeApplier.apply($0) }.store(in: &cancellables)
        applyDockPolicy(prefs.showInDock)
        prefs.$showInDock.removeDuplicates().dropFirst()
            .sink { [weak self] on in self?.applyDockPolicy(on) }.store(in: &cancellables)
        ContextReader.startTracking()
        // The scripted demo assistant (developer mode only) exercises the Island's demo states; real Kiki sessions run in AISessionController.
        assistant = prefs.developerMode ? MockAssistantService() : NoopAssistantService()
        activities = ActivityCenter(media: media, assistant: assistant, timer: focusTimer)
        ai = AISessionController(prefs: prefs)
        pro = ProController(prefs: prefs, voiceEndpoint: config.voiceEndpoint)
        ai.pro = pro
        ai.chatEndpoint = config.chatEndpoint
        ai.chatHeaders = { [weak self] in
            guard let self else { return [:] }
            return self.license.headers(for: self.config.chatEndpoint)
        }
        license = LicenseManager(base: VoiceRequest.serverBase(from: config.voiceEndpoint))
        // The record first: setting licenseActive reads its tier (a Basic key must not start out as Pro).
        pro.licenseRecord = { [weak self] in self?.license.record }
        pro.licenseActive = license.isActive
        license.onChange = { [weak self] in
            self?.pro.licenseActive = self?.license.isActive ?? false
            self?.syncIslandPlan()
        }
        pro.voice.extraHeaders = { [weak self] in
            guard let self else { return [:] }
            // Local speak uses the unlicensed preview path (test Dodo would 402 a live key).
            return self.license.headers(for: self.config.voiceEndpoint)
        }
        pro.post = { [weak self] n in
            guard let self else { return }
            // A reminder that comes due must be seen: clear a finished Kiki card that would otherwise hide it.
            if n.id.hasPrefix("reminder.") || n.id.hasPrefix("promise."), self.ai.snapshot.stage.isTerminal { self.ai.dismiss() }
            self.activities.post(n)
        }
        pro.meetingsProvider = { [weak self] day in self?.calendar.meetings(on: day) ?? [] }
        ai.meetingsProvider = { [weak self] day in self?.calendar.meetings(on: day) ?? [] }
        ai.nowPlaying = { [weak self] in self?.media.nowPlaying }
        pro.nextMeeting = { [weak self] in self?.calendar.next }
        pro.startFocus = { [weak self] mins in self?.startTimer(.focus, minutes: mins) }
        pro.stopFocus = { [weak self] in self?.focusTimer.stop() }
        pro.isOnboardingVisible = { [weak self] in self?.onboarding.isVisible ?? false }
        activities.onNoticePosted = { [weak self] n in self?.pro.noticePosted(n) }
        // Kiki Rules + Mac control
        runner = ActionRunner()
        runner.pro = pro
        runner.preferredMusicApp = { [weak self] in
            guard let self else { return nil }
            let pref = PreferredMusicApp.resolved(
                preference: self.prefs.preferredMusicApp,
                spotifyPresent: SpotifySource.isInstalled, musicPresent: MusicSource.isInstalled,
                spotifyRunning: SpotifySource.isRunningNow, musicRunning: MusicSource.isRunningNow)
            return pref == .music ? "Music" : "Spotify"
        }
        runner.post = { [weak self] n in self?.activities.post(n) }
        runner.media = { [weak self] c in self?.media.perform(c) }
        runner.ducker = ai.ducker
        ai.ducker.isSpeaking = { [weak self] in self?.pro.voice.isSpeaking ?? false }
        ai.ducker.notchIsPlaying = { [weak self] in self?.media.nowPlaying?.isPlaying ?? false }
        ai.ducker.notchCommand = { [weak self] c in self?.media.perform(c) }
        // While Kiki's reply plays, pause Spotify and YouTube. YouTube is paused with the system
        // media key (the same event as the keyboard play button), never by controlling the browser.
        pro.voice.onSpeakStarted = { [weak self] in
            guard let self else { return }
            let overMusic = self.ai.ducker.takeLeaveMusic()
            guard self.prefs.pauseMusicWhileTalking, !overMusic else { return }
            self.ai.ducker.pause()
            self.ai.ducker.pauseOtherApps()
            self.ai.replyStarted()
        }
        let voiceFailed = pro.voice.onFailure
        pro.voice.onFailure = { [weak self] why in
            voiceFailed?(why)
            self?.ai.ducker.releaseAnswerHold()
            self?.ai.ducker.resumeAfterReply()
        }
        pro.voice.onFinished = { [weak self] in
            self?.ai.ducker.resumeAfterReply()
            self?.ai.maybeOfferFollowUp()
        }
        runner.startTimer = { [weak self] m in self?.startTimer(.focus, minutes: m) }
        rules = RuleEngine()
        rules.runner = runner
        rules.isActive = { [weak self] in self?.pro.isUnlocked ?? false }
        rules.nextMeeting = { [weak self] in self?.calendar.next }
        ai.rules = rules
        KikiTry.submit = { [weak self] text in
            guard let self else { return }
            if Activation.isRequired(self.pro.planTier) { self.showActivation(); return }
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
        ai.onChange = { [weak self] snap in
            self?.activities.setSession(snap)
            self?.updateEscHotKey()
            if snap.stage.isTerminal || snap.stage == .idle { self?.island?.offerPendingMonitor() }
            else { self?.island?.deferDisplayAsk() }
            guard let self, self.island.model.opensPanel else { return }
            self.island.model.panelStatus = snap.doing?.line ?? "Thinking\u{2026}"
            self.island.model.panelSymbol = snap.doing?.symbol
            if snap.stage.isTerminal {
                self.island.model.panelThinking = false
                self.island.model.panelAnswer = snap.result?.body ?? snap.errorMessage ?? ""
                self.island.model.panelIsAnswer = snap.result?.isAnswer == true
                self.island.model.panelNeedsScreen = snap.result?.needsScreenAccess == true
                self.island.model.panelScreenNote = snap.result?.screenAccessNote
                self.island.model.panelChoices = snap.result?.choices ?? []
                self.island.model.panelOffer = snap.result?.offer != nil
                self.island.model.panelSources = snap.result?.sources ?? []
            } else if snap.stage == .idle {
                self.island.model.panelThinking = false
            } else if self.island.model.panelThinking, !snap.stage.isBusy {
                // Listening / typing / approval are not "Thinking…".
                self.island.model.panelThinking = false
            }
        }
        media.onNotice = { [weak self] n in self?.activities.post(n) }
        focusTimer.onFinish = { [weak self] t in self?.timerFinished(t) }
        battery.onEvent = { [weak self] e in self?.activities.post(Self.batteryNotice(e)) }
        downloads.onFile = { [weak self] url in
            self?.activities.post(Self.downloadNotice(url))
            self?.rules.handle(.download(filename: url.lastPathComponent))
        }
        calendar.onMeeting = { [weak self] n in
            guard let self else { return }
            // A meeting heads-up must be seen: clear a finished Kiki card that would otherwise hide it (as reminders do).
            if self.ai.snapshot.stage.isTerminal { self.ai.dismiss() }
            self.activities.post(n)
        }
        clipboard.onClip = { [weak self] n in self?.activities.post(n) }
        clipboard.onText = { [weak self] t in self?.pro.noteCopied(t) }
        bluetooth.onEvent = { [weak self] n in self?.activities.post(n) }
        volume.onChange = { [weak self] level, muted in self?.volumeChanged(level: level, muted: muted) }
        audioOutput.onSwitch = { [weak self] n in self?.activities.post(n) }
        audioOutput.start()
        onboarding = OnboardingWindowController(prefs: prefs)
        onboarding.license = license
        onboarding.pro = pro
        onboarding.permissions.onRefresh = { [weak self] in self?.recheckPermissionGatedActivities() }
        onboarding.onClosed = { [weak self] in self?.pro.introduceIfNeeded() }
        // After the tour: the app if a plan is active, otherwise nothing.
        onboarding.onFinished = { [weak self] in
            guard let self, Activation.settingsAllowed(self.pro.planTier) else { return }
            self.openSettingsOrActivation()
        }
        DistributedNotificationCenter.default().addObserver(
            forName: SingleInstance.reopenNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleReopen() }
        }

        let model = IslandViewModel(prefs: prefs, activities: activities, closed: closedNotch)
        model.hasPlan = { [weak self] in self?.pro.hasPlan ?? false }
        model.onNeedsPlan = { [weak self] in self?.showActivation() }
        pro.voice.$isSpeaking.removeDuplicates()
            .sink { [weak self] on in self?.closedNotch.setSpeaking(on) }.store(in: &cancellables)
        let reply = ReplyActions(
            copy: { [weak self] in self?.ai.copyAnswer() },
            insert: { [weak self] in self?.ai.insertAnswer() ?? false },
            saveNote: { [weak self] done in
                Task { @MainActor in done(await self?.ai.saveAnswerNote() ?? false) }
            })
        // The address is checked once more on the way out (`WebSource.link`).
        let openSource: (WebSource) -> Void = { source in if let link = source.link { NSWorkspace.shared.open(link) } }
        let actions = IslandActions(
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
                openPlan: { [weak self] in
                    self?.ai.dismiss()
                    SettingsRouter.shared.tab = .pro
                    self?.openPreferences()
                },
                submit: { [weak self] t in self?.ai.submit(text: t) },
                cancel: { [weak self] in self?.ai.cancel() },
                approve: { [weak self] in self?.ai.approve() },
                alwaysAllow: { [weak self] in self?.ai.alwaysAllow() },
                reject: { [weak self] in self?.ai.reject() },
                retry: { [weak self] in self?.ai.retry() },
                dismiss: { [weak self] in self?.ai.dismiss() },
                viewResult: { [weak self] in self?.ai.viewResult() },
                reply: reply,
                pickChoice: { [weak self] i in self?.ai.pickChoice(i) },
                answerOffer: { [weak self] yes in self?.ai.answerOffer(yes) },
                openScreenSettings: { ScreenGrabber.openSettings() },
                openSource: openSource,
                            holdDismiss: { [weak self] held in self?.ai.holdAutoDismiss(held) }),
            commandPanel: CommandPanelActions(
                ask: { [weak self] text, seeScreen in self?.askFromPanel(text, seeScreen: seeScreen) },
                reply: reply,
                pickChoice: { [weak self] i in self?.askFromPanel("open option \(i + 1)") },
                answerOffer: { [weak self] yes in self?.askFromPanel(yes ? "yes" : "no") },
                openSource: openSource,
                openScreenSettings: { ScreenGrabber.openSettings() },
                startVoice: { [weak self] in self?.ai.startVoice() },
                openPlan: { [weak self] in
                    SettingsRouter.shared.tab = .pro
                    self?.openPreferences()
                },
                openSettings: { [weak self] in self?.openPreferences() },
                performMedia: { [weak self] in self?.media.perform($0) },
                startTimer: { [weak self] m in self?.startTimer(.focus, minutes: m) },
                toggleTimer: { [weak self] in self?.focusTimer.togglePause() },
                stopTimer: { [weak self] in self?.focusTimer.stop() },
                copySaved: { item in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.text, forType: .string)
                },
                deleteSaved: { [weak self] item in
                    SavedNotes.delete(id: item.id)
                    if item.id.hasPrefix("rem-") {
                        self?.pro.deleteReminder(id: String(item.id.dropFirst(4)))
                    }
                },
                nowPlaying: { [weak self] in self?.media.nowPlaying },
                timer: { [weak self] in self?.focusTimer.state },
                saved: { [weak self] in
                    SavedNotes.combined(reminders: self?.pro.reminders ?? [], promises: self?.pro.promises ?? [])
                },
                isPro: { [weak self] in self?.pro.isUnlocked ?? false },
                chatsLeft: { [weak self] in
                    guard let self, self.pro.isBasic else { return nil }
                    return "Basic · \(PlanCatalog.basicChatPerDay) AI chats a day, \(PlanCatalog.basicChatPerMonth.formatted()) a month"
                },
                history: { [weak self] in self?.ai.chatLog.entries ?? [] },
                clearHistory: { [weak self] in self?.ai.clearChatHistory() },
                dropFiles: { [weak self] urls in self?.handleDroppedFiles(urls) },
                openFile: { path in NSWorkspace.shared.open(URL(fileURLWithPath: path)) },
                revealFile: { path in NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) },
                removeFile: { [weak self] path in self?.removeShelfFile(path) },
                clearShelf: { [weak self] in self?.clearFileShelf() }),
            chooseDisplay: { [weak self] monitor in self?.island.answerDisplayAsk(monitor: monitor) })
        island = IslandController(model: model, prefs: prefs, actions: actions)
        // The panel reads the history when it draws: redraw it when a chat is added or the history is cleared.
        ai.onChatLogChange = { [weak model] in model?.objectWillChange.send() }
        pro.onEraseMemory = { [weak self] in self?.ai.clearChatHistory() }
        syncIslandPlan()
        pro.$status.removeDuplicates()
            // The value, not pro.planTier: @Published calls this before the property changes.
            .sink { [weak self] s in self?.syncIslandPlan(s.tier) }
            .store(in: &cancellables)
        island.onKeyCommand = { [weak self] in self?.media.perform($0) }
        island.aiSessionActive = { [weak self] in self?.ai.isActive ?? false }
        island.onAIEscape = { [weak self] in self?.aiEscape() }
        island.onFilesDropped = { [weak self] urls in self?.handleDroppedFiles(urls) }
        loadFileShelf()
        ai.onShelfRequest = { [weak self] req in self?.answerShelfRequest(req) ?? "Your shelf is empty." }
        ai.onReaction = { [weak self] reaction in self?.closedNotch.setReaction(reaction) }
        island.show()
        pro.keepCannedVoiceReady()
        ai.isIslandExpanded = { [weak self] in self?.island.model.presentation == .expanded }
        ai.onNeedsAttention = { [weak self] in
            guard let self else { return }
            if self.island.model.opensPanel { return }
            let typing = self.ai.snapshot.typing
            if self.island.model.presentation != .expanded || typing {
                self.island.model.expand(pinned: true, wantsKeyFocus: typing)
            }
        }
        // Esc is grabbed system-wide only while a session can be cancelled (listening … approval), or while a finished
        // answer is open in the Island (it isn't key, so Esc wouldn't reach it otherwise).
        ai.onCancellableChange = { [weak self] _ in self?.updateEscHotKey() }
        // Transient notices wait while the user is looking at expanded music or a timer.
        model.$presentation.removeDuplicates()
            .sink { [weak self] p in
                self?.activities.setHoldTransient(p == .expanded)
                if p != .expanded { self?.ai.islandCollapsed() }
                self?.updateEscHotKey()
            }
            .store(in: &cancellables)

        applySourcePreferences()
        prefs.objectWillChange.debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySourcePreferences() }.store(in: &cancellables)

        statusItem = StatusItemController(app: self, media: media, prefs: prefs)
        statusItem.setActivationRequired(Activation.isRequired(pro.planTier))
        // One Sparkle updater for the process (menu bar + Settings › About).
        _ = UpdateController.shared
        hotKey = HotKey { [weak self] in self?.island.model.toggleFromHotKey() }
        if hotKey == nil { Log.app.error("Could not register ⌃⌥N hotkey (in use by another app?)") }
        if ScreenVision.isEnabled {
            screenHotKey = HotKey(keyCode: UInt32(kVK_ANSI_S)) { [weak self] in self?.askAboutScreen() }
            if screenHotKey == nil { Log.app.error("Could not register ⌃⌥S hotkey (in use by another app?)") }
        }
        setUpWakeWord()
        applyVoiceShortcut()
        prefs.$aiVoiceShortcut.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyVoiceShortcut() } }.store(in: &cancellables)

        if CommandLine.arguments.contains("--preview") && prefs.developerMode { setMockMedia(true) }
        // A short welcome tour on first launch and until HeyKiki is unlocked (also in the menu bar and Settings).
        if MoveToApplications.offerIfNeeded() { return }
        let tourPending = OnboardingPlan.shouldShow(completedVersion: prefs.onboardingCompletedVersion)
        if !CommandLine.arguments.contains("--skip-onboarding"),
           let page = Activation.launchPage(tourPending: tourPending, hasSavedLicense: license.record != nil,
                                            tier: pro.planTier) {
            openOnboarding(page: page)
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
        Log.app.info("HeyKiki started (developer mode: \(self.prefs.developerMode)); server \(self.config.voiceEndpoint.absoluteString, privacy: .public) chat \(self.config.chatEndpoint.absoluteString, privacy: .public)")
    }

    var wake: WakeListener?

    /// Hands-free "Hey Kiki": `HandsFreeCoordinator` owns the wake listener and starts and stops it on events
    /// (setting, session stage, Kiki speaking, lock, sleep, audio device changes). No polling timer.
    private func setUpWakeWord() {
        wake = HandsFreeCoordinator.install(app: self).listener
    }

    private func applyVoiceShortcut() {
        voiceHotKey?.invalidate(); voiceHotKey = nil
        guard prefs.aiVoiceShortcut else { prefs.voiceShortcutLabel = "mic button"; prefs.voiceShortcutNote = ""; return }
        // Hold to talk, let go to send. A quick tap works like a switch: it keeps listening and finishes on silence.
        func register(_ key: Int, _ mods: Int) -> HotKey? {
            HotKey(keyCode: UInt32(key), modifiers: UInt32(mods), onRelease: { [weak self] in self?.ai.shortcutUp() }) { [weak self] in
                guard let self else { return }
                if Activation.isRequired(self.pro.planTier) { self.showActivation() } else { self.ai.shortcutDown() }
            }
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

    /// Registers the system-wide Esc only while it has something to do: a session that can be cancelled, or a finished
    /// answer on screen in the expanded Island.
    private func updateEscHotKey() {
        guard let ai, let island else { return }
        let stage = ai.snapshot.stage
        let cancellable = stage.isActive && !stage.isTerminal
        let answerOpen = stage.isTerminal && island.model.presentation == .expanded
        let wanted = cancellable || answerOpen
        if wanted, escHotKey == nil {
            escHotKey = HotKey(keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in self?.aiEscape() }
        } else if !wanted, escHotKey != nil {
            escHotKey?.invalidate(); escHotKey = nil
        }
    }

    /// Esc: cancel a running session immediately; on a finished one, close it.
    private func aiEscape() {
        guard ai.isActive else { island.model.collapse(); return }
        if ai.snapshot.stage.isTerminal { ai.dismiss(); island.model.collapse() } else { ai.cancel() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ai?.cancel()
        ListenMic.restoreHeadsetInput()
        voiceHotKey?.invalidate()
        escHotKey?.invalidate()
        hotKey?.invalidate()
        screenHotKey?.invalidate()
        media.stopAll()
        island?.teardown()
    }

    /// Shows or hides the notch for the plan, and confirms the moment a key unlocks it.
    private func syncIslandPlan(_ newTier: PlanTier? = nil) {
        guard let island else { return }
        let tier = newTier ?? pro.planTier
        let previous = shownPlanTier
        shownPlanTier = tier
        island.model.setPlan(active: PlanChrome.showsIsland(tier), isPro: PlanChrome.showsVoiceAsk(tier))
        statusItem?.setActivationRequired(Activation.isRequired(tier))
        // Losing the plan closes Settings: without one, the welcome tour is the only window.
        if Activation.isRequired(tier), let w = preferencesWindow, w.isVisible || w.isMiniaturized {
            w.close()
            // On the next turn: the new plan status is published before it is stored.
            DispatchQueue.main.async { [weak self] in self?.showActivation() }
        }
        guard Activation.justUnlocked(from: previous, to: tier) else { return }
        activities.post(IslandNotice(id: "activated", symbol: "checkmark.seal.fill", title: Activation.unlockedTitle(tier),
                                     subtitle: Activation.unlockedText, tone: .positive, duration: 6, isTransient: false))
        // Kiki's one-time hello, once the confirmation has had its moment (the tour calls it itself on close).
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in self?.pro.introduceIfNeeded() }
    }

    /// The welcome tour where a key is entered: the only way in without a plan.
    func showActivation() {
        if onboarding.bringForward() { return }
        let tourPending = OnboardingPlan.shouldShow(completedVersion: prefs.onboardingCompletedVersion)
        openOnboarding(page: tourPending ? .meet : .plan)
    }

    @objc private func openSettingsFromMenu() { openSettingsOrActivation() }

    private func openSettingsOrActivation() {
        if Activation.isRequired(pro.planTier) { showActivation(); return }
        SettingsRouter.shared.tab = .general
        openPreferences()
    }

    private func applySourcePreferences() {
        toggle(prefs.spotifyEnabled, name: "Spotify") { SpotifySource() }
        let enhanced = prefs.spotifyWebEnhanced, lookup = prefs.artworkLookup
        toggle(prefs.appleMusicEnabled, name: "Music") { MusicSource() }
        (media.source(named: "Music") as? MusicSource)?.artworkLookup = lookup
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
        guard prefs.calendarEnabled else { return }
        let granted = CalendarAccess.isGranted
        if (CalendarWatcher.status == .denied || CalendarWatcher.status == .waiting), granted {
            calendar.stop(); calendar.start()
        } else if CalendarWatcher.status == .active, !granted {
            calendar.stop(); calendar.start(requestIfNeeded: false)
        }
    }

    func openOnboarding(page: OnboardingView.Page = .meet) {
        // An open tour comes forward where it is; rebuilding it would start it over.
        if page == .meet && onboarding.bringForward() { return }
        onboarding.show(page: page)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleReopen()
        return false
    }

    private func handleReopen() {
        if onboarding.isVisible { NSApp.activate(ignoringOtherApps: true); return }
        let tourPending = OnboardingPlan.shouldShow(completedVersion: prefs.onboardingCompletedVersion)
        switch Activation.destination(tourPending: tourPending, tier: pro.planTier) {
        case .tour: openOnboarding()
        case .activation, .settings: openSettingsOrActivation()
        }
    }

    private func applyDockPolicy(_ show: Bool) {
        NSApp.setActivationPolicy(show ? .regular : .accessory)
        if show { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: Activities

    func startTimer(_ kind: FocusTimerState.Kind, minutes: Int) {
        guard prefs.focusTimerEnabled, !Activation.isRequired(pro.planTier) else { return }
        if kind == .focus && minutes != 25 { prefs.customTimerMinutes = minutes }
        focusTimer.start(kind, minutes: Double(minutes))
        if !island.model.opensPanel { island.model.collapse() }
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

    /// Return in the panel's Ask box.
    func askFromPanel(_ text: String, seeScreen: Bool = false) {
        island.model.panelThinking = true
        island.model.panelAnswer = ""
        island.model.panelIsAnswer = false
        island.model.panelNeedsScreen = false
        island.model.panelChoices = []
        island.model.panelOffer = false
        island.model.panelSources = []
        ai.submit(text: text, seeScreen: seeScreen)
    }

    /// ⌃⌥S: the Ask tab with "See screen" on.
    func askAboutScreen() {
        guard ScreenVision.isEnabled else { return }
        guard !Activation.isRequired(pro.planTier) else { showActivation(); return }
        // The app you're in now, before the panel opens.
        island.model.panelSeeScreen = true
        island.model.panelTab = .ask
        if !island.model.opensPanel || island.model.presentation != .expanded {
            island.model.expand(pinned: true, wantsKeyFocus: true, panel: true)
        }
    }

    func openPreferences() {
        // Every way into Settings ends here, so this is where a Mac without a plan is turned back.
        guard Activation.settingsAllowed(pro.planTier) else { showActivation(); return }
        if preferencesWindow == nil {
            let view = PreferencesView(prefs: prefs, permissions: onboarding.permissions, pro: pro, license: license, rules: rules,
                                       showTour: { [weak self] in self?.openOnboarding() })
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: PreferencesView.size),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: view)
            w.title = "HeyKiki Settings"
            w.isMovableByWindowBackground = true
            w.isOpaque = false                           // Glass shows the desktop through the window
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            w.appearance = prefs.theme.appearance
            w.useStandardControls(minContent: PreferencesView.size)
            w.setContentSize(PreferencesView.size)
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onboarding.permissions.stopPolling(owner: "settings") }
            }
            preferencesWindow = w
        }
        if SettingsRouter.shared.tab == .permissions { onboarding.permissions.startPolling(owner: "settings") }
        presentPreferences()
    }

    /// Accessory apps can lose key status when Settings is opened from the status menu or a URL.
    /// Activate and make the window key so typing and ⌘V work immediately.
    private func presentPreferences() {
        guard let w = preferencesWindow else { return }
        // Opening it centres it; a window that is already up stays where the user put it.
        if !w.isVisible && !w.isMiniaturized { w.centerOnScreen() }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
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
        case "expand":
            if Activation.isRequired(pro.planTier) { showActivation() }
            else { island.model.expand(pinned: true, wantsKeyFocus: false) }
        case "collapse": island.model.collapse()
        case "preferences", "settings":
            if let t = parts.first.flatMap(SettingsRouter.Tab.resolve) { SettingsRouter.shared.tab = t }
            SettingsRouter.shared.scrollTarget = parts.dropFirst().first
            openPreferences()
        case "welcome", "onboarding": openOnboarding()
        case "control": if let c = parts.first.flatMap(MediaCommand.init(urlName:)) { media.perform(c) }
        case "dev":
            guard AppIdentity.takesDeveloperURLs(developerMode: prefs.developerMode, info: Bundle.main.infoDictionary) else { return }
            let keyFile = NudgeConfig.defaultFileURL?.deletingLastPathComponent().appendingPathComponent(AppIdentity.developerKeyFile)
            guard AppIdentity.hasDeveloperKey(url, key: keyFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }) else {
                Log.app.info("Developer link ignored: it has no key. Open it with scripts/dev.sh.")
                return
            }
            handleDeveloperURL(parts, url)
        default: break
        }
    }
}

// MARK: - Notch File Shelf

extension AppDelegate {
    private static let shelfFile = "shelf.json"

    func loadFileShelf() {
        var loaded = ProStore.load(FileShelf.self, Self.shelfFile) ?? FileShelf()
        if loaded.forgetMissing() > 0 { ProStore.save(loaded, Self.shelfFile) }
        fileShelf = loaded
        island.model.shelfFiles = fileShelf.paths
    }

    func handleDroppedFiles(_ urls: [URL]) {
        guard pro.hasPlan else { showActivation(); return }
        let paths = urls.filter { $0.isFileURL }.map { $0.path }
        guard !paths.isEmpty else { return }
        _ = fileShelf.forgetMissing()
        let drop = fileShelf.add(paths)
        ProStore.save(fileShelf, Self.shelfFile)
        island.model.shelfFiles = fileShelf.paths
        island.model.showShelfNote(FileShelf.describe(drop))
        island.model.openFilesTab()
    }

    func removeShelfFile(_ path: String) {
        if fileShelf.remove(path) {
            ProStore.save(fileShelf, Self.shelfFile)
            island.model.shelfFiles = fileShelf.paths
        }
    }

    func clearFileShelf() {
        fileShelf.clear()
        ProStore.save(fileShelf, Self.shelfFile)
        island.model.shelfFiles = []
        island.model.shelfNote = nil
    }

    func answerShelfRequest(_ request: ShelfRequest) -> String {
        guard pro.hasPlan else { showActivation(); return "Activate a plan to use the file shelf." }
        _ = fileShelf.forgetMissing()
        island.model.shelfFiles = fileShelf.paths
        switch request {
        case .clear:
            guard !fileShelf.isEmpty else {
                return "Your shelf is already empty."
            }
            clearFileShelf()
            return "Done, your shelf is empty. The files themselves are still where they were."
        case .hide:
            island.model.collapse()
            return "Okay."
        case .show:
            guard !fileShelf.isEmpty else {
                return "Your shelf is empty. Drag a file to the notch and I'll keep it there."
            }
            island.model.openFilesTab()
            return "Here " + (fileShelf.count == 1 ? "is your file." : "are your " + FileShelf.label(for: fileShelf.count) + ".")
        }
    }
}

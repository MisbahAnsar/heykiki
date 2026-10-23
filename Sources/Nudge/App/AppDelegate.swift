import AppKit
import SwiftUI
import Combine
import ServiceManagement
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
    let focusTimer = FocusTimerController()
    private let battery = BatteryMonitor()
    private let downloads = DownloadsWatcher()
    private let calendar = CalendarWatcher()

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs = NudgePreferences(config: config)
        // AI: no live provider yet. Developer mode uses the scripted mock to exercise the UI states.
        assistant = prefs.developerMode ? MockAssistantService() : NoopAssistantService()
        activities = ActivityCenter(media: media, assistant: assistant, timer: focusTimer)
        media.onNotice = { [weak self] n in self?.activities.post(n) }
        focusTimer.onFinish = { [weak self] t in self?.timerFinished(t) }
        battery.onEvent = { [weak self] e in self?.activities.post(Self.batteryNotice(e)) }
        downloads.onFile = { [weak self] url in self?.activities.post(Self.downloadNotice(url)) }
        calendar.onMeeting = { [weak self] n in self?.activities.post(n) }

        let model = IslandViewModel(prefs: prefs, activities: activities)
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
            customMinutes: { [weak self] in self?.prefs.customTimerMinutes ?? 15 })
        island = IslandController(model: model, prefs: prefs, actions: actions)
        island.onKeyCommand = { [weak self] in self?.media.perform($0) }
        island.show()
        // Transient notices wait while the user is looking at expanded music or a timer.
        model.$presentation.removeDuplicates()
            .sink { [weak self] p in self?.activities.setHoldTransient(p == .expanded) }
            .store(in: &cancellables)

        applySourcePreferences()
        prefs.objectWillChange.debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySourcePreferences() }.store(in: &cancellables)

        statusItem = StatusItemController(app: self, media: media, prefs: prefs)
        hotKey = HotKey { [weak self] in self?.island.model.toggleFromHotKey() }
        if hotKey == nil { Log.app.error("Could not register ⌃⌥N hotkey (in use by another app?)") }

        if CommandLine.arguments.contains("--preview") && prefs.developerMode { setMockMedia(true) }
        Log.app.info("Nudge started (developer mode: \(self.prefs.developerMode))")
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey?.invalidate()
        media.stopAll()
        island?.teardown()
    }

    private func applySourcePreferences() {
        toggle(prefs.spotifyEnabled, name: "Spotify") { SpotifySource() }
        let enhanced = prefs.spotifyWebEnhanced
        toggle(prefs.spotifyWebEnabled, name: "Spotify Web") { SpotifyWebSource(enhanced: enhanced) }
        (media.source(named: "Spotify Web") as? SpotifyWebSource)?.enhanced = enhanced
        applyActivityPreferences()
    }

    private func applyActivityPreferences() {
        if !prefs.focusTimerEnabled && focusTimer.state != nil { focusTimer.stop() }
        if prefs.batteryEnabled { battery.start() } else { battery.stop() }
        if prefs.downloadsEnabled { downloads.start() } else { downloads.stop() }
        if prefs.calendarEnabled { calendar.start() } else { calendar.stop() }
    }

    // MARK: Activities

    func startTimer(_ kind: FocusTimerState.Kind, minutes: Int) {
        guard prefs.focusTimerEnabled else { return }
        if kind == .focus && minutes != 25 { prefs.customTimerMinutes = minutes }
        focusTimer.start(kind, minutes: Double(minutes))
        island.model.collapse()
    }

    private func timerFinished(_ t: FocusTimerState) {
        let length = t.total >= 60 ? "\(Int((t.total / 60).rounded())) min" : "\(Int(t.total.rounded())) s"
        activities.post(IslandNotice(symbol: t.kind == .focus ? "checkmark.circle.fill" : "cup.and.saucer.fill",
                                     title: t.kind == .focus ? "Focus session complete" : "Break's over",
                                     subtitle: t.kind == .focus ? "\(length) done · time for a break" : "Ready when you are",
                                     tone: .positive, duration: 6, isTransient: true))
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

    /// Developer-only triggers for screenshots/tests (nudge://dev/... and the Developer menu).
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
            // A sample file inside Nudge's own support folder (never the user's Downloads).
            guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("Quarterly-report-sample.pdf")
            if !FileManager.default.fileExists(atPath: f.path) { try? Data("%PDF-1.4\n% Nudge sample\n".utf8).write(to: f) }
            activities.post(Self.downloadNotice(f))
        case "calendar":
            let start = Date().addingTimeInterval(5 * 60)
            activities.post(CalendarWatcher.notice(title: "Design sync (sample)", start: start,
                                                   time: start.formatted(date: .omitted, time: .shortened),
                                                   link: URL(string: "https://meet.google.com/abc-defg-hij")))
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
        activities.post(IslandNotice(symbol: "bell.fill", title: "Design review in 5 minutes", subtitle: "Room 4 · Nudge demo"))
    }

    func openPreferences() {
        if preferencesWindow == nil {
            let view = PreferencesView(prefs: prefs, assistantConfig: config.assistant)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Nudge Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            preferencesWindow = w
        }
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
            "spotifyInstalled": SpotifySource.isInstalled, "spotifyRunning": SpotifySource.isRunningNow, "braveRunning": SpotifyWebSource.isBraveRunning, "braveAutomationDenied": SpotifyWebSource.lastAutomationDenied, "braveJavaScript": SpotifyWebSource.lastJSStatus.rawValue, "mediaKeysPermission": MediaKeys.hasPermission,
            "timer": focusTimer.state.map { ["kind": $0.kind.rawValue, "remaining": $0.remaining(), "running": $0.isRunning] as [String: Any] } ?? NSNull(),
            "battery": BatteryMonitor.read().map { ["percent": $0.percent, "onAC": $0.onAC, "charging": $0.isCharging] as [String: Any] } ?? NSNull(),
            "downloads": "\(DownloadsWatcher.status)", "calendar": "\(CalendarWatcher.status)",
            "activity": activities.current?.transitionKey ?? "none", "screens": NSScreen.screens.map { $0.localizedName },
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

    // MARK: URL scheme  nudge://toggle | expand | collapse | control/<toggle|next|previous> | preferences | dev/...

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "nudge" { handle(url) }
    }

    private func handle(_ url: URL) {
        let host = url.host ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "toggle": toggleIsland()
        case "expand": island.model.expand(pinned: true, wantsKeyFocus: false)
        case "collapse": island.model.collapse()
        case "preferences", "settings": openPreferences()
        case "control": if let c = parts.first.flatMap(MediaCommand.init(urlName:)) { media.perform(c) }
        case "dev":
            guard prefs.developerMode else { return }
            switch parts.first {
            case "mock-media": setMockMedia(parts.dropFirst().first != "off")
            case "assistant-demo": runAssistantDemo()
            case "notice": showDemoNotice()
            case "state": writeDebugState()
            case "hover": island.model.setHovering(parts.dropFirst().first != "off")
            case "timer", "timer-pause", "timer-done", "timer-picker", "battery", "download", "calendar":
                devTrigger(parts[0], parts.dropFirst().first)
            default: break
            }
        default: break
        }
    }
}

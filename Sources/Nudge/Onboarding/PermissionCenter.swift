import AppKit
import AVFoundation
import Speech
import EventKit
import Carbon
import ApplicationServices
import Combine
import UserNotifications
import NudgeCore

/// Live status + "Grant" for every permission HeyKiki uses. Reads never prompt; only `grant` does.
/// Polls (cheaply, off the main thread for Apple Events) only while a coach screen is visible.
@MainActor
final class PermissionCenter: ObservableObject {
    @Published private(set) var states: [PermissionKind: PermissionState] = [:]
    /// Called after each refresh so watchers (Bluetooth, Calendar) can pick up a new answer.
    var onRefresh: (() -> Void)?
    private var timer: Timer?
    private var pollers: Set<String> = []
    private var automationInFlight = false
    private var calendarAskInFlight = false

    init() {
        // Coming back from System Settings (or any app): re-read the answers, since a grant made there while we ran
        // is invisible to EventKit's cached status until it is asked again.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    static let spotifyID = "com.spotify.client"
    static let musicID = "com.apple.Music"
    /// Posted when any permission answer changes (watchers re-check right away instead of waiting).
    static let didChange = Notification.Name("lol.heykiki.app.permissionsChanged")
    static let braveID = "com.brave.Browser"

    /// Live status while a permissions screen is visible. `owner` lets the tour and Settings poll independently.
    func startPolling(owner: String = "tour") {
        pollers.insert(owner)
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopPolling(owner: String = "tour") {
        pollers.remove(owner)
        guard pollers.isEmpty else { return }
        timer?.invalidate(); timer = nil
    }

    /// Permissions still waiting on the user (for the Settings sidebar badge).
    func pendingCount(_ kinds: [PermissionKind] = PermissionKind.allCases.filter { $0 != .screenRecording }) -> Int {
        kinds.filter { k in
            let s = states[k] ?? .notDetermined
            return s == .notDetermined || s == .denied
        }.count
    }

    func refresh() {
        var s = states
        s[.accessibility] = AXIsProcessTrusted() ? .granted : .notDetermined
        s[.microphone] = Self.map(AVCaptureDevice.authorizationStatus(for: .audio))
        s[.speech] = Self.map(SFSpeechRecognizer.authorizationStatus())
        s[.calendar] = CalendarAccess.current
        s[.bluetooth] = BluetoothWatcher.authorization
        s[.screenRecording] = ScreenGrabber.isAllowed ? .granted : .notDetermined
        if s != states { states = s; NotificationCenter.default.post(name: Self.didChange, object: nil) }
        refreshNotifications()
        refreshAutomation()
        onRefresh?()
        recheckCalendar()
    }

    /// EventKit keeps its first answer for the life of the process, so a change made in System Settings while the app
    /// runs is not seen in its status: a grant after a refusal, or access turned off. Asking again shows no prompt
    /// once the person has decided, and answers with the live state.
    private func recheckCalendar() {
        guard CalendarAccess.canRecheck, !calendarAskInFlight else { return }
        calendarAskInFlight = true
        EKEventStore().requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.calendarAskInFlight = false
                    let before = CalendarAccess.current
                    CalendarAccess.record(granted)
                    if CalendarAccess.current != before { self.refresh() }
                }
            }
        }
    }

    private func refreshNotifications() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let mapped: PermissionState
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: mapped = .granted
            case .denied: mapped = .denied
            default: mapped = .notDetermined
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    var s = self.states
                    if s[.notifications] != mapped {
                        s[.notifications] = mapped
                        self.states = s
                        NotificationCenter.default.post(name: Self.didChange, object: nil)
                    }
                }
            }
        }
    }

    private func refreshAutomation() {
        guard !automationInFlight else { return }
        automationInFlight = true
        let targets: [(PermissionKind, String)] = [
            (.automationSpotify, Self.spotifyID), (.automationMusic, Self.musicID), (.automationBrave, Self.braveID),
        ]
        let installed = targets.map { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.1) != nil }
        let running = targets.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.1).isEmpty }
        DispatchQueue.global(qos: .utility).async {
            var out: [PermissionKind: PermissionState] = [:]
            for (i, t) in targets.enumerated() {
                if !installed[i] { out[t.0] = .unavailable; continue }
                if !running[i] {
                    // macOS can only answer for a running app. A grant seen earlier (kept across launches) still counts
                    // as allowed; otherwise ask the user to open the app. Nothing is launched to check.
                    out[t.0] = AppleScriptRunner.rememberedAllowed(t.1) ? .granted : .needsAppRunning
                    continue
                }
                let live = AutomationStatus.state(osStatus: Self.determineAutomation(bundleID: t.1, ask: false))
                if live == .granted { AppleScriptRunner.rememberPermission(t.1, allowed: true) }
                if live == .denied { AppleScriptRunner.rememberPermission(t.1, allowed: false) }
                out[t.0] = live
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.automationInFlight = false
                    var s = self.states
                    for (k, v) in out {
                        if v == .needsAppRunning, s[k] == .granted { continue }
                        s[k] = v
                    }
                    if s != self.states { self.states = s; NotificationCenter.default.post(name: Self.didChange, object: nil) }
                }
            }
        }
    }

    nonisolated static func determineAutomation(bundleID: String, ask: Bool) -> Int32 {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return -1 }
        return Int32(AEDeterminePermissionToAutomateTarget(desc, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask))
    }

    /// The row's button: shows the system prompt when macOS can still ask, otherwise opens the right Settings pane.
    func grant(_ kind: PermissionKind) {
        let state = states[kind] ?? .notDetermined
        if state == .needsAppRunning, let id = Self.bundleID(for: kind),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            // macOS can only ask while the target app runs; the user tapped "Open Spotify/Brave".
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { self.refresh() } }
            }
            return
        }
        if state.action == .openSettings { NSWorkspace.shared.open(kind.settingsURL); return }
        switch kind {
        case .automationSpotify, .automationMusic, .automationBrave:
            let id = Self.bundleID(for: kind) ?? Self.spotifyID
            DispatchQueue.global(qos: .userInitiated).async {
                _ = Self.determineAutomation(bundleID: id, ask: true)   // shows "HeyKiki wants to control …"
                DispatchQueue.main.async { MainActor.assumeIsolated { self.refresh() } }
            }
        case .accessibility:
            ContextReader.promptForAccessibility()
            // The prompt only offers "Open System Settings"; take the user straight there too.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSWorkspace.shared.open(kind.settingsURL) }
        case .microphone:
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.refresh() } }
            }
        case .speech:
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.refresh() } }
            }
        case .calendar:
            EKEventStore().requestFullAccessToEvents { granted, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        CalendarAccess.record(granted)
                        self.refresh()
                    }
                }
            }
        case .bluetooth:
            BluetoothWatcher.requestPermission()
        case .screenRecording:
            ScreenGrabber.requestAccess()
            // macOS only shows its own prompt the first time: take the user to the switch as well.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSWorkspace.shared.open(kind.settingsURL) }
        case .notifications:
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.refresh() } }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func bundleID(for kind: PermissionKind) -> String? {
        switch kind {
        case .automationSpotify: return spotifyID
        case .automationMusic: return musicID
        case .automationBrave: return braveID
        default: return nil
        }
    }

    private static func map(_ s: AVAuthorizationStatus) -> PermissionState {
        switch s {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    private static func map(_ s: SFSpeechRecognizerAuthorizationStatus) -> PermissionState {
        switch s {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

}

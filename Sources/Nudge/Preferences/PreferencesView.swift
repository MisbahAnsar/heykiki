import SwiftUI
import ServiceManagement
import NudgeCore

struct PreferencesView: View {
    @ObservedObject var prefs: NudgePreferences
    let assistantConfig: AssistantConfiguration

    var body: some View {
        TabView {
            GeneralTab(prefs: prefs).tabItem { Label("General", systemImage: "capsule") }
            MediaTab(prefs: prefs).tabItem { Label("Media", systemImage: "music.note") }
            ActivitiesTab(prefs: prefs).tabItem { Label("Activities", systemImage: "square.stack.3d.up") }
            AssistantTab(config: assistantConfig).tabItem { Label("Assistant", systemImage: "sparkles") }
        }
        .padding(20)
        .frame(width: 540, height: 460)
    }
}

private struct GeneralTab: View {
    @ObservedObject var prefs: NudgePreferences
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LocalState private var loginError: String? = nil

    var body: some View {
        Form {
            Picker("Style", selection: $prefs.style) {
                ForEach(NudgePreferences.StyleChoice.allCases) { Text($0.title).tag($0) }
            }
            Picker("Display", selection: $prefs.display) {
                ForEach(NudgePreferences.DisplayChoice.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Expand when hovering", isOn: $prefs.expandOnHover)
            if prefs.expandOnHover {
                Slider(value: $prefs.hoverDelay, in: 0.1...1.0) { Text("Hover delay") }
            }
            Toggle("Show track changes briefly", isOn: $prefs.showTrackBanner)
            Toggle("Haptic feedback on click", isOn: $prefs.hapticsEnabled)
            Slider(value: $prefs.floatingGap, in: 0...40) { Text("Floating gap below menu bar") }
            Slider(value: $prefs.horizontalOffset, in: -400...400) { Text("Floating horizontal offset") }
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Text("Toggle the Island anywhere with ⌃⌥N. When open: Space play/pause, ← → skip, Esc close.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct MediaTab: View {
    @ObservedObject var prefs: NudgePreferences
    let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    @LocalState private var tick = 0

    var body: some View {
        Form {
            Section("Spotify app") {
                Toggle("Spotify (desktop app)", isOn: $prefs.spotifyEnabled)
                LabeledContent("Status") {
                    Text(SpotifySource.isInstalled ? (SpotifySource.isRunningNow ? "Running" : "Installed, not running") : "Spotify is not installed")
                        .foregroundStyle(.secondary)
                }
                Text("Nudge reads Spotify's now-playing info and sends play/pause/skip through Spotify's AppleScript support. macOS asks once for permission (Automation). No account or login is used.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Spotify Web (Brave)") {
                Toggle("Spotify Web in Brave", isOn: $prefs.spotifyWebEnabled)
                LabeledContent("Brave") {
                    Text(braveStatus).foregroundStyle(.secondary)
                }
                Text("Reads the open.spotify.com tab title (\u{201C}Track \u{2022} Artist\u{201D}) through Brave's AppleScript support — no extension, no Spotify login or API. Nudge only checks while Brave is already running and never opens it. macOS asks once to let Nudge control Brave (Automation).")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Media keys") {
                    HStack {
                        Text(MediaKeys.hasPermission ? "Allowed" : "Needs Accessibility").foregroundStyle(.secondary)
                        if !MediaKeys.hasPermission {
                            Button("Grant…") {
                                if !MediaKeys.requestPermissionOnce() { MediaKeys.openAccessibilitySettings() }
                            }
                        }
                    }
                }
                Text("Play/pause and skip for the web player are sent as system media keys, which needs Nudge enabled in System Settings › Privacy & Security › Accessibility. Media keys go to whatever macOS considers the current player. Rebuilt (ad-hoc signed) copies may need to be re-enabled there.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Enhanced: artwork & progress (optional)", isOn: $prefs.spotifyWebEnhanced)
                if prefs.spotifyWebEnhanced {
                    LabeledContent("JavaScript") { Text(jsStatus).foregroundStyle(.secondary) }
                }
                Text("Enhanced mode needs Brave › View › Developer › Allow JavaScript from Apple Events. It then reads the page's media-session info (artwork, progress) and clicks the player's own buttons. Leave it off if you prefer not to enable that Brave setting; Nudge falls back to the tab title.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(refresh) { _ in tick &+= 1 }
        .background(Text(verbatim: "\(tick)").hidden())   // re-reads live status every 2 s while open
    }

    private var braveStatus: String {
        if !SpotifyWebSource.isBraveInstalled { return "Brave is not installed" }
        if SpotifyWebSource.lastAutomationDenied { return "Permission denied — allow in Settings › Privacy & Security › Automation" }
        return SpotifyWebSource.isBraveRunning ? "Running" : "Not running"
    }

    private var jsStatus: String {
        switch SpotifyWebSource.lastJSStatus {
        case .unknown: return "Not checked yet (needs a Spotify tab)"
        case .available: return "Allowed"
        case .blocked: return "Off in Brave — using tab title"
        }
    }
}

private struct ActivitiesTab: View {
    @ObservedObject var prefs: NudgePreferences
    let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    @LocalState private var tick = 0

    var body: some View {
        Form {
            Section {
                Toggle("Focus timer", isOn: $prefs.focusTimerEnabled)
                if prefs.focusTimerEnabled {
                    Toggle("Play a soft sound when a session ends", isOn: $prefs.focusTimerSound)
                }
                Text("Start from the timer button in the expanded Island (25 min focus, 5 min break, or a custom length) or from the menu bar. Music keeps playing; the countdown takes the Island while it runs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Battery", isOn: $prefs.batteryEnabled)
                LabeledContent("Status") { Text(batteryStatus).foregroundStyle(.secondary) }
                Text("A brief notice when the charger is connected or disconnected, and at 20% and 10% while on battery.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Downloads", isOn: $prefs.downloadsEnabled)
                LabeledContent("Status") { Text(downloadsStatus).foregroundStyle(.secondary) }
                Text("Shows finished files in ~/Downloads (partial .crdownload/.download files are ignored). Click the notice to reveal the file in Finder. macOS asks once to let Nudge see the Downloads folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Calendar", isOn: $prefs.calendarEnabled)
                LabeledContent("Status") { Text(calendarStatus).foregroundStyle(.secondary) }
                Text("About 5 minutes before your next meeting, shows its title and a Join button when the event has a Google Meet, Zoom or Teams link. Calendar access is requested only when you turn this on; nothing leaves your Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(refresh) { _ in tick &+= 1 }
        .background(Text(verbatim: "\(tick)").hidden())
    }

    private var batteryStatus: String {
        guard let b = BatteryMonitor.read() else { return "No battery on this Mac" }
        return "\(b.percent)% · \(b.isCharging ? "charging" : (b.onAC ? "on power" : "on battery"))"
    }

    private var downloadsStatus: String {
        switch DownloadsWatcher.status {
        case .off: return prefs.downloadsEnabled ? "Starting…" : "Off"
        case .watching: return "Watching ~/Downloads"
        case .denied(let why): return "No access — \(why)"
        }
    }

    private var calendarStatus: String {
        switch CalendarWatcher.status {
        case .off: return "Off"
        case .waiting: return "Waiting for permission…"
        case .active: return "On"
        case .denied: return "No access — allow in System Settings › Privacy & Security › Calendars"
        }
    }
}

private struct AssistantTab: View {
    let config: AssistantConfiguration
    var body: some View {
        Form {
            Section("Assistant (coming soon)") {
                LabeledContent("Provider") { Text(config.isConfigured ? config.provider : "Not configured").foregroundStyle(.secondary) }
                LabeledContent("API key") { Text("Set \(config.apiKeyEnvVar) (not used yet)").foregroundStyle(.secondary) }
                Text("The Island already renders listening, thinking, speaking and agent-task states. A live AI provider will plug into the AssistantService protocol later.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

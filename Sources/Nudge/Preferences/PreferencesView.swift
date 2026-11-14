import SwiftUI
import ServiceManagement
import NudgeCore

struct PreferencesView: View {
    @ObservedObject var prefs: NudgePreferences
    var showTour: () -> Void = {}
    @ObservedObject var router: SettingsRouter = .shared

    var body: some View {
        TabView(selection: $router.tab) {
            GeneralTab(prefs: prefs, showTour: showTour).tabItem { Label("General", systemImage: "capsule") }.tag(SettingsRouter.Tab.general)
            MediaTab(prefs: prefs).tabItem { Label("Media", systemImage: "music.note") }.tag(SettingsRouter.Tab.media)
            ActivitiesTab(prefs: prefs).tabItem { Label("Activities", systemImage: "square.stack.3d.up") }.tag(SettingsRouter.Tab.activities)
            AssistantTab(prefs: prefs).tabItem { Label("Assistant", systemImage: "sparkles") }.tag(SettingsRouter.Tab.assistant)
        }
        .padding(20)
        .frame(width: 540, height: 460)
    }
}

/// Which Settings tab is showing (lets nudge://settings/<tab> open a specific tab).
@MainActor
final class SettingsRouter: ObservableObject {
    enum Tab: String { case general, media, activities, assistant }
    static let shared = SettingsRouter()
    @Published var tab: Tab = .general
    /// Section id to scroll to when a tab opens (e.g. "volume", "bluetooth").
    @Published var scrollTarget: String?
}

private struct GeneralTab: View {
    @ObservedObject var prefs: NudgePreferences
    var showTour: () -> Void = {}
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
            LabeledContent("Welcome tour") {
                Button("Show welcome tour & permissions…", action: showTour)
            }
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
                Toggle("Use Brave JavaScript when allowed (recommended)", isOn: $prefs.spotifyWebEnhanced)
                LabeledContent("Brave JavaScript") { Text(jsStatus).foregroundStyle(.secondary) }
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
                LabeledContent("Controls") { Text(controlStatus).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
                if let hint = SpotifyWebSource.controlHint ?? setupHint {
                    Label(hint, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("Play/pause/skip: with Brave › View › Developer › Allow JavaScript from Apple Events turned on, Nudge clicks the web player's own buttons in that tab (and reads its artwork and progress). Otherwise it sends system media keys, which needs Nudge in System Settings › Privacy & Security › Accessibility and goes to whatever macOS considers the current player.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Look up album artwork", isOn: $prefs.artworkLookup)
                Text("When the tab only shows \u{201C}Track \u{2022} Artist\u{201D}, Nudge looks the cover up with Apple's public iTunes Search. Only the song title and artist are sent to Apple, once per song; results are cached on this Mac.")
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
        if !prefs.spotifyWebEnhanced { return "Not used" }
        switch SpotifyWebSource.lastJSStatus {
        case .unknown: return "Not checked yet (needs a Spotify tab)"
        case .available: return "Allowed"
        case .blocked: return "Off in Brave"
        }
    }

    private var controlStatus: String {
        let jsOK = prefs.spotifyWebEnhanced && SpotifyWebSource.lastJSStatus == .available
        if jsOK { return "Clicks the player's buttons" }
        if MediaKeys.hasPermission { return "System media keys" }
        if prefs.spotifyWebEnhanced && SpotifyWebSource.lastJSStatus == .unknown { return "Checking…" }
        return "Not available"
    }

    /// Shown before the first press when we already know nothing can reach the tab.
    private var setupHint: String? {
        let jsOff = !prefs.spotifyWebEnhanced || SpotifyWebSource.lastJSStatus == .blocked
        return jsOff && !MediaKeys.hasPermission ? SpotifyWebSource.hintEnableSomething : nil
    }
}

private struct ActivitiesTab: View {
    @ObservedObject var prefs: NudgePreferences
    let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    @LocalState private var tick = 0

    @ObservedObject var router: SettingsRouter = .shared

    var body: some View {
        ScrollViewReader { proxy in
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
            Section {
                Toggle("Clipboard clips", isOn: $prefs.clipboardEnabled)
                Text("After you copy text, a link, a file or an image, a short clip notice appears in the notch. Obvious secrets (API keys, private keys) are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Volume", isOn: $prefs.volumeHUDEnabled).id("volume")
                Text("Shows the volume level and mute in the notch when it changes (not while the Island is open). macOS still shows its own volume indicator too; this one just keeps it where you're already looking.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Bluetooth", isOn: $prefs.bluetoothEnabled)
                LabeledContent("Status") { Text(bluetoothStatus).foregroundStyle(.secondary) }.id("bluetooth")
                Text("A short notice when AirPods, a keyboard, a mouse or another Bluetooth device connects or disconnects. macOS asks for Bluetooth access the first time you turn this on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { scroll(proxy) }
        .onChange(of: router.scrollTarget) { _, _ in scroll(proxy) }
        }
        .onReceive(refresh) { _ in tick &+= 1 }
        .background(Text(verbatim: "\(tick)").hidden())
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let id = router.scrollTarget else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            withAnimation { proxy.scrollTo(id, anchor: .center) }
            router.scrollTarget = nil
        }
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

    private var bluetoothStatus: String {
        switch BluetoothWatcher.status {
        case .off: return "Off"
        case .needsPermission: return "Waiting for permission…"
        case .denied: return "No access — allow in System Settings › Privacy & Security › Bluetooth"
        case .watching: return "On"
        case .unavailable: return "Not available on this Mac"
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
    @ObservedObject var prefs: NudgePreferences
    @LocalState private var appleStatus = "Checking…"
    @LocalState private var keyField = ""
    @LocalState private var hasKey = Keychain.hasKey
    @LocalState private var ollamaStatus = "Not checked"

    var body: some View {
        Form {
            Section("Nudge Actions") {
                LabeledContent("Voice shortcut") { Text("\(prefs.voiceShortcutLabel)  (press again to finish · Esc cancels)").foregroundStyle(.secondary) }
                if !prefs.voiceShortcutNote.isEmpty {
                    Text(prefs.voiceShortcutNote).font(.caption).foregroundStyle(.orange)
                }
                Toggle("Enable voice shortcut (⌃⌥Space)", isOn: $prefs.aiVoiceShortcut)
                Toggle("Speak responses aloud", isOn: $prefs.aiSpeakResponses)
                Text("Explain selected text · explain what you copied · summarize a folder you pick (read-only) · diagnose an error and, with your approval, write a draft fix note. Nudge never runs shell commands, never deletes files and never automates websites or accounts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Model") {
                Picker("Provider", selection: $prefs.aiProvider) {
                    ForEach(ProviderKind.allCases) { Text($0.title).tag($0) }
                }
                switch prefs.aiProvider {
                case .appleOnDevice:
                    LabeledContent("Apple on-device model") { Text(appleStatus).foregroundStyle(.secondary) }
                    Text("Runs entirely on this Mac. Needs Apple Intelligence turned on in System Settings › Apple Intelligence & Siri.")
                        .font(.caption).foregroundStyle(.secondary)
                case .ollama:
                    TextField("Ollama model", text: $prefs.ollamaModel, prompt: Text("llama3.2"))
                    LabeledContent("Ollama") { Text(ollamaStatus).foregroundStyle(.secondary) }
                    Button("Check Ollama") { Task { ollamaStatus = await OllamaProvider(model: prefs.ollamaModel).availability().reason ?? "Ready" } }
                    Text("Local server at http://127.0.0.1:11434. Nothing leaves your Mac.").font(.caption).foregroundStyle(.secondary)
                case .openAICompatible:
                    Toggle("Allow sending task context to this provider", isOn: $prefs.aiRemoteEnabled)
                    Text("⚠️ When on, the text Nudge needs for a task (your request, the selected/copied text or folder outline, secrets redacted) is sent to the server below. Nudge shows you exactly what will be sent and asks before every request.")
                        .font(.caption).foregroundStyle(.orange)
                    TextField("Base URL", text: $prefs.aiBaseURL, prompt: Text("https://api.example.com/v1"))
                    TextField("Model", text: $prefs.aiModel, prompt: Text("model-name"))
                    HStack {
                        SecureField("API key", text: $keyField, prompt: Text(hasKey ? "Saved in Keychain" : "Paste key (stored in Keychain)"))
                        Button("Save") { Keychain.save(keyField); keyField = ""; hasKey = Keychain.hasKey }
                        if hasKey { Button("Remove") { Keychain.delete(); hasKey = false } }
                    }
                    if !prefs.aiRemoteEnabled {
                        Text("Off — Nudge uses the on-device model until you allow this.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { appleStatus = AppleOnDeviceProvider.statusText }
    }
}

import SwiftUI
import ServiceManagement
import Combine
import NudgeCore

struct PreferencesView: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @ObservedObject var pro: ProController
    @ObservedObject var license: LicenseManager
    @ObservedObject var rules: RuleEngine
    var claude: ClaudeCodeController
    var showTour: () -> Void = {}
    @ObservedObject var router: SettingsRouter = .shared

    static let size = CGSize(width: 880, height: 620)

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(router: router, permissions: permissions, showTour: showTour)
                .frame(width: 222)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(router.tab.title).font(.system(size: 26, weight: .semibold)).tracking(-0.7).foregroundStyle(Kiki.ink)
                    Text(router.tab.subtitle).font(.system(size: 13)).foregroundStyle(Kiki.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 28).padding(.top, 36).padding(.bottom, 10)
                Group {
                    switch router.tab {
                    case .general: GeneralTab(prefs: prefs, showTour: showTour).kikiForm()
                    case .permissions: PermissionsTab(prefs: prefs, permissions: permissions)
                    case .activities: ActivitiesTab(prefs: prefs)
                    case .media: MediaTab(prefs: prefs).kikiForm()
                    case .assistant: AssistantTab(prefs: prefs).kikiForm()
                    case .pro: ProTab(prefs: prefs, pro: pro, license: license)
                    case .rules: RulesTab(rules: rules, pro: pro)
                    case .askKiki: AskKikiTab()
                    case .claudeCode: ClaudeCodeTab(claude: claude).kikiForm()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background { KikiCanvas().ignoresSafeArea() }
        .environment(\.kikiIsGlass, prefs.theme == .glass)
        .tint(Kiki.sun)
        .onChange(of: router.tab) { _, t in
            if t == .permissions { permissions.startPolling(owner: "settings") } else { permissions.stopPolling(owner: "settings") }
        }
        .onAppear { permissions.refresh() }
    }
}

/// Which Settings tab is showing (lets heykiki://settings/<tab> open a specific tab).
@MainActor
final class SettingsRouter: ObservableObject {
    enum Tab: String, CaseIterable { case general, permissions, activities, media, assistant, pro, rules, askKiki, claudeCode
        var title: String {
            switch self {
            case .general: return "General"
            case .permissions: return "Permissions"
            case .activities: return "Activities"
            case .media: return "Music"
            case .assistant: return "Kiki voice"
            case .pro: return "Pro"
            case .rules: return "Rules"
            case .askKiki: return "Ask Kiki"
            case .claudeCode: return "Claude Code"
            }
        }
        var subtitle: String {
            switch self {
            case .general: return "How the Island looks, where it sits and how it opens."
            case .permissions: return "What HeyKiki may use on this Mac. Kiki always asks first — nothing turns on by itself."
            case .activities: return "Choose what shows up in your notch."
            case .media: return "Spotify in the desktop app or in Brave — no logins, no extensions."
            case .assistant: return "Talk to Kiki with a shortcut. On-device by default."
            case .pro: return "Kiki's natural voice, briefs, memory and helpers."
            case .rules: return "Things you told Kiki to do automatically."
            case .askKiki: return "Everything Kiki can do, with sentences to try."
            case .claudeCode: return "See when Claude Code finishes or needs you, and answer it from the notch."
            }
        }
        var symbol: String {
            switch self {
            case .general: return "capsule.fill"
            case .permissions: return "hand.raised.fill"
            case .activities: return "square.stack.3d.up.fill"
            case .media: return "music.note"
            case .assistant: return "waveform"
            case .pro: return "sparkles"
            case .rules: return "bolt.fill"
            case .askKiki: return "questionmark.bubble.fill"
            case .claudeCode: return "terminal.fill"
            }
        }
        var tint: KikiTint {
            switch self {
            case .general: return .ink
            case .permissions: return .orange
            case .activities: return .blue
            case .media: return .green
            case .assistant: return .purple
            case .pro: return .orange
            case .rules: return .yellow
            case .askKiki: return .teal
            case .claudeCode: return .ink
            }
        }
    }
    static let shared = SettingsRouter()
    @Published var tab: Tab = .general
    /// Section id to scroll to when a tab opens (e.g. "volume", "bluetooth").
    @Published var scrollTarget: String?
}

private struct SettingsSidebar: View {
    @ObservedObject var router: SettingsRouter
    @ObservedObject var permissions: PermissionCenter
    var showTour: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                KikiGhost(size: 34, style: .tile)
                VStack(alignment: .leading, spacing: 0) {
                    Text("HeyKiki").font(Kiki.title(17)).foregroundStyle(Kiki.ink)
                    Text("Settings").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink3)
                }
            }
            .padding(.horizontal, 10).padding(.top, 46).padding(.bottom, 18)

            ForEach(SettingsRouter.Tab.allCases, id: \.self) { tab in
                let selected = router.tab == tab
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { router.tab = tab }
                } label: {
                    HStack(spacing: 10) {
                        KikiIconTile(symbol: tab.symbol, tint: tab.tint, size: 24)
                        Text(tab.title).font(.system(size: 13.5, weight: selected ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(Kiki.ink)
                        Spacer(minLength: 4)
                        if tab == .permissions, permissions.pendingCount() > 0 {
                            Text("\(permissions.pendingCount())")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(Kiki.sunrise))
                                .accessibilityLabel("\(permissions.pendingCount()) waiting")
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 36)
                    .background {
                        if selected { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Kiki.selection) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            Spacer()

            Button(action: showTour) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold))
                    Text("Welcome tour").font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(KikiSecondaryButton(compact: true))
            Text("Runs on this Mac · \(Self.version)")
                .font(.system(size: 10.5)).foregroundStyle(Kiki.ink3)
                .frame(maxWidth: .infinity).padding(.top, 6)
        }
        .padding(.horizontal, 12).padding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { KikiSurface().ignoresSafeArea() }
        .overlay(alignment: .trailing) { Rectangle().fill(Kiki.line).frame(width: 1) }
    }

    static let version: String = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "v\(v)"
    }()
}

private extension View {
    /// Native grouped Form controls on a plain white card (website style: hairline border, soft shadow).
    func kikiForm() -> some View {
        self.formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .kikiGlass(radius: 18, opacity: 1)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 24)
    }
}

// MARK: - Permissions

private struct PermissionsTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter

    private let groups: [(title: String, note: String, kinds: [PermissionKind])] = [
        ("Music", "So the Island can show and control what's playing.", [.automationSpotify, .automationBrave]),
        ("Activities", "Only needed if you turn these activities on.", [.calendar, .bluetooth]),
        ("Kiki voice & media keys", "Optional. Only used when you talk to Kiki or press a media key.", [.microphone, .speech, .accessibility]),
    ]

    var body: some View {
        let all = PermissionKind.allCases
        let granted = all.filter { permissions.states[$0] == .granted || permissions.states[$0] == .unavailable }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    KikiGhost(size: 48, style: .tile)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tap Allow and macOS shows its own prompt. If you said no before, the button opens the right page in System Settings.")
                            .font(.system(size: 12.5)).foregroundStyle(Kiki.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        KikiPermissionProgress(granted: granted, total: all.count)
                    }
                }
                .padding(16)
                .kikiGlass(radius: 18, opacity: 0.66)

                ForEach(groups, id: \.title) { g in
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(g.title).font(Kiki.heading(15)).foregroundStyle(Kiki.ink)
                            Text(g.note).font(.system(size: 11.5)).foregroundStyle(Kiki.ink3)
                        }
                        .padding(.leading, 4)
                        ForEach(g.kinds) { k in
                            KikiPermissionCard(kind: k, state: permissions.states[k] ?? .notDetermined) { permissions.grant(k) }
                        }
                    }
                }

                HStack(spacing: 12) {
                    KikiIconTile(symbol: "folder.fill", tint: .sky, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Downloads folder").font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
                        Text("macOS asks once, the first time the Downloads activity looks at the folder.")
                            .font(.system(size: 11.5)).foregroundStyle(Kiki.ink2)
                    }
                    Spacer()
                }
                .padding(14)
                .kikiGlass(radius: 16, opacity: 0.55, shadow: false)
            }
            .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
        .onAppear { permissions.startPolling(owner: "settings") }
        .onDisappear { permissions.stopPolling(owner: "settings") }
    }
}

private struct GeneralTab: View {
    @ObservedObject var prefs: NudgePreferences
    var showTour: () -> Void = {}
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LocalState private var loginError: String? = nil

    var body: some View {
        Form {
            Picker("Theme", selection: $prefs.theme) {
                ForEach(NudgePreferences.ThemeChoice.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            Picker("Style", selection: $prefs.style) {
                ForEach(NudgePreferences.StyleChoice.allCases) { Text($0.title).tag($0) }
            }
            if prefs.style == .side {
                Picker("Side", selection: $prefs.sideEdge) {
                    ForEach(NudgePreferences.SideChoice.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Picker("Display", selection: $prefs.display) {
                ForEach(NudgePreferences.DisplayChoice.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Expand when hovering", isOn: $prefs.expandOnHover)
            if prefs.expandOnHover {
                Slider(value: $prefs.hoverDelay, in: 0.1...1.0) { Text("Hover delay") }
            }
            Toggle("Show track changes briefly", isOn: $prefs.showTrackBanner)
            Toggle("Show Kiki in the closed notch", isOn: $prefs.showKikiInClosedNotch)
            Toggle("Haptic feedback on click", isOn: $prefs.hapticsEnabled)
            if prefs.style == .dock || prefs.style == .side {
                Slider(value: $prefs.edgeGap, in: 0...40) { Text(prefs.style == .dock ? "Gap above the Dock" : "Gap from the screen edge") }
            } else {
                Slider(value: $prefs.floatingGap, in: 0...40) { Text("Floating gap below menu bar") }
            }
            if prefs.style == .side {
                Slider(value: $prefs.sideVerticalOffset, in: -150...150) { Text("Side vertical offset") }
            } else {
                Slider(value: $prefs.horizontalOffset, in: -400...400) { Text("Floating horizontal offset") }
            }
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
                Text("HeyKiki reads Spotify's now-playing info and sends play/pause/skip through Spotify's AppleScript support. macOS asks once for permission (Automation). No account or login is used.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Spotify Web (Brave)") {
                Toggle("Spotify Web in Brave", isOn: $prefs.spotifyWebEnabled)
                LabeledContent("Brave") {
                    Text(braveStatus).foregroundStyle(.secondary)
                }
                Text("Reads the open.spotify.com tab title (\u{201C}Track \u{2022} Artist\u{201D}) through Brave's AppleScript support — no extension, no Spotify login or API. HeyKiki only checks while Brave is already running and never opens it. macOS asks once to let HeyKiki control Brave (Automation).")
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
                Text("Play/pause/skip: with Brave › View › Developer › Allow JavaScript from Apple Events turned on, HeyKiki clicks the web player's own buttons in that tab (and reads its artwork and progress). Otherwise it sends system media keys, which needs HeyKiki in System Settings › Privacy & Security › Accessibility and goes to whatever macOS considers the current player.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Look up album artwork", isOn: $prefs.artworkLookup)
                Text("When the tab only shows \u{201C}Track \u{2022} Artist\u{201D}, HeyKiki looks the cover up with Apple's public iTunes Search. Only the song title and artist are sent to Apple, once per song; results are cached on this Mac.")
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
            ScrollView {
                VStack(spacing: 10) {
                    ActivityRow(symbol: "timer", tint: .yellow, title: "Focus timer", on: $prefs.focusTimerEnabled,
                                text: "Start from the timer button in the expanded Island (25 min focus, 5 min break, or custom) or from the menu bar. Music keeps playing.") {
                        if prefs.focusTimerEnabled {
                            Toggle("Play a soft sound when a session ends", isOn: $prefs.focusTimerSound)
                                .toggleStyle(.checkbox).font(.system(size: 12)).foregroundStyle(Kiki.ink2)
                        }
                    }
                    ActivityRow(symbol: "battery.75percent", tint: .green, title: "Battery", on: $prefs.batteryEnabled,
                                text: "A brief notice when the charger connects or disconnects, and at 20% and 10% on battery.",
                                status: batteryStatus)
                    ActivityRow(symbol: "arrow.down.circle.fill", tint: .blue, title: "Downloads", on: $prefs.downloadsEnabled,
                                text: "Finished files in ~/Downloads (partial downloads ignored). Click the notice to reveal the file.",
                                status: downloadsStatus)
                    ActivityRow(symbol: "calendar", tint: .red, title: "Calendar", on: $prefs.calendarEnabled,
                                text: "Your next meeting in the open Island, a heads-up with a countdown before it starts, and Join for Meet, Zoom or Teams links. All-day and declined events are skipped.",
                                status: calendarStatus, needsPermission: calendarNeedsPermission) {
                        if prefs.calendarEnabled {
                            Picker("Heads-up", selection: $prefs.calendarLeadMinutes) {
                                ForEach(CalendarLogic.leadChoices, id: \.self) { m in Text("\(m) min before").tag(m) }
                            }
                            .pickerStyle(.menu).fixedSize().font(.system(size: 12)).foregroundStyle(Kiki.ink2)
                        }
                    }
                    ActivityRow(symbol: "doc.on.clipboard.fill", tint: .purple, title: "Clipboard clips", on: $prefs.clipboardEnabled,
                                text: "A short clip notice after you copy text, a link, a file or an image. Passwords and API keys are skipped.")
                    ActivityRow(symbol: "speaker.wave.2.fill", tint: .teal, title: "Volume", on: $prefs.volumeHUDEnabled,
                                text: "Volume level and mute in the notch when you press the volume keys or change it anywhere. macOS may still show its own indicator too.")
                        .id("volume")
                    ActivityRow(symbol: "headphones", tint: .sky, title: "Bluetooth", on: $prefs.bluetoothEnabled,
                                text: "A short notice when AirPods, a keyboard, a mouse or another device connects or disconnects, with its battery level when macOS reports one.",
                                status: bluetoothStatus, needsPermission: bluetoothNeedsPermission)
                        .id("bluetooth")
                }
                .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
            }
            .scrollIndicators(.never)
            .onAppear { scroll(proxy) }
            .onChange(of: router.scrollTarget) { _, _ in scroll(proxy) }
        }
        .onReceive(refresh) { _ in tick &+= 1 }
        .background(Text(verbatim: "\(tick)").hidden())
    }

    private var calendarNeedsPermission: Bool {
        prefs.calendarEnabled && (CalendarWatcher.status == .waiting || CalendarWatcher.status == .denied)
    }
    private var bluetoothNeedsPermission: Bool {
        prefs.bluetoothEnabled && (BluetoothWatcher.status == .needsPermission || BluetoothWatcher.status == .denied)
    }

    /// One activity: icon, what it does, live status and its switch.
    fileprivate struct ActivityRow<Extra: View>: View {
        let symbol: String, tint: KikiTint, title: String
        @Binding var on: Bool
        let text: String
        var status: String? = nil
        var needsPermission = false
        @ViewBuilder var extra: () -> Extra

        var body: some View {
            HStack(alignment: .top, spacing: 14) {
                KikiIconTile(symbol: symbol, tint: tint, size: 38, dimmed: !on)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                    Text(text).font(.system(size: 12)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                    if on, let status {
                        HStack(spacing: 6) {
                            Circle().fill(needsPermission ? Kiki.amber : Kiki.green).frame(width: 6, height: 6)
                            Text(status).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink2)
                            if needsPermission {
                                Button("Allow in Permissions") { SettingsRouter.shared.tab = .permissions }
                                    .buttonStyle(KikiPrimaryButton(compact: true))
                                    .padding(.leading, 4)
                            }
                        }
                        .padding(.top, 2)
                    }
                    extra()
                }
                Spacer(minLength: 8)
                Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden().tint(Kiki.sun)
            }
            .padding(15)
            .kikiGlass(radius: 16, opacity: on ? 0.72 : 0.55, shadow: on)
            .animation(.easeOut(duration: 0.15), value: on)
        }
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
            Section("Kiki actions") {
                LabeledContent("Voice shortcut") { Text("\(prefs.voiceShortcutLabel)  (press again to finish · Esc cancels)").foregroundStyle(.secondary) }
                if !prefs.voiceShortcutNote.isEmpty {
                    Text(prefs.voiceShortcutNote).font(.caption).foregroundStyle(.orange)
                }
                Toggle("Enable voice shortcut (hold ⌃Space to talk)", isOn: $prefs.aiVoiceShortcut)
                Toggle("Speak responses aloud", isOn: $prefs.aiSpeakResponses)
                Toggle("Pause music while I talk to Kiki, then resume it", isOn: $prefs.pauseMusicWhileTalking)
                Toggle("Hands-free: say “Hey Kiki”", isOn: $prefs.handsFree)
                Text("Off by default. When on, the microphone stays open and HeyKiki listens on this Mac for “Hey Kiki”. Sound is only analysed while someone is speaking, is never recorded or sent anywhere, and listening pauses while Kiki is working. macOS shows its orange microphone dot while this is on.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Explain selected text · explain what you copied · summarize a folder you pick (read-only) · diagnose an error and, with your approval, write a draft fix note. HeyKiki never runs shell commands, never deletes files and never automates websites or accounts.")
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
                    Text("⚠️ When on, the text HeyKiki needs for a task (your request, the selected/copied text or folder outline, secrets redacted) is sent to the server below. HeyKiki shows you exactly what will be sent and asks before every request.")
                        .font(.caption).foregroundStyle(.orange)
                    TextField("Base URL", text: $prefs.aiBaseURL, prompt: Text("https://api.example.com/v1"))
                    TextField("Model", text: $prefs.aiModel, prompt: Text("model-name"))
                    HStack {
                        SecureField("API key", text: $keyField, prompt: Text(hasKey ? "Saved in Keychain" : "Paste key (stored in Keychain)"))
                        Button("Save") { Keychain.save(keyField); keyField = ""; hasKey = Keychain.hasKey }
                        if hasKey { Button("Remove") { Keychain.delete(); hasKey = false } }
                    }
                    if !prefs.aiRemoteEnabled {
                        Text("Off — HeyKiki uses the on-device model until you allow this.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { appleStatus = AppleOnDeviceProvider.statusText }
    }
}

extension ActivitiesTab.ActivityRow where Extra == EmptyView {
    init(symbol: String, tint: KikiTint, title: String, on: Binding<Bool>, text: String,
         status: String? = nil, needsPermission: Bool = false) {
        self.init(symbol: symbol, tint: tint, title: title, on: on, text: text, status: status,
                  needsPermission: needsPermission, extra: { EmptyView() })
    }
}

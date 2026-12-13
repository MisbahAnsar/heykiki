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
    var showTour: () -> Void = {}
    @ObservedObject var router: SettingsRouter = .shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The content below the window's toolbar strip; the window is this plus `WindowChrome.height` tall.
    static let size = CGSize(width: 880, height: 600)
    private static let contentWidth: CGFloat = 880
    /// The window's current size: text, sidebar and columns follow it.
    @LocalState private var window = LayoutScale.base

    var body: some View {
        let scale = LayoutScale.settings(window)
        HStack(spacing: 0) {
            SettingsSidebar(router: router, permissions: permissions, showTour: showTour)
                .frame(width: 222 * scale)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(router.tab.title).kfont(26, .semibold).tracking(-0.7).foregroundStyle(Kiki.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(router.tab.subtitle).kfont(13).foregroundStyle(Kiki.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .kpadding(.horizontal, 28).kpadding(.top, 36).kpadding(.bottom, 10)
                Group {
                    switch router.tab {
                    case .general: GeneralTab(prefs: prefs, showTour: showTour).kikiForm()
                    case .notch: NotchTab(prefs: prefs).kikiForm()
                    case .permissions: PermissionsTab(prefs: prefs, permissions: permissions)
                    case .activities: ActivitiesTab(prefs: prefs)
                    case .media: MediaTab(prefs: prefs).kikiForm()
                    case .assistant: AssistantTab(prefs: prefs).kikiForm()
                    case .handsFree: HandsFreeTab(prefs: prefs, permissions: permissions).kikiForm()
                    case .pro: ProTab(prefs: prefs, pro: pro, license: license)
                    case .rules: RulesTab(rules: rules, pro: pro)
                    case .askKiki: AskKikiTab()
                    case .about: AboutTab(prefs: prefs, showTour: showTour).kikiForm()
                    }
                }
                .id(router.tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            // However wide the window, lines stay readable: the page is capped and centred beside the sidebar.
            .frame(maxWidth: Self.contentWidth * scale)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: Self.size.width, maxWidth: .infinity, minHeight: Self.size.height, maxHeight: .infinity)
        .environment(\.uiScale, scale)
        .environment(\.kikiColumns, LayoutScale.columns(window))
        .environment(\.kikiIsRoomy, LayoutScale.isRoomy(window))
        // Runs up under the window's toolbar strip; the sidebar and title leave room for the controls themselves.
        .ignoresSafeArea()
        .background { KikiCanvas().ignoresSafeArea() }
        .background {
            // Measured inside `ignoresSafeArea`, so the toolbar strip counts as part of the window.
            Color.clear
                .onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }
                .ignoresSafeArea()
        }
        .background { SettingsKeyboardShortcuts(router: router, reduceMotion: reduceMotion) }
        .environment(\.kikiIsGlass, prefs.theme == .glass)
        .preferredColorScheme(prefs.theme.colorScheme)
        .id(prefs.theme)
        .tint(Kiki.sun)
        .onChange(of: router.tab) { _, t in
            if t == .permissions || t == .handsFree { permissions.startPolling(owner: "settings") } else { permissions.stopPolling(owner: "settings") }
        }
        .onAppear { permissions.refresh() }
    }
}

/// Which Settings page is showing (lets heykiki://settings/<page> open a specific page).
@MainActor
final class SettingsRouter: ObservableObject {
    /// The pages, their titles, symbols and order live in NudgeCore (`SettingsPage`), so they can be tested.
    typealias Tab = SettingsPage
    static let shared = SettingsRouter()
    @Published var tab: Tab = .general
    /// Section id to scroll to when a tab opens (e.g. "volume", "bluetooth").
    @Published var scrollTarget: String?
}

/// Keyboard navigation for the whole window: ⌘1…⌘9 pick a page, ⌃Tab / ⌃⇧Tab and ⌘] / ⌘[ step through them.
private struct SettingsKeyboardShortcuts: View {
    @ObservedObject var router: SettingsRouter
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            ForEach(1...9, id: \.self) { n in
                if let page = SettingsPage.forShortcut(n) {
                    Button("") { go(page) }.keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
                }
            }
            Button("") { go(router.tab.step(1)) }.keyboardShortcut(.tab, modifiers: .control)
            Button("") { go(router.tab.step(-1)) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("") { go(router.tab.step(1)) }.keyboardShortcut("]", modifiers: .command)
            Button("") { go(router.tab.step(-1)) }.keyboardShortcut("[", modifiers: .command)
        }
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func go(_ page: SettingsPage) {
        if reduceMotion { router.tab = page } else { withAnimation(.easeOut(duration: 0.15)) { router.tab = page } }
    }
}

private struct SettingsSidebar: View {
    @ObservedObject var router: SettingsRouter
    @ObservedObject var permissions: PermissionCenter
    var showTour: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.uiScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * scale) {
            HStack(spacing: 10) {
                KikiGhost(size: 34, style: .tile).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("HeyKiki").kfont(17, .bold, design: .rounded).foregroundStyle(Kiki.ink)
                    Text("Settings").kfont(11.5, .medium).foregroundStyle(Kiki.ink3)
                }
            }
            .accessibilityElement(children: .combine)
            .kpadding(.horizontal, 10).padding(.top, WindowChrome.height + 6).kpadding(.bottom, 14)

            ForEach(Array(SettingsPage.ordered.enumerated()), id: \.element) { index, tab in
                if index > 0, SettingsPage.ordered[index - 1].group != tab.group {
                    Rectangle().fill(Kiki.line).frame(height: 1).kpadding(.horizontal, 10).kpadding(.vertical, 5)
                        .accessibilityHidden(true)
                }
                SidebarRow(tab: tab, selected: router.tab == tab, badge: tab == .permissions ? permissions.pendingCount() : 0,
                           shortcut: index < 9 ? index + 1 : nil) {
                    if reduceMotion { router.tab = tab } else { withAnimation(.easeOut(duration: 0.15)) { router.tab = tab } }
                }
            }

            Spacer(minLength: 8)

            Button(action: showTour) {
                HStack(spacing: 8) {
                    KikiIcon(symbol: "sparkles", size: 15)
                    Text("Welcome tour").kfont(12.5, .semibold, design: .rounded)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(KikiSecondaryButton(compact: true))
            .accessibilityHint("Shows the first-launch tour again")
            Text("Runs on this Mac \u{00B7} \(Self.version)")
                .kfont(10.5).foregroundStyle(Kiki.ink3)
                .frame(maxWidth: .infinity).kpadding(.top, 6)
        }
        .kpadding(.horizontal, 12).kpadding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { KikiSurface().ignoresSafeArea() }
        .overlay(alignment: .trailing) { Rectangle().fill(Kiki.line).frame(width: 1) }
    }

    static let version = AppVersionText.short(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
}

/// One sidebar entry: icon tile, title, optional badge. Hover and press states; selected is announced to VoiceOver.
private struct SidebarRow: View {
    let tab: SettingsPage
    let selected: Bool
    let badge: Int
    let shortcut: Int?
    let action: () -> Void
    @LocalState private var hovered = false
    @Environment(\.uiScale) private var scale

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10 * scale) {
                KikiIcon(symbol: tab.symbol, size: 18)
                    .foregroundStyle(selected ? Kiki.ink : Kiki.ink2)
                    .kframe(width: 24)
                Text(tab.title).kfont(13.5, selected ? .semibold : .medium, design: .rounded)
                    .foregroundStyle(Kiki.ink)
                Spacer(minLength: 4)
                if badge > 0 {
                    Text("\(badge)")
                        .kfont(10.5, .bold, design: .rounded).foregroundStyle(.white)
                        .kframe(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(Kiki.sun))
                        .accessibilityHidden(true)
                }
            }
            .kpadding(.horizontal, 8).kframe(height: 31)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Kiki.selection : (hovered ? Kiki.hover : Color.clear))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(KikiRowButton())
        .onHover { hovered = $0 }
        .accessibilityLabel(tab.title)
        .accessibilityValue(badge > 0 ? "\(badge) waiting" : "")
        .accessibilityHint(shortcut.map { "Command \($0)" } ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(shortcut.map { "\(tab.title)  \u{2318}\($0)" } ?? tab.title)
    }
}

extension View {
    /// Native grouped Form controls on a plain white card (website style: hairline border, soft shadow).
    func kikiForm() -> some View { modifier(KikiFormStyle()) }
}

/// In a big window the sections stand on their own, as in System Settings: a card around them would be left
/// mostly empty.
private struct KikiFormStyle: ViewModifier {
    @Environment(\.kikiIsRoomy) private var roomy
    @Environment(\.kikiIsGlass) private var glass

    func body(content: Content) -> some View {
        content
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .kfont(13)
            .background {
                if !roomy {
                    Color.clear.kikiGlass(radius: 18, opacity: 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .kpadding(.horizontal, roomy ? 14 : 28).kpadding(.top, 6).kpadding(.bottom, 24)
    }
}

// MARK: - Permissions

private struct PermissionsTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter

    /// Screen Recording sits beside Accessibility, the other half of "ask Kiki about what's in front of you".
    private static var kinds: [PermissionKind] {
        var list = PermissionKind.setupOrder + PermissionKind.allCases.filter { !PermissionKind.setupOrder.contains($0) && $0 != .screenRecording }
        list.insert(.screenRecording, at: (list.firstIndex(of: .accessibility) ?? list.count - 1) + 1)
        return list
    }

    var body: some View {
        let kinds = Self.kinds
        let granted = kinds.filter { permissions.states[$0] == .granted || permissions.states[$0] == .unavailable }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    KikiGhost(size: 48, style: .tile)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tap Allow and macOS shows its own prompt. Skip any row and continue — you can come back here any time. Status refreshes when you return from System Settings.")
                            .kfont(12.5).foregroundStyle(Kiki.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        KikiPermissionProgress(granted: granted, total: kinds.count)
                    }
                }
                .kpadding(16)
                .kikiGlass(radius: 18, opacity: 0.66)

                KikiColumns(spacing: 9) {
                    ForEach(kinds) { k in
                        KikiPermissionCard(kind: k, state: permissions.states[k] ?? .notDetermined, showsDetail: true) { permissions.grant(k) }
                    }
                }

                HStack(spacing: 12) {
                    KikiIcon(symbol: "folder.fill", size: 22).foregroundStyle(Kiki.ink).kframe(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Downloads folder").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                        Text("macOS asks once, the first time the Downloads activity looks at the folder.")
                            .kfont(11.5).foregroundStyle(Kiki.ink2)
                    }
                    Spacer()
                }
                .kpadding(14)
                .kikiGlass(radius: 16, opacity: 0.55, shadow: false)
            }
            .kpadding(.horizontal, 28).kpadding(.top, 6).kpadding(.bottom, 28)
        }
        .scrollIndicators(.never)
        .onAppear { permissions.startPolling(owner: "settings") }
        .onDisappear { permissions.stopPolling(owner: "settings") }
    }
}

private struct MediaTab: View {
    @ObservedObject var prefs: NudgePreferences
    let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    @LocalState private var tick = 0

    var body: some View {
        KikiFormColumns {
            Section("Preferred music app") {
                Picker("Preferred music app", selection: $prefs.preferredMusicApp) {
                    ForEach(PreferredMusicApp.allCases) { Text($0.title).tag($0) }
                }
                Text("“I'm sad, play something” uses this app. Automatic picks whichever is installed or already running.")
                    .kfont(10).foregroundStyle(.secondary)
            }
            Section("Apple Music") {
                Toggle("Apple Music (Music app)", isOn: $prefs.appleMusicEnabled)
                LabeledContent("Status") {
                    Text(MusicSource.isInstalled ? (MusicSource.isRunningNow ? "Running" : "Installed, not running") : "Music is not installed")
                        .foregroundStyle(.secondary)
                }
                Text("Same play, pause and skip as Spotify, through the Music app's scripting interface. macOS asks once for Automation. No Apple ID is used.")
                    .kfont(10).foregroundStyle(.secondary)
            }
            Section("Spotify app") {
                Toggle("Spotify (desktop app)", isOn: $prefs.spotifyEnabled)
                LabeledContent("Status") {
                    Text(SpotifySource.isInstalled ? (SpotifySource.isRunningNow ? "Running" : "Installed, not running") : "Spotify is not installed")
                        .foregroundStyle(.secondary)
                }
                Text("HeyKiki reads Spotify's now-playing info and sends play/pause/skip through Spotify's AppleScript support. macOS asks once for permission (Automation). No account or login is used.")
                    .kfont(10).foregroundStyle(.secondary)
            }
        } right: {
            Section("Spotify Web (Brave)") {
                Toggle("Spotify Web in Brave", isOn: $prefs.spotifyWebEnabled)
                LabeledContent("Brave") {
                    Text(braveStatus).foregroundStyle(.secondary)
                }
                Text("Reads the open.spotify.com tab title (\u{201C}Track \u{2022} Artist\u{201D}) through Brave's AppleScript support - no extension, no Spotify login or API. HeyKiki only checks while Brave is already running and never opens it. macOS asks once to let HeyKiki control Brave (Automation).")
                    .kfont(10).foregroundStyle(.secondary)
                Toggle("Use Brave JavaScript when allowed (recommended)", isOn: $prefs.spotifyWebEnhanced)
                LabeledContent("Brave JavaScript") { Text(jsStatus).foregroundStyle(.secondary) }
                LabeledContent("Media keys") {
                    HStack {
                        Text(MediaKeys.hasPermission ? "Allowed" : "Needs Accessibility").foregroundStyle(.secondary)
                            .fixedSize()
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
                        .kfont(10).foregroundStyle(.orange)
                }
                Text("Play/pause/skip: with Brave › View › Developer › Allow JavaScript from Apple Events turned on, HeyKiki clicks the web player's own buttons in that tab (and reads its artwork and progress). Otherwise it sends system media keys, which needs HeyKiki in System Settings › Privacy & Security › Accessibility and goes to whatever macOS considers the current player.")
                    .kfont(10).foregroundStyle(.secondary)
                Toggle("Look up album artwork", isOn: $prefs.artworkLookup)
                Text("For Apple Music, and when the Brave tab only shows \u{201C}Track \u{2022} Artist\u{201D}, HeyKiki looks the cover up with Apple's public iTunes Search. Only the song title and artist are sent to Apple, once per song; results are cached on this Mac.")
                    .kfont(10).foregroundStyle(.secondary)
            }
        }
        .onReceive(refresh) { _ in tick &+= 1 }
        .background(Text(verbatim: "\(tick)").hidden())   // re-reads live status every 2 s while open
    }

    private var braveStatus: String {
        if !SpotifyWebSource.isBraveInstalled { return "Brave is not installed" }
        if SpotifyWebSource.lastAutomationDenied { return "Permission denied - allow in Settings › Privacy & Security › Automation" }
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
                KikiColumns {
                    ActivityRow(symbol: "timer", tint: .yellow, title: "Focus timer", on: $prefs.focusTimerEnabled,
                                text: "Start from the timer button in the expanded Island (25 min focus, 5 min break, or custom) or from the menu bar. Music keeps playing.") {
                        if prefs.focusTimerEnabled {
                            Toggle("Play a soft sound when a session ends", isOn: $prefs.focusTimerSound)
                                .toggleStyle(.checkbox).kfont(12).foregroundStyle(Kiki.ink2)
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
                            .pickerStyle(.menu).fixedSize().kfont(12).foregroundStyle(Kiki.ink2)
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
                .kpadding(.horizontal, 28).kpadding(.top, 6).kpadding(.bottom, 28)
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
                    Text(title).kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                    Text(text).kfont(12).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                    if on, let status {
                        // The button goes under the status when a narrow card can't hold them side by side.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { statusLine(status).fixedSize(); permissionButton }
                            VStack(alignment: .leading, spacing: 7) { statusLine(status); permissionButton }
                        }
                        .kpadding(.top, 2)
                    }
                    extra()
                }
                Spacer(minLength: 8)
                Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden().tint(Kiki.sun)
            }
            .kpadding(15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .kikiGlass(radius: 16, opacity: on ? 0.72 : 0.55, shadow: on)
            .animation(.easeOut(duration: 0.15), value: on)
        }

        private func statusLine(_ status: String) -> some View {
            HStack(spacing: 6) {
                Circle().fill(needsPermission ? Kiki.amber : Kiki.green).kframe(width: 6, height: 6)
                Text(status).kfont(11.5, .medium).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }

        @ViewBuilder private var permissionButton: some View {
            if needsPermission {
                Button("Allow in Permissions") { SettingsRouter.shared.tab = .permissions }
                    .buttonStyle(KikiPrimaryButton(compact: true))
                    .fixedSize()
            }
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
        case .denied(let why): return "No access - \(why)"
        }
    }

    private var bluetoothStatus: String {
        switch BluetoothWatcher.status {
        case .off: return "Off"
        case .needsPermission: return "Waiting for permission…"
        case .denied: return "No access - allow in System Settings › Privacy & Security › Bluetooth"
        case .watching: return "On"
        case .unavailable: return "Not available on this Mac"
        }
    }

    private var calendarStatus: String {
        switch CalendarWatcher.status {
        case .off: return "Off"
        case .waiting: return "Waiting for permission…"
        case .active: return "On"
        case .denied: return "No access - allow in System Settings › Privacy & Security › Calendars"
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
        KikiFormColumns {
            Section("Kiki actions") {
                LabeledContent("Voice shortcut") { Text("\(prefs.voiceShortcutLabel)  (press again to finish · Esc cancels)").foregroundStyle(.secondary) }
                if !prefs.voiceShortcutNote.isEmpty {
                    Text(prefs.voiceShortcutNote).kfont(10).foregroundStyle(.orange)
                }
                Toggle("Enable voice shortcut (hold ⌃Space to talk)", isOn: $prefs.aiVoiceShortcut)
                Toggle("Speak responses aloud", isOn: $prefs.aiSpeakResponses)
                Picker("Voice", selection: $prefs.kikiVoice) {
                    ForEach(KikiVoices.all) { v in Text("\(v.name) — \(v.blurb)").tag(v.id) }
                }
                Text("Pro. Spoken replies and alerts use this voice. Preview clips are bundled; changing it does not call the network.")
                    .kfont(10).foregroundStyle(.secondary)
                Toggle("Pause music while I talk to Kiki, then resume it", isOn: $prefs.pauseMusicWhileTalking)
                LabeledContent("Hands-free \u{201C}Hey Kiki\u{201D}") {
                    HStack(spacing: 10) {
                        Text(prefs.handsFree ? "On" : "Off").foregroundStyle(.secondary)
                        Button("Open Hands-free") { SettingsRouter.shared.tab = .handsFree }.buttonStyle(KikiLinkButton())
                    }
                }
                .accessibilityElement(children: .combine)
                Text("Explain selected text · explain what you copied · summarize a folder you pick (read-only) · diagnose an error and, with your approval, write a draft fix note. HeyKiki never runs shell commands, never deletes files and never automates websites or accounts.")
                    .kfont(10).foregroundStyle(.secondary)
            }
        } right: {
            Section("Model") {
                Picker("Provider", selection: $prefs.aiProvider) {
                    ForEach(ProviderKind.allCases) { Text($0.title).tag($0) }
                }
                switch prefs.aiProvider {
                case .appleOnDevice:
                    LabeledContent("Apple on-device model") { Text(appleStatus).foregroundStyle(.secondary) }
                    Text("Runs entirely on this Mac. Needs Apple Intelligence turned on in System Settings › Apple Intelligence & Siri.")
                        .kfont(10).foregroundStyle(.secondary)
                case .ollama:
                    TextField("Ollama model", text: $prefs.ollamaModel, prompt: Text("llama3.2"))
                    LabeledContent("Ollama") { Text(ollamaStatus).foregroundStyle(.secondary) }
                    Button("Check Ollama") { Task { ollamaStatus = await OllamaProvider(model: prefs.ollamaModel).availability().reason ?? "Ready" } }
                    Text("Local server at http://127.0.0.1:11434. Nothing leaves your Mac.").kfont(10).foregroundStyle(.secondary)
                case .openAICompatible:
                    Toggle("Allow sending task context to this provider", isOn: $prefs.aiRemoteEnabled)
                    Text("When on, the text HeyKiki needs for a task (your request, the selected/copied text or folder outline, secrets redacted) is sent to the server below. HeyKiki shows you exactly what will be sent and asks before every request.")
                        .kfont(10).foregroundStyle(Kiki.amber)
                    TextField("Base URL", text: $prefs.aiBaseURL, prompt: Text("https://api.example.com/v1"))
                    TextField("Model", text: $prefs.aiModel, prompt: Text("model-name"))
                    HStack {
                        SecureField("API key", text: $keyField, prompt: Text(hasKey ? "Saved in Keychain" : "Paste key (stored in Keychain)"))
                        Button("Save") { Keychain.save(keyField); keyField = ""; hasKey = Keychain.hasKey }
                        if hasKey { Button("Remove") { Keychain.delete(); hasKey = false } }
                    }
                    if !prefs.aiRemoteEnabled {
                        Text("Off - HeyKiki uses the on-device model until you allow this.").kfont(10).foregroundStyle(.secondary)
                    }
                }
            }
        }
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

import AppKit
import Combine
import NudgeCore

/// User preferences backed by UserDefaults. Everything has a sensible default; nothing is required.
@MainActor
final class NudgePreferences: ObservableObject {
    /// Where Kiki sits. `builtIn` is this Mac; `external` is the connected monitor; `external:<id>` is one named monitor.
    struct DisplayChoice: Hashable, Identifiable {
        var rawValue: String
        var id: String { rawValue }
        static let builtIn = DisplayChoice(rawValue: "builtIn")
        static let external = DisplayChoice(rawValue: "external")

        static func stored(_ raw: String?) -> DisplayChoice {
            switch StabilityPolicy.preference(fromSaved: raw) {
            case .builtIn, .primary: return .builtIn
            case .external: return .external
            case .display(let id): return DisplayChoice(rawValue: "external:\(id)")
            }
        }

        static func external(id: UInt32) -> DisplayChoice { DisplayChoice(rawValue: "external:\(id)") }
    }

    enum StyleChoice: String, CaseIterable, Identifiable {
        case automatic, attached, floating, dock
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .attached: return "Attached to notch"
            case .floating: return "Floating pill"
            case .dock: return "Floating pill (above Dock)"
            }
        }
    }

    /// The look of HeyKiki's own windows (Settings, welcome tour) and, for Glass, the floating Island.
    enum ThemeChoice: String, CaseIterable, Identifiable {
        case system, light, dark, glass
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: return "Match macOS"
            case .light: return "Light"
            case .dark: return "Dark"
            case .glass: return "Glass"
            }
        }
        var symbol: String {
            switch self {
            case .system: return "circle.lefthalf.filled"
            case .light: return "sun.max.fill"
            case .dark: return "moon.fill"
            case .glass: return "sparkles.rectangle.stack.fill"
            }
        }
    }

    enum SideChoice: String, CaseIterable, Identifiable {
        case left, right
        var id: String { rawValue }
        var title: String { self == .left ? "Left" : "Right" }
    }

    private let defaults: UserDefaults

    @Published var expandOnHover: Bool = false { didSet { save(expandOnHover, Keys.expandOnHover) } }
    @Published var hoverDelay: Double = 0 { didSet { save(hoverDelay, Keys.hoverDelay) } }
    @Published var showTrackBanner: Bool = false { didSet { save(showTrackBanner, Keys.showTrackBanner) } }
    @Published var showKikiInClosedNotch: Bool = false { didSet { save(showKikiInClosedNotch, Keys.showKikiInClosedNotch) } }
    @Published var display: DisplayChoice = .builtIn { didSet { save(display.rawValue, Keys.display) } }
    @Published var theme: ThemeChoice = .dark { didSet { save(theme.rawValue, Keys.theme) } }
    @Published var style: StyleChoice = .automatic { didSet { save(style.rawValue, Keys.style) } }
    /// Extra gap below the menu bar for the floating pill.
    @Published var floatingGap: Double = 0 { didSet { save(floatingGap, Keys.floatingGap) } }
    @Published var horizontalOffset: Double = 0 { didSet { save(horizontalOffset, Keys.horizontalOffset) } }
    /// Which screen edge the side pill sits on.
    @Published var sideEdge: SideChoice = .right { didSet { save(sideEdge.rawValue, Keys.sideEdge) } }
    /// Gap between the pill and the Dock / the screen edge (above-Dock and side pills).
    @Published var edgeGap: Double = 0 { didSet { save(edgeGap, Keys.edgeGap) } }
    /// Moves the side pill up (positive) or down from the vertical centre.
    @Published var sideVerticalOffset: Double = 0 { didSet { save(sideVerticalOffset, Keys.sideVerticalOffset) } }
    @Published var spotifyEnabled: Bool = false { didSet { save(spotifyEnabled, Keys.spotify) } }
    @Published var spotifyWebEnabled: Bool = false { didSet { save(spotifyWebEnabled, Keys.spotifyWeb) } }
    /// Reads artwork/progress through Brave's "Allow JavaScript from Apple Events" when Brave allows it. On by default; falls back to the tab title.
    @Published var spotifyWebEnhanced: Bool = false { didSet { save(spotifyWebEnhanced, Keys.spotifyWebEnhanced) } }
    @Published var artworkLookup: Bool = false { didSet { save(artworkLookup, Keys.artworkLookup) } }
    @Published var hapticsEnabled: Bool = false { didSet { save(hapticsEnabled, Keys.haptics) } }
    @Published var showInDock: Bool = true { didSet { save(showInDock, Keys.showInDock) } }
    @Published var appleMusicEnabled: Bool = true { didSet { save(appleMusicEnabled, Keys.appleMusic) } }
    @Published var preferredMusicApp: PreferredMusicApp = .automatic { didSet { save(preferredMusicApp.rawValue, Keys.preferredMusicApp) } }
    @Published var kikiVoice: String = KikiVoices.defaultVoiceID { didSet { save(kikiVoice, Keys.kikiVoice) } }
    @Published var introMuted: Bool = false { didSet { save(introMuted, Keys.introMuted) } }
    @Published var focusTimerEnabled: Bool = false { didSet { save(focusTimerEnabled, Keys.focusTimer) } }
    @Published var focusTimerSound: Bool = false { didSet { save(focusTimerSound, Keys.focusTimerSound) } }
    @Published var customTimerMinutes: Int = 0 { didSet { save(customTimerMinutes, Keys.customTimerMinutes) } }
    @Published var batteryEnabled: Bool = false { didSet { save(batteryEnabled, Keys.battery) } }
    @Published var downloadsEnabled: Bool = false { didSet { save(downloadsEnabled, Keys.downloads) } }
    /// On by default, but it only starts once Calendar access is allowed (Settings › Permissions). Never prompts at launch.
    @Published var calendarEnabled: Bool = false { didSet { save(calendarEnabled, Keys.calendar) } }
    /// Minutes before a meeting for the heads-up (one of CalendarLogic.leadChoices).
    @Published var calendarLeadMinutes: Int = 0 { didSet { save(calendarLeadMinutes, Keys.calendarLead) } }
    /// Volume live activity in the notch (Boring Notch / Alcove-style HUD).
    @Published var volumeHUDEnabled: Bool = false { didSet { save(volumeHUDEnabled, Keys.volumeHUD) } }
    /// Clipboard “Clips” - brief notice when you copy text, links, files or images.
    @Published var clipboardEnabled: Bool = false { didSet { save(clipboardEnabled, Keys.clipboard) } }
    /// Bluetooth connect / disconnect live activity. On by default; waits for Bluetooth access (Settings › Permissions).
    @Published var bluetoothEnabled: Bool = false { didSet { save(bluetoothEnabled, Keys.bluetooth) } }
    /// Highest welcome-tour revision the user has finished or closed (0 = never seen).
    var onboardingCompletedVersion: Int {
        get { defaults.integer(forKey: Keys.onboardingVersion) }
        set { defaults.set(newValue, forKey: Keys.onboardingVersion) }
    }
    // Kiki Actions (AI). On-device by default; the remote provider is off until the user enables it.
    @Published var aiProvider: ProviderKind = .appleOnDevice { didSet { save(aiProvider.rawValue, Keys.aiProvider) } }
    @Published var aiRemoteEnabled: Bool = false { didSet { save(aiRemoteEnabled, Keys.aiRemoteEnabled) } }
    @Published var aiBaseURL: String = "" { didSet { save(aiBaseURL, Keys.aiBaseURL) } }
    @Published var aiModel: String = "" { didSet { save(aiModel, Keys.aiModel) } }
    @Published var ollamaModel: String = "" { didSet { save(ollamaModel, Keys.ollamaModel) } }
    @Published var aiSpeakResponses: Bool = false { didSet { save(aiSpeakResponses, Keys.aiSpeak) } }
    @Published var pauseMusicWhileTalking: Bool = false { didSet { save(pauseMusicWhileTalking, Keys.pauseMusic) } }
    @Published var handsFree: Bool = false { didSet { save(handsFree, Keys.handsFree) } }
    @Published var aiVoiceShortcut: Bool = false { didSet { save(aiVoiceShortcut, Keys.aiVoiceShortcut) } }
    /// Not persisted: the voice shortcut that actually registered (⌃Space; ⌃⌥Space or ⌃⌥M when another app owns it).
    @Published var voiceShortcutLabel = "⌃Space"
    @Published var voiceShortcutNote = ""
    /// Last folder the user picked for "summarize this folder" (also where draft fixes may be written).
    var aiLastProject: String? {
        get { defaults.string(forKey: Keys.aiLastProject) }
        set { defaults.set(newValue, forKey: Keys.aiLastProject) }
    }
    // Pro. Each can be switched off individually (Settings › Pro).
    @Published var proVoice: Bool = false { didSet { save(proVoice, Keys.proVoice) } }
    @Published var proSpokenAlerts: Bool = false { didSet { save(proSpokenAlerts, Keys.proSpokenAlerts) } }
    @Published var proBriefs: Bool = false { didSet { save(proBriefs, Keys.proBriefs) } }
    @Published var proClipboardMemory: Bool = false { didSet { save(proClipboardMemory, Keys.proClipMemory) } }
    @Published var proMeetingBriefs: Bool = false { didSet { save(proMeetingBriefs, Keys.proMeetingBriefs) } }
    @Published var proCoaching: Bool = false { didSet { save(proCoaching, Keys.proCoaching) } }
    /// Ask before saving a reminder or note you asked for by voice. Off: she just does it (file writes and reply copies always ask).
    @Published var proConfirmCapture: Bool = false { didSet { save(proConfirmCapture, Keys.proConfirmCapture) } }
    /// "Always allow": skip the Allow card for copying drafted replies / results, and for replacing selected text. Off by default.
    @Published var autoAllowCopy: Bool = false { didSet { save(autoAllowCopy, Keys.autoAllowCopy) } }
    @Published var autoAllowReplace: Bool = false { didSet { save(autoAllowReplace, Keys.autoAllowReplace) } }
    @Published var autoAllowAppControl: Bool = false { didSet { save(autoAllowAppControl, Keys.autoAllowAppControl) } }
    @Published var autoAllowShortcut: Bool = false { didSet { save(autoAllowShortcut, Keys.autoAllowShortcut) } }
    @Published var autoAllowEvent: Bool = false { didSet { save(autoAllowEvent, Keys.autoAllowEvent) } }
    @Published var autoAllowMailSend: Bool = false { didSet { save(autoAllowMailSend, Keys.autoAllowMailSend) } }
    let developerMode: Bool

    /// Key names and factory values live in NudgeCore (`SettingsKeys`, `SettingsDefaults`) so they can be tested.
    typealias Keys = SettingsKeys

    init(config: NudgeConfig, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: SettingsDefaults.registration)
        developerMode = config.developerMode || defaults.bool(forKey: Keys.developerMode)
        load()
    }

    /// True while `load()` copies values in, so nothing is written back (launch-argument overrides such as
    /// `-HandsFreeWake YES` must never become saved settings).
    private var loading = false

    private func save(_ value: Any, _ key: String) {
        guard !loading else { return }
        defaults.set(value, forKey: key)
    }

    /// Reads every setting from UserDefaults (saved value, else launch argument, else the factory default).
    private func load() {
        loading = true
        defer { loading = false }
        expandOnHover = defaults.bool(forKey: Keys.expandOnHover)
        hoverDelay = defaults.double(forKey: Keys.hoverDelay)
        showTrackBanner = defaults.bool(forKey: Keys.showTrackBanner)
        showKikiInClosedNotch = defaults.bool(forKey: Keys.showKikiInClosedNotch)
        display = DisplayChoice.stored(defaults.string(forKey: Keys.display))
        style = StyleChoice(rawValue: NotchStyleSetting.resolved(defaults.string(forKey: Keys.style))) ?? .automatic
        floatingGap = defaults.double(forKey: Keys.floatingGap)
        horizontalOffset = defaults.double(forKey: Keys.horizontalOffset)
        theme = ThemeChoice(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .dark
        sideEdge = SideChoice(rawValue: defaults.string(forKey: Keys.sideEdge) ?? "") ?? .right
        edgeGap = min(40, max(0, defaults.double(forKey: Keys.edgeGap)))
        sideVerticalOffset = defaults.double(forKey: Keys.sideVerticalOffset)
        spotifyEnabled = defaults.bool(forKey: Keys.spotify)
        hapticsEnabled = defaults.bool(forKey: Keys.haptics)
        showInDock = defaults.object(forKey: Keys.showInDock) == nil ? true : defaults.bool(forKey: Keys.showInDock)
        appleMusicEnabled = defaults.object(forKey: Keys.appleMusic) == nil ? true : defaults.bool(forKey: Keys.appleMusic)
        preferredMusicApp = PreferredMusicApp(rawValue: defaults.string(forKey: Keys.preferredMusicApp) ?? "") ?? .automatic
        kikiVoice = defaults.string(forKey: Keys.kikiVoice) ?? KikiVoices.defaultVoiceID
        introMuted = defaults.bool(forKey: Keys.introMuted)
        spotifyWebEnabled = defaults.bool(forKey: Keys.spotifyWeb)
        spotifyWebEnhanced = defaults.bool(forKey: Keys.spotifyWebEnhanced)
        artworkLookup = defaults.bool(forKey: Keys.artworkLookup)
        focusTimerEnabled = defaults.bool(forKey: Keys.focusTimer)
        focusTimerSound = defaults.bool(forKey: Keys.focusTimerSound)
        customTimerMinutes = min(180, max(1, defaults.integer(forKey: Keys.customTimerMinutes)))
        batteryEnabled = defaults.bool(forKey: Keys.battery)
        downloadsEnabled = defaults.bool(forKey: Keys.downloads)
        calendarEnabled = defaults.bool(forKey: Keys.calendar)
        calendarLeadMinutes = CalendarLogic.validLead(defaults.integer(forKey: Keys.calendarLead))
        volumeHUDEnabled = defaults.bool(forKey: Keys.volumeHUD)
        clipboardEnabled = defaults.bool(forKey: Keys.clipboard)
        bluetoothEnabled = defaults.bool(forKey: Keys.bluetooth)
        aiProvider = ProviderKind(rawValue: defaults.string(forKey: Keys.aiProvider) ?? "") ?? .appleOnDevice
        aiRemoteEnabled = defaults.bool(forKey: Keys.aiRemoteEnabled)
        aiBaseURL = defaults.string(forKey: Keys.aiBaseURL) ?? ""
        aiModel = defaults.string(forKey: Keys.aiModel) ?? ""
        ollamaModel = defaults.string(forKey: Keys.ollamaModel) ?? "llama3.2"
        aiSpeakResponses = defaults.bool(forKey: Keys.aiSpeak)
        aiVoiceShortcut = defaults.bool(forKey: Keys.aiVoiceShortcut)
        handsFree = defaults.bool(forKey: Keys.handsFree)
        pauseMusicWhileTalking = defaults.bool(forKey: Keys.pauseMusic)
        proVoice = defaults.bool(forKey: Keys.proVoice)
        proSpokenAlerts = defaults.bool(forKey: Keys.proSpokenAlerts)
        proBriefs = defaults.bool(forKey: Keys.proBriefs)
        proClipboardMemory = defaults.bool(forKey: Keys.proClipMemory)
        proMeetingBriefs = defaults.bool(forKey: Keys.proMeetingBriefs)
        proCoaching = defaults.bool(forKey: Keys.proCoaching)
        proConfirmCapture = defaults.bool(forKey: Keys.proConfirmCapture)
        autoAllowCopy = defaults.bool(forKey: Keys.autoAllowCopy)
        autoAllowReplace = defaults.bool(forKey: Keys.autoAllowReplace)
        autoAllowShortcut = defaults.bool(forKey: Keys.autoAllowShortcut)
        autoAllowAppControl = defaults.bool(forKey: Keys.autoAllowAppControl)
        autoAllowEvent = defaults.bool(forKey: Keys.autoAllowEvent)
        autoAllowMailSend = defaults.bool(forKey: Keys.autoAllowMailSend)
    }

    /// Settings › About › Reset to defaults. Removes the saved value of every setting that has a factory default, so
    /// each one falls back to `SettingsDefaults`. Never touches the welcome-tour progress, developer mode, the last
    /// picked folder, the licence, rules, Kiki's memory, the Keychain API key or launch at
    /// login (those are not NudgePreferences keys). Returns the keys it cleared.
    /// Settings › Notch › Reset placement: gaps and offsets back to their defaults (centred). Style and Display stay.
    func resetPlacement() {
        for key in PlacementRange.resetKeys { defaults.removeObject(forKey: key) }
        load()
    }

    @discardableResult
    func resetToDefaults() -> [String] {
        let keys = SettingsReset.defaultKeysToReset
        for key in keys { defaults.removeObject(forKey: key) }
        load()
        return keys
    }
}

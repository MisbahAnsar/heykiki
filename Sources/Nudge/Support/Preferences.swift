import AppKit
import Combine
import NudgeCore

/// User preferences backed by UserDefaults. Everything has a sensible default; nothing is required.
@MainActor
final class NudgePreferences: ObservableObject {
    enum DisplayChoice: String, CaseIterable, Identifiable {
        case builtIn, primary
        var id: String { rawValue }
        var title: String { self == .builtIn ? "Built-in display (with notch)" : "Primary display" }
    }

    enum StyleChoice: String, CaseIterable, Identifiable {
        case automatic, attached, floating, dock, side
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .attached: return "Attached to notch"
            case .floating: return "Floating pill"
            case .dock: return "Floating pill (above Dock)"
            case .side: return "Floating pill (side)"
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

    @Published var expandOnHover: Bool { didSet { defaults.set(expandOnHover, forKey: Keys.expandOnHover) } }
    @Published var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) } }
    @Published var showTrackBanner: Bool { didSet { defaults.set(showTrackBanner, forKey: Keys.showTrackBanner) } }
    @Published var showKikiInClosedNotch: Bool { didSet { defaults.set(showKikiInClosedNotch, forKey: Keys.showKikiInClosedNotch) } }
    @Published var display: DisplayChoice { didSet { defaults.set(display.rawValue, forKey: Keys.display) } }
    @Published var theme: ThemeChoice { didSet { defaults.set(theme.rawValue, forKey: Keys.theme) } }
    @Published var style: StyleChoice { didSet { defaults.set(style.rawValue, forKey: Keys.style) } }
    /// Extra gap below the menu bar for the floating pill.
    @Published var floatingGap: Double { didSet { defaults.set(floatingGap, forKey: Keys.floatingGap) } }
    @Published var horizontalOffset: Double { didSet { defaults.set(horizontalOffset, forKey: Keys.horizontalOffset) } }
    /// Which screen edge the side pill sits on.
    @Published var sideEdge: SideChoice { didSet { defaults.set(sideEdge.rawValue, forKey: Keys.sideEdge) } }
    /// Gap between the pill and the Dock / the screen edge (above-Dock and side pills).
    @Published var edgeGap: Double { didSet { defaults.set(edgeGap, forKey: Keys.edgeGap) } }
    /// Moves the side pill up (positive) or down from the vertical centre.
    @Published var sideVerticalOffset: Double { didSet { defaults.set(sideVerticalOffset, forKey: Keys.sideVerticalOffset) } }
    @Published var spotifyEnabled: Bool { didSet { defaults.set(spotifyEnabled, forKey: Keys.spotify) } }
    @Published var spotifyWebEnabled: Bool { didSet { defaults.set(spotifyWebEnabled, forKey: Keys.spotifyWeb) } }
    /// Reads artwork/progress through Brave's "Allow JavaScript from Apple Events" when Brave allows it. On by default; falls back to the tab title.
    @Published var spotifyWebEnhanced: Bool { didSet { defaults.set(spotifyWebEnhanced, forKey: Keys.spotifyWebEnhanced) } }
    @Published var artworkLookup: Bool { didSet { defaults.set(artworkLookup, forKey: Keys.artworkLookup) } }
    @Published var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Keys.haptics) } }
    @Published var focusTimerEnabled: Bool { didSet { defaults.set(focusTimerEnabled, forKey: Keys.focusTimer) } }
    @Published var focusTimerSound: Bool { didSet { defaults.set(focusTimerSound, forKey: Keys.focusTimerSound) } }
    @Published var customTimerMinutes: Int { didSet { defaults.set(customTimerMinutes, forKey: Keys.customTimerMinutes) } }
    @Published var batteryEnabled: Bool { didSet { defaults.set(batteryEnabled, forKey: Keys.battery) } }
    @Published var downloadsEnabled: Bool { didSet { defaults.set(downloadsEnabled, forKey: Keys.downloads) } }
    /// On by default, but it only starts once Calendar access is allowed (Settings › Permissions). Never prompts at launch.
    @Published var calendarEnabled: Bool { didSet { defaults.set(calendarEnabled, forKey: Keys.calendar) } }
    /// Minutes before a meeting for the heads-up (one of CalendarLogic.leadChoices).
    @Published var calendarLeadMinutes: Int { didSet { defaults.set(calendarLeadMinutes, forKey: Keys.calendarLead) } }
    /// Volume live activity in the notch (Boring Notch / Alcove-style HUD).
    @Published var volumeHUDEnabled: Bool { didSet { defaults.set(volumeHUDEnabled, forKey: Keys.volumeHUD) } }
    /// Clipboard “Clips” — brief notice when you copy text, links, files or images.
    @Published var clipboardEnabled: Bool { didSet { defaults.set(clipboardEnabled, forKey: Keys.clipboard) } }
    /// Bluetooth connect / disconnect live activity. On by default; waits for Bluetooth access (Settings › Permissions).
    @Published var bluetoothEnabled: Bool { didSet { defaults.set(bluetoothEnabled, forKey: Keys.bluetooth) } }
    /// Highest welcome-tour revision the user has finished or closed (0 = never seen).
    var onboardingCompletedVersion: Int {
        get { defaults.integer(forKey: Keys.onboardingVersion) }
        set { defaults.set(newValue, forKey: Keys.onboardingVersion) }
    }
    // Kiki Actions (AI). On-device by default; the remote provider is off until the user enables it.
    @Published var aiProvider: ProviderKind { didSet { defaults.set(aiProvider.rawValue, forKey: Keys.aiProvider) } }
    @Published var aiRemoteEnabled: Bool { didSet { defaults.set(aiRemoteEnabled, forKey: Keys.aiRemoteEnabled) } }
    @Published var aiBaseURL: String { didSet { defaults.set(aiBaseURL, forKey: Keys.aiBaseURL) } }
    @Published var aiModel: String { didSet { defaults.set(aiModel, forKey: Keys.aiModel) } }
    @Published var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: Keys.ollamaModel) } }
    @Published var aiSpeakResponses: Bool { didSet { defaults.set(aiSpeakResponses, forKey: Keys.aiSpeak) } }
    @Published var pauseMusicWhileTalking: Bool { didSet { defaults.set(pauseMusicWhileTalking, forKey: Keys.pauseMusic) } }
    @Published var handsFree: Bool { didSet { defaults.set(handsFree, forKey: Keys.handsFree) } }
    @Published var aiVoiceShortcut: Bool { didSet { defaults.set(aiVoiceShortcut, forKey: Keys.aiVoiceShortcut) } }
    /// Not persisted: the voice shortcut that actually registered (⌃Space; ⌃⌥Space or ⌃⌥M when another app owns it).
    @Published var voiceShortcutLabel = "⌃Space"
    @Published var voiceShortcutNote = ""
    /// Last folder the user picked for "summarize this folder" (also where draft fixes may be written).
    var aiLastProject: String? {
        get { defaults.string(forKey: Keys.aiLastProject) }
        set { defaults.set(newValue, forKey: Keys.aiLastProject) }
    }
    // Pro. Each can be switched off individually (Settings › Pro).
    @Published var proVoice: Bool { didSet { defaults.set(proVoice, forKey: Keys.proVoice) } }
    @Published var proSpokenAlerts: Bool { didSet { defaults.set(proSpokenAlerts, forKey: Keys.proSpokenAlerts) } }
    @Published var proBriefs: Bool { didSet { defaults.set(proBriefs, forKey: Keys.proBriefs) } }
    @Published var proClipboardMemory: Bool { didSet { defaults.set(proClipboardMemory, forKey: Keys.proClipMemory) } }
    @Published var proMeetingBriefs: Bool { didSet { defaults.set(proMeetingBriefs, forKey: Keys.proMeetingBriefs) } }
    @Published var proCoaching: Bool { didSet { defaults.set(proCoaching, forKey: Keys.proCoaching) } }
    /// Ask before saving a reminder or note you asked for by voice. Off: she just does it (file writes and reply copies always ask).
    @Published var proConfirmCapture: Bool { didSet { defaults.set(proConfirmCapture, forKey: Keys.proConfirmCapture) } }
    /// "Always allow": skip the Allow card for copying drafted replies / results, and for replacing selected text. Off by default.
    @Published var autoAllowCopy: Bool { didSet { defaults.set(autoAllowCopy, forKey: Keys.autoAllowCopy) } }
    @Published var autoAllowReplace: Bool { didSet { defaults.set(autoAllowReplace, forKey: Keys.autoAllowReplace) } }
    @Published var autoAllowAppControl: Bool { didSet { defaults.set(autoAllowAppControl, forKey: Keys.autoAllowAppControl) } }
    @Published var autoAllowShortcut: Bool { didSet { defaults.set(autoAllowShortcut, forKey: Keys.autoAllowShortcut) } }
    let developerMode: Bool

    enum Keys {
        static let proVoice = "ProVoice", proSpokenAlerts = "ProSpokenAlerts", proBriefs = "ProBriefs"
        static let proClipMemory = "ProClipboardMemory", proMeetingBriefs = "ProMeetingBriefs", proCoaching = "ProCoaching", proConfirmCapture = "ProConfirmCapture", autoAllowCopy = "AutoAllowCopy", autoAllowReplace = "AutoAllowReplace", autoAllowShortcut = "AutoAllowShortcut", autoAllowAppControl = "AutoAllowAppControl"
        static let expandOnHover = "ExpandOnHover", hoverDelay = "HoverDelay", showTrackBanner = "ShowTrackBanner", showKikiInClosedNotch = "ShowKikiInClosedNotch"
        static let display = "Display", style = "Style", floatingGap = "FloatingGap", horizontalOffset = "HorizontalOffset"
        static let theme = "Theme", sideEdge = "SideEdge", edgeGap = "EdgeGap", sideVerticalOffset = "SideVerticalOffset"
        static let spotify = "SourceSpotify", haptics = "Haptics"
        static let spotifyWeb = "SourceSpotifyWeb", spotifyWebEnhanced = "SpotifyWebEnhanced", artworkLookup = "ArtworkLookup"
        static let focusTimer = "ActivityFocusTimer", focusTimerSound = "FocusTimerSound", customTimerMinutes = "FocusTimerCustomMinutes"
        static let battery = "ActivityBattery", downloads = "ActivityDownloads", calendar = "ActivityCalendar"
        static let calendarLead = "CalendarLeadMinutes"
        static let volumeHUD = "ActivityVolumeHUD", clipboard = "ActivityClipboard", bluetooth = "ActivityBluetooth"
        static let developerMode = "NudgeDeveloperMode", onboardingVersion = "OnboardingCompletedVersion"
        static let aiProvider = "AIProvider", aiRemoteEnabled = "AIRemoteEnabled", aiBaseURL = "AIBaseURL", aiModel = "AIModel"
        static let ollamaModel = "AIOllamaModel", aiSpeak = "AISpeakResponses", aiVoiceShortcut = "AIVoiceShortcut", handsFree = "HandsFreeWake", pauseMusic = "PauseMusicWhileTalking", aiLastProject = "AILastProject"
    }

    init(config: NudgeConfig, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.expandOnHover: true, Keys.hoverDelay: 0.32, Keys.showTrackBanner: true, Keys.showKikiInClosedNotch: true,
            Keys.display: DisplayChoice.builtIn.rawValue, Keys.style: StyleChoice.automatic.rawValue,
            Keys.floatingGap: 6.0, Keys.horizontalOffset: 0.0,
            Keys.theme: ThemeChoice.dark.rawValue, Keys.sideEdge: SideChoice.right.rawValue, Keys.edgeGap: 8.0, Keys.sideVerticalOffset: 0.0,
            Keys.spotify: true, Keys.haptics: true, Keys.spotifyWeb: true, Keys.spotifyWebEnhanced: true, Keys.artworkLookup: true,
            Keys.focusTimer: true, Keys.focusTimerSound: true, Keys.customTimerMinutes: 15,
            Keys.battery: true, Keys.downloads: true, Keys.calendar: true, Keys.calendarLead: CalendarLogic.defaultLead,
            Keys.volumeHUD: false, Keys.clipboard: true, Keys.bluetooth: true,
            Keys.aiProvider: ProviderKind.appleOnDevice.rawValue, Keys.aiRemoteEnabled: false,
            Keys.aiBaseURL: "", Keys.aiModel: "", Keys.ollamaModel: "llama3.2",
            Keys.aiSpeak: false, Keys.aiVoiceShortcut: true, Keys.handsFree: false, Keys.pauseMusic: true,
            Keys.proVoice: true, Keys.proSpokenAlerts: true, Keys.proBriefs: true, Keys.proClipMemory: true,
            Keys.proMeetingBriefs: true, Keys.proCoaching: true, Keys.proConfirmCapture: false, Keys.autoAllowCopy: false, Keys.autoAllowReplace: false, Keys.autoAllowShortcut: false, Keys.autoAllowAppControl: false,
        ])
        expandOnHover = defaults.bool(forKey: Keys.expandOnHover)
        hoverDelay = defaults.double(forKey: Keys.hoverDelay)
        showTrackBanner = defaults.bool(forKey: Keys.showTrackBanner)
        showKikiInClosedNotch = defaults.bool(forKey: Keys.showKikiInClosedNotch)
        display = DisplayChoice(rawValue: defaults.string(forKey: Keys.display) ?? "") ?? .builtIn
        style = StyleChoice(rawValue: defaults.string(forKey: Keys.style) ?? "") ?? .automatic
        floatingGap = defaults.double(forKey: Keys.floatingGap)
        horizontalOffset = defaults.double(forKey: Keys.horizontalOffset)
        theme = ThemeChoice(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .dark
        sideEdge = SideChoice(rawValue: defaults.string(forKey: Keys.sideEdge) ?? "") ?? .right
        edgeGap = min(40, max(0, defaults.double(forKey: Keys.edgeGap)))
        sideVerticalOffset = defaults.double(forKey: Keys.sideVerticalOffset)
        spotifyEnabled = defaults.bool(forKey: Keys.spotify)
        hapticsEnabled = defaults.bool(forKey: Keys.haptics)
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
        developerMode = config.developerMode || defaults.bool(forKey: Keys.developerMode)
    }
}

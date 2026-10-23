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
        case automatic, attached, floating
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .attached: return "Attached to notch"
            case .floating: return "Floating pill"
            }
        }
    }

    private let defaults: UserDefaults

    @Published var expandOnHover: Bool { didSet { defaults.set(expandOnHover, forKey: Keys.expandOnHover) } }
    @Published var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) } }
    @Published var showTrackBanner: Bool { didSet { defaults.set(showTrackBanner, forKey: Keys.showTrackBanner) } }
    @Published var display: DisplayChoice { didSet { defaults.set(display.rawValue, forKey: Keys.display) } }
    @Published var style: StyleChoice { didSet { defaults.set(style.rawValue, forKey: Keys.style) } }
    /// Extra gap below the menu bar for the floating pill.
    @Published var floatingGap: Double { didSet { defaults.set(floatingGap, forKey: Keys.floatingGap) } }
    @Published var horizontalOffset: Double { didSet { defaults.set(horizontalOffset, forKey: Keys.horizontalOffset) } }
    @Published var spotifyEnabled: Bool { didSet { defaults.set(spotifyEnabled, forKey: Keys.spotify) } }
    @Published var spotifyWebEnabled: Bool { didSet { defaults.set(spotifyWebEnabled, forKey: Keys.spotifyWeb) } }
    /// Optional: reads artwork/progress via Brave's "Allow JavaScript from Apple Events". Off by default.
    @Published var spotifyWebEnhanced: Bool { didSet { defaults.set(spotifyWebEnhanced, forKey: Keys.spotifyWebEnhanced) } }
    @Published var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Keys.haptics) } }
    @Published var focusTimerEnabled: Bool { didSet { defaults.set(focusTimerEnabled, forKey: Keys.focusTimer) } }
    @Published var focusTimerSound: Bool { didSet { defaults.set(focusTimerSound, forKey: Keys.focusTimerSound) } }
    @Published var customTimerMinutes: Int { didSet { defaults.set(customTimerMinutes, forKey: Keys.customTimerMinutes) } }
    @Published var batteryEnabled: Bool { didSet { defaults.set(batteryEnabled, forKey: Keys.battery) } }
    @Published var downloadsEnabled: Bool { didSet { defaults.set(downloadsEnabled, forKey: Keys.downloads) } }
    /// Off by default: calendar access is requested only when the user turns this on.
    @Published var calendarEnabled: Bool { didSet { defaults.set(calendarEnabled, forKey: Keys.calendar) } }
    let developerMode: Bool

    enum Keys {
        static let expandOnHover = "ExpandOnHover", hoverDelay = "HoverDelay", showTrackBanner = "ShowTrackBanner"
        static let display = "Display", style = "Style", floatingGap = "FloatingGap", horizontalOffset = "HorizontalOffset"
        static let spotify = "SourceSpotify", haptics = "Haptics"
        static let spotifyWeb = "SourceSpotifyWeb", spotifyWebEnhanced = "SpotifyWebEnhanced"
        static let focusTimer = "ActivityFocusTimer", focusTimerSound = "FocusTimerSound", customTimerMinutes = "FocusTimerCustomMinutes"
        static let battery = "ActivityBattery", downloads = "ActivityDownloads", calendar = "ActivityCalendar"
        static let developerMode = "NudgeDeveloperMode"
    }

    init(config: NudgeConfig, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.expandOnHover: true, Keys.hoverDelay: 0.32, Keys.showTrackBanner: true,
            Keys.display: DisplayChoice.builtIn.rawValue, Keys.style: StyleChoice.automatic.rawValue,
            Keys.floatingGap: 6.0, Keys.horizontalOffset: 0.0,
            Keys.spotify: true, Keys.haptics: true, Keys.spotifyWeb: true, Keys.spotifyWebEnhanced: false,
            Keys.focusTimer: true, Keys.focusTimerSound: true, Keys.customTimerMinutes: 15,
            Keys.battery: true, Keys.downloads: true, Keys.calendar: false,
        ])
        expandOnHover = defaults.bool(forKey: Keys.expandOnHover)
        hoverDelay = defaults.double(forKey: Keys.hoverDelay)
        showTrackBanner = defaults.bool(forKey: Keys.showTrackBanner)
        display = DisplayChoice(rawValue: defaults.string(forKey: Keys.display) ?? "") ?? .builtIn
        style = StyleChoice(rawValue: defaults.string(forKey: Keys.style) ?? "") ?? .automatic
        floatingGap = defaults.double(forKey: Keys.floatingGap)
        horizontalOffset = defaults.double(forKey: Keys.horizontalOffset)
        spotifyEnabled = defaults.bool(forKey: Keys.spotify)
        hapticsEnabled = defaults.bool(forKey: Keys.haptics)
        spotifyWebEnabled = defaults.bool(forKey: Keys.spotifyWeb)
        spotifyWebEnhanced = defaults.bool(forKey: Keys.spotifyWebEnhanced)
        focusTimerEnabled = defaults.bool(forKey: Keys.focusTimer)
        focusTimerSound = defaults.bool(forKey: Keys.focusTimerSound)
        customTimerMinutes = min(180, max(1, defaults.integer(forKey: Keys.customTimerMinutes)))
        batteryEnabled = defaults.bool(forKey: Keys.battery)
        downloadsEnabled = defaults.bool(forKey: Keys.downloads)
        calendarEnabled = defaults.bool(forKey: Keys.calendar)
        developerMode = config.developerMode || defaults.bool(forKey: Keys.developerMode)
    }
}

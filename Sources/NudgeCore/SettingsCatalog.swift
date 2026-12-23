import Foundation

// MARK: - Settings: pages, keys, defaults and reset (pure; the app's NudgePreferences and Settings window use these)

/// Every Settings page, in sidebar order. Raw values are the `heykiki://settings/<page>` names, so the old ones
/// (general, permissions, activities, media, assistant, pro, rules, askKiki) keep working.
public enum SettingsPage: String, CaseIterable, Sendable, Identifiable {
    case general, notch, assistant, handsFree, activities, media, permissions, pro, rules, askKiki, about
    public var id: String { rawValue }

    /// Sidebar groups (a small gap is drawn between them).
    public enum Group: Int, Sendable, CaseIterable { case app, kiki, extras, info }

    public var group: Group {
        switch self {
        case .general, .notch, .activities, .media: return .app
        case .assistant, .handsFree, .permissions: return .kiki
        case .pro, .rules, .askKiki: return .extras
        case .about: return .info
        }
    }

    /// Sidebar order: grouped, and within a group in declaration order.
    public static let ordered: [SettingsPage] = Group.allCases.flatMap { g in allCases.filter { $0.group == g } }

    public var title: String {
        switch self {
        case .general: return "General"
        case .notch: return "Notch"
        case .assistant: return "Kiki voice"
        case .handsFree: return "Hands-free"
        case .activities: return "Activities"
        case .media: return "Music"
        case .permissions: return "Permissions"
        case .pro: return "Pro"
        case .rules: return "Rules"
        case .askKiki: return "Ask Kiki"
        case .about: return "About"
        }
    }

    public var subtitle: String {
        switch self {
        case .general: return "Theme, startup and the basics."
        case .notch: return "How the Island looks, where it sits and how it opens."
        case .assistant: return "Talk to Kiki with a shortcut. On-device by default."
        case .handsFree: return "Say \u{201C}Hey Kiki\u{201D} instead of pressing a key. Off unless you turn it on."
        case .activities: return "Choose what shows up in your notch."
        case .media: return "Spotify or Apple Music. No logins, no extensions."
        case .permissions: return "What HeyKiki may use on this Mac, and why. Nothing is asked until you tap Allow."
        case .pro: return "Basic or Pro. Paste a license key, or start a trial."
        case .rules: return "Things you told Kiki to do automatically."
        case .askKiki: return "Everything Kiki can do, with sentences to try."
        case .about: return "Version, logs and resetting settings."
        }
    }

    public var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .notch: return "capsule.fill"
        case .assistant: return "waveform"
        case .handsFree: return "ear.fill"
        case .activities: return "square.stack.3d.up.fill"
        case .media: return "music.note"
        case .permissions: return "hand.raised.fill"
        case .pro: return "sparkles"
        case .rules: return "bolt.fill"
        case .askKiki: return "questionmark.bubble.fill"
        case .about: return "info.circle.fill"
        }
    }

    /// Accepts the raw value or a friendly alias, case- and punctuation-insensitive
    /// (`voice`, `music`, `hands-free`, `look`, `logs`, …).
    public static func resolve(_ name: String) -> SettingsPage? {
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        if let p = allCases.first(where: { $0.rawValue.lowercased() == key }) { return p }
        switch key {
        case "voice", "kiki", "kikivoice", "ai", "shortcut": return .assistant
        case "handsfreewake", "heykiki", "wake", "wakeword": return .handsFree
        case "music", "spotify", "applemusic": return .media
        case "look", "island", "placement", "appearance", "display": return .notch
        case "logs", "diagnostics", "version", "reset": return .about
        case "privacy", "permission": return .permissions
        case "ask", "examples", "help": return .askKiki
        default: return nil
        }
    }

    /// Next / previous page in sidebar order, wrapping around (keyboard navigation).
    public func step(_ delta: Int) -> SettingsPage {
        let list = Self.ordered
        guard let i = list.firstIndex(of: self), !list.isEmpty else { return self }
        let n = list.count
        return list[((i + delta) % n + n) % n]
    }

    /// ⌘1 … ⌘9 select the first nine pages in sidebar order.
    public static func forShortcut(_ number: Int) -> SettingsPage? {
        guard number >= 1, number <= 9, number <= ordered.count else { return nil }
        return ordered[number - 1]
    }
}

/// Every UserDefaults key NudgePreferences reads or writes.
public enum SettingsKeys {
    public static let proVoice = "ProVoice", proSpokenAlerts = "ProSpokenAlerts", proBriefs = "ProBriefs"
    public static let proClipMemory = "ProClipboardMemory", proMeetingBriefs = "ProMeetingBriefs", proCoaching = "ProCoaching"
    public static let proConfirmCapture = "ProConfirmCapture", autoAllowCopy = "AutoAllowCopy", autoAllowReplace = "AutoAllowReplace"
    public static let autoAllowShortcut = "AutoAllowShortcut", autoAllowAppControl = "AutoAllowAppControl"
    public static let autoAllowEvent = "AutoAllowEvent", autoAllowMailSend = "AutoAllowMailSend"
    public static let expandOnHover = "ExpandOnHover", hoverDelay = "HoverDelay", showTrackBanner = "ShowTrackBanner"
    public static let showKikiInClosedNotch = "ShowKikiInClosedNotch"
    public static let display = "Display", style = "Style", floatingGap = "FloatingGap", horizontalOffset = "HorizontalOffset"
    public static let theme = "Theme", sideEdge = "SideEdge", edgeGap = "EdgeGap", sideVerticalOffset = "SideVerticalOffset"
    public static let spotify = "SourceSpotify", haptics = "Haptics"
    public static let spotifyWeb = "SourceSpotifyWeb", spotifyWebEnhanced = "SpotifyWebEnhanced", artworkLookup = "ArtworkLookup"
    public static let focusTimer = "ActivityFocusTimer", focusTimerSound = "FocusTimerSound", customTimerMinutes = "FocusTimerCustomMinutes"
    public static let battery = "ActivityBattery", downloads = "ActivityDownloads", calendar = "ActivityCalendar"
    public static let calendarLead = "CalendarLeadMinutes"
    public static let volumeHUD = "ActivityVolumeHUD", clipboard = "ActivityClipboard", bluetooth = "ActivityBluetooth"
    public static let developerMode = "NudgeDeveloperMode", onboardingVersion = "OnboardingCompletedVersion"
    public static let aiProvider = "AIProvider", aiRemoteEnabled = "AIRemoteEnabled", aiBaseURL = "AIBaseURL", aiModel = "AIModel"
    public static let ollamaModel = "AIOllamaModel", aiSpeak = "AISpeakResponses", aiVoiceShortcut = "AIVoiceShortcut"
    public static let handsFree = "HandsFreeWake", pauseMusic = "PauseMusicWhileTalking", aiLastProject = "AILastProject"
    public static let showInDock = "ShowInDock", preferredMusicApp = "PreferredMusicApp", kikiVoice = "KikiVoice"
    public static let appleMusic = "SourceAppleMusic", introMuted = "IntroAudioMuted"
}

/// A registered default value (Sendable, unlike `Any`).
public enum SettingValue: Equatable, Sendable {
    case bool(Bool), double(Double), int(Int), string(String)

    public var plistValue: Any {
        switch self {
        case .bool(let b): return b
        case .double(let d): return d
        case .int(let i): return i
        case .string(let s): return s
        }
    }
    public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var double: Double? { if case .double(let d) = self { return d }; return nil }
    public var int: Int? { if case .int(let i) = self { return i }; return nil }
    public var string: String? { if case .string(let s) = self { return s }; return nil }
}

/// The factory settings. `NudgePreferences` registers exactly this table, and Reset to defaults returns to it.
public enum SettingsDefaults {
    public typealias K = SettingsKeys
    public static let values: [String: SettingValue] = [
        // Notch
        K.expandOnHover: .bool(true), K.hoverDelay: .double(0.32), K.showTrackBanner: .bool(true), K.showKikiInClosedNotch: .bool(true),
        K.display: .string("builtIn"), K.style: .string("automatic"),
        K.floatingGap: .double(6), K.horizontalOffset: .double(0),
        K.theme: .string("dark"), K.sideEdge: .string("right"), K.edgeGap: .double(8), K.sideVerticalOffset: .double(0),
        K.haptics: .bool(true), K.showInDock: .bool(true),
        // Music
        K.spotify: .bool(true), K.spotifyWeb: .bool(true), K.spotifyWebEnhanced: .bool(true), K.artworkLookup: .bool(true),
        K.appleMusic: .bool(true), K.preferredMusicApp: .string("automatic"), K.kikiVoice: .string("kiki"),
        K.introMuted: .bool(false),
        // Activities
        K.focusTimer: .bool(true), K.focusTimerSound: .bool(true), K.customTimerMinutes: .int(15),
        K.battery: .bool(true), K.downloads: .bool(true), K.calendar: .bool(true), K.calendarLead: .int(CalendarLogic.defaultLead),
        K.volumeHUD: .bool(false), K.clipboard: .bool(true), K.bluetooth: .bool(true),
        // Kiki
        K.aiProvider: .string(ProviderKind.appleOnDevice.rawValue), K.aiRemoteEnabled: .bool(false),
        K.aiBaseURL: .string(""), K.aiModel: .string(""), K.ollamaModel: .string("llama3.2"),
        K.aiSpeak: .bool(false), K.aiVoiceShortcut: .bool(true), K.handsFree: .bool(false), K.pauseMusic: .bool(true),
        // Pro switches (the licence itself is not a setting)
        K.proVoice: .bool(true), K.proSpokenAlerts: .bool(true), K.proBriefs: .bool(true), K.proClipMemory: .bool(true),
        K.proMeetingBriefs: .bool(true), K.proCoaching: .bool(true), K.proConfirmCapture: .bool(false),
        K.autoAllowCopy: .bool(false), K.autoAllowReplace: .bool(false), K.autoAllowShortcut: .bool(false), K.autoAllowAppControl: .bool(false),
        K.autoAllowEvent: .bool(false), K.autoAllowMailSend: .bool(false),
    ]

    /// For `UserDefaults.register(defaults:)`.
    public static var registration: [String: Any] { values.mapValues(\.plistValue) }
}

/// What "Reset to defaults" may touch. It only removes NudgePreferences keys that have a factory default, and never
/// the welcome-tour progress, developer mode, the last picked folder, or anything stored outside these keys
/// (licence, rules, Kiki's memory, Keychain API key, launch at login).
public enum SettingsReset {
    public static let preservedKeys: Set<String> = [SettingsKeys.onboardingVersion, SettingsKeys.developerMode, SettingsKeys.aiLastProject]

    /// Words in a key that mark data, not a setting. A key containing one is never reset, even if registered by mistake.
    public static let protectedFragments = ["license", "licence", "rule", "memory.json", "keychain", "apikey", "token", "onboarding"]

    public static func isProtected(_ key: String) -> Bool {
        if preservedKeys.contains(key) { return true }
        let k = key.lowercased()
        return protectedFragments.contains { k.contains($0) }
    }

    /// The keys to remove, sorted (stable for tests and logs).
    public static func keysToReset<S: Sequence>(registered: S) -> [String] where S.Element == String {
        Array(Set(registered.filter { !isProtected($0) })).sorted()
    }

    /// The keys a reset removes for the factory table.
    public static var defaultKeysToReset: [String] { keysToReset(registered: SettingsDefaults.values.keys) }
}

/// "Version 0.1.0 (1)" for About.
public enum AppVersionText {
    public static func display(short: String?, build: String?) -> String {
        let s = short?.trimmingCharacters(in: .whitespaces) ?? ""
        let b = build?.trimmingCharacters(in: .whitespaces) ?? ""
        switch (s.isEmpty, b.isEmpty) {
        case (true, true): return "Development build"
        case (false, true): return "Version \(s)"
        case (true, false): return "Build \(b)"
        case (false, false): return s == b ? "Version \(s)" : "Version \(s) (\(b))"
        }
    }

    /// Short form for the sidebar footer: "v0.1.0".
    public static func short(_ short: String?) -> String {
        let s = short?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? "dev" : "v\(s)"
    }
}

/// The UI rule "no emojis": catches pictographs and emoji presentation, but not the symbols the UI uses on purpose
/// (⌃ ⌥ ⌘ › · – - “ ” ← →).
public enum UICopy {
    /// Text-style marks that are fine in plain UI copy: ✓ ✕ ✗.
    static let plainDingbats: Set<UInt32> = [0x2713, 0x2715, 0x2717]

    public static func containsEmoji(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0xFE0F || v == 0x20E3 { return true }                 // emoji presentation / keycap
            if (0x1F000...0x1FAFF).contains(v) { return true }           // pictographs, emoticons, transport, flags
            if (0x2600...0x27BF).contains(v), !plainDingbats.contains(v) { return true }  // misc symbols, dingbats (☀ ✨ ✅ ⚠)
            if (0x2B00...0x2BFF).contains(v), v != 0x2B06, v != 0x2B07 { return true }  // ⭐ ⬛ and friends
        }
        return false
    }
}

/// Settings › Notch › Style. The old left/right side pill is not offered; stored `"side"` becomes Automatic.
public enum NotchStyleSetting {
    public static let allowed: Set<String> = ["automatic", "attached", "floating", "dock"]
    public static func resolved(_ raw: String?) -> String {
        guard let raw, allowed.contains(raw) else { return "automatic" }
        return raw
    }
}

/// Settings › Notch › Placement: how far the floating pill may move sideways, snapping to centre, Reset placement,
/// and how wide the expanded Island may be once it sits near a screen edge (so it never runs off the screen).
public enum PlacementRange {
    /// Space kept between the Island and the screen edge.
    public static let edgeMargin: Double = 12
    /// The expanded Island is allowed to narrow to this near an edge (cards still lay out at this width).
    public static let minCardWidth: Double = 360
    /// Within this share of the range from 0, the slider snaps to centre.
    public static let snapShare: Double = 0.04
    /// Gap below the menu bar (and above the Dock / from the side edge).
    public static let gapRange: ClosedRange<Double> = 0...40
    /// The keys "Reset placement" clears (Style and Display are left alone).
    public static let resetKeys = [SettingsKeys.floatingGap, SettingsKeys.horizontalOffset, SettingsKeys.edgeGap, SettingsKeys.sideVerticalOffset]

    /// Largest sideways offset from centre on a screen this wide: the Island's centre may go as far as leaves room for a
    /// `minCardWidth` card plus the margin. On a 1512 pt screen that is 564 pt, so the closed pill's outer edge reaches
    /// about 88% of the way from centre to the edge.
    public static func horizontalLimit(screenWidth: Double) -> Double {
        guard screenWidth.isFinite, screenWidth > 0 else { return 0 }
        return max(0, (screenWidth / 2 - minCardWidth / 2 - edgeMargin).rounded(.down))
    }

    /// A saved offset (possibly from a wider display, or the old ±400 range) kept inside this screen's limit.
    public static func clampOffset(_ offset: Double, screenWidth: Double) -> Double {
        guard offset.isFinite else { return 0 }
        let l = horizontalLimit(screenWidth: screenWidth)
        return min(l, max(-l, offset))
    }

    /// What the slider stores: whole points, and exactly 0 near the middle so the centre is easy to find.
    public static func snapped(_ offset: Double, limit: Double) -> Double {
        guard offset.isFinite else { return 0 }
        if abs(offset) <= max(1, limit * snapShare) { return 0 }
        return min(limit, max(-limit, offset.rounded()))
    }

    /// Widest the expanded Island may be when centred at `islandCenterX`, so it stays `edgeMargin` inside the screen.
    public static func expandedWidthBound(islandCenterX: Double, screenMinX: Double, screenMaxX: Double) -> Double {
        let room = min(islandCenterX - screenMinX, screenMaxX - islandCenterX) - edgeMargin
        return max(minCardWidth, 2 * room)
    }

    /// "Centred", "120 pt right", "80 pt left".
    public static func offsetLabel(_ offset: Double) -> String {
        let v = Int(offset.rounded())
        if v == 0 { return "Centred" }
        return "\(abs(v)) pt \(v > 0 ? "right" : "left")"
    }

    /// "6 pt".
    public static func gapLabel(_ gap: Double) -> String { "\(Int(gap.rounded())) pt" }
}

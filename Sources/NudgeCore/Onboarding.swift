import Foundation

// MARK: - Permissions & first-launch onboarding (pure logic; the app supplies live status)

/// Every macOS permission HeyKiki can use. Order here is the order the onboarding coach shows them.
public enum PermissionKind: String, CaseIterable, Sendable, Identifiable {
    case automationSpotify, automationBrave, accessibility, microphone, speech, calendar, bluetooth
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automationSpotify: return "Control Spotify"
        case .automationBrave: return "Read Spotify in Brave"
        case .accessibility: return "Accessibility"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .calendar: return "Calendar"
        case .bluetooth: return "Bluetooth"
        }
    }

    public var symbol: String {
        switch self {
        case .automationSpotify: return "music.note"
        case .automationBrave: return "globe"
        case .accessibility: return "accessibility"
        case .microphone: return "mic.fill"
        case .speech: return "waveform"
        case .calendar: return "calendar"
        case .bluetooth: return "headphones"
        }
    }

    /// One plain sentence: what it is for and what it never does.
    public var reason: String {
        switch self {
        case .automationSpotify: return "Shows what's playing and lets the Island play, pause and skip. No Spotify login."
        case .automationBrave: return "Reads the open.spotify.com tab title in Brave. No extension, never opens Brave."
        case .accessibility: return "Media keys for web players, and reading text you select when you ask Kiki about it."
        case .microphone: return "Only while you hold ⌃Space or after you tap the mic. Nothing is recorded."
        case .speech: return "Turns what you say into text on this Mac."
        case .calendar: return "Your next meeting about 5 minutes before it starts, with a Join button."
        case .bluetooth: return "A small notice when AirPods or other devices connect or disconnect."
        }
    }

    /// Optional permissions don't block anything in the free Island.
    public var isOptional: Bool { self == .microphone || self == .speech || self == .accessibility }

    /// The System Settings › Privacy & Security pane for this permission.
    public var settingsURL: URL {
        let anchor: String
        switch self {
        case .automationSpotify, .automationBrave: anchor = "Privacy_Automation"
        case .accessibility: anchor = "Privacy_Accessibility"
        case .microphone: anchor = "Privacy_Microphone"
        case .speech: anchor = "Privacy_SpeechRecognition"
        case .calendar: anchor = "Privacy_Calendars"
        case .bluetooth: anchor = "Privacy_Bluetooth"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

public enum PermissionState: String, Sendable, Equatable {
    case granted, notDetermined, denied
    /// The app to automate isn't running, so macOS can't ask yet.
    case needsAppRunning
    /// The app isn't installed / feature unavailable on this Mac.
    case unavailable

    public var label: String {
        switch self {
        case .granted: return "Allowed"
        case .notDetermined: return "Not yet"
        case .denied: return "Denied"
        case .needsAppRunning: return "Open the app first"
        case .unavailable: return "Not installed"
        }
    }

    /// What the row's button should do.
    public enum Action: Equatable, Sendable { case none, prompt, openSettings }
    public var action: Action {
        switch self {
        case .granted, .unavailable: return .none
        case .notDetermined: return .prompt
        case .denied, .needsAppRunning: return .openSettings
        }
    }
}

/// Maps OSStatus from AEDeterminePermissionToAutomateTarget to a permission state.
public enum AutomationStatus {
    public static func state(osStatus: Int32) -> PermissionState {
        switch osStatus {
        case 0: return .granted
        case -1743: return .denied            // errAEEventNotPermitted
        case -1744: return .notDetermined     // errAEEventWouldRequireUserConsent
        case -600: return .needsAppRunning    // procNotFound
        default: return .notDetermined
        }
    }
}

/// Which activities the user picked in onboarding (mirrors the preferences).
public struct OnboardingChoices: Equatable, Sendable {
    public var spotifyApp: Bool, spotifyWeb: Bool, calendar: Bool, bluetooth: Bool, voice: Bool
    public var spotifyInstalled: Bool, braveInstalled: Bool
    public init(spotifyApp: Bool, spotifyWeb: Bool, calendar: Bool, bluetooth: Bool, voice: Bool = true,
                spotifyInstalled: Bool = true, braveInstalled: Bool = true) {
        self.spotifyApp = spotifyApp; self.spotifyWeb = spotifyWeb; self.calendar = calendar
        self.bluetooth = bluetooth; self.voice = voice
        self.spotifyInstalled = spotifyInstalled; self.braveInstalled = braveInstalled
    }
}

public enum OnboardingPlan {
    /// Current onboarding revision. Bump to show the tour again after a big change.
    public static let version = 1

    public static func shouldShow(completedVersion: Int, developerSkip: Bool = false) -> Bool {
        !developerSkip && completedVersion < version
    }

    /// Only the permissions the chosen activities actually use, in display order.
    public static func permissions(for c: OnboardingChoices) -> [PermissionKind] {
        PermissionKind.allCases.filter { k in
            switch k {
            case .automationSpotify: return c.spotifyApp && c.spotifyInstalled
            case .automationBrave: return c.spotifyWeb && c.braveInstalled
            case .accessibility: return c.spotifyWeb || c.voice
            case .microphone, .speech: return c.voice
            case .calendar: return c.calendar
            case .bluetooth: return c.bluetooth
            }
        }
    }

    /// True when every required (non-optional) permission is granted.
    public static func requiredGranted(_ states: [PermissionKind: PermissionState], for kinds: [PermissionKind]) -> Bool {
        kinds.filter { !$0.isOptional }.allSatisfy { states[$0] == .granted || states[$0] == .unavailable }
    }
}

// MARK: - Bluetooth notice formatting

public enum BluetoothLogic {
    /// Bluetooth major device classes (Bluetooth Assigned Numbers, Class of Device).
    public static let majorAudio: UInt32 = 0x04, majorPeripheral: UInt32 = 0x05, majorPhone: UInt32 = 0x02, majorComputer: UInt32 = 0x01

    public static func symbol(name: String, major: UInt32, minor: UInt32) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") || n.contains("headphone") || n.contains("buds") { return "headphones" }
        if n.contains("keyboard") { return "keyboard" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") { return "computermouse" }
        if n.contains("controller") || n.contains("dualsense") || n.contains("xbox") { return "gamecontroller" }
        switch major {
        case majorAudio: return (minor == 0x06 || minor == 0x01) ? "headphones" : "hifispeaker"
        case majorPeripheral:
            // Minor bits 7..6: 01 keyboard, 10 pointing device.
            let kind = (minor >> 4) & 0x3
            return kind == 0x1 ? "keyboard" : (kind == 0x2 ? "computermouse" : "dot.radiowaves.left.and.right")
        case majorPhone: return "iphone"
        default: return "dot.radiowaves.left.and.right"
        }
    }

    public static func title(name: String, connected: Bool) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = clean.isEmpty ? "Bluetooth device" : SystemHUD.clipPreview(clean, limit: 32)
        return "\(display) \(connected ? "connected" : "disconnected")"
    }
}

// MARK: - Clipboard privacy policy

public enum ClipboardPolicy {
    /// nspasteboard.org markers set by password managers and apps for data that must not be shown.
    public static let skipTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword", "com.typeit4me.clipping", "de.petermaurer.TransientPasteboardType",
        "Pasteboard generator type", "net.antelle.keeweb",
    ]

    public static func shouldSkip(types: [String]) -> Bool { types.contains { skipTypes.contains($0) } }

    private static let secretPrefixes = ["sk-", "sk_live_", "sk_test_", "rk_live_", "ghp_", "gho_", "github_pat_", "xox", "xai-",
                                         "AKIA", "AIza", "glpat-", "eyJhbGci", "-----BEGIN"]

    /// Obvious one-shot secrets: API keys, tokens, private keys, long random strings.
    public static func looksSecret(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        if t.contains("PRIVATE KEY") { return true }
        if secretPrefixes.contains(where: { t.hasPrefix($0) }) && !t.contains(" ") { return true }
        if t.count >= 20 && t.allSatisfy({ $0.isHexDigit }) { return true }
        // A long single "word" mixing upper, lower and digits with no dots/slashes looks like a token.
        if t.count >= 32, !t.contains(where: { $0.isWhitespace || $0 == "." || $0 == "/" || $0 == ":" || $0 == "@" }),
           t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "+" || $0 == "=" }),
           t.contains(where: \.isUppercase), t.contains(where: \.isLowercase), t.contains(where: \.isNumber) {
            return true
        }
        return false
    }
}

// MARK: - Volume HUD policy

public enum VolumeHUDPolicy {
    /// The notch HUD only appears when it adds something and never interrupts what the user is doing.
    public static func shouldShow(enabled: Bool, islandExpanded: Bool, aiActive: Bool) -> Bool {
        enabled && !islandExpanded && !aiActive
    }
}

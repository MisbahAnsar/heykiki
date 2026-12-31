import Foundation

// MARK: - Permissions & first-launch onboarding (pure logic; the app supplies live status)

/// Every macOS permission HeyKiki can use. Order here is the order the onboarding coach shows them.
public enum PermissionKind: String, CaseIterable, Sendable, Identifiable {
    case microphone, accessibility, automationSpotify, automationMusic, automationBrave, notifications, speech, calendar, bluetooth, screenRecording
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .microphone: return "Microphone"
        case .accessibility:
            if #available(macOS 27.3, *) { return "App access" }
            return "Accessibility"
        case .automationSpotify: return "Control Spotify"
        case .automationMusic: return "Control Apple Music"
        case .automationBrave: return "Read Spotify in Brave"
        case .notifications: return "Notifications"
        case .speech: return "Speech Recognition"
        case .calendar: return "Calendar"
        case .bluetooth: return "Bluetooth"
        case .screenRecording: return "Screen Recording"
        }
    }

    public var symbol: String {
        switch self {
        case .microphone: return "mic.fill"
        case .accessibility: return "accessibility"
        case .automationSpotify: return "music.note"
        case .automationMusic: return "music.note.list"
        case .automationBrave: return "globe"
        case .notifications: return "bell.fill"
        case .speech: return "waveform"
        case .calendar: return "calendar"
        case .bluetooth: return "headphones"
        case .screenRecording: return "eye"
        }
    }

    /// One plain sentence: what it is for and what it never does.
    public var reason: String {
        switch self {
        case .microphone: return "Only while you hold ⌃Space or after you tap the mic. Nothing is recorded."
        case .accessibility:
            if #available(macOS 27.3, *) {
                return "Choose the apps Kiki may use. She needs that to read text you select, point at a button, type when you ask, and send media keys. You do not need Override System Protections."
            }
            return "Media keys for web players, reading text you select when you ask Kiki about it, and finding the button you ask her to point at."
        case .automationSpotify: return "Shows what's playing and lets the Island play, pause and skip. No Spotify login."
        case .automationMusic: return "Shows what's playing in the Music app and lets the Island play, pause and skip."
        case .automationBrave: return "Reads the open.spotify.com tab title in Brave, and the page you ask about. No extension, never opens Brave."
        case .notifications: return "A banner when a timer ends or an agent needs you. Never used for marketing."
        case .speech: return "Turns what you say into text on this Mac."
        case .calendar: return "Your next meeting about 5 minutes before it starts, with a Join button, and events you ask Kiki to add."
        case .bluetooth: return "A small notice when AirPods or other devices connect or disconnect."
        case .screenRecording: return "One picture of your screen, only when you ask Kiki about it. Never stored."
        }
    }

    /// What still works, and what doesn't, if the user says no. Shown under the reason in Settings › Permissions.
    public var withoutIt: String {
        switch self {
        case .microphone: return "Without it you can still type to Kiki; talking to her and hands-free \u{201C}Hey Kiki\u{201D} are off."
        case .accessibility:
            if #available(macOS 27.3, *) {
                return "Without it, Kiki can't read that app's selection, point at its buttons, or type there. Spotify and Apple Music still work."
            }
            return "Without it media keys for web players, \u{201C}explain this selection\u{201D} and pointing at buttons don't work."
        case .automationSpotify: return "Without it the Island can't see or control the Spotify app."
        case .automationMusic: return "Without it the Island can't see or control the Music app."
        case .automationBrave: return "Without it Spotify playing in Brave won't show up."
        case .notifications: return "Without it finished timers and waiting agents stay in the notch only."
        case .speech: return "Without it Kiki can't understand what you say. Typing still works."
        case .calendar: return "Without it the Island doesn't show meetings and Kiki can't add events."
        case .bluetooth: return "Without it you won't see device connect notices or AirPods battery."
        case .screenRecording: return "Without it Kiki answers from text only."
        }
    }

    /// The Settings page or activity that uses this permission, for "Used by …".
    public var usedBy: String {
        switch self {
        case .automationSpotify, .automationMusic, .automationBrave: return "Music"
        case .accessibility: return "Music, Kiki voice"
        case .microphone, .speech: return "Kiki voice, Hands-free"
        case .notifications: return "Timers, Agents"
        case .calendar: return "Calendar activity"
        case .bluetooth: return "Bluetooth activity"
        case .screenRecording: return "See my screen"
        }
    }

    /// Optional permissions don't block anything in the free Island.
    public var isOptional: Bool { self == .microphone || self == .speech || self == .accessibility || self == .screenRecording }

    /// The System Settings › Privacy & Security pane for this permission.
    public var settingsURL: URL {
        let anchor: String
        switch self {
        case .automationSpotify, .automationMusic, .automationBrave: anchor = "Privacy_Automation"
        case .accessibility:
            if #available(macOS 27.3, *) {
                return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!
            }
            anchor = "Privacy_Accessibility"
        case .microphone: anchor = "Privacy_Microphone"
        case .speech: anchor = "Privacy_SpeechRecognition"
        case .calendar: anchor = "Privacy_Calendars"
        case .bluetooth: anchor = "Privacy_Bluetooth"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        case .notifications: anchor = "Notifications"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    /// Rows the welcome tour and the redesigned Permissions page lead with.
    public static let setupOrder: [PermissionKind] = [
        PermissionKind.microphone, .accessibility, .screenRecording, .automationSpotify, .automationMusic, .automationBrave, .notifications,
    ].filter { $0.isOffered }

    /// Screen Recording is only for screen questions, so it isn't asked for or listed while those are paused.
    public var isOffered: Bool { self != .screenRecording || ScreenVision.isEnabled }
}

public enum PermissionState: String, Sendable, Equatable {
    case granted, notDetermined, denied
    /// The app to automate isn't running, so macOS can't ask yet.
    case needsAppRunning
    /// The app isn't installed / feature unavailable on this Mac.
    case unavailable

    public var label: String {
        switch self {
            case .granted: return "Granted"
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
    public var spotifyInstalled: Bool, braveInstalled: Bool, musicInstalled: Bool
    public init(spotifyApp: Bool, spotifyWeb: Bool, calendar: Bool, bluetooth: Bool, voice: Bool = true,
                spotifyInstalled: Bool = true, braveInstalled: Bool = true, musicInstalled: Bool = true) {
        self.spotifyApp = spotifyApp; self.spotifyWeb = spotifyWeb; self.calendar = calendar
        self.bluetooth = bluetooth; self.voice = voice
        self.spotifyInstalled = spotifyInstalled; self.braveInstalled = braveInstalled
        self.musicInstalled = musicInstalled
    }
}

public enum OnboardingPlan {
    /// Current onboarding revision. Bump to show the tour again after a big change.
    public static let version = 2

    public static func shouldShow(completedVersion: Int, developerSkip: Bool = false) -> Bool {
        !developerSkip && completedVersion < version
    }

    /// Only the permissions the chosen activities actually use, in display order.
    public static func permissions(for c: OnboardingChoices) -> [PermissionKind] {
        PermissionKind.allCases.filter(\.isOffered).filter { k in
            switch k {
            case .automationSpotify: return c.spotifyApp && c.spotifyInstalled
            case .automationMusic: return c.musicInstalled
            case .automationBrave: return c.spotifyWeb && c.braveInstalled
            case .accessibility: return c.spotifyWeb || c.voice
            case .microphone, .speech: return c.voice
            case .notifications: return true
            case .calendar: return c.calendar
            case .bluetooth: return c.bluetooth
            case .screenRecording: return true   // screen questions are on every plan: asked for up front (when not paused)
            }
        }
    }

    /// True when every required (non-optional) permission is granted.
    public static func requiredGranted(_ states: [PermissionKind: PermissionState], for kinds: [PermissionKind]) -> Bool {
        kinds.filter { !$0.isOptional }.allSatisfy { states[$0] == .granted || states[$0] == .unavailable }
    }
}

// MARK: - Welcome tour steps

/// The welcome tour, in order. The app's OnboardingView shows one page per step.
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case meet, ask, voice, setup, plan

    public var label: String {
        switch self {
        case .meet: return "Meet Kiki"
        case .ask: return "Just ask"
        case .voice: return "Pick a voice"
        case .setup: return "Set up"
        case .plan: return "Choose your plan"
        }
    }

    public var headline: String {
        switch self {
        case .meet: return "Meet Kiki."
        case .ask: return "Just ask."
        case .voice: return "Pick a voice."
        case .setup: return "Set up."
        case .plan: return "Choose your plan."
        }
    }

    public var blurb: String {
        switch self {
        case .meet: return "A small ghost in your notch. She listens, then she does the thing."
        case .ask: return "Type what you want. Search, play a song, start a timer, save a note."
        case .voice: return "Every spoken update uses this voice. You can change it later in Settings."
        case .setup: return "Allow only what you need. You can skip any row and continue."
        case .plan: return "Basic for the command panel, Pro for Kiki's voice. The notch turns on once a plan is active."
        }
    }

    /// The footer's main button.
    public var primaryTitle: String {
        switch self {
        case .meet: return "Continue"
        case .plan: return "Continue"
        default: return "Continue"
        }
    }

    /// Optional steps get a "Skip" button next to Continue.
    public var isSkippable: Bool { self == .setup || self == .voice }
    public var skipTitle: String { self == .setup ? "Skip for now" : "Not now" }
    public var showsBack: Bool { self != .meet }
    /// Pages with live permission status (polled only while one of them is showing).
    public var usesPermissions: Bool { self == .setup }

    public func moved(_ delta: Int) -> OnboardingStep? { OnboardingStep(rawValue: rawValue + delta) }

    /// "Step 3 of 6, Permissions" for VoiceOver and the footer.
    public var progressText: String { "\(rawValue + 1) of \(Self.allCases.count) \u{00B7} \(label)" }
}

// MARK: - Kiki's hello from the notch (first launch)

/// Timing for the intro where the notch opens, Kiki says hello in text, and the notch closes again before the
/// welcome window appears. Pure so it can be tested; the view samples it while it runs (about 5 s, then nothing).
public struct NotchIntroScript: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case opening, talking, holding, closing, finished }

    public var lines: [String]
    public var reduceMotion: Bool
    public var charactersPerSecond: Double = 32
    public var linePause: Double = 0.32

    public init(lines: [String] = NotchIntroScript.defaultLines, reduceMotion: Bool = false) {
        self.lines = lines
        self.reduceMotion = reduceMotion
    }

    public static let defaultLines = ["Hi, I\u{2019}m Kiki.", "I live up here, in your notch."]

    /// Reduce Motion: a short fade in and out, the text shown whole, a little longer to read it.
    public var openDuration: Double { reduceMotion ? 0.2 : 0.62 }
    public var closeDuration: Double { reduceMotion ? 0.2 : 0.42 }
    public var holdDuration: Double { reduceMotion ? 2.6 : 1.5 }

    public var talkDuration: Double {
        guard !reduceMotion else { return 0 }
        let chars = lines.reduce(0) { $0 + $1.count }
        return Double(chars) / charactersPerSecond + linePause * Double(max(0, lines.count - 1))
    }

    public var talkStart: Double { openDuration }
    public var holdStart: Double { talkStart + talkDuration }
    public var closeStart: Double { holdStart + holdDuration }
    public var totalDuration: Double { closeStart + closeDuration }

    public func phase(at t: Double) -> Phase {
        if t < talkStart { return .opening }
        if t < holdStart { return .talking }
        if t < closeStart { return .holding }
        if t < totalDuration { return .closing }
        return .finished
    }

    /// How open the notch is, 0 (hardware notch) … 1 (fully open). Eased, never outside 0…1.
    public func openness(at t: Double) -> Double {
        func ease(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        switch phase(at: t) {
        case .opening: return ease(t / openDuration)
        case .talking, .holding: return 1
        case .closing: return 1 - ease((t - closeStart) / closeDuration)
        case .finished: return 0
        }
    }

    /// The text typed so far, one entry per line (lines not reached yet are empty).
    public func visibleLines(at t: Double) -> [String] {
        if reduceMotion { return t >= talkStart && t < totalDuration ? lines : lines.map { _ in "" } }
        if t >= holdStart { return lines }
        var clock = t - talkStart
        var out: [String] = []
        for (i, line) in lines.enumerated() {
            let need = Double(line.count) / charactersPerSecond
            if clock >= need {
                out.append(line)
                clock -= need + (i < lines.count - 1 ? linePause : 0)
            } else if clock > 0 {
                out.append(String(line.prefix(Int(clock * charactersPerSecond))))
                clock = -.infinity
            } else {
                out.append("")
                clock = -.infinity
            }
        }
        return out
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

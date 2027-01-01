import Foundation
import CoreGraphics

/// Pure placement and lifecycle rules for the Island window and the background watchers (Session 4).
/// The app feeds in what AppKit reports (screens, power state); nothing here touches AppKit.
public enum StabilityPolicy {
    /// What the app knows about one connected display.
    public struct Screen: Equatable, Sendable {
        public var id: UInt32
        public var isBuiltIn: Bool
        public var frame: CGRect
        public init(id: UInt32, isBuiltIn: Bool, frame: CGRect) { self.id = id; self.isBuiltIn = isBuiltIn; self.frame = frame }
    }

    public enum DisplayPreference: Equatable, Sendable {
        case builtIn
        /// Legacy saved value: the menu-bar display (`screens[0]`).
        case primary
        /// The first connected display that is not the Mac's built-in screen.
        case external
        /// A specific display, by `CGDirectDisplayID`.
        case display(UInt32)
    }

    /// Saved Settings value → placement preference. `primary` is the old "Primary display" choice and now means
    /// the external monitor, which is what that label failed to do when the Mac itself was the main display.
    public static func preference(fromSaved raw: String?) -> DisplayPreference {
        switch raw {
        case "external", "primary": return .external
        case let value? where value.hasPrefix("external:"):
            if let id = UInt32(value.dropFirst("external:".count)) { return .display(id) }
            return .external
        default: return .builtIn
        }
    }

    /// True when both the Mac's own display and at least one other display are connected, so Settings can offer a choice.
    public static func canChooseDisplay(_ screens: [Screen]) -> Bool {
        screens.contains(where: \.isBuiltIn) && screens.contains(where: { !$0.isBuiltIn })
    }

    /// A monitor that was not connected a moment ago, and only when this Mac is also connected so there is a real choice.
    /// Launch with a monitor already plugged in is not a new monitor: `known` starts as the screens already there.
    public static func newMonitor(known: Set<UInt32>, screens: [Screen]) -> Screen? {
        guard screens.contains(where: \.isBuiltIn) else { return nil }
        return screens.first { !$0.isBuiltIn && !known.contains($0.id) }
    }

    /// The name on the notch button: the monitor's own name, or "Monitor" when macOS gives none.
    public static func monitorTitle(_ name: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Monitor" : clean
    }

    /// Index of the screen the Island belongs on. `screens[0]` is the primary (menu bar) display, as in
    /// `NSScreen.screens`. Built-in preferred but closed (clamshell) or absent: the primary display. External
    /// preferred but unplugged: the built-in display. No screens at all (mid-reconfiguration, all displays
    /// asleep): nil, and the caller waits for the next change.
    public static func targetScreenIndex(_ screens: [Screen], preference: DisplayPreference) -> Int? {
        guard !screens.isEmpty else { return nil }
        switch preference {
        case .builtIn:
            if let i = screens.firstIndex(where: \.isBuiltIn) { return i }
            return 0
        case .primary:
            return 0
        case .external:
            if let i = screens.firstIndex(where: { !$0.isBuiltIn }) { return i }
            if let i = screens.firstIndex(where: \.isBuiltIn) { return i }
            return 0
        case .display(let id):
            if let i = screens.firstIndex(where: { $0.id == id }) { return i }
            if let i = screens.firstIndex(where: { !$0.isBuiltIn }) { return i }
            if let i = screens.firstIndex(where: \.isBuiltIn) { return i }
            return 0
        }
    }

    /// Keeps a top-centred window fully on its screen horizontally (a large horizontal offset set on a wide display
    /// must not push the Island off a smaller one after a resolution change or display swap).
    public static func clampedOriginX(_ x: CGFloat, width: CGFloat, screen: CGRect) -> CGFloat {
        guard width < screen.width else { return (screen.midX - width / 2).rounded() }
        return min(max(x, screen.minX), screen.maxX - width).rounded()
    }

    /// A short description of the display set, logged when it changes (ids, built-in flag, sizes).
    public static func signature(_ screens: [Screen]) -> String {
        screens.map { s in
            "\(s.id)\(s.isBuiltIn ? "b" : "")@\(Int(s.frame.minX)),\(Int(s.frame.minY)) \(Int(s.frame.width))x\(Int(s.frame.height))"
        }.joined(separator: "; ")
    }

    /// Background poll intervals stretch in Low Power Mode (twice as long, capped) so watchers wake the CPU less.
    public static func pollInterval(_ base: TimeInterval, lowPower: Bool, cap: TimeInterval = 120) -> TimeInterval {
        lowPower ? min(cap, max(base, base * 2)) : base
    }

    /// Device connect/disconnect notices are held back around sleep: macOS drops and re-adds Bluetooth devices when
    /// the Mac sleeps and wakes, which would otherwise show a burst of notices on wake.
    public static func quietUntilAfterWake(_ wokeAt: Date, seconds: TimeInterval = 6) -> Date {
        wokeAt.addingTimeInterval(seconds)
    }
}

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

    public enum DisplayPreference: Sendable { case builtIn, primary }

    /// Index of the screen the Island belongs on. `screens[0]` is the primary (menu bar) display, as in
    /// `NSScreen.screens`. Built-in preferred but closed (clamshell) or absent: the primary display. No screens
    /// at all (mid-reconfiguration, all displays asleep): nil, and the caller waits for the next change.
    public static func targetScreenIndex(_ screens: [Screen], preference: DisplayPreference) -> Int? {
        guard !screens.isEmpty else { return nil }
        if preference == .builtIn, let i = screens.firstIndex(where: \.isBuiltIn) { return i }
        return 0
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

import AppKit
import ApplicationServices

/// System media keys (the same events as the F7/F8/F9 keys). macOS routes them to the app that
/// currently owns "Now Playing" (e.g. Brave playing open.spotify.com).
///
/// Posting synthetic key events requires the Accessibility / "post events" permission. Without it
/// macOS silently drops the events, so we check first and ask at most once per launch.
@MainActor
enum MediaKeys {
    // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h
    static let play: Int32 = 16, fast: Int32 = 19, rewind: Int32 = 20

    static var hasPermission: Bool { CGPreflightPostEventAccess() || AXIsProcessTrusted() }

    private static var askedThisLaunch = false

    /// Shows the system prompt (adds HeyKiki to Settings › Privacy & Security › Accessibility) once per launch.
    @discardableResult
    static func requestPermissionOnce() -> Bool {
        if hasPermission { return true }
        guard !askedThisLaunch else { return false }
        askedThisLaunch = true
        return CGRequestPostEventAccess()
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Returns false when the event could not be delivered because permission is missing.
    @discardableResult
    static func send(_ key: Int32) -> Bool {
        guard hasPermission else { return false }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = (Int(key) << 16) | ((down ? 0xa : 0xb) << 8)
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                           context: nil, subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
        return true
    }
}

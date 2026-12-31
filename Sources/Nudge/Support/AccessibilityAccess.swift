import AppKit
import ApplicationServices
import NudgeCore

/// Accessibility on macOS 27.3 and later is per app. Asking without a target, or asking to post events to every
/// app, opens “Choose Apps … to Control” and pushes people toward Override System Protections. HeyKiki asks only
/// for the app a feature is about, and otherwise opens Settings so the user can Choose Apps.
@MainActor
enum AccessibilityAccess {
    static var settingsURL: URL { PermissionKind.accessibility.settingsURL }

    /// True when macOS will let HeyKiki talk to at least one app, or to every app on older systems.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// True when HeyKiki may read or control this app. A missing bundle id falls back to the general check.
    static func canControl(bundleID: String?) -> Bool {
        guard #available(macOS 27.3, *), let bundleID, !bundleID.isEmpty else { return AXIsProcessTrusted() }
        let options: [String: Any] = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false,
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func canControl(pid: pid_t) -> Bool {
        canControl(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
    }

    /// Ask only for `bundleID`. Never asks to control every app.
    static func request(bundleID: String?) {
        if #available(macOS 27.3, *) {
            if let bundleID, !bundleID.isEmpty {
                let options: [String: Any] = [
                    kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID,
                    kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true,
                ]
                _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
            }
            openSettings()
            return
        }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { openSettings() }
    }

    static func openSettings() {
        NSWorkspace.shared.open(settingsURL)
    }
}

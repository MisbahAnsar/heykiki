import AppKit
import ApplicationServices
import NudgeCore

/// On macOS 27.3 and later, a prompt call lists HeyKiki under Recently Requested, and adding it from that
/// menu opens “Choose Apps … to Control”. Allow opens System Settings and does not call that prompt.
/// On the dialog, Choose Apps is enough. Override System Protections is not required.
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

    /// Open the settings page. On 27.3 and later this does not call the prompt API, so HeyKiki is not
    /// added to Recently Requested. The user adds the app and taps Choose Apps.
    static func request(bundleID: String?) {
        if #available(macOS 27.3, *) {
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

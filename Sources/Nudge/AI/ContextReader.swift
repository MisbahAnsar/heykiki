import AppKit
import ApplicationServices

/// Reads context the user pointed at. Never simulates key presses (no silent ⌘C).
@MainActor
enum ContextReader {
    struct FrontApp { let name: String; let pid: pid_t; let bundleID: String? }

    private static var lastExternal: FrontApp?
    private static var tracker: NSObjectProtocol?

    /// Remembers the last app that wasn't HeyKiki, so "type that" still knows where to type even if HeyKiki was
    /// briefly active (a URL or notification activated it) when you asked.
    static func startTracking() {
        guard tracker == nil else { return }
        if let a = NSWorkspace.shared.frontmostApplication, a.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastExternal = FrontApp(name: a.localizedName ?? "App", pid: a.processIdentifier, bundleID: a.bundleIdentifier)
        }
        tracker = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated { lastExternal = FrontApp(name: a.localizedName ?? "App", pid: a.processIdentifier, bundleID: a.bundleIdentifier) }
        }
    }

    static func frontApp() -> FrontApp? {
        if let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            return FrontApp(name: app.localizedName ?? "App", pid: app.processIdentifier, bundleID: app.bundleIdentifier)
        }
        // HeyKiki itself is in front for a moment: use the app you were in.
        if let l = lastExternal, NSRunningApplication(processIdentifier: l.pid) != nil { return l }
        return nil
    }

    static var accessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system Accessibility prompt (only when the user asks to explain a selection).
    static func promptForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    enum SelectionResult { case text(String), empty, notTrusted, unsupported }

    /// AXSelectedText of the focused element in `pid` (the app that was in front when HeyKiki was invoked).
    static func selectedText(pid: pid_t) -> SelectionResult {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return .unsupported }
        let el = f as! AXUIElement
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, kAXSelectedTextAttribute as CFString, &value)
        guard err == .success else { return .unsupported }
        guard let s = value as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        return .text(s)
    }

    /// Clipboard text. Callers must only use this when the user explicitly asked about copied text.
    static func clipboardText() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    static func openAccessibilitySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }
}

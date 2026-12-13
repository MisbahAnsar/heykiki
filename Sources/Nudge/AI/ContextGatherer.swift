import AppKit
import ApplicationServices
import NudgeCore

/// The app you were in, its window title, the web page and the selected text: gathered only for a request that
/// points at them. Anything macOS hasn't allowed is simply left out.
@MainActor
enum ContextGatherer {
    static func gather(front: ContextReader.FrontApp?) async -> AppContext {
        guard let front else { return AppContext() }
        var context = AppContext(app: front.name, window: windowTitle(pid: front.pid))
        if let page = await browserPage(bundleID: front.bundleID) { context.url = page.url; context.title = page.title }
        return context
    }

    private static func windowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let w = window, CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }

    private static let chromium = ["com.brave.Browser", "com.google.Chrome", "company.thebrowser.Browser", "com.microsoft.edgemac"]

    /// The active tab, only if you already allowed HeyKiki to control that browser. Never asks.
    private static func browserPage(bundleID: String?) async -> (url: String, title: String)? {
        guard let bundleID else { return nil }
        let tab: String
        if bundleID == "com.apple.Safari" { tab = "current tab of front window"; }
        else if chromium.contains(bundleID) { tab = "active tab of front window" }
        else { return nil }
        let allowed = await Task.detached { PermissionCenter.determineAutomation(bundleID: bundleID, ask: false) == 0 }.value
        guard allowed else { return nil }
        let name = bundleID == "com.apple.Safari" ? "name" : "title"
        let source = """
        tell application id "\(bundleID)"
            if (count of windows) = 0 then return ""
            set t to \(tab)
            return (URL of t) & linefeed & (\(name) of t)
        end tell
        """
        let output: String? = await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(source, target: bundleID) { result in
                if case .success(let s) = result { c.resume(returning: s) } else { c.resume(returning: nil) }
            }
        }
        let lines = (output ?? "").split(separator: "\n", maxSplits: 1).map(String.init)
        guard let url = lines.first, !url.isEmpty else { return nil }
        return (url, lines.count > 1 ? lines[1] : "")
    }
}

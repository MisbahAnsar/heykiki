import AppKit
import ApplicationServices

/// Types text into whatever field has the cursor in the app you were using, by putting it on the clipboard and
/// pressing ⌘V there, then putting your previous clipboard back. It never presses Return, so nothing is sent or
/// run. Needs the Accessibility / "post events" permission (the same one the media keys use).
@MainActor
enum TextInjector {
    /// Ignore our own clipboard changes (no "copied" clip, nothing added to clipboard memory).
    private(set) static var suppressClipboardUntil = Date.distantPast
    static var isSuppressingClipboard: Bool { Date() < suppressClipboardUntil }

    static var hasPermission: Bool { MediaKeys.hasPermission }

    /// - Returns: false when macOS has not allowed HeyKiki to send key presses.
    @discardableResult
    static func paste(_ text: String, intoApp pid: pid_t?) -> Bool {
        guard hasPermission, !text.isEmpty else { return false }
        if let pid, let app = NSRunningApplication(processIdentifier: pid), !app.isActive { app.activate() }
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
        }
        suppressClipboardUntil = Date().addingTimeInterval(3)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let ours = pb.changeCount
        let delay: TimeInterval = (pid != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier != pid) ? 0.25 : 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            sendCommandV()
            // Put the user's clipboard back once the paste has landed (only if nothing else changed it meanwhile).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                guard pb.changeCount == ours else { return }
                pb.clearContents()
                for item in saved {
                    let it = NSPasteboardItem()
                    for (t, d) in item { it.setData(d, forType: t) }
                    pb.writeObjects([it])
                }
            }
        }
        return true
    }

    private static func sendCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down)   // 9 = V
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}

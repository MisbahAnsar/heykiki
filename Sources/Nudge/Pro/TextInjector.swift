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

    /// Reads the selection of apps that don't expose it to Accessibility: ⌘C, read, put the clipboard back.
    /// Only called when the user asked Kiki to act on their selection. Returns nil if nothing was selected/copied.
    static func copySelection(fromApp pid: pid_t) async -> String? {
        guard hasPermission else { return nil }
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
        }
        let before = pb.changeCount
        suppressClipboardUntil = Date().addingTimeInterval(3)
        if let app = NSRunningApplication(processIdentifier: pid), !app.isActive { app.activate() }
        // While Kiki's own panel has the keyboard, the keys have to go straight to the other app.
        sendKey(8, command: true, to: NSApp.keyWindow == nil ? nil : pid)   // 8 = C
        var text: String?
        for _ in 0..<12 {   // up to ~0.6 s for the app to answer
            try? await Task.sleep(nanoseconds: 50_000_000)
            if pb.changeCount != before { text = pb.string(forType: .string); break }
        }
        if pb.changeCount != before {
            pb.clearContents()
            for item in saved {
                let it = NSPasteboardItem()
                for (t, d) in item { it.setData(d, forType: t) }
                pb.writeObjects([it])
            }
        }
        let t = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t?.isEmpty == false) ? t : nil
    }

    /// Developer testing only: ⌘A in the front app (to make a selection from a script).
    static func devSelectAll() {
        if let f = ContextReader.frontApp(), let app = NSRunningApplication(processIdentifier: f.pid) { app.activate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sendKey(0, command: true) }
    }

    /// Presses one named key ("return", "tab", "down", "cmd+l" …) in the app in front (activating `pid` first when given).
    /// Only a fixed list of keys is allowed. Returns false without Accessibility permission or for an unknown key.
    @discardableResult
    static func press(_ name: String, intoApp pid: pid_t? = nil) -> Bool {
        let keys: [String: (CGKeyCode, Bool, Bool)] = [   // code, command, shift
            "return": (36, false, false), "tab": (48, false, false), "shift+tab": (48, false, true), "down": (125, false, false), "up": (126, false, false),
            "space": (49, false, false), "escape": (53, false, false), "cmd+l": (37, true, false), "cmd+k": (40, true, false), "cmd+t": (17, true, false)]
        guard hasPermission, let k = keys[name.lowercased()] else { return false }
        if let pid, let app = NSRunningApplication(processIdentifier: pid), !app.isActive { app.activate() }
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: k.0, keyDown: down)
            var f: CGEventFlags = []
            if k.1 { f.insert(.maskCommand) }; if k.2 { f.insert(.maskShift) }
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }
        return true
    }

    private static func sendKey(_ key: CGKeyCode, command: Bool, to pid: pid_t? = nil) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
            if command { e?.flags = .maskCommand }
            if let pid { e?.postToPid(pid) } else { e?.post(tap: .cghidEventTap) }
        }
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

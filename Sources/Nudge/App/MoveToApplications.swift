import AppKit
import NudgeCore

/// Offer to copy HeyKiki into /Applications when launched from a DMG, Downloads or the Desktop.
enum MoveToApplications {
    @discardableResult
    static func offerIfNeeded(bundle: Bundle = .main) -> Bool {
        let path = bundle.bundlePath
        guard MoveOffer.shouldOffer(bundlePath: path) else { return false }
        let dest = MoveOffer.destinationURL()
        let alert = NSAlert()
        alert.messageText = "Move HeyKiki to Applications?"
        alert.informativeText = "HeyKiki works best from the Applications folder. Moving it now keeps permissions and updates working. The tour continues after it reopens."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not now")
        alert.alertStyle = .informational
        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        guard choice == .alertFirstButtonReturn else { return false }
        do {
            try move(from: URL(fileURLWithPath: path), to: dest)
            NSWorkspace.shared.open(dest)
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return true
        } catch {
            let fail = NSAlert()
            fail.messageText = "Couldn’t move HeyKiki"
            fail.informativeText = error.localizedDescription + " You can drag HeyKiki into Applications yourself."
            fail.alertStyle = .warning
            fail.addButton(withTitle: "OK")
            fail.runModal()
            return false
        }
    }

    static func move(from src: URL, to dest: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: src, to: dest)
    }
}

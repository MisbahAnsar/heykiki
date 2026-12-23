import AppKit
import NudgeCore

// MARK: - Developer mode: Calendar and Mail (heykiki://dev/hands/...)

extension AppDelegate {
    /// `hands/remove-event?id=…` (default: the last event Kiki added) cleans up after a check.
    func devHands(_ parts: [String], _ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch parts.first {
        case "remove-event":
            if let id = items.first(where: { $0.name == "id" })?.value ?? LocalCalendar.lastAddedID {
                devHandsLastRemoved = LocalCalendar.remove(id: id) ? id : "failed: \(id)"
                if LocalCalendar.lastAddedID == id { LocalCalendar.lastAddedID = nil }
            }
        case "discard-draft":
            // Closes the last draft Kiki opened, without saving or sending it.
            // Or every draft matching ?subject=&to=&body= (all of them, e.g. two identical test drafts).
            func q(_ n: String) -> String? { items.first { $0.name == n }?.value }
            let given = q("subject").map { MailRequest.DraftMark(subject: $0, to: (q("to") ?? "").split(separator: ",").map(String.init), body: q("body") ?? "") }
            guard let mark = given ?? LocalMail.lastDraft else { devHandsLastRemoved = "no draft"; writeDebugState(); return }
            Task { @MainActor in
                let out = (try? await LocalMail.run(MailRequest.discardDraftScript(mark, every: given != nil))) ?? "error"
                devHandsLastRemoved = "draft: \(out)"
                if out.hasPrefix("OK") && given == nil { LocalMail.lastDraft = nil }
                self.writeDebugState()
            }
            return
        case "delete-saved-drafts":
            // Deletes saved drafts whose subject contains ?subject= (8+ characters), to clean up after a check.
            guard let raw = items.first(where: { $0.name == "subject" })?.value, raw.count >= 8 else { return }
            let term = MailRequest.escape(raw)
            Task { @MainActor in
                let out = (try? await LocalMail.run("""
                tell application id "com.apple.mail"
                    set ms to (messages of drafts mailbox whose subject contains "\(term)")
                    set n to count of ms
                    repeat with m in ms
                        delete m
                    end repeat
                    return n as text
                end tell
                """)) ?? "error"
                devHandsLastRemoved = "deleted saved drafts: \(out)"
                self.writeDebugState()
            }
            return
        case "count-drafts":
            // How many saved drafts in Mail have this in their subject (checks a test left nothing behind).
            let term = MailRequest.escape(items.first { $0.name == "subject" }?.value ?? "HeyKiki test")
            Task { @MainActor in
                let out = (try? await LocalMail.run("""
                tell application id "com.apple.mail"
                    return (count of (messages of drafts mailbox whose subject contains "\(term)")) as text
                end tell
                """)) ?? "error"
                devHandsLastRemoved = "saved drafts: \(out)"
                self.writeDebugState()
            }
            return
        default: break
        }
        writeDebugState()
    }

    func devHandsDebug() -> [String: Any] {
        ["lastEventID": LocalCalendar.lastAddedID ?? "", "lastDraft": LocalMail.lastDraft.map { "\($0.subject) → \($0.to.joined(separator: ", "))" } ?? "", "lastRemoved": devHandsLastRemoved]
    }
}

@MainActor private var devHandsLastRemoved = ""

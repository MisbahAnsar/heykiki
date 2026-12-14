import Foundation
import NudgeCore

/// Notes and reminders Kiki saved on this Mac (Saved tab). Newest first.
enum SavedNotes {
    private static let file = "saved-items.json"

    static func all() -> [SavedItem] {
        ProStore.load([SavedItem].self, file) ?? []
    }

    static func add(kind: SavedItem.Kind, text: String, due: Date? = nil) {
        var items = all()
        items.insert(SavedItem(id: UUID().uuidString, kind: kind, text: text, createdAt: Date(), due: due), at: 0)
        ProStore.save(items, file)
    }

    static func clear() { ProStore.wipe(file) }

    static func delete(id: String) {
        ProStore.save(all().filter { $0.id != id }, file)
    }

    static func combined(reminders: [ScheduledReminder], promises: [Promise]) -> [SavedItem] {
        var items = all()
        for r in reminders {
            if items.contains(where: { $0.text == r.title && $0.kind == .reminder }) { continue }
            items.append(SavedItem(id: "rem-\(r.id)", kind: .reminder, text: r.title, createdAt: r.due, due: r.due))
        }
        for p in promises {
            if items.contains(where: { $0.text == p.text }) { continue }
            items.append(SavedItem(id: "pro-\(p.id)", kind: .note, text: p.text, createdAt: p.due ?? Date(), due: p.due))
        }
        return SavedItems.sorted(items)
    }
}

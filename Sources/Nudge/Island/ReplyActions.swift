import NudgeCore
import SwiftUI

/// What can be done with an answer, wired by the app delegate to the session controller.
struct ReplyActions {
    var copy: () -> Void = {}
    /// False when macOS hasn't allowed HeyKiki to type.
    var insert: () -> Bool = { false }
    var saveNote: (@escaping (Bool) -> Void) -> Void = { $0(false) }
}

/// "Copy result", "Insert" and "Save note" under an answer, each confirming for a moment.
struct ReplyButtons: View {
    let actions: ReplyActions
    var compact = false

    private enum Slot { case copy, insert, note }
    @LocalState private var done: Slot?
    @LocalState private var failed: Slot?

    var body: some View {
        HStack(spacing: 8) {
            button(.copy, "Copy result", done: "Copied", failed: "Not copied", symbol: "doc.on.doc") {
                actions.copy()
                flash(.copy, ok: true)
            }
            button(.insert, "Insert", done: "Inserted", failed: "Allow Accessibility", symbol: "text.insert") {
                flash(.insert, ok: actions.insert())
            }
            .help("Type it into the app you were using. It never presses Return.")
            button(.note, "Save note", done: "Saved", failed: "Not saved", symbol: "note.text") {
                actions.saveNote { ok in flash(.note, ok: ok) }
            }
        }
    }

    @ViewBuilder private func button(_ slot: Slot, _ title: String, done doneTitle: String, failed failedTitle: String,
                                     symbol: String, action: @escaping () -> Void) -> some View {
        let label = done == slot ? doneTitle : (failed == slot ? failedTitle : title)
        let icon = done == slot ? "checkmark" : symbol
        if compact {
            Button(action: action) { KikiIcon(symbol: icon, size: 13, weight: 2) }
                .buttonStyle(IslandButtonStyle(diameter: 24))
                .help(label)
                .accessibilityLabel(label)
        } else {
            PillButton(title: label, symbol: icon, action: action)
        }
    }

    private func flash(_ slot: Slot, ok: Bool) {
        done = ok ? slot : nil
        failed = ok ? nil : slot
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if done == slot { done = nil }
            if failed == slot { failed = nil }
        }
    }
}

/// Shown when a request wanted the screen and macOS hasn't allowed it.
struct ScreenAccessPrompt: View {
    var text: String? = nil
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            KikiIcon(symbol: "eye.slash", size: 16).foregroundStyle(Color.white.opacity(0.8))
            Text(text ?? ScreenPlan.enablePrompt)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.65))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            PillButton(title: "Turn on", symbol: nil, action: open)
        }
    }
}

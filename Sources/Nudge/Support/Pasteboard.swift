import AppKit

extension NSPasteboard {
    /// Replaces the clipboard with `text`.
    func replaceContents(with text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}

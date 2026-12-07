import Foundation

/// Standard Edit-menu items a menu-bar (LSUIElement) app must install itself.
/// macOS routes ⌘Z / ⌘X / ⌘C / ⌘V / ⌘A through the Edit menu's key equivalents; without that
/// menu they never reach text fields (Settings, onboarding, Ask Kiki's keyboard fallback).
public enum AppEditMenu {
    public struct Item: Equatable, Sendable {
        public var title: String
        public var selector: String
        /// Passed to `NSMenuItem.keyEquivalent`. An uppercase letter implies Shift (⌘⇧Z for Redo).
        public var keyEquivalent: String
        public var isSeparator: Bool

        public static func command(_ title: String, selector: String, key: String) -> Item {
            Item(title: title, selector: selector, keyEquivalent: key, isSeparator: false)
        }
        public static let separator = Item(title: "", selector: "", keyEquivalent: "", isSeparator: true)
    }

    public static let items: [Item] = [
        .command("Undo", selector: "undo:", key: "z"),
        .command("Redo", selector: "redo:", key: "Z"),
        .separator,
        .command("Cut", selector: "cut:", key: "x"),
        .command("Copy", selector: "copy:", key: "c"),
        .command("Paste", selector: "paste:", key: "v"),
        .separator,
        .command("Select All", selector: "selectAll:", key: "a"),
    ]

    public static func item(titled title: String) -> Item? {
        items.first { !$0.isSeparator && $0.title == title }
    }
}

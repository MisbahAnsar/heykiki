import AppKit
import NudgeCore

/// Installs a hidden main menu so text-field shortcuts work even without a full app menu.
/// Dock visibility is a separate activation-policy toggle (`Show in Dock`).
enum AppMainMenu {
    static func install() {
        let main = NSMenu()

        // First submenu is the application menu; keep it so Edit stays a real Edit menu.
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        for spec in AppEditMenu.items {
            if spec.isSeparator {
                edit.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: spec.title, action: NSSelectorFromString(spec.selector), keyEquivalent: spec.keyEquivalent)
            item.target = nil   // first responder
            edit.addItem(item)
        }
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }
}

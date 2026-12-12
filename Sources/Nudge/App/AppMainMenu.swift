import AppKit
import NudgeCore

/// The menu bar while HeyKiki shows in the Dock. Its key equivalents (⌘W, ⌘Q, ⌘V and the rest) also work when
/// it is a menu-bar-only app with no menu bar of its own.
enum AppMainMenu {
    static func install(settings: Selector, target: AnyObject) {
        let main = NSMenu()

        // The first submenu is the application menu.
        let app = submenu("HeyKiki", in: main)
        add("Settings…", settings, ",", to: app).target = target
        app.addItem(.separator())
        add("Hide HeyKiki", #selector(NSApplication.hide(_:)), "h", to: app)
        add("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", to: app).keyEquivalentModifierMask = [.command, .option]
        add("Show All", #selector(NSApplication.unhideAllApplications(_:)), "", to: app)
        app.addItem(.separator())
        add("Quit HeyKiki", #selector(NSApplication.terminate(_:)), "q", to: app)

        let file = submenu("File", in: main)
        add("Close Window", #selector(NSWindow.performClose(_:)), "w", to: file)

        let edit = submenu("Edit", in: main)
        for spec in AppEditMenu.items {
            if spec.isSeparator {
                edit.addItem(.separator())
                continue
            }
            add(spec.title, NSSelectorFromString(spec.selector), spec.keyEquivalent, to: edit)
        }

        let view = submenu("View", in: main)
        add("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", to: view).keyEquivalentModifierMask = [.command, .control]

        let window = submenu("Window", in: main)
        add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: window)
        add("Zoom", #selector(NSWindow.performZoom(_:)), "", to: window)

        NSApp.mainMenu = main
        NSApp.windowsMenu = window   // macOS adds its own tiling and window-list items here
    }

    private static func submenu(_ title: String, in main: NSMenu) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        item.submenu = menu
        main.addItem(item)
        return menu
    }

    /// No target means the first responder, so each item acts on whichever window is in front.
    @discardableResult
    private static func add(_ title: String, _ action: Selector, _ key: String, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menu.addItem(item)
        return item
    }
}

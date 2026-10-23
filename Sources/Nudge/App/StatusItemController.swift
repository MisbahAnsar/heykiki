import AppKit
import Combine
import NudgeCore

/// Menu bar item: quick controls, settings and quit (Nudge has no Dock icon).
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private unowned let app: AppDelegate
    private let media: MediaCenter
    private let prefs: NudgePreferences

    init(app: AppDelegate, media: MediaCenter, prefs: NudgePreferences) {
        self.app = app
        self.media = media
        self.prefs = prefs
        super.init()
        if let b = item.button {
            b.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Nudge")
            b.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let np = media.nowPlaying {
            let title = NSMenuItem(title: "\(np.title)\(np.artist.isEmpty ? "" : " — \(np.artist)")", action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            menu.addItem(make(np.isPlaying ? "Pause" : "Play", #selector(playPause)))
            menu.addItem(make("Next", #selector(next)))
            menu.addItem(make("Previous", #selector(previous)))
        } else {
            let t = NSMenuItem(title: "Nothing playing", action: nil, keyEquivalent: "")
            t.isEnabled = false
            menu.addItem(t)
        }
        menu.addItem(.separator())
        let toggle = make("Toggle Island", #selector(toggleIsland), key: "n")
        toggle.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(toggle)
        menu.addItem(make("Settings…", #selector(openSettings), key: ","))
        if prefs.developerMode {
            menu.addItem(.separator())
            let dev = NSMenuItem(title: "Developer", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.addItem(make(app.isMockMediaOn ? "Stop Preview Media" : "Start Preview Media", #selector(toggleMock)))
            sub.addItem(make("Assistant Demo", #selector(assistantDemo)))
            sub.addItem(make("Show Notice", #selector(notice)))
            sub.addItem(make("Write Debug State", #selector(debugState)))
            dev.submenu = sub
            menu.addItem(dev)
        }
        menu.addItem(.separator())
        menu.addItem(make("Quit Nudge", #selector(quit), key: "q"))
    }

    private func make(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func playPause() { app.perform(.togglePlayPause) }
    @objc private func next() { app.perform(.next) }
    @objc private func previous() { app.perform(.previous) }
    @objc private func toggleIsland() { app.toggleIsland() }
    @objc private func openSettings() { app.openPreferences() }
    @objc private func toggleMock() { app.setMockMedia(!app.isMockMediaOn) }
    @objc private func assistantDemo() { app.runAssistantDemo() }
    @objc private func notice() { app.showDemoNotice() }
    @objc private func debugState() { app.writeDebugState() }
    @objc private func quit() { NSApp.terminate(nil) }
}

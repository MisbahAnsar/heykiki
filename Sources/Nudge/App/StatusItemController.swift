import AppKit
import Combine
import NudgeCore

/// Menu bar item: quick controls, settings and quit (HeyKiki has no Dock icon).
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
            b.image = Self.menuBarImage()
            b.imagePosition = .imageOnly
            b.imageScaling = .scaleProportionallyDown
            b.toolTip = "Heykiki"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Without a plan the notch is hidden, so the menu bar says why.
    func setActivationRequired(_ required: Bool) {
        item.button?.toolTip = required ? "HeyKiki \u{2014} \(Activation.menuStatus)" : "Heykiki"
    }

    /// Ghost-blob mascot as an 18×18pt template (with @2x/@3x reps). Falls back to SF Symbol.
    private static func menuBarImage() -> NSImage {
        let points = NSSize(width: 18, height: 18)
        let image = NSImage(size: points)
        image.isTemplate = true
        var added = false
        if let base = Bundle.main.resourceURL {
            let files: [(file: String, scale: CGFloat)] = [
                ("MenuBarIcon.png", 1),
                ("MenuBarIcon@2x.png", 2),
                ("MenuBarIcon@3x.png", 3),
            ]
            for f in files {
                let url = base.appendingPathComponent(f.file)
                guard let data = try? Data(contentsOf: url),
                      let rep = NSBitmapImageRep(data: data) else { continue }
                // Point size = pixels / scale so Retina picks the right bitmap.
                rep.size = NSSize(width: CGFloat(rep.pixelsWide) / f.scale,
                                  height: CGFloat(rep.pixelsHigh) / f.scale)
                image.addRepresentation(rep)
                added = true
            }
        }
        if added { return image }
        let fallback = NSImage(systemSymbolName: "face.dashed", accessibilityDescription: "Heykiki")
        fallback?.isTemplate = true
        fallback?.size = points
        return fallback ?? image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let locked = Activation.isRequired(app.pro.planTier)
        if locked {
            let status = NSMenuItem(title: Activation.menuStatus, action: nil, keyEquivalent: "")
            status.isEnabled = false
            status.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
            menu.addItem(status)
            menu.addItem(make(Activation.menuAction, #selector(activate)))
            menu.addItem(.separator())
        }
        if let np = media.nowPlaying {
            let title = NSMenuItem(title: "\(np.title)\(np.artist.isEmpty ? "" : " - \(np.artist)")", action: nil, keyEquivalent: "")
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
        if prefs.focusTimerEnabled && !locked {
            menu.addItem(.separator())
            let ft = NSMenuItem(title: "Focus Timer", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            if let s = app.focusTimer.state {
                let st = NSMenuItem(title: "\(s.title) · \(FocusTimerState.clock(s.remaining())) left\(s.isRunning ? "" : " (paused)")", action: nil, keyEquivalent: "")
                st.isEnabled = false
                sub.addItem(st)
                sub.addItem(make(s.isRunning ? "Pause" : "Resume", #selector(timerPause)))
                sub.addItem(make("Stop", #selector(timerStop)))
                sub.addItem(.separator())
            }
            for (label, kind, minutes) in [("Focus 25 min", FocusTimerState.Kind.focus, 25), ("Break 5 min", .rest, 5),
                                           ("Focus 15 min", .focus, 15), ("Focus 45 min", .focus, 45), ("Focus 60 min", .focus, 60)] {
                let i = make(label, #selector(timerStart(_:)))
                i.representedObject = [kind.rawValue, minutes] as [Any]
                sub.addItem(i)
            }
            ft.submenu = sub
            menu.addItem(ft)
        }
        menu.addItem(.separator())
        if !locked {
            let toggle = make("Toggle Island", #selector(toggleIsland), key: "n")
            toggle.keyEquivalentModifierMask = [.control, .option]
            menu.addItem(toggle)
        }
        if app.pro.isUnlocked {
            let ask = make("Ask Kiki (voice)", #selector(askVoice), key: " ")
            ask.keyEquivalentModifierMask = [.control, .option]
            menu.addItem(ask)
        }
        if app.pro.hasPlan {
            menu.addItem(make("Type to Kiki…", #selector(askType)))
        }
        if !locked { menu.addItem(make("Settings…", #selector(openSettings), key: ",")) }
        menu.addItem(supportItem("Report a bug", #selector(reportBug), help: "Copies a short diagnostic and opens an X direct message"))
        menu.addItem(supportItem("Suggest a feature", #selector(suggestFeature), help: "Opens an X direct message"))
        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        for t in NudgePreferences.ThemeChoice.allCases {
            let i = make(t.title, #selector(pickTheme(_:)))
            i.representedObject = t.rawValue
            i.state = prefs.theme == t ? .on : .off
            i.image = NSImage(systemSymbolName: t.symbol, accessibilityDescription: nil)
            themeMenu.addItem(i)
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)
        menu.addItem(make("Welcome Tour…", #selector(openTour)))
        menu.addItem(make("Check for Updates…", #selector(checkForUpdates)))
        if prefs.developerMode {
            menu.addItem(.separator())
            let dev = NSMenuItem(title: "Developer", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.addItem(make(app.isMockMediaOn ? "Stop Preview Media" : "Start Preview Media", #selector(toggleMock)))
            sub.addItem(make("Assistant Demo", #selector(assistantDemo)))
            sub.addItem(make("Show Notice", #selector(notice)))
            sub.addItem(make("Timer Demo (10 s)", #selector(devTimer)))
            sub.addItem(make("Battery: Charging", #selector(devCharging)))
            sub.addItem(make("Battery: Unplugged", #selector(devUnplugged)))
            sub.addItem(make("Battery: Low", #selector(devLow)))
            sub.addItem(make("Download Finished", #selector(devDownload)))
            sub.addItem(make("Upcoming Meeting", #selector(devCalendar)))
            sub.addItem(make("Clipboard Clip", #selector(devClipboard)))
            sub.addItem(make("Bluetooth Connected", #selector(devBluetooth)))
            sub.addItem(make("Volume HUD", #selector(devVolume)))
            for stage in ["listening", "transcribing", "thinking", "planning", "running", "approval", "completed", "error", "background"] {
                let i = make("AI Preview: \(stage)", #selector(aiPreview(_:)))
                i.representedObject = stage
                sub.addItem(i)
            }
            sub.addItem(make("Write Debug State", #selector(debugState)))
            dev.submenu = sub
            menu.addItem(dev)
        }
        menu.addItem(.separator())
        menu.addItem(make("Quit HeyKiki", #selector(quit), key: "q"))
    }

    private func make(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    private func supportItem(_ title: String, _ sel: Selector, help: String) -> NSMenuItem {
        let i = make(title, sel)
        i.setAccessibilityLabel(title)
        i.setAccessibilityHelp(help)
        return i
    }

    @objc private func playPause() { app.perform(.togglePlayPause) }
    @objc private func next() { app.perform(.next) }
    @objc private func previous() { app.perform(.previous) }
    @objc private func toggleIsland() { app.toggleIsland() }
    @objc private func openSettings() { app.openPreferences() }
    @objc private func activate() { app.showActivation() }
    @objc private func reportBug() {
        SupportContact.reportBug(handsFree: app.prefs.handsFree)
        app.activities.post(IslandNotice(id: "support-copied", symbol: "doc.on.clipboard", title: SupportLinks.copiedNotice,
                                         duration: 2.4, isTransient: false))
    }
    @objc private func suggestFeature() { SupportContact.suggestFeature() }
    @objc private func pickTheme(_ sender: NSMenuItem) {
        if let t = (sender.representedObject as? String).flatMap(NudgePreferences.ThemeChoice.init(rawValue:)) { prefs.theme = t }
    }
    @objc private func openTour() { app.openOnboarding() }
    @objc private func checkForUpdates() { UpdateController.shared.checkForUpdates() }
    @objc private func toggleMock() { app.setMockMedia(!app.isMockMediaOn) }
    @objc private func assistantDemo() { app.runAssistantDemo() }
    @objc private func notice() { app.showDemoNotice() }
    @objc private func debugState() { app.writeDebugState() }
    @objc private func timerStart(_ sender: NSMenuItem) {
        guard let a = sender.representedObject as? [Any], let k = (a.first as? String).flatMap(FocusTimerState.Kind.init(rawValue:)),
              let m = a.last as? Int else { return }
        app.focusTimer.start(k, minutes: Double(m))
    }
    @objc private func timerPause() { app.focusTimer.togglePause() }
    @objc private func timerStop() { app.focusTimer.stop() }
    @objc private func devTimer() { app.devTrigger("timer") }
    @objc private func devCharging() { app.devTrigger("battery", "charging") }
    @objc private func devUnplugged() { app.devTrigger("battery", "unplugged") }
    @objc private func devLow() { app.devTrigger("battery", "low") }
    @objc private func devDownload() { app.devTrigger("download") }
    @objc private func devCalendar() { app.devTrigger("calendar") }
    @objc private func devClipboard() { app.devTrigger("clipboard") }
    @objc private func devBluetooth() { app.devTrigger("bluetooth") }
    @objc private func devVolume() { app.devTrigger("volume") }
    @objc private func askVoice() { app.ai.toggleVoice() }
    @objc private func askType() { app.ai.startTyping() }
    @objc private func aiPreview(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String, let u = URL(string: "heykiki://dev/ai/preview/\(s)") { app.handleDeveloperURL(["ai", "preview", s], u) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

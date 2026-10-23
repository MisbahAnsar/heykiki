import AppKit
import SwiftUI
import Combine
import ServiceManagement
import NudgeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var config = NudgeConfig.load()
    private var prefs: NudgePreferences!
    private let media = MediaCenter()
    private var activities: ActivityCenter!
    private var island: IslandController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey?
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var assistant: AssistantService!

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs = NudgePreferences(config: config)
        // AI: no live provider yet. Developer mode uses the scripted mock to exercise the UI states.
        assistant = prefs.developerMode ? MockAssistantService() : NoopAssistantService()
        activities = ActivityCenter(media: media, assistant: assistant)
        media.onNotice = { [weak self] n in self?.activities.post(n) }

        let model = IslandViewModel(prefs: prefs, activities: activities)
        let actions = IslandActions(
            perform: { [weak self] in self?.media.perform($0) },
            openPreferences: { [weak self] in self?.openPreferences() },
            cancelAssistant: { [weak self] in self?.assistant.cancel() },
            quit: { NSApp.terminate(nil) })
        island = IslandController(model: model, prefs: prefs, actions: actions)
        island.onKeyCommand = { [weak self] in self?.media.perform($0) }
        island.show()

        applySourcePreferences()
        prefs.objectWillChange.debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySourcePreferences() }.store(in: &cancellables)

        statusItem = StatusItemController(app: self, media: media, prefs: prefs)
        hotKey = HotKey { [weak self] in self?.island.model.toggleFromHotKey() }
        if hotKey == nil { Log.app.error("Could not register ⌃⌥N hotkey (in use by another app?)") }

        if CommandLine.arguments.contains("--preview") && prefs.developerMode { setMockMedia(true) }
        Log.app.info("Nudge started (developer mode: \(self.prefs.developerMode))")
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey?.invalidate()
        media.stopAll()
        island?.teardown()
    }

    private func applySourcePreferences() {
        toggle(prefs.spotifyEnabled, name: "Spotify") { SpotifySource() }
        let enhanced = prefs.spotifyWebEnhanced
        toggle(prefs.spotifyWebEnabled, name: "Spotify Web") { SpotifyWebSource(enhanced: enhanced) }
        (media.source(named: "Spotify Web") as? SpotifyWebSource)?.enhanced = enhanced
    }

    private func toggle(_ on: Bool, name: String, make: () -> MediaSource) {
        if on && !media.has(named: name) { media.add(make()) }
        if !on && media.has(named: name) { media.remove(named: name) }
    }

    // MARK: Public actions (menus, URL scheme)

    var developerMode: Bool { prefs.developerMode }
    var isMockMediaOn: Bool { media.has(named: "Preview") }

    func toggleIsland() { island.model.toggleFromHotKey() }
    func perform(_ c: MediaCommand) { media.perform(c) }

    func setMockMedia(_ on: Bool) {
        if on && !media.has(named: "Preview") { media.add(MockMediaSource()) }
        if !on { media.remove(named: "Preview") }
    }

    func runAssistantDemo() { assistant.startListening() }

    func showDemoNotice() {
        activities.post(IslandNotice(symbol: "bell.fill", title: "Design review in 5 minutes", subtitle: "Room 4 · Nudge demo"))
    }

    func openPreferences() {
        if preferencesWindow == nil {
            let view = PreferencesView(prefs: prefs, assistantConfig: config.assistant)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Nudge Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            preferencesWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    /// Developer diagnostics used by the test scripts (only in developer mode).
    func writeDebugState() {
        guard prefs.developerMode, let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = island.model
        let r = island.islandScreenRect, f = island.panelFrame
        var o: [String: Any] = [
            "presentation": "\(m.presentation)", "contentKind": "\(m.contentKind)", "style": m.style.rawValue,
            "notch": ["hasNotch": m.notch.hasNotch, "width": m.notch.width, "height": m.notch.height],
            "islandRect": [r.minX, r.minY, r.width, r.height], "panelFrame": [f.minX, f.minY, f.width, f.height],
            "ignoresMouseEvents": island.ignoresMouseEvents,
            "spotifyInstalled": SpotifySource.isInstalled, "spotifyRunning": SpotifySource.isRunningNow, "braveRunning": SpotifyWebSource.isBraveRunning, "braveAutomationDenied": SpotifyWebSource.lastAutomationDenied, "braveJavaScript": SpotifyWebSource.lastJSStatus.rawValue, "mediaKeysPermission": MediaKeys.hasPermission, "screens": NSScreen.screens.map { $0.localizedName },
        ]
        if let np = media.nowPlaying {
            o["nowPlaying"] = ["title": np.title, "artist": np.artist, "source": np.source.rawValue,
                               "status": np.status.rawValue, "elapsed": np.currentElapsed() ?? -1, "instance": np.instanceID,
                               "statusKnown": np.statusKnown, "artwork": np.artworkURL?.absoluteString ?? ""]
        }
        if let data = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("debug-state.json"))
        }
    }

    // MARK: URL scheme  nudge://toggle | expand | collapse | control/<toggle|next|previous> | preferences | dev/...

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "nudge" { handle(url) }
    }

    private func handle(_ url: URL) {
        let host = url.host ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "toggle": toggleIsland()
        case "expand": island.model.expand(pinned: true, wantsKeyFocus: false)
        case "collapse": island.model.collapse()
        case "preferences", "settings": openPreferences()
        case "control": if let c = parts.first.flatMap(MediaCommand.init(urlName:)) { media.perform(c) }
        case "dev":
            guard prefs.developerMode else { return }
            switch parts.first {
            case "mock-media": setMockMedia(parts.dropFirst().first != "off")
            case "assistant-demo": runAssistantDemo()
            case "notice": showDemoNotice()
            case "state": writeDebugState()
            case "hover": island.model.setHovering(parts.dropFirst().first != "off")
            default: break
            }
        default: break
        }
    }
}

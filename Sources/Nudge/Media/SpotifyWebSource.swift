import AppKit
import NudgeCore

/// Spotify web player (open.spotify.com) in Brave. No extension, no Spotify API, no login:
/// - reads tab titles/URLs through Brave's AppleScript dictionary ("Track • Artist" while playing),
/// - only talks to Brave while it is already running (never launches it),
/// - polls gently: 2 s while a Spotify tab exists, 8 s while Brave runs without one, nothing otherwise,
/// - controls: system media keys (needs Accessibility), or with "Enhanced" mode clicks the player's
///   own buttons via Brave's optional "Allow JavaScript from Apple Events".
@MainActor
final class SpotifyWebSource: MediaSource {
    static let braveBundleID = "com.brave.Browser"
    static let instanceID = "spotify-web"
    static var isBraveRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: braveBundleID).isEmpty }
    static var isBraveInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: braveBundleID) != nil }

    /// Shared status for the Settings window.
    enum JSStatus: String { case unknown, available, blocked }
    static var lastJSStatus: JSStatus = .unknown
    static var lastAutomationDenied = false

    let name = "Spotify Web"
    var onEvent: ((MediaSourceEvent) -> Void)?
    var enhanced: Bool { didSet { if enhanced != oldValue { jsBlockedUntil = nil; if enhanced { schedule(after: 0.2) } } } }

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var current: NowPlaying?
    private var activeTab: SpotifyWebParsing.Tab?
    private var inFlight = false
    private var started = false
    private var reportedPermission = false
    private var permissionDenied = false
    private var jsBlockedUntil: Date?
    private var reportedKeyPermission = false

    init(enhanced: Bool) { self.enhanced = enhanced }

    func start() {
        guard !started else { return }
        started = true
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if bid == Self.braveBundleID { self?.schedule(after: 3) } }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, bid == Self.braveBundleID else { return }
                self.timer?.invalidate(); self.timer = nil
                self.clear()
            }
        })
        if Self.isBraveRunning { schedule(after: 0.5) }
    }

    func stop() {
        started = false
        timer?.invalidate(); timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        clear()
    }

    func owns(_ instanceID: String) -> Bool { instanceID == Self.instanceID }

    private func clear() {
        activeTab = nil
        if current != nil {
            current = nil
            onEvent?(.remove(instanceID: Self.instanceID))
        }
    }

    // MARK: Polling

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        guard started else { return }
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = min(1, interval * 0.2)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // `tab` is a class in Brave's dictionary, so the separator is defined outside the tell block.
    private static let listScript = """
    set sep to character id 9
    set nl to character id 10
    tell application id "com.brave.Browser"
        set out to ""
        repeat with w in (every window)
            set wid to id of w
            set us to URL of every tab of w
            set ts to title of every tab of w
            repeat with i from 1 to count of us
                set u to item i of us
                if u starts with "https://open.spotify.com" then set out to out & (wid as text) & sep & (i as text) & sep & (item i of ts) & sep & u & nl
            end repeat
        end repeat
        return out
    end tell
    """

    private static let probeJS = "(function(){var m=navigator.mediaSession,md=m&&m.metadata;function q(s){var e=document.querySelector('[data-testid='+s+']');return e?e.textContent:''}var art='';if(md&&md.artwork&&md.artwork.length){art=md.artwork[md.artwork.length-1].src}var pb=document.querySelector('[data-testid=control-button-playpause]');return JSON.stringify({state:m?m.playbackState:'',title:md?md.title:'',artist:md?md.artist:'',album:md?md.album:'',art:art,pos:q('playback-position'),dur:q('playback-duration'),label:pb?pb.getAttribute('aria-label'):''})})()"

    private func jsScript(_ js: String, tab: SpotifyWebParsing.Tab) -> String {
        let escaped = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
        tell application id "com.brave.Browser"
            return execute (tab \(tab.tabIndex) of window id \(tab.windowID)) javascript "\(escaped)"
        end tell
        """
    }

    private func poll() {
        guard started else { return }
        guard Self.isBraveRunning else { clear(); return }   // relaunch is observed; no polling meanwhile
        guard !inFlight else { schedule(after: 2); return }
        inFlight = true
        AppleScriptRunner.shared.run(Self.listScript) { [weak self] result in
            guard let self else { return }
            self.inFlight = false
            switch result {
            case .success(let out):
                self.permissionDenied = false
                Self.lastAutomationDenied = false
                let tabs = SpotifyWebParsing.parseTabs(out)
                self.handle(tabs)
                self.schedule(after: tabs.isEmpty ? 8 : 2)
            case .failure(let f):
                Log.media.error("Brave tabs script failed: \(f.code) \(f.message, privacy: .public)")
                if f.isPermissionDenied {
                    self.permissionDenied = true
                    Self.lastAutomationDenied = true
                    if !self.reportedPermission {
                        self.reportedPermission = true
                        self.onEvent?(.problem(IslandNotice(symbol: "lock.fill", title: "Allow Nudge to read Brave tabs",
                                                            subtitle: "System Settings › Privacy & Security › Automation",
                                                            tone: .warning, duration: 5)))
                    }
                    self.clear()
                    self.schedule(after: 30)   // no prompt is shown again once denied; check rarely
                } else {
                    self.schedule(after: 5)
                }
            }
        }
    }

    private func handle(_ tabs: [SpotifyWebParsing.Tab]) {
        guard let tab = SpotifyWebParsing.pickTab(tabs) else { clear(); return }   // tab closed: drop metadata
        activeTab = tab
        let canUseJS = enhanced && (jsBlockedUntil.map { $0 <= Date() } ?? true)
        if canUseJS {
            runEnhancedProbe(tab) { [weak self] in self?.publishFromTitle(tab) }
        } else {
            publishFromTitle(tab)
        }
    }

    /// Title-only path (default): "Track • Artist" means playing; any other title means paused.
    private func publishFromTitle(_ tab: SpotifyWebParsing.Tab) {
        let now = Date()
        if let parsed = SpotifyWebParsing.parseTitle(tab.title) {
            let same = current.map { $0.title == parsed.title && $0.artist == parsed.artist } ?? false
            var item = NowPlaying(instanceID: Self.instanceID, source: .spotifyWeb, title: parsed.title, artist: parsed.artist,
                                  album: same ? current?.album ?? "" : "",
                                  artworkURL: same ? current?.artworkURL : nil,
                                  duration: same ? current?.duration : nil,
                                  elapsed: same ? current?.currentElapsed(at: now) : nil,
                                  elapsedTimestamp: now, status: .playing, canSkip: true, canSeek: false,
                                  isAdvertisement: parsed.artist == "Spotify" && parsed.title.lowercased().contains("advert"),
                                  trackID: "\(parsed.title)|\(parsed.artist)")
            if same, let cur = current, !cur.isPlaying { item.elapsed = cur.elapsed }   // resumed: continue from pause point
            publish(item)
        } else if var last = current {
            // Paused (page title without "Track • Artist"): keep the last-known track, frozen.
            if last.isPlaying {
                last.elapsed = last.currentElapsed(at: now)
                last.elapsedTimestamp = now
                last.status = .paused
            }
            publish(last)
        }
    }

    /// Optional "Enhanced" path: navigator.mediaSession + player DOM via Brave's
    /// "Allow JavaScript from Apple Events". Falls back silently (and retries only once a minute).
    private func runEnhancedProbe(_ tab: SpotifyWebParsing.Tab, fallback: @escaping @MainActor @Sendable () -> Void) {
        AppleScriptRunner.shared.run(jsScript(Self.probeJS, tab: tab)) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let json):
                Self.lastJSStatus = .available
                guard let e = SpotifyWebParsing.parseEnhanced(json), !e.title.isEmpty else { fallback(); return }
                let now = Date()
                let same = self.current.map { $0.title == e.title } ?? false
                var item = self.current ?? NowPlaying(instanceID: Self.instanceID, source: .spotifyWeb, title: e.title, status: .paused)
                item.title = e.title
                if !e.artist.isEmpty { item.artist = e.artist }
                item.album = e.album
                item.artworkURL = e.artworkURL ?? (same ? item.artworkURL : nil)
                item.duration = e.duration ?? (same ? item.duration : nil)
                if let p = e.position { item.elapsed = p; item.elapsedTimestamp = now } else if !same { item.elapsed = nil }
                if let playing = e.isPlaying {
                    item.status = playing ? .playing : .paused
                } else {
                    item.status = SpotifyWebParsing.parseTitle(tab.title) != nil ? .playing : .paused
                }
                item.canSeek = false
                item.trackID = "\(item.title)|\(item.artist)"
                self.publish(item)
            case .failure(let f):
                if f.message.localizedCaseInsensitiveContains("javascript") { Self.lastJSStatus = .blocked }
                self.jsBlockedUntil = Date().addingTimeInterval(60)
                fallback()
            }
        }
    }

    private func publish(_ item: NowPlaying) {
        current = item
        onEvent?(.update(item))
    }

    // MARK: Controls

    func perform(_ command: MediaCommand, on item: NowPlaying) {
        if enhanced, Self.lastJSStatus == .available, let tab = activeTab, let id = buttonID(command) {
            let js = "(function(){var b=document.querySelector('[data-testid=\(id)]');if(b){b.click();return 'ok'}return 'missing'})()"
            AppleScriptRunner.shared.run(jsScript(js, tab: tab)) { [weak self] result in
                guard let self else { return }
                if case .success(let s) = result, s == "ok" {
                    self.schedule(after: 0.6)
                } else {
                    self.sendKey(command)
                }
            }
            return
        }
        sendKey(command)
    }

    private func buttonID(_ c: MediaCommand) -> String? {
        switch c {
        case .togglePlayPause, .play, .pause: return "control-button-playpause"
        case .next: return "control-button-skip-forward"
        case .previous: return "control-button-skip-back"
        case .seek: return nil
        }
    }

    private func sendKey(_ c: MediaCommand) {
        let key: Int32
        switch c {
        case .togglePlayPause: key = MediaKeys.play
        case .play: guard current?.isPlaying != true else { return }; key = MediaKeys.play
        case .pause: guard current?.isPlaying == true else { return }; key = MediaKeys.play
        case .next: key = MediaKeys.fast
        case .previous: key = MediaKeys.rewind
        case .seek: return
        }
        if MediaKeys.send(key) {
            schedule(after: 0.7)
        } else {
            MediaKeys.requestPermissionOnce()
            if !reportedKeyPermission {
                reportedKeyPermission = true
                onEvent?(.problem(IslandNotice(symbol: "hand.raised.fill", title: "Allow Nudge to send media keys",
                                               subtitle: "Settings › Privacy & Security › Accessibility",
                                               tone: .warning, duration: 5)))
            }
            schedule(after: 0.7)   // undo the optimistic toggle on the next poll
        }
    }
}

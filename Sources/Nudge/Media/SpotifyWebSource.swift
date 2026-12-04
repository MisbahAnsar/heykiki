import AppKit
import NudgeCore

/// Spotify web player (open.spotify.com) in Brave. No extension, no Spotify API, no login:
/// - reads tab titles/URLs through Brave's AppleScript dictionary ("Track • Artist" while playing),
/// - only talks to Brave while it is already running (never launches it),
/// - polls gently (BravePollPolicy): 2 s while a Spotify tab plays, 4 s paused (10 s while Brave is in the background), 8 to 30 s while Brave runs
///   without one (and right away when Brave comes to the front), 60 s while waiting for Allow, nothing otherwise,
/// - controls: when Brave's optional "Allow JavaScript from Apple Events" is on, clicks the web player's
///   own buttons in that tab (precise: never hits another player). Otherwise system media keys (needs
///   Accessibility). The Island updates optimistically, is confirmed from the tab within ~1 s, and
///   reverts with a one-line hint when nothing changed.
/// - artwork: the page's media-session artwork (JavaScript path) or, when only the title is known,
///   an optional iTunes Search lookup (title + artist only; see ArtworkLookup).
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
    enum ControlPath: String { case none, javascript, mediaKeys, unavailable }
    static var lastControlPath: ControlPath = .none
    /// One line telling the user exactly what to enable; nil while controls work.
    static var controlHint: String?
    static let hintEnableSomething = "Enable Brave › View › Developer › Allow JavaScript from Apple Events, or allow HeyKiki in Settings › Privacy & Security › Accessibility"
    static let hintKeysIgnored = "Brave ignored the media key. Enable Brave › View › Developer › Allow JavaScript from Apple Events"

    let name = "Spotify Web"
    var onEvent: ((MediaSourceEvent) -> Void)?
    var enhanced: Bool { didSet { if enhanced != oldValue { jsBlockedUntil = nil; if enhanced { schedule(after: 0.2) } } } }
    var artworkLookup: Bool { didSet { if artworkLookup && !oldValue, let c = current { lookupArtwork(for: c) } } }

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var current: NowPlaying?
    private var activeTab: SpotifyWebParsing.Tab?
    private var inFlight = false
    private var started = false
    private var reportedPermission = false
    private var reportedConsent = false
    private var permissionDenied = false
    private var jsBlockedUntil: Date?
    private var lastHintAt: Date?
    /// Consecutive reads that found no Spotify tab (slows polling down).
    private var emptyReads = 0
    private var lastInterval: TimeInterval = 0
    private var screensAsleep = false

    /// Expected result of a control press, used for the optimistic UI.
    private struct Pending { var playing: Bool?; var fromTrack: String?; var deadline: Date; var path: ControlPath }
    private var pending: Pending?

    init(enhanced: Bool, artworkLookup: Bool = true) { self.enhanced = enhanced; self.artworkLookup = artworkLookup }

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
        // Brave coming to the front or going to the back is when a Spotify tab usually appears or changes.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { if bid == Self.braveBundleID { self?.pollSoonIfSlow() } }
            })
        }
        // The user just tapped Allow (Settings or the tour): check again now instead of in a minute.
        observers.append(NotificationCenter.default.addObserver(forName: PermissionCenter.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollSoonIfSlow() }
        })
        // Displays asleep: stop reading Brave's tabs; read once right after they wake.
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.screensAsleep = true
                self.timer?.invalidate(); self.timer = nil
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.screensAsleep = false
                if Self.isBraveRunning { self.schedule(after: 1) }
            }
        })
        if Self.isBraveRunning { schedule(after: 0.5) }
    }

    /// Polls within a second when the current cadence is slow (no tab, waiting for consent).
    private func pollSoonIfSlow() {
        guard started, Self.isBraveRunning, !inFlight, lastInterval > 2 else { return }
        emptyReads = 0
        schedule(after: 0.8)
    }

    func stop() {
        started = false
        timer?.invalidate(); timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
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

    private func schedule(after requested: TimeInterval) {
        timer?.invalidate()
        guard started, !screensAsleep else { return }
        // Low Power Mode: background reads (not the quick follow-ups after a press) happen half as often.
        let interval = requested >= 2 ? StabilityPolicy.pollInterval(requested, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled) : requested
        lastInterval = interval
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

    private static let probeJS = "(function(){var m=navigator.mediaSession,md=m&&m.metadata;function q(s){var e=document.querySelector('[data-testid='+s+']');return e?e.textContent:''}var art='',best=-1;if(md&&md.artwork){for(var i=0;i<md.artwork.length;i++){var a=md.artwork[i],z=0,p=String(a.sizes||'').split(/[x ]/);if(p.length>1){z=(+p[0]||0)*(+p[1]||0)}if(z>=best){best=z;art=a.src}}}var pb=document.querySelector('[data-testid=control-button-playpause]');return JSON.stringify({state:m?m.playbackState:'',title:md?md.title:'',artist:md?md.artist:'',album:md?md.album:'',art:art,pos:q('playback-position'),dur:q('playback-duration'),label:pb?pb.getAttribute('aria-label'):''})})()"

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
        AppleScriptRunner.shared.run(Self.listScript, target: Self.braveBundleID) { [weak self] result in
            guard let self else { return }
            self.inFlight = false
            switch result {
            case .success(let out):
                self.permissionDenied = false
                Self.lastAutomationDenied = false
                let tabs = SpotifyWebParsing.parseTabs(out)
                self.handle(tabs)
                if let p = self.pending, p.deadline.addingTimeInterval(1) < Date() { self.pending = nil }   // never linger
                self.emptyReads = tabs.isEmpty ? self.emptyReads + 1 : 0
                let state: BravePollPolicy.State = self.pending != nil ? .confirmingControl
                    : tabs.isEmpty ? .noTab(misses: self.emptyReads)
                    : (self.current?.isPlaying == true ? .playing
                       : (NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.braveBundleID ? .paused : .pausedInBackground))
                self.schedule(after: BravePollPolicy.interval(state))
            case .failure(let f) where f.needsConsent:
                // Not asked yet: wait quietly for the user's Allow tap (Settings › Permissions).
                if !self.reportedConsent {
                    self.reportedConsent = true
                    self.onEvent?(.problem(IslandNotice(symbol: "hand.raised.fill", title: "Let Kiki see Spotify in Brave",
                                                        subtitle: "Settings › Permissions › Allow", tone: .warning, duration: 5)))
                }
                self.clear()
                self.schedule(after: BravePollPolicy.interval(.waitingForConsent))
            case .failure(let f):
                Log.media.error("Brave tabs script failed: \(f.code) \(f.message, privacy: .public)")
                if f.isPermissionDenied {
                    self.permissionDenied = true
                    Self.lastAutomationDenied = true
                    if !self.reportedPermission {
                        self.reportedPermission = true
                        self.onEvent?(.problem(IslandNotice(symbol: "lock.fill", title: "Allow HeyKiki to read Brave tabs",
                                                            subtitle: "System Settings › Privacy & Security › Automation",
                                                            tone: .warning, duration: 5)))
                    }
                    self.clear()
                    self.schedule(after: BravePollPolicy.interval(.denied))   // no prompt once denied; check rarely
                } else {
                    self.schedule(after: BravePollPolicy.interval(.failed))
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
        AppleScriptRunner.shared.run(jsScript(Self.probeJS, tab: tab), target: Self.braveBundleID) { [weak self] result in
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
        var item = item
        if let known = current, known.trackID == item.trackID, item.artworkURL == nil { item.artworkURL = known.artworkURL }
        if let p = pending {
            let confirmed: Bool
            if let want = p.playing { confirmed = item.isPlaying == want } else { confirmed = item.trackID != p.fromTrack }
            if confirmed {
                pending = nil
                Self.controlHint = nil
                Self.lastControlPath = p.path
            } else if Date() < p.deadline {
                // Not reflected by the tab yet: keep showing the optimistic state a little longer.
                if let want = p.playing, item.isPlaying != want {
                    let now = Date()
                    item.elapsed = item.currentElapsed(at: now)
                    item.elapsedTimestamp = now
                    item.status = want ? .playing : .paused
                }
            } else {
                pending = nil
                if p.playing != nil { controlFailed(p.path) }   // revert: publish what the tab really shows
            }
        }
        current = item
        onEvent?(.update(item))
        if item.artworkURL == nil { lookupArtwork(for: item) }
    }

    /// Title-only tracks get cover art from the optional iTunes lookup (once per track, cached).
    private func lookupArtwork(for item: NowPlaying) {
        guard artworkLookup, item.artworkURL == nil, !item.isAdvertisement, !item.title.isEmpty else { return }
        let trackID = item.trackID
        ArtworkLookup.shared.lookup(title: item.title, artist: item.artist) { [weak self] url in
            guard let self, let url, var cur = self.current, cur.trackID == trackID, cur.artworkURL == nil else { return }
            cur.artworkURL = url
            self.current = cur
            self.onEvent?(.update(cur))
        }
    }

    private func controlFailed(_ path: ControlPath) {
        let hint: String
        switch path {
        case .mediaKeys: hint = Self.hintKeysIgnored
        default: hint = Self.hintEnableSomething
        }
        Self.controlHint = hint
        Self.lastControlPath = path == .mediaKeys ? .mediaKeys : .unavailable
        Log.media.error("Spotify Web control not reflected (path \(path.rawValue, privacy: .public))")
        // One line in the Island, at most every 20 s so repeated presses don't spam.
        if lastHintAt.map({ Date().timeIntervalSince($0) > 20 }) ?? true {
            lastHintAt = Date()
            onEvent?(.problem(IslandNotice(symbol: "hand.raised.fill", title: "Can't control Spotify in Brave",
                                           subtitle: hint, tone: .warning, duration: 6)))
        }
    }

    /// Developer mode only: behave as if the tab title were "title • artist" (exercises artwork lookup and controls).
    func devInject(title: String, artist: String) {
        let tab = activeTab ?? SpotifyWebParsing.Tab(windowID: "0", tabIndex: 1, title: "", url: "https://open.spotify.com/")
        var t = tab; t.title = title + SpotifyWebParsing.separator + artist
        publishFromTitle(t)
    }

    // MARK: Controls

    private var jsUsable: Bool {
        guard enhanced else { return false }
        if Self.lastJSStatus != .blocked { return true }
        return jsBlockedUntil.map { $0 <= Date() } ?? true
    }

    func perform(_ command: MediaCommand, on item: NowPlaying) {
        if case .seek = command { return }
        let base = current ?? item
        let wantPlaying: Bool?
        switch command {
        case .togglePlayPause: wantPlaying = !base.isPlaying
        case .play: wantPlaying = true
        case .pause: wantPlaying = false
        default: wantPlaying = nil
        }
        var isToggle = false
        if case .togglePlayPause = command { isToggle = true }
        if let want = wantPlaying, want == base.isPlaying, !isToggle { return }   // already there
        let deadline = Date().addingTimeInterval(wantPlaying != nil ? 1.3 : 2.0)
        if jsUsable, let tab = activeTab, let id = buttonID(command) {
            pending = Pending(playing: wantPlaying, fromTrack: base.trackID, deadline: deadline, path: .javascript)
            let js = "(function(){var b=document.querySelector('[data-testid=\(id)]');if(b){b.click();return 'ok'}return 'missing'})()"
            AppleScriptRunner.shared.run(jsScript(js, tab: tab), target: Self.braveBundleID, allowPrompt: true) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let s) where s == "ok":
                    Self.lastJSStatus = .available
                    self.schedule(after: 0.35)
                case .success:
                    Log.media.error("Spotify Web button missing; falling back to media keys")
                    self.sendKey(command, wantPlaying: wantPlaying, fromTrack: base.trackID)
                case .failure(let f):
                    if f.message.localizedCaseInsensitiveContains("javascript") { Self.lastJSStatus = .blocked }
                    self.jsBlockedUntil = Date().addingTimeInterval(60)
                    self.sendKey(command, wantPlaying: wantPlaying, fromTrack: base.trackID)
                }
            }
            return
        }
        sendKey(command, wantPlaying: wantPlaying, fromTrack: base.trackID)
    }

    private func buttonID(_ c: MediaCommand) -> String? {
        switch c {
        case .togglePlayPause, .play, .pause: return "control-button-playpause"
        case .next: return "control-button-skip-forward"
        case .previous: return "control-button-skip-back"
        case .seek: return nil
        }
    }

    private func sendKey(_ c: MediaCommand, wantPlaying: Bool?, fromTrack: String?) {
        let key: Int32
        switch c {
        case .togglePlayPause, .play, .pause: key = MediaKeys.play
        case .next: key = MediaKeys.fast
        case .previous: key = MediaKeys.rewind
        case .seek: return
        }
        let deadline = Date().addingTimeInterval(wantPlaying != nil ? 1.3 : 2.0)
        if MediaKeys.send(key) {
            pending = Pending(playing: wantPlaying, fromTrack: fromTrack, deadline: deadline, path: .mediaKeys)
        } else {
            MediaKeys.requestPermissionOnce()
            // Neither path can reach the tab: revert right away (next poll) and say what to enable.
            pending = nil
            controlFailed(.unavailable)
        }
        schedule(after: 0.35)
    }
}

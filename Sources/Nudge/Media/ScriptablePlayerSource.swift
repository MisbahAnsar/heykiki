import AppKit
import NudgeCore

/// Shared implementation for scriptable desktop players (currently only Spotify):
/// event-driven via their distributed notifications, AppleScript for details and control.
/// AppleScript is only ever sent to a player that is already running, so HeyKiki never launches it.
@MainActor
class ScriptablePlayerSource: MediaSource {
    struct Descriptor {
        let name: String
        let bundleID: String
        let notification: String
        let kind: MediaSourceKind
        let instanceID: String
        let durationIsMilliseconds: Bool
        let stateScript: String
        let hasArtworkURL: Bool
    }

    let d: Descriptor
    var name: String { d.name }
    /// For a player that gives no artwork URL (Apple Music): the optional "Look up album artwork" setting.
    var artworkLookup = false {
        didSet { if artworkLookup && !oldValue, let current { lookupArtwork(for: current) } }
    }
    var onEvent: ((MediaSourceEvent) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var distributedObserver: NSObjectProtocol?
    private var current: NowPlaying?
    private var driftTimer: Timer?
    private var reportedPermissionProblem = false
    private var reportedConsentNeeded = false
    private var started = false
    private var notAnsweringRetries = 0
    private var screensAsleep = false

    init(_ d: Descriptor) { self.d = d }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: d.bundleID).isEmpty }

    func start() {
        guard !started else { return }
        started = true
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(d.notification), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.handleNotification(info) }
            }
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, bid == self.d.bundleID else { return }
                self.clear()
            }
        })
        // Displays asleep: stop the drift correction (nobody is looking); catch up once they wake.
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.screensAsleep = true
                self.driftTimer?.invalidate(); self.driftTimer = nil
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.screensAsleep = false
                if self.started && self.current != nil { self.refresh() }
            }
        })
        if shouldRefreshOnLaunch && isRunning { refresh() }
    }

    /// Query the player once at launch if it is already running.
    var shouldRefreshOnLaunch: Bool { true }

    func stop() {
        started = false
        if let distributedObserver { DistributedNotificationCenter.default().removeObserver(distributedObserver) }
        distributedObserver = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        driftTimer?.invalidate()
        driftTimer = nil
        clear()
    }

    func owns(_ instanceID: String) -> Bool { instanceID == d.instanceID }

    private func clear() {
        driftTimer?.invalidate()
        driftTimer = nil
        if current != nil {
            current = nil
            onEvent?(.remove(instanceID: d.instanceID))
        }
    }

    // MARK: Notifications

    private func handleNotification(_ info: [AnyHashable: Any]) {
        let state = (info["Player State"] as? String ?? "").lowercased()
        if state == "stopped" || state.isEmpty && info["Name"] == nil {
            clear()
            return
        }
        let title = info["Name"] as? String ?? current?.title ?? ""
        let artist = info["Artist"] as? String ?? ""
        let album = info["Album"] as? String ?? ""
        let trackID = (info["Track ID"] as? String) ?? (info["PersistentID"] as? NSNumber)?.stringValue
        var duration: Double?
        if let n = info["Duration"] as? NSNumber {
            duration = d.durationIsMilliseconds || n.doubleValue > 10_000 ? n.doubleValue / 1000 : n.doubleValue
        } else if let n = info["Total Time"] as? NSNumber {
            duration = n.doubleValue / 1000
        }
        let position = (info["Playback Position"] as? NSNumber)?.doubleValue
        let sameTrack = current.map { $0.title == title && $0.artist == artist } ?? false

        var item = NowPlaying(instanceID: d.instanceID, source: d.kind, title: title, artist: artist, album: album,
                              artworkURL: sameTrack ? current?.artworkURL : nil, duration: duration,
                              elapsed: position ?? (sameTrack ? current?.currentElapsed() : 0),
                              status: state == "playing" ? .playing : .paused, trackID: trackID)
        if title.isEmpty, let current { item = current }
        publish(item)
        // Fetch artwork / precise position when the track changed .
        if !sameTrack || position == nil || (d.hasArtworkURL && item.artworkURL == nil) { refresh() }
    }

    // MARK: AppleScript

    func refresh() {
        guard isRunning else { clear(); return }
        AppleScriptRunner.shared.run(d.stateScript, target: d.bundleID) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let out):
                self.notAnsweringRetries = 0
                if let item = ScriptParsing.parsePlayer(out, source: self.d.kind, instanceID: self.d.instanceID,
                                                        durationIsMilliseconds: self.d.durationIsMilliseconds) {
                    var merged = item
                    if merged.artworkURL == nil, let cur = self.current, cur.trackKey == item.trackKey { merged.artworkURL = cur.artworkURL }
                    self.publish(merged)
                } else if out.trimmingCharacters(in: .whitespacesAndNewlines) == "stopped" {
                    self.clear()
                }
            case .failure(let f):
                if f.code == -1712 {   // the player didn't answer in time (starting up, busy): try again shortly
                    if self.notAnsweringRetries < 6 {
                        self.notAnsweringRetries += 1
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { if self.started { self.refresh() } } }
                    }
                    return
                }
                if f.needsConsent {
                    if !self.reportedConsentNeeded {
                        self.reportedConsentNeeded = true
                        self.onEvent?(.problem(IslandNotice(symbol: "hand.raised.fill", title: "Let Kiki show \(self.d.name)",
                                                            subtitle: "Settings › Permissions › Allow", tone: .warning, duration: 5)))
                    }
                    return
                }
                Log.media.error("\(self.d.name, privacy: .public) script failed: \(f.code) \(f.message, privacy: .public)")
                ErrorLog.warning("\(self.d.name) script failed: \(f.code) \(f.message)", category: "media")
                if f.isPermissionDenied && !self.reportedPermissionProblem {
                    self.reportedPermissionProblem = true
                    self.onEvent?(.problem(IslandNotice(symbol: "lock.fill", title: "Allow HeyKiki to control \(self.d.name)",
                                                        subtitle: "System Settings › Privacy & Security › Automation",
                                                        tone: .warning, duration: 5)))
                }
            }
        }
    }

    private func publish(_ item: NowPlaying) {
        current = item
        onEvent?(.update(item))
        lookupArtwork(for: item)
        // Low-frequency drift correction only while playing (events cover play/pause/track changes).
        if item.isPlaying && !screensAsleep {
            if driftTimer == nil {
                let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                }
                t.tolerance = 5
                RunLoop.main.add(t, forMode: .common)
                driftTimer = t
            }
        } else {
            driftTimer?.invalidate()
            driftTimer = nil
        }
    }

    /// Same lookup the Brave tab uses: title and artist only, cached (a cached cover answers at once).
    private func lookupArtwork(for item: NowPlaying) {
        guard !d.hasArtworkURL, artworkLookup, item.artworkURL == nil, !item.title.isEmpty else { return }
        ArtworkLookup.shared.lookup(title: item.title, artist: item.artist) { [weak self] url in
            guard let self, let url, var cur = self.current, cur.title == item.title, cur.artist == item.artist,
                  cur.artworkURL == nil else { return }
            cur.artworkURL = url
            self.current = cur
            self.onEvent?(.update(cur))
        }
    }

    func perform(_ command: MediaCommand, on item: NowPlaying) {
        guard isRunning else { return }
        let verb: String
        switch command {
        case .togglePlayPause: verb = "playpause"
        case .play: verb = "play"
        case .pause: verb = "pause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        case .seek(let s): verb = "set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), s))"
        }
        AppleScriptRunner.shared.run("tell application id \"\(d.bundleID)\" to \(verb)", target: d.bundleID, allowPrompt: true) { [weak self] result in
            guard let self else { return }
            if case .failure(let f) = result, f.isPermissionDenied {
                self.onEvent?(.problem(IslandNotice(symbol: "lock.fill", title: "Allow HeyKiki to control \(self.d.name)",
                                                    subtitle: "System Settings › Privacy & Security › Automation",
                                                    tone: .warning, duration: 5)))
            }
            // Track changes and play/pause can land a moment after the verb returns.
            for delay in [0.2, 0.55] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated { self?.refresh() }
                }
            }
        }
    }
}

/// Apple Music (the Music app). Same verbs as Spotify; duration is in seconds, artwork is looked up.
@MainActor
final class MusicSource: ScriptablePlayerSource {
    static let bundleID = "com.apple.Music"
    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    static var isRunningNow: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    init() {
        super.init(Descriptor(
            name: "Music", bundleID: Self.bundleID, notification: "com.apple.Music.playerInfo",
            kind: .appleMusic, instanceID: "music", durationIsMilliseconds: false,
            stateScript: """
            tell application id "com.apple.Music"
                set ps to player state as string
                if ps is "stopped" then return "stopped"
                set t to current track
                return ps & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & ((duration of t) as string) & linefeed & ((player position) as string) & linefeed & "" & linefeed & ((persistent ID of t) as string)
            end tell
            """,
            hasArtworkURL: false))
    }
}

/// Spotify desktop app. Uses Spotify's documented AppleScript dictionary and its
/// `com.spotify.client.PlaybackStateChanged` distributed notification. No credentials needed.
@MainActor
final class SpotifySource: ScriptablePlayerSource {
    static let bundleID = "com.spotify.client"
    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    static var isRunningNow: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    init() {
        super.init(Descriptor(
            name: "Spotify", bundleID: "com.spotify.client", notification: "com.spotify.client.PlaybackStateChanged",
            kind: .spotify, instanceID: "spotify", durationIsMilliseconds: true,
            stateScript: """
            tell application id "com.spotify.client"
                set ps to player state as string
                if ps is "stopped" then return "stopped"
                set t to current track
                return ps & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & ((duration of t) as string) & linefeed & ((player position) as string) & linefeed & (artwork url of t) & linefeed & (id of t)
            end tell
            """,
            hasArtworkURL: true))
    }
}


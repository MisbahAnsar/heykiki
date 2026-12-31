import AppKit
import UniformTypeIdentifiers
import NudgeCore

enum MacControlError: Error, CustomStringConvertible {
    case volumeFailed, appNotFound(String), playerWouldNot(String, String), noPermission, nothingFrontmost, songNotFound(String), shortcutNotFound(String), shortcutFailed(String), badLink(String)
    var description: String {
        switch self {
        case .appNotFound(let n): return "I couldn't find an app called “\(n)”."
        case .volumeFailed: return "I couldn't change the volume on this output."
        case .playerWouldNot(let n, let v): return "I told \(n) to \(v), but it didn't. Allow HeyKiki to control \(n) in System Settings › Privacy & Security › Automation."
        case .noPermission: return "I need access to that app to type and press keys. Choose it for HeyKiki in System Settings. Override System Protections is not required."
        case .nothingFrontmost: return "I couldn't tell which app to use. Open it first, then ask again."
        case .songNotFound(let q): return "I couldn't start “\(q)”. I've opened the search so you can pick it."
        case .shortcutNotFound(let n): return "I couldn't find a Shortcut called “\(n)”. Open the Shortcuts app to check its name."
        case .shortcutFailed(let n): return "The “\(n)” shortcut didn't finish."
        case .badLink(let u): return "I can only open https links (not “\(u)”)."
        }
    }
}

/// Installed apps, found without Spotlight or any permission.
@MainActor
enum AppLocator {
    private static var cache: (at: Date, apps: [String: URL])?

    static func apps() -> [String: URL] {
        if let c = cache, Date().timeIntervalSince(c.at) < 300 { return c.apps }
        var out: [String: URL] = [:]
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices", "/System/Library/CoreServices/Applications",
                    NSHomeDirectory() + "/Applications"]
        for d in dirs {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: d) else { continue }
            for i in items where i.hasSuffix(".app") { out[String(i.dropLast(4))] = URL(fileURLWithPath: d + "/" + i) }
        }
        cache = (Date(), out)
        return out
    }

    /// The running app the user named, by its menu-bar name ("Grok Bot" for "grokbot").
    static func running(_ name: String) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.localizedName != nil }
        let names = apps.compactMap(\.localizedName)
        guard let best = AppNameMatcher.best(name, in: names) else { return nil }
        return apps.first { $0.localizedName == best }
    }

    static func find(_ name: String) -> (name: String, url: URL)? {
        let all = apps()
        guard let best = AppNameMatcher.best(name, in: Array(all.keys)), let url = all[best] else { return nil }
        return (best, url)
    }
}

/// The app one request works in: the one its last "open …" brought forward. Typing and key presses go there. It ends with
/// the request, so a later "send it" goes to the app you are in by then.
@MainActor
final class ActionTarget { var pid: pid_t? }

/// Does the small, safe set of things a rule or a voice command may do. Nothing here runs arbitrary code.
@MainActor
final class ActionRunner {
    var post: (IslandNotice) -> Void = { _ in }
    var media: (MediaCommand) -> Void = { _ in }
    var startTimer: (Int) -> Void = { _ in }
    weak var pro: ProController?
    weak var ducker: MusicDucker?
    /// "Spotify" or "Music". Nil app on playMusic uses this.
    var preferredMusicApp: () -> String? = { nil }

    /// Asks the named app to quit. A save dialog can still appear. HeyKiki herself quits only when named.
    private func quit(_ name: String) -> String {
        guard let app = AppLocator.running(name) else {
            if let installed = AppLocator.find(name) { return "\(installed.name) isn't open." }
            return "I couldn't find an app called “\(name)”."
        }
        let label = app.localizedName ?? name
        let folded = name.lowercased().filter { $0.isLetter || $0.isNumber }
        let askedForUs = folded == "heykiki" || folded == "kiki"
        if app.bundleIdentifier == Bundle.main.bundleIdentifier, !askedForUs {
            return "I couldn't find an app called “\(name)”."
        }
        guard app.terminate() else { return "\(label) didn't close." }
        return "Closed \(label)."
    }

    /// - Parameter target: pass the same one for every step of a request, so "open Notes and type hello" types in Notes.
    /// - Returns: a short past-tense description ("Paused the music.").
    @discardableResult
    func perform(_ a: RuleAction, ruleID: String? = nil, settle: Bool = true, in target: ActionTarget? = nil) async throws -> String {
        if a.startsMusic { HandsFreeCoordinator.shared?.expectMusic() }
        switch a {
        case .notify(let t):
            post(IslandNotice(id: "rule.\(ruleID ?? "now").\(UUID().uuidString.prefix(4))", symbol: "bolt.fill", title: t, subtitle: ruleID == nil ? "" : "Kiki rule",
                              tone: .neutral, duration: 8, isTransient: false))
            return "Showed it in the notch."
        case .speak(let t):
            if let pro, pro.mode != .windDown { pro.say(t) }
            return "Said it."
        case .media(let m):
            return try await mediaCommand(m)
        case .volume(let v):
            // Setting a level also unmutes, otherwise "volume 20%" on a muted Mac would stay silent.
            let src: String
            if let v, v == ActionClauseParser.louder || v == ActionClauseParser.quieter {
                let step = v == ActionClauseParser.louder ? ActionClauseParser.volumeStep : -ActionClauseParser.volumeStep
                src = "set volume output volume ((output volume of (get volume settings)) + (\(step))) without output muted"
            }
            else if let v, v == ActionClauseParser.unmute { src = "set volume without output muted" }
            else if let v { src = "set volume output volume \(v)\(v > 0 ? " without output muted" : "")" }
            else { src = "set volume with output muted" }
            let ok: Bool = await withCheckedContinuation { c in
                AppleScriptRunner.shared.run(src) { r in if case .success = r { c.resume(returning: true) } else { c.resume(returning: false) } }
            }
            guard ok else { throw MacControlError.volumeFailed }
            if v == ActionClauseParser.louder { return "Turned it up." }
            if v == ActionClauseParser.quieter { return "Turned it down." }
            if v == ActionClauseParser.unmute { return "Unmuted." }
            return v == nil ? "Muted." : "Volume set to \(v!)%."
        case .startTimer(let m):
            startTimer(m)
            return "Started a \(m)-minute timer."
        case .quitApp(let name):
            return quit(name)
        case .openApp(let name):
            guard let app = AppLocator.find(name) else {
                // Not an installed app, but a website people say by name ("open GitHub"): open it in the browser instead.
                if let site = SiteDirectory.resolve(name) { return try await openSite(site, browser: nil) }
                throw MacControlError.appNotFound(name)
            }
            let pid = try await openAndWait(app.url, settle: settle)
            target?.pid = pid
            return "Opened \(app.name)."
        case .openURL(let u):
            guard RuleValidator.isSafeURL(u), let url = URL(string: u) else { throw MacControlError.badLink(u) }
            NSWorkspace.shared.open(url)
            return "Opened \(u.replacingOccurrences(of: "https://", with: ""))."
        case .openSite(let spoken, let browser):
            guard let site = SiteDirectory.resolve(spoken, guess: true) else { throw MacControlError.appNotFound(spoken) }
            return try await openSite(site, browser: browser)
        case .webSearch(let q, let site, let browser):
            guard let url = WebSearch.url(q, site: site) else { throw MacControlError.badLink(q) }
            let label = try await openInNewTab(url, browser: browser)
            return "Opened a \(site == "youtube" ? "YouTube" : "Google") search for “\(q)” in \(label)."
        case .newTab(let spoken, let browser):
            guard let spoken else { return try await openBlankTab(browser: browser) }
            guard let site = SiteDirectory.resolve(spoken, guess: true), let url = URL(string: site.url) else { throw MacControlError.appNotFound(spoken) }
            let label = try await openInNewTab(url, browser: browser)
            return "Opened \(site.name) in a new \(label) tab."
        case .playMusic(let q, let app):
            ducker?.cancelResume()
            return try await play(q, in: app)
        case .typeText(let t):
            guard TextInjector.hasPermission else { throw MacControlError.noPermission }
            guard let pid = target?.pid ?? ContextReader.frontApp()?.pid else { throw MacControlError.nothingFrontmost }
            TextInjector.paste(t, intoApp: pid)
            try? await Task.sleep(nanoseconds: 700_000_000)
            return "Typed it."
        case .pressKey(let k):
            guard TextInjector.hasPermission else { throw MacControlError.noPermission }
            guard let pid = target?.pid ?? ContextReader.frontApp()?.pid else { throw MacControlError.nothingFrontmost }
            TextInjector.press(k, intoApp: pid)
            try? await Task.sleep(nanoseconds: 300_000_000)
            return k == "return" ? "Sent." : "Pressed \(k)."
        case .runShortcut(let name):
            let exact = try await Self.resolveShortcut(name)
            let ok = await Self.runShortcutProcess(exact)
            guard ok else { throw MacControlError.shortcutFailed(exact) }
            return "Ran “\(exact)”."
        case .mode(let m):
            pro?.setMode(m)
            return m == .normal ? "Back to normal." : "\(m.title) mode on."
        case .brief(let k):
            if let pro {
                let b = await pro.brief(k)
                pro.say(b.spoken)
                return b.spoken
            }
            return "Here's your \(k == .morning ? "brief" : "recap")."
        }
    }

    /// A link you picked from a list: a new tab in the browser you named, else the Mac's default.
    func open(_ url: URL, browser: String?) async throws {
        if let browser { _ = try await openInNewTab(url, browser: browser) }
        else { NSWorkspace.shared.open(url) }
    }

    // MARK: Music players (controlled directly, so "pause" really pauses)

    private static let players: [(bundle: String, name: String)] = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]

    private static func scriptResult(_ src: String, bundle: String) async -> String? {
        await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(src, target: bundle, allowPrompt: true) { r in
                if case .success(let v) = r { c.resume(returning: v) } else { c.resume(returning: nil) }
            }
        }
    }

    private static func state(_ bundle: String) async -> String? {
        await scriptResult("tell application id \"\(bundle)\" to return player state as string", bundle: bundle)?.lowercased()
    }

    private func mediaCommand(_ m: RuleMedia) async throws -> String {
        // Kiki paused the music while you were talking; "pause" is already done, and anything else is yours to decide.
        if let d = ducker, d.isActive {
            let names = d.pausedNames
            let withKey = d.pausedWithKey
            d.cancelResume()
            if m == .pause { return "Paused \(names)." }
            if m == .play, withKey, MediaKeys.send(MediaKeys.play) { return "Playing." }   // a browser video
        }
        let running = Self.players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundle).isEmpty }
        let verb = m == .play ? "play" : (m == .pause ? "pause" : (m == .next ? "next track" : "previous track"))
        let done = m == .play ? "Playing" : (m == .pause ? "Paused" : (m == .next ? "Skipped to the next song" : "Went back a song"))
        // Players that aren't Spotify/Music (a browser tab, another app) still go through the notch's media controls.
        let viaNotch: () -> Void = { [weak self] in self?.media(m == .play ? .play : (m == .pause ? .pause : (m == .next ? .next : .previous))) }
        guard !running.isEmpty else { viaNotch(); return m == .play ? "Playing." : (m == .pause ? "Paused the music." : done + ".") }

        var targets = running
        if m != .pause {   // play / next / previous act on the one that is playing, else the first one open
            var playing: [(bundle: String, name: String)] = []
            for p in running where await Self.state(p.bundle) == "playing" { playing.append(p) }
            targets = playing.isEmpty ? [running[0]] : [playing[0]]
        }
        var acted: [String] = []
        for p in targets {
            if m == .pause, await Self.state(p.bundle) == "paused" { continue }   // nothing to do there
            try Task.checkCancellation()
            _ = await Self.scriptResult("tell application id \"\(p.bundle)\" to \(verb)", bundle: p.bundle)
            try? await Task.sleep(nanoseconds: 400_000_000)
            if m == .pause || m == .play {
                let want = m == .pause ? "paused" : "playing"
                try Task.checkCancellation()   // "Hey Kiki" may have paused it since: don't ask again
                if await Self.state(p.bundle) != want {   // once more: some players ignore the first request while buffering
                    _ = await Self.scriptResult("tell application id \"\(p.bundle)\" to \(verb)", bundle: p.bundle)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if await Self.state(p.bundle) != want { throw MacControlError.playerWouldNot(p.name, verb) }
                }
            }
            acted.append(p.name)
        }
        if m == .pause { viaNotch() }   // also quiet anything else the notch is showing
        if acted.isEmpty { return "Nothing was playing." }
        // "Paused Spotify", but "Skipped to the next song on Spotify".
        return "\(done) \(m == .next || m == .previous ? "on " : "")\(acted.joined(separator: " and "))."
    }

    // MARK: Websites: reuse the tab if it's already open

    private static let chromium: [String: String] = ["com.brave.Browser": "Brave Browser", "com.google.Chrome": "Google Chrome",
                                                     "com.microsoft.edgemac": "Microsoft Edge", "company.thebrowser.Browser": "Arc"]

    private func openSite(_ site: Site, browser: String?) async throws -> String {
        guard let url = URL(string: site.url) else { throw MacControlError.badLink(site.url) }
        // Which browser: the one named, else the Mac's default.
        var appURL: URL?
        if let browser { appURL = AppLocator.find(browser)?.url; if appURL == nil { throw MacControlError.appNotFound(browser) } }
        else { appURL = NSWorkspace.shared.urlForApplication(toOpen: url) }
        guard let appURL, let bundle = Bundle(url: appURL)?.bundleIdentifier else { NSWorkspace.shared.open(url); return "Opened \(site.name)." }
        let label = FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
        let hosts = site.hosts.map { $0.replacingOccurrences(of: "\"", with: "") }
        let matchAny = hosts.map { "u contains \"//\($0)\" or u contains \".\($0)\"" }.joined(separator: " or ")
        let safeURL = site.url.replacingOccurrences(of: "\"", with: "")
        var src: String?
        if let appName = Self.chromium[bundle] {
            src = """
            tell application "\(appName)"
                activate
                set found to false
                if (count of windows) > 0 then
                    repeat with wi from 1 to (count of windows)
                        set ti to 0
                        repeat with t in tabs of window wi
                            set ti to ti + 1
                            set u to URL of t
                            if \(matchAny) then
                                set active tab index of window wi to ti
                                set index of window wi to 1
                                set found to true
                                exit repeat
                            end if
                        end repeat
                        if found then exit repeat
                    end repeat
                end if
                if not found then
                    if (count of windows) = 0 then make new window
                    tell window 1 to make new tab with properties {URL:"\(safeURL)"}
                    return "new"
                end if
                return "existing"
            end tell
            """
        } else if bundle == "com.apple.Safari" {
            src = """
            tell application "Safari"
                activate
                set found to false
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u is not missing value and (\(matchAny)) then
                            set current tab of w to t
                            set index of w to 1
                            set found to true
                            exit repeat
                        end if
                    end repeat
                    if found then exit repeat
                end repeat
                if not found then
                    if (count of windows) = 0 then make new document
                    tell window 1 to set current tab to (make new tab with properties {URL:"\(safeURL)"})
                    return "new"
                end if
                return "existing"
            end tell
            """
        }
        if let src {
            let r = await Self.scriptResult(src, bundle: bundle)
            if r == "existing" { return "Switched to your open \(site.name) tab in \(label)." }
            if r == "new" { return "Opened \(site.name) in a new \(label) tab." }
            // The script couldn't run (Automation not allowed yet): still open it, as a new tab.
        }
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: cfg) { _, _ in }
        return "Opened \(site.name) in \(label)."
    }

    // MARK: New tabs and web searches

    /// Any web browser, not a fixed list: it opens both web links and web pages.
    /// (Chat apps also register for links, and editors for HTML files; only browsers do both.)
    private static func isBrowser(_ bundle: String) -> Bool {
        guard let link = URL(string: "https://example.com") else { return false }
        func has(_ apps: [URL]) -> Bool { apps.contains { Bundle(url: $0)?.bundleIdentifier == bundle } }
        return has(NSWorkspace.shared.urlsForApplications(toOpen: link)) && has(NSWorkspace.shared.urlsForApplications(toOpen: .html))
    }

    /// The browser named, else the one you're looking at, else the Mac's default.
    private func browserApp(_ named: String?) throws -> (url: URL, bundle: String, label: String) {
        var appURL: URL?
        if let named {
            appURL = AppLocator.find(named)?.url
            if appURL == nil { throw MacControlError.appNotFound(named) }
        } else if let front = ContextReader.frontApp()?.bundleID, Self.isBrowser(front) {
            appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: front)
        }
        if appURL == nil { appURL = URL(string: "https://www.google.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } }
        guard let appURL, let bundle = Bundle(url: appURL)?.bundleIdentifier else { throw MacControlError.appNotFound("a web browser") }
        return (appURL, bundle, FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: ""))
    }

    /// Hands a link to the browser, which opens it in a new tab. Needs no permission at all.
    private func openInNewTab(_ url: URL, browser: String?) async throws -> String {
        let app = try browserApp(browser)
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        let ok: Bool = await withCheckedContinuation { c in
            NSWorkspace.shared.open([url], withApplicationAt: app.url, configuration: cfg) { _, error in c.resume(returning: error == nil) }
        }
        guard ok else { throw MacControlError.appNotFound(app.label) }
        return app.label
    }

    private func openBlankTab(browser: String?) async throws -> String {
        let app = try browserApp(browser)
        var src: String?
        if let name = Self.chromium[app.bundle] {
            src = """
            tell application "\(name)"
                activate
                if (count of windows) = 0 then
                    make new window
                else
                    tell window 1 to make new tab
                    set index of window 1 to 1
                end if
                return "new"
            end tell
            """
        } else if app.bundle == "com.apple.Safari" {
            src = """
            tell application "Safari"
                activate
                if (count of windows) = 0 then
                    make new document
                else
                    tell window 1 to set current tab to (make new tab)
                end if
                return "new"
            end tell
            """
        }
        if let src, await Self.scriptResult(src, bundle: app.bundle) == "new" { return "Opened a new \(app.label) tab." }
        // No script for this browser, or Automation isn't allowed: press ⌘T in it instead.
        guard TextInjector.hasPermission else { throw MacControlError.noPermission }
        let pid = try await openAndWait(app.url)
        TextInjector.press("cmd+t", intoApp: pid)
        return "Opened a new \(app.label) tab."
    }

    // MARK: Opening apps and playing music

    /// Opens (or brings forward) an app and waits until it is in front and ready for typing.
    @discardableResult
    func openAndWait(_ url: URL, settle: Bool = true) async throws -> pid_t {
        let bundle = Bundle(url: url)?.bundleIdentifier
        let wasRunning = bundle.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        let app: NSRunningApplication? = await withCheckedContinuation { c in
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { app, _ in c.resume(returning: app) }
        }
        guard let app else { throw MacControlError.appNotFound(url.deletingPathExtension().lastPathComponent) }
        guard settle else { return app.processIdentifier }
        for _ in 0..<40 where !app.isActive { try? await Task.sleep(nanoseconds: 200_000_000) }
        try? await Task.sleep(nanoseconds: wasRunning ? 600_000_000 : 2_000_000_000)
        return app.processIdentifier
    }

    private func play(_ query: String, in app: String?) async throws -> String {
        let resolved = (app?.isEmpty == false ? app : preferredMusicApp()) ?? app
        let wantsMusic = resolved?.lowercased() == "music"
        let spotify = AppLocator.find("Spotify")
        if !wantsMusic, let spotify {
            try await spotifyPlay(query, url: spotify.url)
            return "Playing “\(query)” on Spotify."
        }
        guard let music = AppLocator.find("Music") else { throw MacControlError.appNotFound("Spotify or Music") }
        let safe = query.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        let src = "tell application \"Music\" to play (first track of library playlist 1 whose name contains \"\(safe)\" or artist contains \"\(safe)\" or album contains \"\(safe)\")"
        if await Self.script(src) == false {
            try await openAndWait(music.url)
            if await Self.script(src) == false { throw MacControlError.songNotFound(query) }
        }
        return "Playing “\(query)” in Music."
    }

    /// Spotify can't be told to play a search by script, so: open the search, then press the top result's play button.
    private func spotifyPlay(_ query: String, url: URL) async throws {
        try await openAndWait(url)
        guard let enc = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let link = URL(string: "spotify:search:\(enc)") else { throw MacControlError.songNotFound(query) }
        try Task.checkCancellation()
        NSWorkspace.shared.open(link)
        try await Task.sleep(nanoseconds: 3_500_000_000)   // throws when "Hey Kiki" stops the request: no press
        guard TextInjector.hasPermission else { throw MacControlError.noPermission }
        let pressed = await SpotifyDriver.playTopResult(query: query)
        try Task.checkCancellation()
        guard pressed else { throw MacControlError.songNotFound(query) }
    }

    static func script(_ src: String) async -> Bool {
        await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(src, target: "com.apple.Music", allowPrompt: true) { r in
                if case .success = r { c.resume(returning: true) } else { c.resume(returning: false) }
            }
        }
    }

    // MARK: Shortcuts (the macOS `shortcuts` command, no extra permission)

    nonisolated static func shortcutNames() async -> [String] {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["list"]
                let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: []); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                cont.resume(returning: String(decoding: data, as: UTF8.self).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            }
        }
    }

    static func resolveShortcut(_ query: String) async throws -> String {
        let names = await shortcutNames()
        guard let best = AppNameMatcher.best(query, in: names) else { throw MacControlError.shortcutNotFound(query) }
        return best
    }

    nonisolated static func runShortcutProcess(_ name: String) async -> Bool {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["run", name]
                // Not a pipe: nobody reads it, so a Shortcut with a long result would fill it and hang.
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: false); return }
                let deadline = Date().addingTimeInterval(90)
                while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
                if p.isRunning { p.terminate(); cont.resume(returning: false); return }
                cont.resume(returning: p.terminationStatus == 0)
            }
        }
    }
}


/// Presses play on the top result of Spotify's search page, through the accessibility tree (Spotify is a web view, so
/// it has to be switched on with AXManualAccessibility first). The top result's button is just labelled "Play"; the
/// one in the player bar is also "Play" but sits at the bottom, so position tells them apart.
@MainActor
enum SpotifyDriver {
    static var log: [String] = []

    static func playTopResult(query: String) async -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first else { return false }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        for attempt in 0..<12 {   // the page needs a moment to build its accessibility tree and show the results
            if Task.isCancelled { return false }
            var buttons: [(label: String, el: AXUIElement)] = []
            var seen = 0
            collect(ax, depth: 0, into: &buttons, seen: &seen)
            let win = window(of: ax)
            if win.height > 0 {
                let upper = win.minY + win.height * 0.6
                // Wait until results for this search are on screen (a row or card mentions the query's first word). A
                // mood or a misspelling may match no title: after a few seconds take the results that are there.
                let word = query.lowercased().split(separator: " ").first.map(String.init) ?? ""
                let loaded = buttons.contains { $0.label.lowercased().contains(word) && $0.label.lowercased().hasPrefix("play ") }
                let waited = attempt >= 6
                if loaded || waited || word.isEmpty {
                    if let top = buttons.first(where: { $0.label.lowercased() == "play" && frame($0.el).minY < upper && frame($0.el).midY > win.minY + win.height * 0.2 })
                        ?? buttons.first(where: {
                            let l = $0.label.lowercased()
                            return l.hasPrefix("play ") && !l.contains("pause") && (loaded || word.isEmpty || l.contains(" by "))
                        }) {
                        if AXUIElementPerformAction(top.el, kAXPressAction as CFString) == .success { return true }
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        Log.app.error("Spotify: no play button found (window \(Int(window(of: ax).height)) pt high)")
        return false
    }

    /// Spotify's window. "Focused" is empty while another app has the keyboard, so the main and first windows count too.
    private static func window(of app: AXUIElement) -> CGRect {
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute, kAXWindowsAttribute] {
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, name as CFString, &v) == .success, let v else { continue }
            if let list = v as? [AXUIElement] {
                if let first = list.first { return frame(first) }
            } else {
                return frame(v as! AXUIElement)
            }
        }
        return .zero
    }

    private static func attr(_ e: AXUIElement, _ a: String) -> String {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let s = v as? String else { return "" }
        return s
    }

    private static func frame(_ e: AXUIElement) -> CGRect {
        var p: CFTypeRef?, sz: CFTypeRef?
        var pt = CGPoint.zero, size = CGSize.zero
        if AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p) == .success, let p { AXValueGetValue(p as! AXValue, .cgPoint, &pt) }
        if AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &sz) == .success, let sz { AXValueGetValue(sz as! AXValue, .cgSize, &size) }
        return CGRect(origin: pt, size: size)
    }

    private static func collect(_ e: AXUIElement, depth: Int, into out: inout [(label: String, el: AXUIElement)], seen: inout Int) {
        guard depth < 40, seen < 4000 else { return }
        seen += 1
        if attr(e, kAXRoleAttribute as String) == "AXButton" {
            let label = [attr(e, kAXDescriptionAttribute as String), attr(e, kAXTitleAttribute as String)].first { !$0.isEmpty } ?? ""
            out.append((label, e))
        }
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &kids) == .success, let arr = kids as? [AXUIElement] else { return }
        for k in arr { collect(k, depth: depth + 1, into: &out, seen: &seen) }
    }
}

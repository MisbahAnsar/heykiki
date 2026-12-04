import AppKit
import AVFoundation
import Carbon
import Combine
import NudgeCore

/// The spoken one-liner. Swap in another voice by giving the controller a different implementation.
@MainActor
protocol ClaudeVoice {
    func speak(_ line: String)
}

/// macOS's built-in speech, entirely on this Mac.
@MainActor
final class SystemClaudeVoice: ClaudeVoice {
    private let synthesizer = AVSpeechSynthesizer()
    func speak(_ line: String) { synthesizer.speak(AVSpeechUtterance(string: line)) }
}

/// Claude Code integration: receives hook events, shows them in the Island, returns permission decisions,
/// and connects / disconnects the hooks when you press the buttons in Settings. Event driven throughout.
@MainActor
final class ClaudeCodeController: ObservableObject {
    @Published var spokenUpdates: Bool { didSet { defaults.set(spokenUpdates, forKey: Key.spoken) } }
    @Published var finishedAlerts: Bool { didSet { defaults.set(finishedAlerts, forKey: Key.finished) } }
    @Published var needsYouAlerts: Bool { didSet { defaults.set(needsYouAlerts, forKey: Key.needsYou) } }
    @Published var permissionCards: Bool {
        didSet {
            defaults.set(permissionCards, forKey: Key.permissions)
            if !permissionCards { answerAll(.none) }
        }
    }
    @Published private(set) var status: ClaudeHookInstaller.Status = .notConnected
    /// The last Connect / Disconnect problem, or why HeyKiki can't listen.
    @Published private(set) var problem: String?
    /// Connect was pressed and is being applied (a short, visible step).
    @Published private(set) var connecting = false
    /// Set right after a successful Connect, until the first real event arrives.
    @Published private(set) var justConnected = false
    /// When a real Claude Code session last reached HeyKiki, and how many have since the app started.
    @Published private(set) var lastEvent: Date?
    @Published private(set) var eventCount = 0
    @Published private(set) var test: TestState = .idle
    @Published private(set) var usage: Usage?

    enum TestState: Equatable { case idle, sending, passed, failed }
    struct Usage: Equatable { var today: ClaudeUsageSummary; var week: ClaudeUsageSummary; var updated: Date }

    var post: (IslandNotice) -> Void = { _ in }
    var show: (ClaudePermissionCard?) -> Void = { _ in }
    var expandIsland: () -> Void = {}
    var collapseIsland: () -> Void = {}
    /// A finished Kiki card would hide a request that is waiting: close it.
    var dismissFinishedKiki: () -> Void = {}
    var isKikiListening: () -> Bool = { false }
    var voice: ClaudeVoice = SystemClaudeVoice()

    private enum Key {
        static let spoken = "ClaudeCodeSpoken", finished = "ClaudeCodeFinished", needsYou = "ClaudeCodeNeedsYou", permissions = "ClaudeCodePermissions"
        /// Developer mode only: point Connect at another file (for testing without touching the real one).
        static let settingsPath = "ClaudeCodeSettingsPath"
    }
    /// A little before the hook's own 60 s limit, so the card never outlives the request.
    private static let patience: TimeInterval = 58

    private let defaults = UserDefaults.standard
    private let developerMode: Bool
    private var server: ClaudeHookServer?
    private var queue = ClaudePermissionQueue()
    private var replies: [String: ClaudeReply] = [:]
    private var expiries: [String: DispatchWorkItem] = [:]
    private var shownID: String?
    private var shownAt = Date.distantPast
    private var hotKeys: [HotKey] = []
    private var cardVisible = false
    private var lastSpoken: [String: Date] = [:]
    private var lastTerminal: String?
    private var terminalObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private(set) var received = 0
    var listening: Bool { server != nil }

    init(developerMode: Bool) {
        self.developerMode = developerMode
        let d = UserDefaults.standard
        spokenUpdates = d.bool(forKey: Key.spoken)
        finishedAlerts = d.object(forKey: Key.finished) as? Bool ?? true
        needsYouAlerts = d.object(forKey: Key.needsYou) as? Bool ?? true
        permissionCards = d.object(forKey: Key.permissions) as? Bool ?? true
    }

    // MARK: Lifecycle

    /// Starts listening. Never touches Claude Code's settings.
    func start() {
        let s = ClaudeHookServer(path: ClaudeSocketPath.standard) { [weak self] event, terminal, reply in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event, terminal: terminal, reply: reply) } }
        }
        do { try s.start(); server = s }
        catch {
            problem = "HeyKiki couldn't open its local channel for Claude Code (\(error))."
            Log.app.error("Claude Code socket failed: \(String(describing: error), privacy: .public)")
            ErrorLog.error("Claude Code local socket failed: \(error)", category: "claude")
        }
        terminalObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if let id, Self.terminals.contains(id) { self?.lastTerminal = id } }
        }
    }

    func stop() {
        answerAll(.none)
        server?.stop(); server = nil
        if let terminalObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminalObserver) }
        terminalObserver = nil
        setVisible(false)
    }

    /// Shortcuts exist only while a request is on screen.
    func watch(activities: ActivityCenter, island: IslandViewModel) {
        activities.$current.combineLatest(island.$presentation)
            .map { activity, presentation -> Bool in
                if case .claudePermission? = activity { return presentation == .expanded }
                return false
            }
            .removeDuplicates()
            .sink { [weak self] visible in self?.setVisible(visible) }
            .store(in: &cancellables)
    }

    // MARK: Events

    private func handle(_ event: ClaudeHookEvent, terminal: String?, reply: ClaudeReply?) {
        received += 1
        if event.sessionID == Self.testSession {
            test = .passed
        } else {
            lastEvent = Date(); eventCount += 1; justConnected = false
            scheduleUsageRefresh()
        }
        switch event.kind {
        case .stop:
            drop(session: event.sessionID)
            if finishedAlerts { post(ClaudeMessages.notice(finished: true, event: event, terminal: terminal)); say(.finished, event) }
        case .notification:
            guard ClaudeHookEvent.waitingNotificationTypes.contains(event.notificationType) else { return }
            if event.notificationType == "permission_prompt" && queue.hasRequest(session: event.sessionID) { return }   // already on screen
            if event.notificationType == "idle_prompt" { drop(session: event.sessionID) }
            needsYou(event, terminal: terminal)
        case .permissionRequest:
            guard let reply else { return }
            if event.needsTerminalAnswer { reply.send(.none); needsYou(event, terminal: terminal); return }
            guard permissionCards else { reply.send(.none); return }
            let card = ClaudePermissionCard(event: event, terminal: terminal, expires: Date().addingTimeInterval(Self.patience))
            replies[card.id] = reply
            let id = card.id
            reply.hold { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(id, decision: nil) } }
            }
            let expiry = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.finish(id, decision: ClaudeDecision.none) } }
            expiries[id] = expiry
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience, execute: expiry)
            queue.add(card)
            dismissFinishedKiki()
            refresh()
            say(.permission, event)
        }
    }

    private func needsYou(_ event: ClaudeHookEvent, terminal: String?) {
        guard needsYouAlerts else { return }
        post(ClaudeMessages.notice(finished: false, event: event, terminal: terminal))
        say(.needsYou, event)
    }

    private func say(_ kind: ClaudeMessages.Spoken, _ event: ClaudeHookEvent) {
        guard spokenUpdates, !isKikiListening() else { return }
        let key = "\(kind).\(event.sessionID)"
        if let t = lastSpoken[key], Date().timeIntervalSince(t) < 10 { return }
        lastSpoken[key] = Date()
        voice.speak(ClaudeMessages.spoken(kind, project: event.project))
    }

    // MARK: Requests

    /// A button or shortcut. Only the request on screen can be answered.
    func decide(_ id: String, _ decision: ClaudeDecision) {
        guard let card = queue.current, card.id == id else { return }
        finish(id, decision: decision == .always && card.alwaysDescription == nil ? .allow : decision)
    }

    /// `decision` nil: the hook already went away, nothing to send.
    private func finish(_ id: String, decision: ClaudeDecision?) {
        expiries.removeValue(forKey: id)?.cancel()
        if let reply = replies.removeValue(forKey: id), let decision { reply.send(decision) }
        if queue.remove(id) { refresh() }
    }

    private func drop(session: String) {
        let ids = queue.removeSession(session)
        for id in ids {
            expiries.removeValue(forKey: id)?.cancel()
            replies.removeValue(forKey: id)?.send(.none)
        }
        if !ids.isEmpty { refresh() }
    }

    private func answerAll(_ decision: ClaudeDecision) {
        for card in queue.items { finish(card.id, decision: decision) }
    }

    private func refresh() {
        let card = queue.current
        show(card)
        guard card?.id != shownID else { return }
        let wasShowing = shownID != nil
        shownID = card?.id
        shownAt = Date()
        if card != nil { expandIsland() } else if wasShowing { collapseIsland() }
    }

    // MARK: Keyboard

    private func setVisible(_ visible: Bool) {
        guard visible != cardVisible else { return }
        cardVisible = visible
        hotKeys.forEach { $0.invalidate() }
        hotKeys = []
        guard visible else { return }
        shownAt = Date()
        func key(_ code: Int, _ modifiers: Int, _ decision: ClaudeDecision) -> HotKey? {
            HotKey(keyCode: UInt32(code), modifiers: UInt32(modifiers)) { [weak self] in
                // A keystroke already on its way when the card appears must not answer it.
                guard let self, self.cardVisible, Date().timeIntervalSince(self.shownAt) > 0.4, let id = self.queue.current?.id else { return }
                self.decide(id, decision)
            }
        }
        hotKeys = [key(kVK_ANSI_Y, cmdKey, .allow), key(kVK_ANSI_Y, cmdKey | shiftKey, .always), key(kVK_ANSI_N, cmdKey, .deny)].compactMap { $0 }
    }

    // MARK: Terminal

    static let terminals = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
                            "org.alacritty", "io.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"]

    /// Brings forward the app Claude Code runs in, else the terminal you used last, else Terminal.
    func openTerminal(_ preferred: String?) {
        let running = { (id: String) in NSRunningApplication.runningApplications(withBundleIdentifier: id).first }
        let candidates = [preferred, lastTerminal].compactMap { $0 } + Self.terminals
        if let app = candidates.lazy.compactMap(running).first(where: { $0.bundleIdentifier != Bundle.main.bundleIdentifier && $0.activationPolicy == .regular }) {
            if let url = app.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) } else { app.activate() }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: Connect / Disconnect

    private var settingsURL: URL {
        if developerMode, let p = defaults.string(forKey: Key.settingsPath), !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    var settingsDisplayPath: String { (settingsURL.path as NSString).abbreviatingWithTildeInPath }

    private var helperURL: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/heykiki-hook") }

    private var installer: ClaudeHookInstaller {
        let support = (ClaudeSocketPath.standard as NSString).deletingLastPathComponent
        return ClaudeHookInstaller(settingsURL: settingsURL, stateURL: URL(fileURLWithPath: support).appendingPathComponent("claude-connect.json"),
                                   helperPath: helperURL.path)
    }

    /// Reads the settings file (never writes). Called when the Settings section appears and after the buttons.
    func refreshStatus() { status = installer.status() }

    /// The Connect button: shows "Connecting…" for a moment, then applies the change.
    func beginConnect() {
        guard !connecting else { return }
        connecting = true; problem = nil; test = .idle
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            connect()
            connecting = false
            justConnected = status == .connected
            refreshUsage()
        }
    }

    func connect() {
        problem = nil
        guard FileManager.default.isExecutableFile(atPath: helperURL.path) else {
            problem = "This copy of HeyKiki is missing its hook helper. Rebuild or reinstall the app."
            return
        }
        do { try installer.connect() } catch { problem = String(describing: error) }
        refreshStatus()
    }

    func disconnect() {
        problem = nil; justConnected = false; test = .idle
        do { try installer.disconnect() } catch { problem = String(describing: error) }
        answerAll(.none)
        refreshStatus()
    }

    // MARK: Test and usage

    private static let testSession = "heykiki-test"

    /// Runs the real hook helper with a made-up "finished" event, so the whole path is checked:
    /// helper → local socket → this app → the notch.
    func sendTest() {
        guard test != .sending else { return }
        test = .sending
        let helper = helperURL
        Task.detached {
            let p = Process()
            p.executableURL = helper
            let input = Pipe()
            p.standardInput = input
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            let payload = #"{"hook_event_name":"Stop","session_id":"heykiki-test","cwd":"/HeyKiki test"}"#
            do {
                try p.run()
                input.fileHandleForWriting.write(Data(payload.utf8))
                try? input.fileHandleForWriting.close()
                p.waitUntilExit()
            } catch {}
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { [weak self] in if self?.test == .sending { self?.test = .failed } }
        }
    }

    private var usageWork: DispatchWorkItem?
    private var usageReading = false
    /// Remembers how far each Claude log was read, so a refresh reads only what was appended (the logs can be
    /// hundreds of MB a week; re-reading them all after every hook event cost seconds of CPU and ~70 MB spikes).
    private let usageIndex = ClaudeUsageIndex()

    private func scheduleUsageRefresh() {
        usageWork?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refreshUsage() } }
        usageWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w)
    }

    /// Reads Claude Code's own session logs (counts only) on a background queue.
    func refreshUsage() {
        guard !usageReading else { return }
        usageReading = true
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: startOfDay) ?? startOfDay
        let index = usageIndex
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = index.summarize(root: root, since: [startOfDay, weekAgo])
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.usageReading = false
                    if r.count == 2 { self.usage = Usage(today: r[0], week: r[1], updated: Date()) }
                }
            }
        }
    }

    // MARK: Developer

    var debug: [String: Any] {
        var d: [String: Any] = ["listening": server != nil, "received": received, "pending": queue.items.count, "shortcuts": hotKeys.count,
                                "status": String(describing: status)]
        if let c = queue.current { d["card"] = ["project": c.project, "tool": c.tool, "detail": c.detail, "always": c.alwaysDescription ?? ""] }
        return d
    }

    #if DEBUG
    /// Debug builds only (compiled out of the release app): lets an automated test answer the request on screen,
    /// and press Connect / Disconnect, but only on a test settings file.
    func debugDecide(_ name: String) {
        if let d = ClaudeDecision(rawValue: name), let id = queue.current?.id { decide(id, d) }
        guard settingsURL != FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json") else { return }
        if name == "connect" { connect() } else if name == "disconnect" { disconnect() }
    }
    #endif
}

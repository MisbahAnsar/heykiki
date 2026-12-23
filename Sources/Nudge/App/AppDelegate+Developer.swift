import AppKit
import ApplicationServices
import NudgeCore

// MARK: - Developer mode (testing only; heykiki://dev/... and the Developer menu)

extension AppDelegate {
    var isMockMediaOn: Bool { media.has(named: "Preview") }

    func setMockMedia(_ on: Bool) {
        if on && !media.has(named: "Preview") { media.add(MockMediaSource()) }
        if !on { media.remove(named: "Preview") }
    }

    func runAssistantDemo() { assistant.startListening() }

    func showDemoNotice() {
        activities.post(IslandNotice(symbol: "bell.fill", title: "Design review in 5 minutes", subtitle: "Room 4 · HeyKiki demo"))
    }

    /// Query-item lookup for a developer URL: `arg("text")` is the value of `?text=`.
    private static func queryArgs(_ url: URL) -> (String) -> String? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return { name in items.first { $0.name == name }?.value }
    }

    private static let sampleMeetLink = URL(string: "https://meet.google.com/abc-defg-hij")
    private static func sampleMeeting(id: String = "dev", title: String = "Design sync (sample)", start: Date) -> MeetingCandidate {
        MeetingCandidate(id: id, title: title, start: start, end: start.addingTimeInterval(1800), link: sampleMeetLink)
    }

    /// Developer-only triggers for screenshots/tests (heykiki://dev/... and the Developer menu).
    func devTrigger(_ name: String, _ arg: String? = nil) {
        guard prefs.developerMode else { return }
        switch name {
        case "timer":
            let seconds = arg.flatMap(Double.init) ?? 10
            focusTimer.start(.focus, minutes: seconds / 60)
        case "timer-pause": focusTimer.togglePause()
        case "timer-picker":
            island.model.expand(pinned: true, wantsKeyFocus: false)
            island.model.timerPicker = true
        case "timer-done":
            if focusTimer.state != nil { focusTimer.finishNow() } else { timerFinished(.start(.focus, duration: 25 * 60)) }
        case "battery":
            let e: BatteryEvent
            switch arg {
            case "unplugged": e = .disconnected(percent: 76)
            case "low": e = .low(percent: 20, threshold: 20)
            default: e = .connected(percent: 76, charging: true)
            }
            activities.post(Self.batteryNotice(e))
        case "download":
            // A sample file inside HeyKiki's own support folder (never the user's Downloads).
            guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("Quarterly-report-sample.pdf")
            if !FileManager.default.fileExists(atPath: f.path) { try? Data("%PDF-1.4\n% HeyKiki sample\n".utf8).write(to: f) }
            activities.post(Self.downloadNotice(f))
        case "calendar":
            let start = Date().addingTimeInterval(5 * 60)
            activities.post(CalendarWatcher.notice(title: "Design sync (sample)", start: start,
                                                   time: start.formatted(date: .omitted, time: .shortened),
                                                   link: Self.sampleMeetLink))
        case "calendar-next":
            // Sample next meeting for the expanded Island ("off" clears it; a number sets minutes from now).
            defer { updateClosedMeeting() }
            if arg == "off" { devMeeting = nil; return }
            let start = Date().addingTimeInterval((arg.flatMap(Double.init) ?? 25) * 60)
            devMeeting = Self.sampleMeeting(start: start)
        case "calendar-start":
            let start = Date()
            activities.post(CalendarWatcher.notice(for: Self.sampleMeeting(start: start), kind: .start))
        case "volume":
            let pct = arg.flatMap(Double.init).map { min(100, max(0, $0)) } ?? 62
            activities.post(Self.volumeNotice(level: pct / 100, muted: arg == "mute"))
        case "clipboard":
            activities.post(IslandNotice(id: "clipboard", symbol: "doc.on.clipboard.fill",
                                         title: SystemHUD.clipPreview("Ship the notch polish tonight"),
                                         subtitle: "Copied", tone: .neutral, duration: 3.2, isTransient: true))
        case "bluetooth":
            let disconnect = arg == "off"
            activities.post(IslandNotice(id: "bluetooth",
                                         symbol: BluetoothLogic.symbol(name: "AirPods Pro", major: BluetoothLogic.majorAudio, minor: 0x06),
                                         title: BluetoothLogic.title(name: "AirPods Pro", connected: !disconnect),
                                         tone: disconnect ? .neutral : .positive, duration: 3.5, isTransient: true,
                                         accessory: disconnect ? "" : (BluetoothBattery.Levels(left: 80, right: 75).label ?? "")))
        default: break
        }
    }

    /// Developer diagnostics used by the test scripts (only in developer mode).
    func writeDebugState() {
        guard prefs.developerMode, let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = island.model
        let r = island.islandScreenRect, f = island.panelFrame
        var o: [String: Any] = [
            "presentation": "\(m.presentation)", "contentKind": "\(m.contentKind)", "style": m.style.rawValue, "panelTab": m.panelTab.rawValue, "opensPanel": m.opensPanel,
            "notch": ["hasNotch": m.notch.hasNotch, "width": m.notch.width, "height": m.notch.height],
            "menuBarRoom": ["left": Double(island.menuBarRoom.left ?? -1), "right": Double(island.menuBarRoom.right ?? -1),
                            "wing": Double(m.menuBarWing ?? -1), "scanMs": island.menuBarScanMs],
            "islandRect": [r.minX, r.minY, r.width, r.height], "panelFrame": [f.minX, f.minY, f.width, f.height],
            "ignoresMouseEvents": island.ignoresMouseEvents,
            "spotifyInstalled": SpotifySource.isInstalled, "spotifyRunning": SpotifySource.isRunningNow, "braveRunning": SpotifyWebSource.isBraveRunning, "braveAutomationDenied": SpotifyWebSource.lastAutomationDenied, "braveJavaScript": SpotifyWebSource.lastJSStatus.rawValue, "mediaKeysPermission": MediaKeys.hasPermission, "accessibilityTrustedNow": AXIsProcessTrusted(), "islandStickySpace": island?.isPinnedInOwnSpace ?? false, "islandFrame": island.map { NSStringFromRect($0.panelFrame) } ?? "", "spotifyWebControlPath": SpotifyWebSource.lastControlPath.rawValue, "spotifyWebControlHint": SpotifyWebSource.controlHint ?? "", "artworkLookupEnabled": prefs.artworkLookup, "artworkLookupLast": ArtworkLookup.shared.lastStatus,
            "timer": focusTimer.state.map { ["kind": $0.kind.rawValue, "remaining": $0.remaining(), "running": $0.isRunning] as [String: Any] } ?? NSNull(),
            "battery": BatteryMonitor.read().map { ["percent": $0.percent, "onAC": $0.onAC, "charging": $0.isCharging] as [String: Any] } ?? NSNull(),
            "downloads": "\(DownloadsWatcher.status)", "calendar": "\(CalendarWatcher.status)", "calendarNext": calendar.next.map { ["startsIn": Int($0.start.timeIntervalSinceNow), "hasJoinLink": $0.link != nil] as [String: Any] } ?? NSNull(), "bluetooth": "\(BluetoothWatcher.status)",
            "volumeHUD": prefs.volumeHUDEnabled, "onboardingVersion": prefs.onboardingCompletedVersion, "onboardingVisible": onboarding.isVisible,
            "permissions": Dictionary(uniqueKeysWithValues: onboarding.permissions.states.map { ($0.key.rawValue, $0.value.rawValue) }),
            "activity": activities.current?.transitionKey ?? "none", "screens": NSScreen.screens.map { $0.localizedName },
            "queuedNotices": activities.queuedNoticeCount, "point": devPointDebug(), "hands": devHandsDebug(),
            "ai": aiDebug(), "pro": pro.debug, "rules": rules.debug, "wake": ["running": wake?.isRunning ?? false, "capturing": wake?.isCapturing ?? false, "heard": wake?.lastHeard ?? "", "starts": wake?.starts ?? 0], "handsFree": HandsFreeCoordinator.shared?.debug ?? [:], "license": ["active": license.isActive, "masked": license.record?.masked ?? "", "email": license.record?.email ?? "", "message": license.message ?? ""],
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

    private func aiDebug() -> [String: Any] {
        let sn = ai.snapshot
        return ["stage": sn.stage.rawValue, "typing": sn.typing, "transcript": sn.transcript, "plan": sn.plan, "provider": sn.provider,
                "planSource": ai.lastPlanSource, "classifier": ai.lastClassifierReply, "app": sn.activeApp ?? "",
                "steps": sn.steps.map { ["id": $0.id, "title": $0.title, "status": $0.status.rawValue, "detail": $0.detail] },
                "approval": sn.approval.map { ["title": $0.title, "subject": $0.subject, "kind": $0.kind.rawValue, "diffLines": $0.diff.count, "payload": String($0.payload.prefix(240))] as [String: Any] } ?? NSNull(),
                "result": sn.result.map { ["title": $0.title, "body": $0.body, "file": $0.filePath ?? "", "sources": $0.sources.map { ["title": $0.title, "url": $0.url] }, "choices": $0.choices.map { ["name": $0.name, "source": $0.source, "url": $0.url] }, "offer": $0.offer.map { ["title": $0.title, "due": ISO8601DateFormatter().string(from: $0.due)] } ?? NSNull()] as [String: Any] } ?? NSNull(),
                "listed": sn.listed.count,
                "error": sn.errorMessage ?? "", "retryable": sn.retryable,
                "appleModel": AppleOnDeviceProvider.statusText, "chatURL": config.chatEndpoint.absoluteString,
                "escHotKey": escHotKey != nil, "voiceHotKey": voiceHotKey != nil, "voiceShortcut": prefs.voiceShortcutLabel,
                "micStatus": VoiceCapture.micStatus.rawValue, "speechStatus": VoiceCapture.speechStatus.rawValue,
                "accessibilityTrusted": ContextReader.accessibilityTrusted]
    }

    /// Developer-only AI hooks (heykiki://dev/ai/...): previews for screenshots, and real runs without the picker.
    private func devAI(_ parts: [String], _ url: URL) {
        let arg = Self.queryArgs(url)
        switch parts.first ?? "" {
        case "ask":
            ai.devProjectOverride = arg("project").map { URL(fileURLWithPath: $0) }
            var pasted: String?
            if let f = arg("pastefile") { pasted = try? String(contentsOfFile: f, encoding: .utf8) }
            if arg("expand") != "0" { island.model.expand(pinned: true, wantsKeyFocus: false) }
            ai.submit(text: arg("text") ?? "", pasted: pasted, spoken: arg("spoken") == "1")
        case "transcribe":
            guard let f = arg("file") else { return }
            ai.devProjectOverride = arg("project").map { URL(fileURLWithPath: $0) }
            Task { @MainActor in
                do {
                    let text = try await VoiceCapture.transcribeFile(URL(fileURLWithPath: f))
                    Log.app.info("AI dev transcript: \(text, privacy: .public)")
                    if arg("run") == "1" { self.ai.submit(text: text) } else { self.ai.devShowTranscript(text) }
                } catch {
                    Log.app.error("AI dev transcribe failed: \(String(describing: error), privacy: .public)")
                    self.ai.devShowTranscript("[transcription failed: \(error)]")
                }
                self.writeDebugState()
            }
        case "approve": ai.approve()
        case "always": ai.alwaysAllow()
        case "reject": ai.reject()
        case "cancel": ai.cancel()
        case "retry": ai.retry()
        case "dismiss": ai.dismiss()
        case "type": ai.startTyping()
        case "voice": ai.toggleVoice()
        case "hold": ai.shortcutDown()
        case "release": ai.shortcutUp()
        case "view": ai.viewResult()
        case "provider": if let p = arg("kind").flatMap(ProviderKind.init(rawValue:)) { prefs.aiProvider = p }
        case "preview":
            let name = parts.dropFirst().first ?? "listening"
            if name == "background" { island.model.collapse() } else { island.model.expand(pinned: true, wantsKeyFocus: false) }
            if name == "answer", let text = arg("text") { ai.devShowAnswer(text); return }
            ai.devPreview(name)
        default: break
        }
    }

    /// Developer-only rule hooks (heykiki://dev/rules/...): feed events to the rules engine without the real hardware.
    private func devRules(_ parts: [String], _ url: URL) {
        let arg = Self.queryArgs(url)
        switch parts.first ?? "" {
        case "battery":
            let pct = Int(arg("percent") ?? "29") ?? 29, prev = Int(arg("prev") ?? "31") ?? 31
            rules.handle(.battery(percent: pct, previousPercent: prev, onAC: arg("ac") == "1", previousOnAC: arg("prevac").map { $0 == "1" } ?? (arg("ac") == "1")))
        case "bluetooth": rules.handle(.bluetooth(name: arg("name") ?? "AirPods Pro", connected: arg("connected") != "0"))
        case "download": rules.handle(.download(filename: arg("name") ?? "HeyKiki.dmg"))
        case "timer": rules.handle(.timerFinished)
        case "app": rules.handle(.appOpened(name: arg("name") ?? "Xcode", bundleID: nil))
        case "wake": rules.handle(.wake)
        case "clear": rules.removeAll()
        case "run": if let r = rules.rules.first(where: { $0.id.hasPrefix(arg("id") ?? "") || $0.description.lowercased().contains((arg("text") ?? "\u{0}").lowercased()) }) { rules.execute(r, force: true) }
        default: break
        }
        writeDebugState()
    }

    /// Developer-only Pro hooks (heykiki://dev/pro/...): trigger each Pro behaviour without waiting for its real moment.
    private func devPro(_ parts: [String], _ url: URL) {
        let arg = Self.queryArgs(url)
        switch parts.first ?? "" {
        case "brief": pro.deliver(parts.dropFirst().first == "recap" ? .recap : .morning, markDone: false)
        case "speak": pro.say(arg("text") ?? "Hi, I'm Kiki.")
        case "intro": pro.hearKiki()
        case "lock": pro.devStatusOverride = .locked
        case "force-basic": pro.devStatusOverride = .basic
        case "free-used": pro.devSetFreeUsed(Int(arg("n") ?? "0") ?? 0)
        case "trial-set": pro.devSetTrial(used: Int(arg("used") ?? "0") ?? 0, daysAgo: Double(arg("daysAgo") ?? "1") ?? 1)
        case "trial-expire":
            // Simulate a Dodo 7-day Pro trial that ended: no active plan, plan screen.
            pro.devSetTrial(used: TrialPolicy.voiceLimit, daysAgo: Double(TrialPolicy.days + 1))
            pro.devStatusOverride = .locked
            SettingsRouter.shared.tab = .pro
            openPreferences()
        case "license": if let k = arg("key") { Task { await license.activate(k); writeDebugState() } }
        case "license-revalidate": Task { await license.revalidate(force: true); writeDebugState() }
        case "license-clear": Task { await license.deactivate(); writeDebugState() }
        case "erase": pro.eraseMemory()   // the Settings button: writes real data, back it up first
        case "unlock": pro.devStatusOverride = nil
        case "force-pro": pro.devStatusOverride = .active   // testing only: behave as Pro without a licence
        case "clip": if let t = arg("text") { pro.noteCopied(t) }
        case "focus":
            // A finished focus session (minutes) so streaks/coaching can be exercised.
            pro.focusFinished(.start(.focus, duration: (Double(arg("minutes") ?? "25") ?? 25) * 60))
        case "mode": pro.setMode(["deepwork": .deepWork, "winddown": .windDown][parts.dropFirst().first ?? ""] ?? .normal)
        case "promise": pro.addPromise(arg("text") ?? "send the report", due: Double(arg("in") ?? "").map { Date().addingTimeInterval($0) })
        case "meeting":
            // A meeting 5 minutes away: posts the heads-up the way the Calendar watcher would, with Kiki's spoken brief.
            let start = Date().addingTimeInterval(5 * 60)
            ProController.devMeeting = Self.sampleMeeting(id: "dev-pro", title: "Design sync", start: start)
            devTrigger("calendar")
        case "battery-low": devTrigger("battery", "low")
        case "timer-done": devTrigger("timer-done")
        default: break
        }
        writeDebugState()
    }

    /// Developer mode only: draws each visible HeyKiki window into a PNG under Application Support/HeyKiki/snapshots
    /// (works while the screen is locked or asleep, when screencapture cannot). Our own windows only.
    private func snapshotWindows(name: String) {
        guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent().appendingPathComponent("snapshots", isDirectory: true) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, w) in NSApp.windows.enumerated() where w.isVisible {
            guard let v = w.contentView, v.bounds.width > 1, v.bounds.height > 1,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            let kind = w is NSPanel ? "island" : "window\(i)"
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(name)-\(kind).png"))
            }
        }
    }

    /// Developer mode only: opens a throwaway window of our own, takes it full screen (a Space
    /// transition) and back, then closes it. Used to check the Island stays pinned at the notch.
    private func runFullScreenTest() {
        guard fullScreenTestWindow == nil else { return }
        let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 400),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "HeyKiki full-screen test"
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenPrimary]
        w.backgroundColor = .systemTeal
        fullScreenTestWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { w.toggleFullScreen(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { w.toggleFullScreen(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.5) { [weak self] in
            w.close(); self?.fullScreenTestWindow = nil
        }
    }

    func handleDeveloperURL(_ parts: [String], _ url: URL) {
            switch parts.first {
            case "mock-media": setMockMedia(parts.dropFirst().first != "off")
            case "assistant-demo": runAssistantDemo()
            case "ai": devAI(Array(parts.dropFirst()), url)
            case "pro": devPro(Array(parts.dropFirst()), url)
            case "rules": devRules(Array(parts.dropFirst()), url)
            case "stability": devStability(parts, url)   // heykiki://dev/stability/...: display, sleep and power checks (AppDelegate+DevStability.swift)
            case "hands": devHands(Array(parts.dropFirst()), url)   // heykiki://dev/hands/remove-event: clean up after a check (AppDelegate+DevHands.swift)
            case "point": devPoint(Array(parts.dropFirst()), url)   // heykiki://dev/point?say=...: find and ring a control (AppDelegate+DevPoint.swift)
            case "voice": devVoice(parts, url)   // heykiki://dev/voice/...: voice-state previews (AppDelegate+DevVoice.swift)
            case "media":   // heykiki://dev/media/pause|play|toggle: the same path as the notch buttons
                let w = parts.dropFirst().first
                media.perform(w == "pause" ? .pause : (w == "play" ? .play : .togglePlayPause))
            case "spotify":   // heykiki://dev/spotify?q=blinding%20lights&keys=tab,return
                let q = Self.queryArgs(url)("q") ?? "blinding lights"
                Task { @MainActor in
                    do { _ = try await self.runner.perform(.playMusic(q, app: "Spotify")) } catch { Log.app.error("spotify dev: \(String(describing: error))") }
                }
            case "notice": showDemoNotice()
            case "snapshot": snapshotWindows(name: parts.dropFirst().first ?? "snap")
            case "fullscreen-test": runFullScreenTest()
            case "webtrack":
                let arg = Self.queryArgs(url)
                if let t = arg("title"), let a = arg("artist") {
                    (media.source(named: "Spotify Web") as? SpotifyWebSource)?.devInject(title: t, artist: a)
                }
            case "state": writeDebugState()
            case "skip-ax": ContextReader.devSkipAX = parts.dropFirst().first != "off"
            case "select-all": TextInjector.devSelectAll()
            case "onboarding":
                let names: [String: OnboardingView.Page] = [
                    "meet": .meet, "welcome": .meet, "ask": .ask, "voice": .voice, "setup": .setup,
                    "permissions": .setup, "plan": .plan, "done": .plan,
                ]
                if parts.dropFirst().first == "reset" {
                    prefs.onboardingCompletedVersion = 0
                    onboarding.show()
                } else if parts.dropFirst().first == "close" { onboarding.close() } else {
                    onboarding.show(page: names[parts.dropFirst().first ?? ""] ?? .meet)
                }
            case "hover": island.model.setHovering(parts.dropFirst().first != "off")
            case "panel":   // heykiki://dev/panel/commands|music|timer|saved|ask: the click-to-open panel on that tab
                // Tab first, then open, the order the click and the shortcut use.
                if let tab = parts.dropFirst().first.flatMap(CommandPanelTab.init(rawValue:)) { island.model.panelTab = tab }
                island.model.expand(pinned: true, wantsKeyFocus: true, panel: true)
            case "panel-ask":   // heykiki://dev/panel-ask?text=...: the same path as Return in the panel's Ask box
                if let text = Self.queryArgs(url)("text") { askFromPanel(text) }
            case "track": island.devTrackMouse()   // heykiki://dev/track: hover/click-through from the cursor's real position
            case "expand":   // heykiki://dev/expand|off: open (pinned) or close the Island without the mouse
                if parts.dropFirst().first == "off" { island.model.collapse() } else { island.model.expand(pinned: true, wantsKeyFocus: false) }
            case "closed-battery":   // heykiki://dev/closed-battery/15|off: a sample low battery for the closed notch
                closedNotch.setBattery(device: "dev", percent: parts.dropFirst().first.flatMap(Int.init))
            case "timer", "timer-pause", "timer-done", "timer-picker", "battery", "download", "calendar",
                 "volume", "clipboard", "bluetooth", "calendar-next", "calendar-start":
                devTrigger(parts[0], parts.dropFirst().first)
            default: break
            }
    }
}

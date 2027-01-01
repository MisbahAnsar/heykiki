import Foundation
import CoreGraphics
import NudgeCore

// Minimal, dependency-free test runner (Command Line Tools ship without a guaranteed XCTest).
var failures = 0, passes = 0
/// A new folder for one test. Settings under a path in it ("<folder>/settings") stay there: for a suite that only has a
/// name, macOS leaves an empty file in ~/Library/Preferences, even after the test removes it.
func testFolder() -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heykiki-selftest-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

func check(_ cond: @autoclosure () -> Bool, _ name: String, line: Int = #line) {
    if cond() { passes += 1 } else { failures += 1; print("FAIL [line \(line)]: \(name)") }
}

// Notch detection from real-geometry inputs (14" MacBook Pro: 1512pt wide, 32pt inset)
let n = NotchInfo.detect(screenWidth: 1512, safeAreaTop: 32, auxiliaryLeftWidth: 664, auxiliaryRightWidth: 663, menuBarHeight: 33)
check(n.hasNotch && n.width == 185 && n.height == 32, "notch detected")
let nn = NotchInfo.detect(screenWidth: 2560, safeAreaTop: 0, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil, menuBarHeight: 25)
check(!nn.hasNotch && nn.height == 25, "no notch on external display")

// Layout: compact attached == notch body, everything fits in the window
let compact = IslandGeometry.layout(presentation: .compact, content: .idle, notch: n, style: .attached, floatingTopOffset: 0)
check(compact.bodyWidth == 185 && compact.size.height == 32, "compact idle hugs the notch")
for p in [IslandPresentation.compact, .hovered, .expanded] {
    for c in [IslandContentKind.idle, .media, .mediaBump, .assistant, .aiSession, .aiApproval, .timer, .notice, .commandPanel, .displayAsk] {
        for s in IslandStyle.allCases {
            let l = IslandGeometry.layout(presentation: p, content: c, notch: n, style: s, floatingTopOffset: 39)
            let ws = IslandGeometry.windowSize(for: s)
            let r = IslandGeometry.islandRect(l, style: s)
            check(l.size.width <= ws.width && l.size.height <= ws.height && (s.isSide || l.size.height + l.topOffset <= ws.height),
                  "fits window \(p) \(c) \(s)")
            check(r.minX >= 0 && r.minY >= 0 && r.maxX <= ws.width && r.maxY <= ws.height, "rect inside window \(p) \(c) \(s)")
        }
    }
}
let exp = IslandGeometry.layout(presentation: .expanded, content: .media, notch: n, style: .attached, floatingTopOffset: 0)
check(exp.size.width > compact.size.width && exp.size.height > compact.size.height, "expanded is larger")

// Arbiter
var arb = NowPlayingArbiter()
let t0 = Date()
arb.update(NowPlaying(instanceID: "spotify", source: .spotify, title: "A", status: .paused), now: t0)
arb.update(NowPlaying(instanceID: "mock", source: .mock, title: "B", status: .playing), now: t0.addingTimeInterval(1))
check(arb.current(now: t0.addingTimeInterval(2))?.instanceID == "mock", "playing beats paused")
arb.update(NowPlaying(instanceID: "spotify", source: .spotify, title: "A", status: .playing), now: t0.addingTimeInterval(3))
check(arb.current(now: t0.addingTimeInterval(4))?.instanceID == "spotify", "most recently started wins")
check(arb.current(now: t0.addingTimeInterval(200))?.status == .paused, "stale playing demoted")
arb.remove(instanceID: "spotify"); arb.remove(instanceID: "mock")
check(arb.current(now: t0) == nil, "empty after removal")

// Elapsed interpolation
let np = NowPlaying(instanceID: "x", source: .spotify, title: "T", duration: 100, elapsed: 10, elapsedTimestamp: t0, status: .playing)
check(abs((np.currentElapsed(at: t0.addingTimeInterval(5)) ?? 0) - 15) < 0.001, "elapsed interpolates")
check(np.currentElapsed(at: t0.addingTimeInterval(500)) == 100, "elapsed clamps to duration")

// Spotify AppleScript output parsing (locale comma decimals)
let out = "playing\nSong\nArtist\nAlbum\n215000\n12,5\nhttps://i.scdn.co/image/abc\nspotify:track:1"
let p = ScriptParsing.parsePlayer(out, source: .spotify, instanceID: "spotify", durationIsMilliseconds: true)
check(p?.title == "Song" && p?.duration == 215 && p?.elapsed == 12.5 && p?.isPlaying == true, "spotify parse")
check(p?.artworkURL?.host == "i.scdn.co", "spotify artwork url")
check(ScriptParsing.parsePlayer("stopped", source: .spotify, instanceID: "s", durationIsMilliseconds: true) == nil, "stopped -> nil")
// Apple Music answers in the same shape: no artwork line, seconds not milliseconds, decimals in the user's locale.
let am = ScriptParsing.parsePlayer("paused\nSong\nArtist\nAlbum\n215,5\n12,25\n\nABC123", source: .appleMusic, instanceID: "music",
                                   durationIsMilliseconds: false)
check(am?.title == "Song" && am?.artist == "Artist" && am?.status == .paused && am?.duration == 215.5 && am?.elapsed == 12.25
      && am?.artworkURL == nil && am?.trackID == "ABC123", "apple music: state parsed")

// Activity priority
let notice = IslandNotice(symbol: "bell", title: "N")
check(IslandActivity.resolve(media: np, assistant: .thinking, notice: nil) == .assistant(.thinking), "assistant beats media")
check(IslandActivity.resolve(media: np, assistant: .thinking, notice: notice) == .notice(notice), "notice beats all")
check(IslandActivity.resolve(media: nil, assistant: .idle, notice: nil) == nil, "idle -> nil")

// Config placeholders are ignored
let cfg = NudgeConfig.load(environment: ["NUDGE_SPOTIFY_CLIENT_ID": "YOUR_SPOTIFY_CLIENT_ID", "NUDGE_AI_PROVIDER": ""], fileURL: nil)
check(cfg.spotifyClientID == nil && !cfg.assistant.isConfigured, "placeholders ignored")
check(MediaCommand(urlName: "next") == .next && MediaCommand(urlName: "bogus") == nil, "url commands")
check(TimeFormatting.clock(3723) == "1:02:03" && TimeFormatting.clock(7) == "0:07", "clock format")

// Spotify Web (Brave) title parsing
let real = SpotifyWebParsing.parseTitle("Soch Na Sake (From \"Airlift) \u{2022} Arijit Singh")
check(real?.title == "Soch Na Sake (From \"Airlift)" && real?.artist == "Arijit Singh", "web: real Brave title parsed")
check(SpotifyWebParsing.parseTitle("Spotify \u{2013} Web Player") == nil, "web: page title = not playing")
check(SpotifyWebParsing.parseTitle("Spotify - Liked Songs") == nil, "web: playlist page title = not playing")
check(SpotifyWebParsing.parseTitle("Song \u{2022} A, B")?.artist == "A, B", "web: multi-artist")
let tabsOut = "1234\t1\tGoogle\thttps://google.com\n1234\t3\tSpotify \u{2013} Web Player\thttps://open.spotify.com/\n99\t2\tSong \u{2022} Artist\thttps://open.spotify.com/track/x\n5\t1\tFake\thttps://open.spotify.com.evil.com/\n"
let tabs = SpotifyWebParsing.parseTabs(tabsOut)
check(tabs.count == 2, "web: only open.spotify.com tabs")
check(SpotifyWebParsing.pickTab(tabs)?.windowID == "99" && SpotifyWebParsing.pickTab(tabs)?.tabIndex == 2, "web: prefers playing tab")
check(SpotifyWebParsing.clock("3:07") == 187 && SpotifyWebParsing.clock("1:02:03") == 3723 && SpotifyWebParsing.clock("-0:10") == nil && SpotifyWebParsing.clock("") == nil, "web: clock parser")
let enh = SpotifyWebParsing.parseEnhanced(#"{"state":"","title":"T","artist":"A","album":"","art":"https://i.scdn.co/image/x","pos":"0:42","dur":"3:30","label":"Pause"}"#)
check(enh?.isPlaying == true && enh?.position == 42 && enh?.duration == 210 && enh?.artworkURL != nil, "web: enhanced JSON")
var arb2 = NowPlayingArbiter()
let w0 = Date()
arb2.update(NowPlaying(instanceID: "spotify-web", source: .spotifyWeb, title: "W", status: .playing), now: w0)
arb2.update(NowPlaying(instanceID: "spotify", source: .spotify, title: "D", status: .paused), now: w0.addingTimeInterval(1))
check(arb2.current(now: w0.addingTimeInterval(2))?.source == .spotifyWeb, "web: playing web beats paused desktop")
arb2.update(NowPlaying(instanceID: "spotify", source: .spotify, title: "D", status: .playing), now: w0.addingTimeInterval(3))
arb2.update(NowPlaying(instanceID: "spotify-web", source: .spotifyWeb, title: "W", status: .playing), now: w0.addingTimeInterval(4))
check(arb2.current(now: w0.addingTimeInterval(5))?.source == .spotify, "web: no flip-flop on repeated web updates")

// Focus timer
let ft0 = Date()
let ft = FocusTimerState.start(.focus, duration: 25 * 60, now: ft0)
check(ft.isRunning && abs(ft.remaining(at: ft0.addingTimeInterval(60)) - 24 * 60) < 0.001, "timer: remaining while running")
let ftp = ft.paused(at: ft0.addingTimeInterval(300))
check(!ftp.isRunning && ftp.remaining(at: ft0.addingTimeInterval(9999)) == 20 * 60, "timer: pause freezes remaining")
let ftr = ftp.resumed(at: ft0.addingTimeInterval(1000))
check(ftr.isRunning && abs(ftr.remaining(at: ft0.addingTimeInterval(1060)) - 19 * 60) < 0.001, "timer: resume continues")
check(abs(ft.progress(at: ft0.addingTimeInterval(750)) - 0.5) < 0.001 && ft.progress(at: ft0.addingTimeInterval(99999)) == 1, "timer: progress")
check(FocusTimerState.clock(25 * 60) == "25:00" && FocusTimerState.clock(59.2) == "1:00" && FocusTimerState.clock(3900) == "1:05:00", "timer: clock")
let ftx = ft.extended(by: 5 * 60, at: ft0)
check(abs(ftx.remaining(at: ft0) - 30 * 60) < 0.001 && ftx.total == 30 * 60, "timer: +5 min extends remaining + total")
check(SystemHUD.volumeSymbol(level: 0.8, muted: false) == "speaker.wave.3.fill" && SystemHUD.volumeTitle(level: 0, muted: true) == "Muted", "hud: volume symbols")
check(SystemHUD.clipPreview("  hello   world  ") == "hello world", "hud: clip collapses whitespace")
check(SystemHUD.clipPreview(String(repeating: "a", count: 100)).hasSuffix("…") && SystemHUD.clipPreview(String(repeating: "a", count: 100)).count == 72, "hud: clip truncates")
let mediaNP = NowPlaying(instanceID: "x", source: .mock, title: "S", status: .playing)
check(IslandActivity.resolve(media: mediaNP, timer: ft, assistant: .idle, notice: nil) == .timer(ft), "timer beats media")
let transient = IslandNotice(symbol: "arrow.down", title: "D", isTransient: true)
check(IslandActivity.resolve(media: mediaNP, timer: nil, assistant: .idle, notice: transient, holdTransient: true) == .media(mediaNP), "expanded music holds transient notice")
check(IslandActivity.resolve(media: nil, timer: ft, assistant: .idle, notice: transient, holdTransient: true) == .timer(ft), "expanded timer holds transient notice")
check(IslandActivity.resolve(media: mediaNP, timer: nil, assistant: .idle, notice: transient, holdTransient: false) == .notice(transient), "compact: transient notice shows briefly")
let warn = IslandNotice(symbol: "lock", title: "P")
check(IslandActivity.resolve(media: mediaNP, timer: nil, assistant: .idle, notice: warn, holdTransient: true) == .notice(warn), "permission notice is never held")

// Battery
let b80 = BatterySnapshot(percent: 80, onAC: false, isCharging: false)
check(BatteryLogic.events(previous: nil, current: b80).isEmpty, "battery: first snapshot silent")
check(BatteryLogic.events(previous: b80, current: BatterySnapshot(percent: 80, onAC: true, isCharging: true)) == [.connected(percent: 80, charging: true)], "battery: charger connected")
check(BatteryLogic.events(previous: BatterySnapshot(percent: 80, onAC: true, isCharging: true), current: b80) == [.disconnected(percent: 80)], "battery: charger disconnected")
check(BatteryLogic.events(previous: BatterySnapshot(percent: 21, onAC: false, isCharging: false), current: BatterySnapshot(percent: 20, onAC: false, isCharging: false)) == [.low(percent: 20, threshold: 20)], "battery: low at 20%")
check(BatteryLogic.events(previous: BatterySnapshot(percent: 20, onAC: false, isCharging: false), current: BatterySnapshot(percent: 19, onAC: false, isCharging: false)).isEmpty, "battery: 20% warns once")
check(BatteryLogic.events(previous: BatterySnapshot(percent: 11, onAC: false, isCharging: false), current: BatterySnapshot(percent: 10, onAC: false, isCharging: false)) == [.low(percent: 10, threshold: 10)], "battery: low at 10%")
check(BatteryLogic.events(previous: BatterySnapshot(percent: 11, onAC: true, isCharging: true), current: BatterySnapshot(percent: 10, onAC: true, isCharging: false)).isEmpty, "battery: no low warning on AC")

// Downloads
check(DownloadFilter.isPartial("movie.mp4.crdownload") && DownloadFilter.isPartial("a.zip.download") && DownloadFilter.isPartial("x.part") && DownloadFilter.isPartial(".DS_Store"), "downloads: partial/hidden ignored")
check(!DownloadFilter.isPartial("report.pdf") && !DownloadFilter.isPartial("archive.tar.gz"), "downloads: complete files kept")
check(DownloadFilter.newFiles(known: ["a.pdf", "b.zip.crdownload"], current: ["a.pdf", "b.zip", "c.png.crdownload"]) == ["b.zip"], "downloads: crdownload rename -> new file")

// Calendar
check(MeetingLinks.find(in: [nil, "Room 4", "Join: https://meet.google.com/abc-defg-hij thanks"])?.absoluteString == "https://meet.google.com/abc-defg-hij", "calendar: Meet link")
check(MeetingLinks.find(in: ["https://us02web.zoom.us/j/123456789?pwd=abc"])?.host == "us02web.zoom.us", "calendar: Zoom link")
check(MeetingLinks.find(in: ["<https://teams.microsoft.com/l/meetup-join/19%3ameeting_x%40thread.v2/0?context=y>"])?.host == "teams.microsoft.com", "calendar: Teams link")
check(MeetingLinks.find(in: ["https://example.com/meeting", nil]) == nil, "calendar: no false positive")
// Join links exactly as invites carry them (URL field, location or notes), per service.
for (name, text, link, service) in [
    ("Meet in Google Calendar notes", "Join with Google Meet: https://meet.google.com/abc-defg-hij\nLearn more about Meet at: https://support.google.com/a/users/answer/9282720", "https://meet.google.com/abc-defg-hij", "Meet"),
    ("Meet nickname", "https://meet.google.com/lookup/abcd1234?authuser=0", "https://meet.google.com/lookup/abcd1234", "Meet"),
    ("Zoom invite", "Join Zoom Meeting\nhttps://us06web.zoom.us/j/81234567890?pwd=Q2xhc3NpY1Bhc3M.1\n\nMeeting ID: 812 3456 7890", "https://us06web.zoom.us/j/81234567890?pwd=Q2xhc3NpY1Bhc3M.1", "Zoom"),
    ("Zoom encoded passcode", "https://zoom.us/j/81234567890?pwd=ab%2Bcd%3D&from=addon", "https://zoom.us/j/81234567890?pwd=ab%2Bcd%3D&from=addon", "Zoom"),
    ("Zoom at the end of a sentence", "We meet on https://zoom.us/j/81234567890.", "https://zoom.us/j/81234567890", "Zoom"),
    ("Zoom webinar", "https://us02web.zoom.us/w/87654321098", "https://us02web.zoom.us/w/87654321098", "Zoom"),
    ("Zoom personal room", "https://acme.zoom.us/my/jane.doe", "https://acme.zoom.us/my/jane.doe", "Zoom"),
    ("Zoom for Government", "https://acme.zoomgov.com/j/1601234567", "https://acme.zoomgov.com/j/1601234567", "Zoom"),
    ("Teams classic", "Join the meeting <https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%22Tid%22%3a%22x%22%7d>", "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%22Tid%22%3a%22x%22%7d", "Teams"),
    ("Teams short link", "Join: https://teams.microsoft.com/meet/23456789012345?p=AbCdEf123gh\nMeeting ID: 234 567 890 123 45", "https://teams.microsoft.com/meet/23456789012345?p=AbCdEf123gh", "Teams"),
    ("Teams free", "https://teams.live.com/meet/9312345678901?p=AbC123", "https://teams.live.com/meet/9312345678901?p=AbC123", "Teams"),
] {
    let found = MeetingLinks.find(in: [nil, nil, text])
    check(found?.absoluteString == link && MeetingLinks.service(for: found) == service, "calendar: \(name) link (got \(found?.absoluteString ?? "none"))")
}
check(MeetingLinks.find(in: ["https://zoom.us/pricing", "https://teams.microsoft.com/downloads", "https://meet.google.com/"]) == nil,
      "calendar: ordinary pages of those sites are not join links")
check(MeetingLinks.timeUntil(Date().addingTimeInterval(299)) == "in 5 min", "calendar: time until")


// MARK: Kiki Actions - task state machine
do {
    var m = TaskMachine()
    func ok(_ e: TaskEvent) -> Bool { (try? m.apply(e)) != nil }
    check(ok(.startListening(activeApp: "Xcode")) && m.snapshot.stage == .listening && m.snapshot.activeApp == "Xcode", "ai: idle -> listening")
    check(ok(.level(1.7)) && m.snapshot.level == 1, "ai: level clamps")
    check(ok(.partialTranscript("summarize")) && m.snapshot.stage == .transcribing, "ai: partial -> transcribing")
    check(ok(.finalTranscript("summarize this folder")) && m.snapshot.stage == .thinking && m.snapshot.transcript == "summarize this folder", "ai: final -> thinking")
    check(!ok(.stepStarted("a", detail: "")), "ai: no step before plan")
    let steps = [TaskStep(id: "a", title: "Read"), TaskStep(id: "b", title: "Ask"), TaskStep(id: "c", title: "Write")]
    check(ok(.plan(summary: "Do it", steps: steps, provider: "On-device")) && m.snapshot.stage == .planning, "ai: thinking -> planning")
    check(ok(.stepStarted("a", detail: "reading")) && m.snapshot.stage == .running && m.snapshot.steps[0].status == .running, "ai: step running")
    check(!ok(.complete(AIResult(title: "x", body: ""))), "ai: cannot complete while a step runs")
    check(ok(.stepCompleted("a", detail: "12 files")) && m.snapshot.progress == 1.0 / 3.0, "ai: step completed + progress")
    check(!ok(.stepCompleted("b", detail: "")), "ai: cannot complete a pending step")
    check(ok(.stepStarted("b", detail: "")) && ok(.stepFailed("b", message: "model busy", recoverable: true)), "ai: step fails")
    check(m.snapshot.stage == .failed && m.snapshot.retryable && m.snapshot.failedStep?.id == "b", "ai: failed state is retryable")
    check(ok(.retry) && m.snapshot.stage == .running && m.snapshot.steps[0].status == .completed && m.snapshot.steps[1].status == .pending, "ai: retry keeps completed steps, resets failed step")
    check(ok(.stepStarted("b", detail: "")) && ok(.stepCompleted("b", detail: "")) && ok(.stepStarted("c", detail: "")), "ai: retried step runs")
    let req = ApprovalRequest(kind: .writeFile, stepID: "c", title: "Write KIKI_FIX.md", subject: "KIKI_FIX.md", explanation: "new file", diff: [DiffLine(.added, "x")])
    check(ok(.requestApproval(req)) && m.snapshot.stage == .needsApproval && m.snapshot.steps[2].status == .awaitingApproval, "ai: running -> needsApproval")
    check(!ok(.stepCompleted("c", detail: "")), "ai: step can't complete while awaiting approval")
    check(ok(.approved) && m.snapshot.stage == .running && m.snapshot.approval == nil, "ai: approve resumes")
    check(ok(.stepCompleted("c", detail: "")) && ok(.complete(AIResult(title: "Done", body: "ok"))) && m.snapshot.stage == .completed, "ai: completed")
    check(!ok(.cancel), "ai: cancel after completion is a no-op error")
    check(ok(.reset) && m.snapshot.stage == .idle, "ai: reset")
    // Rejection + cancellation
    var r = TaskMachine()
    try? r.apply(.submitText("write a note", activeApp: nil))
    check(r.snapshot.stage == .thinking, "ai: text fallback skips listening")
    try? r.apply(.plan(summary: "", steps: [TaskStep(id: "w", title: "Write")], provider: "x"))
    try? r.apply(.stepStarted("w", detail: ""))
    try? r.apply(.requestApproval(ApprovalRequest(kind: .writeFile, stepID: "w", title: "", subject: "f", explanation: "")))
    try? r.apply(.rejected)
    check(r.snapshot.stage == .cancelled && r.snapshot.steps[0].status == .cancelled, "ai: reject -> cancelled, nothing written")
    var c = TaskMachine()
    try? c.apply(.startListening(activeApp: nil))
    check((try? c.apply(.cancel)) != nil && c.snapshot.stage == .cancelled && c.snapshot.level == 0, "ai: Esc cancels while listening")
    var c2 = TaskMachine()
    try? c2.apply(.submitText("x", activeApp: nil)); try? c2.apply(.plan(summary: "", steps: [TaskStep(id: "1", title: "A"), TaskStep(id: "2", title: "B")], provider: ""))
    try? c2.apply(.stepStarted("1", detail: ""))
    try? c2.apply(.cancel)
    check(c2.snapshot.stage == .cancelled && c2.snapshot.steps.allSatisfy { $0.status == .cancelled }, "ai: cancel marks running+pending steps cancelled")
    check((try? c2.apply(.retry)) == nil, "ai: cancelled task can't retry")
    var f = TaskMachine()
    try? f.apply(.submitText("x", activeApp: nil)); try? f.apply(.fail("Apple Intelligence is off", recoverable: false))
    check(f.snapshot.stage == .failed && (try? f.apply(.retry)) == nil, "ai: unrecoverable failure blocks retry")
    check((try? f.apply(.startListening(activeApp: nil))) != nil, "ai: new session after failure")
}

// MARK: Kiki Actions - validation & permissions
do {
    check(ActionKind.runShell.permission == .shell && !PermissionLevel.shell.isAllowed, "perm: shell disabled")
    check(ActionKind.deleteFile.permission == .destructiveForbidden && !ActionKind.deleteFile.permission.isAllowed, "perm: delete forbidden")
    check(ActionKind.writeDraftFile.permission.requiresApproval && !ActionKind.summarizeFolder.permission.requiresApproval, "perm: only writes need approval")
    check(ActionKind.allCases.filter { $0.permission.requiresApproval } == [.writeDraftFile], "perm: exactly one approval action")
    let ctx = ActionContext(utterance: "explain this", activeApp: "Safari", selectedText: "let x = 1")
    check((try? ActionValidator.validate(ActionProposal(action: "explain_selection"), context: ctx).get())?.input == "let x = 1", "val: explain selection")
    if case .failure(let e) = ActionValidator.validate(ActionProposal(action: "explain_selection"), context: ActionContext(utterance: "explain")) {
        check(e.isRecoverable, "val: missing selection is recoverable")
    } else { check(false, "val: missing selection fails") }
    let clipNoConsent = ActionContext(utterance: "explain this", clipboardText: "secret stuff")
    check(ActionValidator.validate(ActionProposal(action: "explain_clipboard"), context: clipNoConsent) == .failure(.clipboardNotRequested), "val: clipboard needs explicit request")
    let clipConsent = ActionContext(utterance: "explain what I copied", clipboardText: "SELECT 1")
    check((try? ActionValidator.validate(ActionProposal(action: "explain_clipboard"), context: clipConsent).get())?.input == "SELECT 1", "val: clipboard with consent")
    check(ActionValidator.validate(ActionProposal(action: "run_shell"), context: ctx) == .failure(.shellDisabled), "val: shell rejected")
    check(ActionValidator.validate(ActionProposal(action: "delete_file"), context: ctx) == .failure(.forbidden(.deleteFile)), "val: delete rejected")
    check(ActionValidator.validate(ActionProposal(action: "format_disk"), context: ctx) == .failure(.unknownAction("format_disk")), "val: unknown rejected")
    check(ActionValidator.validate(ActionProposal(action: "summarize_folder"), context: ctx) == .failure(.needsProject), "val: folder needs a chosen project")
    let tooBig = ActionContext(utterance: "explain", selectedText: String(repeating: "a", count: 20_000))
    check(ActionValidator.validate(ActionProposal(action: "explain_selection"), context: tooBig) == .failure(.tooLarge(20_000)), "val: size cap")
    // diagnose: model-invented error text is ignored, pasted error is used
    let noErr = ActionContext(utterance: "diagnose my error")
    if case .failure = ActionValidator.validate(ActionProposal(action: "diagnose_error", arguments: ["error_text": "made up by model and long enough to pass"]), context: noErr) {
        check(true, "val: model-invented error text ignored")
    } else { check(false, "val: model-invented error text ignored") }
    let pasted = "TypeError: Cannot read properties of undefined (reading 'map')\n    at App (src/App.tsx:12:5)"
    check((try? ActionValidator.validate(ActionProposal(action: "diagnose_error"), context: ActionContext(utterance: pasted)).get())?.input == pasted, "val: pasted error in request")
    check(ErrorText.looksLikeError(pasted) && !ErrorText.looksLikeError("diagnose the error I copied"), "val: error text heuristic")
    // Write paths
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("heykiki-selftest-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
    let wctx = ActionContext(utterance: "", projectRoot: tmp)
    let good = try? ActionValidator.validate(ActionProposal(action: "write_draft_file", arguments: ["path": "src/KIKI_FIX.md", "content": "hi"]), context: wctx).get()
    check(good?.requiresApproval == true && good?.target?.lastPathComponent == "KIKI_FIX.md", "val: draft write needs approval")
    for bad in ["../escape.md", "/etc/hosts", "~/x.md", "src/../../x", ".git/config", "node_modules/a.js", "./a.md"] {
        if case .failure = PathSafety.resolve(bad, in: tmp) { check(true, "path rejected \(bad)") } else { check(false, "path rejected \(bad)") }
    }
    check(PathSafety.resolve(".env", in: tmp) == .failure(.secretFile(".env")), "path: .env rejected")
    check(PathSafety.resolve("config/server.pem", in: tmp) == .failure(.secretFile("server.pem")), "path: key file rejected")
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("heykiki-outside-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    try? FileManager.default.createSymbolicLink(at: tmp.appendingPathComponent("link"), withDestinationURL: outside)
    check(PathSafety.resolve("link/evil.md", in: tmp) == .failure(.unsafePath("link/evil.md")), "path: symlink escape rejected")
    // Folder scan
    let fm = FileManager.default
    try? "# Demo\nA demo app\napi_key = sk-abcdefghijklmnop1234567890\n".write(to: tmp.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
    try? "SECRET=1".write(to: tmp.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
    try? "k".write(to: tmp.appendingPathComponent("server.pem"), atomically: true, encoding: .utf8)
    try? "print(1)".write(to: tmp.appendingPathComponent("src/main.swift"), atomically: true, encoding: .utf8)
    try? fm.createDirectory(at: tmp.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
    try? "x".write(to: tmp.appendingPathComponent("node_modules/pkg/index.js"), atomically: true, encoding: .utf8)
    try? fm.createDirectory(at: tmp.appendingPathComponent(".git"), withIntermediateDirectories: true)
    try? Data(count: 200_000).write(to: tmp.appendingPathComponent("big.txt"))
    try? Data([0, 1, 2]).write(to: tmp.appendingPathComponent("logo.png"))
    if let sum = try? FolderScanner.scan(tmp) {
        check(!sum.paths.contains { $0.contains("node_modules") || $0.contains(".git") || $0.contains(".env") || $0.contains("server.pem") }, "scan: skips git/node_modules/secrets")
        check(sum.skippedDirectories.contains("node_modules") && sum.skippedDirectories.contains(".git"), "scan: reports skipped folders")
        check(sum.skippedSecrets == 2 && sum.skippedLarge == 1 && sum.skippedBinary == 1, "scan: .env + .pem skipped, large/binary caps (\(sum.skippedSecrets),\(sum.skippedLarge),\(sum.skippedBinary))")
        check(sum.keyFiles["README.md"]?.contains("sk-abc") == false && sum.keyFiles["README.md"]?.contains("A demo app") == true, "scan: README read + redacted")
        check(sum.promptText().contains("src/") || sum.promptText().contains("src"), "scan: prompt has tree")
    } else { check(false, "scan: ran") }
    // Cancellation propagates into the scan
    let cancelled = Task { () -> Bool in
        withUnsafeCurrentTask { $0?.cancel() }
        do { _ = try FolderScanner.scan(tmp); return false } catch is CancellationError { return true } catch { return false }
    }
    let wasCancelled = await cancelled.value
    check(wasCancelled, "cancel: folder scan stops on cancellation")
    try? fm.removeItem(at: tmp); try? fm.removeItem(at: outside)
}

// MARK: Kiki Actions - parsing, routing, redaction, diff, priority
do {
    let pp = ActionProposal.parse("Sure!\n```json\n{\"action\": \"Summarize_Folder\", \"summary\": \"Look {at} it\"}\n```")
    check(pp?.action == "summarize_folder" && pp?.summary == "Look {at} it", "parse: fenced JSON with braces in strings")
    check(ActionProposal.parse("no json here") == nil, "parse: garbage -> nil")
    check(IntentRouter.route("summarize this project folder")?.action == "summarize_folder", "route: folder")
    check(IntentRouter.route("explain the selected text")?.action == "explain_selection", "route: selection")
    check(IntentRouter.route("explain what I copied")?.action == "explain_clipboard", "route: clipboard")
    check(IntentRouter.route("explain what a race condition is like I am five") == nil && IntentRouter.route("what does recursion mean") == nil, "route: general explain questions go to chat")
    check(IntentRouter.route("explain this")?.action == "explain_selection" && IntentRouter.route("what does this mean")?.action == "explain_selection", "route: explain this stays on the selection")
    check(IntentRouter.route("why does my build fail with this error")?.action == "diagnose_error", "route: error")
    check(IntentRouter.route("delete the readme")?.action == "delete_file", "route: delete is routed then rejected")
    let d = DiagnosisReply.parse("{\"diagnosis\": \"x is nil\", \"fix\": \"guard it\", \"draft_path\": \"\"}")
    check(d.diagnosis == "x is nil" && d.fix == "guard it" && d.draftPath == nil && d.draftNote(errorText: "E").contains("guard it"), "parse: diagnosis")
    // Redaction
    let secrets = "key sk-proj-ABCDEFGHIJKLMNOPQRSTUV and ghp_abcdefghijklmnopqrstuvwxyz0123 Authorization: Bearer abc.def.ghijklmnop password=hunter22 AKIAABCDEFGHIJKLMNOP https://user:pa55w0rd@host.com x"
    let red = Redactor.redact(secrets)
    for leak in ["sk-proj-ABC", "ghp_abc", "abc.def.ghijklmnop", "hunter22", "AKIAABCDEFGHIJKLMNOP", "pa55w0rd"] { check(!red.contains(leak), "redact: \(leak)") }
    check(red.contains("password=[REDACTED]") && red.hasSuffix(" x"), "redact: keeps structure")
    check(Redactor.redact("-----BEGIN RSA PRIVATE KEY-----\nMIIabc\n-----END RSA PRIVATE KEY-----") == "[REDACTED PRIVATE KEY]", "redact: private key block")
    check(Redactor.redact("normal text 123") == "normal text 123", "redact: leaves normal text")
    check(FolderRules.isSecretLooking(".env.local") && FolderRules.isSecretLooking("id_ed25519") && !FolderRules.isSecretLooking("Tokenizer.swift") && !FolderRules.isSecretLooking("README.md"), "secret names")
    // Diff
    let df = LineDiff.diff(old: "a\nb\nc", new: "a\nB\nc")
    check(df == [DiffLine(.context, "a"), DiffLine(.removed, "b"), DiffLine(.added, "B"), DiffLine(.context, "c")], "diff: replace line")
    check(LineDiff.diff(old: "", new: "x\ny").allSatisfy { $0.kind == .added }, "diff: new file all added")
    check(LineDiff.diff(old: "same", new: "same").isEmpty, "diff: no changes")
    check(LineDiff.stats(df) == (1, 1), "diff: stats")
    // Priority: AI session beats timer, media and every notice; notices wait
    var sm = TaskMachine(); try? sm.apply(.startListening(activeApp: nil))
    let session = AssistantPhase.session(sm.snapshot)
    check(IslandActivity.resolve(media: mediaNP, timer: ft, assistant: session, notice: warn) == .assistant(session), "priority: AI beats notice/timer/media")
    check(IslandActivity.resolve(media: mediaNP, timer: ft, assistant: session, notice: transient) == .assistant(session), "priority: transient notice queued during AI")
    check(IslandActivity.resolve(media: mediaNP, timer: ft, assistant: .session(AISnapshot()), notice: nil) == .timer(ft), "priority: idle session falls back to timer")
    check(IslandActivity.resolve(media: mediaNP, timer: nil, assistant: .session(AISnapshot()), notice: nil) == .media(mediaNP), "priority: then music")
    check(!IslandPriority.noticeMayShow(aiStage: .running) && IslandPriority.noticeMayShow(aiStage: .idle), "priority: notice gate")
    // Wire format
    check(OpenAIWire.chatURL(base: URL(string: "https://api.example.com/v1/")!).absoluteString == "https://api.example.com/v1/chat/completions", "wire: chat url")
    check(OpenAIWire.isAllowedEndpoint(URL(string: "https://x.ai")!) && OpenAIWire.isAllowedEndpoint(URL(string: "http://localhost:11434")!) && !OpenAIWire.isAllowedEndpoint(URL(string: "http://evil.com")!), "wire: https or localhost only")
    check((try? OpenAIWire.content(from: Data(#"{"choices":[{"message":{"content":"hi"}}]}"#.utf8))) == "hi", "wire: parse openai")
    check((try? OpenAIWire.content(from: Data(#"{"message":{"content":"yo"}}"#.utf8))) == "yo", "wire: parse ollama")
    check(OpenAIWire.sseDelta(#"data: {"choices":[{"delta":{"content":"Hi"}}]}"#) == "Hi", "wire: sse delta")
    check(OpenAIWire.sseDelta("data: [DONE]").isEmpty && OpenAIWire.sseDelta(": ping").isEmpty, "wire: sse done and keep-alive")
    check(ChatRequest.endpoint(besideVoice: URL(string: "http://localhost:3000/api/speak")!).absoluteString == "http://localhost:3000/api/chat", "chat: beside local voice")
    check(ChatRequest.endpoint(besideVoice: VoiceRequest.defaultEndpoint) == ChatRequest.defaultEndpoint, "chat: beside production voice")
    check(NudgeConfig.load(environment: [:], fileURL: nil).chatEndpoint == ChatRequest.defaultEndpoint, "config: chat is production without developer mode")
    check(NudgeConfig.load(environment: ["HEYKIKI_CHAT_URL": "http://localhost:3000/api/chat"], fileURL: nil).chatEndpoint == ChatRequest.defaultEndpoint, "config: CHAT_URL ignored without developer mode")
    let devChat = NudgeConfig.load(environment: ["HEYKIKI_DEVELOPER_MODE": "1", "HEYKIKI_ENV": "development"], fileURL: nil)
    check(devChat.chatEndpoint == ChatRequest.developmentEndpoint, "config: developer + development env uses local chat")
    check(NudgeConfig.load(environment: ["HEYKIKI_DEVELOPER_MODE": "1", "HEYKIKI_CHAT_URL": "http://127.0.0.1:3000/api/chat"], fileURL: nil).chatEndpoint.absoluteString == "http://127.0.0.1:3000/api/chat", "config: developer CHAT_URL wins")
    check(NudgeConfig.load(environment: ["HEYKIKI_CHAT_URL": "http://127.0.0.1:3000/api/chat"], fileURL: nil, userDeveloperMode: true).chatEndpoint.absoluteString == "http://127.0.0.1:3000/api/chat", "config: NudgeDeveloperMode allows CHAT_URL")
    check(NudgeConfig.load(environment: ["HEYKIKI_ENV": "development"], fileURL: nil, userDeveloperMode: true).chatEndpoint == ChatRequest.developmentEndpoint, "config: NudgeDeveloperMode + development env uses local chat")
    check(ProviderKind.appleOnDevice.isLocal && ProviderKind.ollama.isLocal && !ProviderKind.openAICompatible.isLocal, "providers: locality")
}

// Artwork lookup matching (iTunes Search API)
do {
    typealias AM = ArtworkMatching
    check(AM.normalize("Soch Na Sake (From \"Airlift)") == "soch na sake", "art: strip (From …)")
    check(AM.normalize("Blinding Lights - Remastered 2020") == "blinding lights", "art: strip - suffix")
    check(AM.normalize("Stay With Me") == "stay with me", "art: keeps 'with' in titles")
    check(AM.normalize("Señorita feat. Someone") == "senorita", "art: diacritics + feat")
    check(AM.artists("Arijit Singh, Amaal Mallik & Tulsi Kumar") == ["arijit singh", "amaal mallik", "tulsi kumar"], "art: artist split")
    check(AM.searchTerm(title: "Soch Na Sake (From \"Airlift)", artist: "Arijit Singh, Tulsi Kumar") == "soch na sake arijit singh", "art: search term")
    let json = Data(#"{"resultCount":3,"results":[{"trackName":"Soch Na Sake (Cover)","artistName":"Random Band","artworkUrl100":"https://is1.mzstatic.com/a/100x100bb.jpg"},{"trackName":"Soch Na Sake","artistName":"Amaal Mallik, Arijit Singh & Tulsi Kumar","artworkUrl100":"https://is1.mzstatic.com/b/100x100bb.jpg"},{"trackName":"Other","artistName":"Arijit Singh"}]}"#.utf8)
    let cands = AM.parseSearch(json)
    check(cands.count == 2, "art: parse results (skips no-artwork)")
    let best = AM.bestMatch(cands, title: "Soch Na Sake (From \"Airlift)", artist: "Arijit Singh, Tulsi Kumar")
    check(best?.artwork100.contains("/b/") == true, "art: picks artist match, not cover")
    check(AM.bestMatch(cands, title: "Totally Different", artist: "Arijit Singh") == nil, "art: no wrong cover")
    check(AM.upscaled("https://is1.mzstatic.com/x/100x100bb.jpg")?.absoluteString == "https://is1.mzstatic.com/x/600x600bb.jpg", "art: upscale 600")
    check(AM.cacheKey(title: "Song (Remix)", artist: "A") == AM.cacheKey(title: "song", artist: "a"), "art: cache key normalized")
    check(AM.largest([("s", "64x64"), ("l", "640x640"), ("m", "300x300")]) == "l", "art: largest media-session artwork")
}


// Step 1: onboarding, permissions, Bluetooth, clipboard policy, volume HUD, calendar countdown
do {
    check(OnboardingPlan.shouldShow(completedVersion: 0) && !OnboardingPlan.shouldShow(completedVersion: OnboardingPlan.version), "onboarding: first launch only")
    check(!OnboardingPlan.shouldShow(completedVersion: 0, developerSkip: true), "onboarding: developer skip")
    let all = OnboardingPlan.permissions(for: OnboardingChoices(spotifyApp: true, spotifyWeb: true, calendar: true, bluetooth: true))
    // Screen questions are paused, so Screen Recording is neither asked for nor listed.
    check(all == PermissionKind.allCases.filter { $0 != .screenRecording }, "onboarding: everything on lists every offered permission in order")
    let minimal = OnboardingPlan.permissions(for: OnboardingChoices(spotifyApp: false, spotifyWeb: false, calendar: false, bluetooth: false, voice: false, musicInstalled: false))
    check(minimal == [.notifications], "onboarding: nothing chosen still offers notifications")
    let noBrave = OnboardingPlan.permissions(for: OnboardingChoices(spotifyApp: true, spotifyWeb: true, calendar: false, bluetooth: false,
                                                                     voice: false, spotifyInstalled: false, braveInstalled: false, musicInstalled: false))
    check(noBrave == [.accessibility, .notifications], "onboarding: skips apps that aren't installed (media keys still need Accessibility)")
    check(!OnboardingPlan.permissions(for: OnboardingChoices(spotifyApp: true, spotifyWeb: false, calendar: false, bluetooth: false)).contains(.calendar), "onboarding: calendar only when chosen")
    check(OnboardingPlan.requiredGranted([.calendar: .granted, .microphone: .notDetermined], for: [.calendar, .microphone]), "onboarding: optional perms don't block")
    check(!OnboardingPlan.requiredGranted([.calendar: .denied], for: [.calendar]), "onboarding: denied required perm blocks")
    check(AutomationStatus.state(osStatus: 0) == .granted && AutomationStatus.state(osStatus: -1743) == .denied
          && AutomationStatus.state(osStatus: -1744) == .notDetermined && AutomationStatus.state(osStatus: -600) == .needsAppRunning, "permissions: Apple Events codes")
    check(PermissionState.notDetermined.action == .prompt && PermissionState.denied.action == .openSettings
          && PermissionState.granted.action == .none && PermissionState.needsAppRunning.action == .openSettings, "permissions: button actions")
    check(PermissionKind.allCases.allSatisfy { $0.settingsURL.scheme == "x-apple.systempreferences" && !$0.reason.isEmpty }, "permissions: settings panes + reasons")
    check(PermissionKind.calendar.settingsURL.absoluteString.hasSuffix("Privacy_Calendars"), "permissions: calendar pane")
    check(PermissionKind.accessibility.reason.contains("Choose"), "permissions: app access asks to choose apps")
    check(!PermissionKind.accessibility.reason.contains("Override System Protections") || PermissionKind.accessibility.reason.contains("do not need"),
          "permissions: app access does not ask to override the Mac")

    check(BluetoothLogic.symbol(name: "Misbah's AirPods Pro", major: BluetoothLogic.majorAudio, minor: 6) == "airpodspro", "bt: airpods pro symbol")
    check(BluetoothLogic.symbol(name: "WH-1000XM5", major: BluetoothLogic.majorAudio, minor: 6) == "headphones", "bt: headphones by class")
    check(BluetoothLogic.symbol(name: "JBL Flip", major: BluetoothLogic.majorAudio, minor: 0x05) == "hifispeaker", "bt: speaker by class")
    check(BluetoothLogic.symbol(name: "MX Keys", major: BluetoothLogic.majorPeripheral, minor: 0x10) == "keyboard", "bt: keyboard by class")
    check(BluetoothLogic.symbol(name: "MX Master", major: BluetoothLogic.majorPeripheral, minor: 0x20) == "computermouse", "bt: mouse by class")
    check(BluetoothLogic.title(name: "AirPods", connected: true) == "AirPods connected" && BluetoothLogic.title(name: " ", connected: false) == "Bluetooth device disconnected", "bt: titles")

    check(ClipboardPolicy.shouldSkip(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), "clip: skips concealed (password managers)")
    check(!ClipboardPolicy.shouldSkip(types: ["public.utf8-plain-text"]), "clip: normal text allowed")
    check(ClipboardPolicy.looksSecret("sk-proj-abcDEF1234567890") && ClipboardPolicy.looksSecret("ghp_16C7e42F292c6912E7710c838347Ae178B4a"), "clip: api key prefixes")
    check(ClipboardPolicy.looksSecret("-----BEGIN OPENSSH PRIVATE KEY-----\nabc"), "clip: private key")
    check(ClipboardPolicy.looksSecret("Zx9Qm2LpT7vR4kW8nB3cJ6hY1sD5fG0aE"), "clip: long random token")
    check(!ClipboardPolicy.looksSecret("Ship the notch polish tonight") && !ClipboardPolicy.looksSecret("https://github.com/misbah/nudge-mac/pull/12"), "clip: normal text and URLs not secret")
    check(!ClipboardPolicy.looksSecret("sk-ip the intro please"), "clip: prefix in a sentence isn't a key")
    check(!ClipboardPolicy.looksSecret("SupercalifragilisticexpialidociousWord"), "clip: long word without digits isn't a token")

    check(VolumeHUDPolicy.shouldShow(enabled: true, islandExpanded: false, aiActive: false), "volume: shows when on")
    check(!VolumeHUDPolicy.shouldShow(enabled: false, islandExpanded: false, aiActive: false), "volume: off by default pref")
    check(!VolumeHUDPolicy.shouldShow(enabled: true, islandExpanded: true, aiActive: false) && !VolumeHUDPolicy.shouldShow(enabled: true, islandExpanded: false, aiActive: true), "volume: never interrupts")

    let now = Date(timeIntervalSince1970: 1_000_000)
    check(MeetingLinks.countdown(to: now.addingTimeInterval(272), now: now) == "4:32", "calendar: mm:ss countdown")
    check(MeetingLinks.countdown(to: now.addingTimeInterval(25 * 60), now: now) == "25 min", "calendar: minutes when far")
    check(MeetingLinks.countdown(to: now.addingTimeInterval(-10), now: now) == "now" && MeetingLinks.countdown(to: now.addingTimeInterval(-150), now: now) == "2 min ago", "calendar: started")
    check(MeetingLinks.service(for: URL(string: "https://meet.google.com/abc")) == "Meet" && MeetingLinks.service(for: URL(string: "https://us02web.zoom.us/j/1")) == "Zoom"
          && MeetingLinks.service(for: URL(string: "https://teams.microsoft.com/l/meetup-join/x")) == "Teams" && MeetingLinks.service(for: nil) == nil, "calendar: service names")
    let cn = IslandNotice(symbol: "calendar", title: "Sync", countdownTo: now)
    check(cn.countdownTo == now && IslandNotice(symbol: "x", title: "y").countdownTo == nil, "notice: countdown field defaults nil")
}

// MARK: Rename to HeyKiki - identity, config and one-time legacy migration
do {
    check(AppIdentity.bundleID == "lol.heykiki.app" && AppIdentity.name == "HeyKiki" && AppIdentity.urlScheme == "heykiki", "identity: HeyKiki ids")
    let local: [String: Any] = [AppIdentity.developerURLsKey: true]
    check(AppIdentity.takesDeveloperURLs(developerMode: true, info: local), "dev URLs: a local build in developer mode")
    check(!AppIdentity.takesDeveloperURLs(developerMode: false, info: local), "dev URLs: not without developer mode")
    check(!AppIdentity.takesDeveloperURLs(developerMode: true, info: ["CFBundleName": "HeyKiki"]), "dev URLs: never in a release, whatever the setting")
    check(!AppIdentity.takesDeveloperURLs(developerMode: true, info: nil), "dev URLs: not without an Info.plist")
    let devKey = String(repeating: "a1", count: 16)
    func devLink(_ s: String, _ key: String?) -> Bool { AppIdentity.hasDeveloperKey(URL(string: s)!, key: key) }
    check(devLink("heykiki://dev/state?devkey=\(devKey)", devKey + "\n") && devLink("heykiki://dev/ai/ask?text=hi&devkey=\(devKey)", devKey), "dev URLs: the key from this Mac opens them")
    check(!devLink("heykiki://dev/ai/ask?text=open%20terminal%20and%20type%20ls%20and%20press%20enter", devKey), "dev URLs: a website's link has no key")
    check(!devLink("heykiki://dev/ai/approve?devkey=", devKey) && !devLink("heykiki://dev/ai/approve?devkey=guess", devKey), "dev URLs: not with a wrong key")
    check(!devLink("heykiki://dev/state?devkey=", "") && !devLink("heykiki://dev/state?devkey=", nil) && !devLink("heykiki://dev/state?devkey=abc", "abc"), "dev URLs: no key file or a short key means none")
    check(NudgeConfig.defaultFileURL?.path.hasSuffix("Application Support/HeyKiki/config.json") == true, "config: lives in HeyKiki support folder")
    let both = NudgeConfig.load(environment: ["HEYKIKI_AI_MODEL": "new", "NUDGE_AI_MODEL": "old", "NUDGE_DEVELOPER_MODE": "1"], fileURL: nil)
    check(both.assistant.model == "new" && both.developerMode, "config: HEYKIKI_ env wins, NUDGE_ still works")

    let copy = LegacyMigration.defaultsToCopy(old: ["A": 1, "B": 2, LegacyMigration.flagKey: true], new: ["B": 9])
    check(Set(copy.keys) == ["A"], "migrate: only keys missing in the new domain")

    let fm = FileManager.default
    let root = testFolder()
    let suite = root.appendingPathComponent("settings").path
    let d = UserDefaults(suiteName: suite)!
    d.set(false, forKey: "Haptics")   // already set under the new id: must survive
    let old = root.appendingPathComponent("Nudge"), new = root.appendingPathComponent("HeyKiki")
    try? fm.createDirectory(at: old.appendingPathComponent("art"), withIntermediateDirectories: true)
    try? fm.createDirectory(at: old.appendingPathComponent("signing"), withIntermediateDirectories: true)
    try? fm.createDirectory(at: new, withIntermediateDirectories: true)
    try? Data("old-config".utf8).write(to: old.appendingPathComponent("config.json"))
    try? Data("img".utf8).write(to: old.appendingPathComponent("art/a.jpg"))
    try? Data("key".utf8).write(to: old.appendingPathComponent("signing/kc"))
    try? Data("old-history".utf8).write(to: old.appendingPathComponent("history.json"))
    try? Data("new-history".utf8).write(to: new.appendingPathComponent("history.json"))
    let legacy: [String: Any] = ["Haptics": true, "ActivityCalendar": true, "FocusTimerCustomMinutes": 15]
    let r = LegacyMigration.run(defaults: d, newDomainName: suite, legacyDomain: legacy, folders: [(old, new)])
    check(r?.defaultsCopied.sorted() == ["ActivityCalendar", "FocusTimerCustomMinutes"], "migrate: copies missing settings")
    check(d.bool(forKey: "ActivityCalendar") && d.integer(forKey: "FocusTimerCustomMinutes") == 15 && d.object(forKey: "Haptics") as? Bool == false,
          "migrate: values copied, existing new value kept")
    check(r?.filesCopied == 2, "migrate: copies missing files only")
    check((try? String(contentsOf: new.appendingPathComponent("config.json"), encoding: .utf8)) == "old-config"
          && fm.fileExists(atPath: new.appendingPathComponent("art/a.jpg").path), "migrate: files and subfolders copied")
    check((try? String(contentsOf: new.appendingPathComponent("history.json"), encoding: .utf8)) == "new-history", "migrate: never overwrites")
    check(!fm.fileExists(atPath: new.appendingPathComponent("signing").path), "migrate: skips the signing keychain")
    check(fm.fileExists(atPath: old.appendingPathComponent("config.json").path) && fm.fileExists(atPath: old.appendingPathComponent("signing/kc").path),
          "migrate: old data left untouched")
    check(d.bool(forKey: LegacyMigration.flagKey), "migrate: flag set")
    check(LegacyMigration.run(defaults: d, newDomainName: suite, legacyDomain: ["Other": 1], folders: [(old, new)]) == nil && d.object(forKey: "Other") == nil,
          "migrate: runs only once")
    let none = LegacyMigration.run(defaults: UserDefaults(suiteName: suite + "-fresh")!, newDomainName: suite + "-fresh", legacyDomain: nil,
                                   folders: [(root.appendingPathComponent("missing"), root.appendingPathComponent("dest"))])
    check(none?.hadLegacyData == false, "migrate: no legacy data is fine")
    try? fm.removeItem(at: root)
}

// MARK: Free plan: calendar next meeting + alerts, Bluetooth battery, Brave polling cadence
do {
    let now = Date(timeIntervalSince1970: 2_000_000)
    func m(_ id: String, _ startMin: Double, _ lenMin: Double = 30, allDay: Bool = false, canceled: Bool = false, declined: Bool = false, link: String? = nil) -> MeetingCandidate {
        MeetingCandidate(id: id, title: id, start: now.addingTimeInterval(startMin * 60), end: now.addingTimeInterval((startMin + lenMin) * 60),
                         isAllDay: allDay, isCanceled: canceled, isDeclined: declined, link: link.flatMap(URL.init(string:)))
    }
    let evs = [m("allday", -60, 24 * 60, allDay: true), m("declined", 10, declined: true), m("cancel", 12, canceled: true),
               m("later", 40), m("soon", 20), m("old", -30)]
    check(CalendarLogic.next(evs, now: now)?.id == "soon", "cal: next skips all-day, declined, cancelled, past")
    check(CalendarLogic.next([m("justStarted", -3)], now: now)?.id == "justStarted", "cal: just-started meeting still next")
    check(CalendarLogic.next([m("startedLong", -10)], now: now) == nil, "cal: meeting started 10 min ago is not next")
    check(CalendarLogic.next([m("tomorrow", 13 * 60)], now: now) == nil, "cal: beyond 12 h horizon ignored")
    check(CalendarLogic.validLead(10) == 10 && CalendarLogic.validLead(0) == 5 && CalendarLogic.validLead(7) == 5, "cal: lead choices")

    let soon = m("soon", 20, link: "https://meet.google.com/abc-defg-hij")
    check(soon.service == "Meet", "cal: service from link")
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: now, shown: []) == nil, "cal: nothing due 20 min out")
    let at15 = now.addingTimeInterval(15 * 60 + 1)
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: at15, shown: []) == .lead, "cal: lead alert due at T-5")
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: at15, shown: [CalendarLogic.alertKey(soon, .lead)]) == nil, "cal: lead alert once")
    let atStart = now.addingTimeInterval(20 * 60 + 5)
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: atStart, shown: [CalendarLogic.alertKey(soon, .lead)]) == .start, "cal: start alert at T-0")
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: atStart, shown: []) == .start, "cal: late launch shows start, not stale heads-up")
    check(CalendarLogic.dueAlert(soon, leadMinutes: 5, now: now.addingTimeInterval(24 * 60), shown: []) == nil, "cal: no start alert 4 min late")
    check(CalendarLogic.alertTimes(soon, leadMinutes: 1).count == 1, "cal: 1-min lead has no separate start alert")
    check(CalendarLogic.dueAlert(soon, leadMinutes: 10, now: now.addingTimeInterval(10 * 60 + 1), shown: []) == .lead, "cal: 10-min lead")
    check(CalendarLogic.nextWake(soon, leadMinutes: 5, now: now) == now.addingTimeInterval(15 * 60), "cal: wakes at the heads-up")
    check(CalendarLogic.nextWake(nil, leadMinutes: 5, now: now) == now.addingTimeInterval(3 * 3600), "cal: slow wake with nothing next")
    check(CalendarLogic.relative(to: now.addingTimeInterval(4 * 60), now: now) == "in 4 min"
          && CalendarLogic.relative(to: now.addingTimeInterval(65 * 60), now: now) == "in 1 h 5 min"
          && CalendarLogic.relative(to: now.addingTimeInterval(120 * 60), now: now) == "in 2 h"
          && CalendarLogic.relative(to: now.addingTimeInterval(-60), now: now) == "now", "cal: relative time text")

    let sp = """
    {"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelLeft":"80%","device_batteryLevelRight":"75%","device_batteryLevelCase":"40%"}},
    {"Magic Mouse":{"device_address":"11:22:33:44:55:66","device_batteryLevelMain":"15%"}},{"Rockerz":{"device_address":"99:88:77:66:55:44"}}]}]}
    """
    let d = Data(sp.utf8)
    let pods = BluetoothBattery.levels(fromSystemProfilerJSON: d, address: "aa-bb-cc-dd-ee-ff", name: "AirPods Pro")
    check(pods?.label == "L 80% R 75%" && pods?.caseLevel == 40 && pods?.lowest == 75, "bt: AirPods left/right by address")
    let mouse = BluetoothBattery.levels(fromSystemProfilerJSON: d, address: nil, name: "Magic Mouse")
    check(mouse?.label == "15%" && mouse?.lowest == 15, "bt: single battery by name")
    check(BluetoothBattery.levels(fromSystemProfilerJSON: d, address: "99-88-77-66-55-44", name: "Rockerz") == nil, "bt: no battery reported -> nil")
    check(BluetoothBattery.levels(fromSystemProfilerJSON: Data("nope".utf8), address: nil, name: "x") == nil, "bt: bad json is safe")
    check(BluetoothBattery.levels(fromSystemProfilerJSON: d, address: "00-00-00-00-00-00", name: "AirPods Pro") == nil, "bt: wrong address never matches by name")

    check(BravePollPolicy.interval(.playing) == 2 && BravePollPolicy.interval(.paused) == 4, "brave: quick while a tab exists")
    check(BravePollPolicy.interval(.noTab(misses: 1)) == 8 && BravePollPolicy.interval(.noTab(misses: 4)) == 15
          && BravePollPolicy.interval(.noTab(misses: 50)) == 30, "brave: backs off without a tab")
    check(BravePollPolicy.interval(.waitingForConsent) == 60 && BravePollPolicy.interval(.denied) == 60, "brave: slow while not allowed")
    check(BravePollPolicy.interval(.pausedInBackground) == 10, "brave: paused tab in background polls gently")
}

// Calendar: later-today count
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let n0 = cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 18, hour: 9))!
    func ev(_ id: String, _ h: Int, canceled: Bool = false) -> MeetingCandidate {
        let s = cal.date(byAdding: .hour, value: h, to: n0)!
        return MeetingCandidate(id: id, title: id, start: s, end: s.addingTimeInterval(1800), isCanceled: canceled)
    }
    let all = [ev("a", 1), ev("b", 2), ev("c", 3, canceled: true), ev("d", 20)]
    check(CalendarLogic.laterToday(all, after: ev("a", 1), now: n0, calendar: cal) == 1, "calendar: counts later meetings today, not cancelled or tomorrow")
    check(CalendarLogic.laterToday(all, after: nil, now: n0, calendar: cal) == 0, "calendar: none when no next")
}

// MARK: Licence
do {
    let now = Date()
    let rec = LicenseRecord(key: "pro-abcd-1234-3f9a", instanceID: "lki_1", activatedAt: now.addingTimeInterval(-86400 * 30), lastValidAt: now.addingTimeInterval(-3600))
    check(rec.masked == "••••3F9A", "licence: masked key")
    check(LicensePolicy.isActive(rec, now: now) && !LicensePolicy.needsRevalidation(rec, now: now), "licence: fresh is active, no recheck")
    var old = rec; old.lastValidAt = now.addingTimeInterval(-2 * 86400)
    check(LicensePolicy.isActive(old, now: now) && LicensePolicy.needsRevalidation(old, now: now), "licence: 2 days old is active but due for a recheck")
    old.lastValidAt = now.addingTimeInterval(-8 * 86400)
    check(!LicensePolicy.isActive(old, now: now), "licence: offline grace ends after 7 days")
    check(!LicensePolicy.isActive(nil), "licence: none is not active")
    check(LicensePolicy.normalize("  \"AbC-123-xyz\"\n") == "AbC-123-xyz", "licence: normalize trims quotes and spaces, keeps case")
    check(LicensePolicy.normalize("  HK-TEST-PASTE-KEY\n ") == "HK-TEST-PASTE-KEY", "licence: trims spaces and trailing newline")
    check(LicensePolicy.normalize("\tHK-TEST-PASTE-KEY\t") == "HK-TEST-PASTE-KEY", "licence: trims tabs")
    check(LicensePolicy.normalize("   \n\t") == "", "licence: whitespace-only is empty")
    check(LicensePolicy.normalize("") == "", "licence: empty stays empty")
    check(LicensePolicy.looksLikeKey("2b1f8e2d-c41e-4e8f-b2d3-d9fd61c38f43") && !LicensePolicy.looksLikeKey("abc") && !LicensePolicy.looksLikeKey("two words here"), "licence: format sanity")
    check(!LicenseFailure.network.revokesAccess && !LicenseFailure.server(500).revokesAccess && LicenseFailure.notFound.revokesAccess && LicenseFailure.inactive.revokesAccess, "licence: only definite answers revoke")
    let act = LicenseAPI.parseActivation(status: 201, data: Data(#"{"instance_id":"lki_9","email":"a@b.co"}"#.utf8))
    check(act == .success(LicenseAPI.Activation(instanceID: "lki_9", email: "a@b.co")), "licence: parse activation")
    check(LicenseAPI.parseActivation(status: 404, data: Data()) == .failure(.notFound), "licence: 404 not found")
    check(LicenseAPI.parseActivation(status: 403, data: Data()) == .failure(.inactive), "licence: 403 inactive")
    check(LicenseAPI.parseActivation(status: 422, data: Data()) == .failure(.limitReached), "licence: 422 limit")
    check(LicenseAPI.parseActivation(status: 201, data: Data("junk".utf8)) == .failure(.server(201)), "licence: junk activation body")
    check(LicenseAPI.parseValidation(status: 200, data: Data(#"{"valid":true}"#.utf8)) == .success(.init(valid: true)), "licence: valid true")
    check(LicenseAPI.parseValidation(status: 200, data: Data(#"{"valid":false}"#.utf8)) == .success(.init(valid: false)), "licence: valid false")
    check(LicenseAPI.parseValidation(status: 200, data: Data(#"{"valid":true,"plan":"basic"}"#.utf8)) == .success(.init(valid: true, plan: "basic")), "licence: valid plan")
    check(LicenseAPI.parseValidation(status: 502, data: Data()) == .failure(.server(502)), "licence: server error is not a verdict")
    let vb = try? JSONSerialization.jsonObject(with: LicenseAPI.validateBody(key: "K", instanceID: "lki_1")) as? [String: String]
    check(vb?["license_key"] == "K" && vb?["license_key_instance_id"] == "lki_1", "licence: validate body")
    let ab = try? JSONSerialization.jsonObject(with: LicenseAPI.activateBody(key: "K", deviceName: "Misbah's Mac")) as? [String: String]
    check(ab?["name"] == "Misbah's Mac", "licence: activate body")
}

// MARK: Conversation
do {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var h = ConversationHistory()
    check(h.recent(now: t0).isEmpty && h.prompt(for: "hi", now: t0).hasSuffix("User: hi") && !h.prompt(for: "hi", now: t0).contains("Earlier"), "chat: empty history")
    h.add(question: "What is the capital of France?", answer: "Paris.", at: t0)
    let p2 = h.prompt(for: "And Spain?", now: t0.addingTimeInterval(60))
    check(p2.contains("User: What is the capital of France?") && p2.contains("Kiki: Paris.") && p2.hasSuffix("User: And Spain?"), "chat: follow-up carries context")
    check(h.recent(now: t0.addingTimeInterval(11 * 60)).isEmpty && !h.prompt(for: "x", now: t0.addingTimeInterval(11 * 60)).contains("Earlier"), "chat: forgets after 10 minutes")
    for i in 0..<9 { h.add(question: "q\(i)", answer: "a\(i)", at: t0.addingTimeInterval(Double(i))) }
    check(h.turns.count == ConversationHistory.maxTurns && h.turns.last?.question == "q8", "chat: keeps only the last turns")
    h.add(question: String(repeating: "x", count: 5_000), answer: "ok", at: t0)
    check(h.turns.last!.question.count <= 600, "chat: long text is capped")
    h.reset(); check(h.turns.isEmpty, "chat: reset")
    check(ChatPrompt.clean("Tokyo is the capital of Japan. I know this from basic facts. You can check a map.") == "Tokyo is the capital of Japan.", "chat: filler removed")
    check(ChatPrompt.clean("Use the slice [::-1]. It reverses the string.") == "Use the slice [::-1]. It reverses the string." && ChatPrompt.clean("I know this one.") == "I know this one.", "chat: real sentences and single sentences kept")
    check(IntentClassifier.parse(#"{"intent":"draft_reply","task":"I'm running late"}"#, utterance: "tell Sam I'm running late") == .draftReply("draft a reply saying I'm running late"), "smarts: classifier reply from task")
    check(ChatPrompt.needsLiveData("what's the weather in Delhi") && !ChatPrompt.needsLiveData("what is a monad"), "chat: live-data questions flagged")
    check(ChatPrompt.instructions.contains("one or two short spoken sentences") && ChatPrompt.instructions.contains("Kiki") && ChatPrompt.instructions.contains("directly and confidently"), "chat: instructions")
    check(IntentRouter.route("what is the capital of France") == nil && IntentRouter.route("how tall is mount everest") == nil, "chat: plain questions are not actions")
}

// MARK: Trial limits
do {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    check(TrialPolicy.isTrial(firstSeen: start, now: start.addingTimeInterval(6 * 86400)) && !TrialPolicy.isTrial(firstSeen: start, now: start.addingTimeInterval(7 * 86400 + 1)), "trial: 7 days")
    check(TrialPolicy.voiceLimit == 10_000, "trial: 10,000 characters")
    check(VoiceAllowance.canSpeak(licensed: true, inTrial: true, trialUsed: 9_999, freeUsedThisMonth: 0) && !VoiceAllowance.canSpeak(licensed: true, inTrial: true, trialUsed: 10_000, freeUsedThisMonth: 0), "voice: trial stops at 10,000")
    check(VoiceAllowance.canSpeak(licensed: true, inTrial: false, trialUsed: 5_000_000, freeUsedThisMonth: 0), "voice: paid is unlimited")
    check(VoiceAllowance.canSpeak(licensed: false, inTrial: false, trialUsed: 0, freeUsedThisMonth: 4_999) && !VoiceAllowance.canSpeak(licensed: false, inTrial: false, trialUsed: 0, freeUsedThisMonth: 5_000), "voice: free stops at 5,000 a month")
    check(OwnerLicense.keyID == "ab1626c12fe0202f" && !OwnerLicense.matches("not-the-owner-key"), "voice: owner fingerprint is the test licence only")
    check(OwnerLicense.email == "zainabansariii444@gmail.com", "voice: owner email is the test licence")
    check(OwnerLicense.matches(LicenseRecord(key: "not-the-owner-key", instanceID: "i", activatedAt: Date(), lastValidAt: Date(), email: "ZainabAnsariii444@gmail.com")),
          "voice: owner email is unlimited even if the key text differs")
    check(!OwnerLicense.matches(LicenseRecord(key: "not-the-owner-key", instanceID: "i", activatedAt: Date(), lastValidAt: Date(), email: "someone@example.com")),
          "voice: another email is not unlimited")
    check(VoiceAllowance.canSpeak(licensed: true, inTrial: true, trialUsed: 50_000, freeUsedThisMonth: 0, unlimited: true), "voice: owner licence stays unlimited on trial")
    check(FreeTier.monthlyVoiceLimit == 5_000, "voice: free limit is 5,000")
    var cal2 = Calendar(identifier: .gregorian); cal2.timeZone = TimeZone(identifier: "UTC")!
    let nov = cal2.date(from: DateComponents(timeZone: cal2.timeZone, year: 2026, month: 11, day: 30, hour: 23))!
    let dec = cal2.date(from: DateComponents(timeZone: cal2.timeZone, year: 2026, month: 12, day: 1, hour: 1))!
    var fl = FreeVoiceLedger()
    fl.record(300, now: nov, calendar: cal2); fl.record(200, now: nov, calendar: cal2)
    check(fl.usedThisMonth(now: nov, calendar: cal2) == 500 && fl.usedThisMonth(now: dec, calendar: cal2) == 0, "voice: free count resets next month")
    fl.record(40, now: dec, calendar: cal2)
    check(fl.usedThisMonth(now: dec, calendar: cal2) == 40 && FreeVoiceLedger.monthKey(dec, calendar: cal2) == "2026-12", "voice: new month starts fresh")
    fl.record(-10, now: dec, calendar: cal2); check(fl.usedThisMonth(now: dec, calendar: cal2) == 40, "voice: negative ignored")
    var l = TrialLedger()
    let id = TrialLedger.keyID(for: "KEY-123456789")
    check(id.count == 16 && id == TrialLedger.keyID(for: "KEY-123456789") && id != TrialLedger.keyID(for: "KEY-123456780"), "trial: key fingerprint")
    let e0 = l.touch(keyID: id, activatedAt: start)
    check(e0.firstSeen == start && e0.used == 0, "trial: first sight starts the clock")
    l.record(keyID: id, characters: 120, activatedAt: start.addingTimeInterval(500)); l.record(keyID: id, characters: -5, activatedAt: start)
    check(l.entries[id]?.used == 120 && l.entries[id]?.firstSeen == start, "trial: counts characters, keeps the first start")
    let rec = LicenseRecord(key: "KEY-123456789", instanceID: "lki_1", activatedAt: start, lastValidAt: start)
    check(rec.keyID == id, "trial: record fingerprint matches")
    let data = try? JSONEncoder().encode(l)
    check(data.flatMap { try? JSONDecoder().decode(TrialLedger.self, from: $0) } == l, "trial: ledger round-trips")
}

// MARK: Smarts
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let now = cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 22, hour: 10, minute: 0))!   // Sunday
    // Number words and seconds
    check(NaturalDate.normalizeRelative("call mom in one minute") == "call mom in 1 minute", "smarts: one minute")
    check(NaturalDate.normalizeRelative("stretch in an hour") == "stretch in 1 hour" && NaturalDate.normalizeRelative("stretch in half an hour") == "stretch in 30 minutes", "smarts: an hour / half an hour")
    check(NaturalDate.normalizeRelative("in a couple of minutes") == "in 2 minutes" && NaturalDate.normalizeRelative("in forty five minutes") == "in 45 minutes", "smarts: couple / forty five")
    check(NaturalDate.normalizeRelative("call one friend") == "call one friend", "smarts: leaves other sentences alone")
    let r1 = NaturalDate.extract(from: "call my mom in one minute", now: now, calendar: cal)
    check(r1.date == now.addingTimeInterval(60) && r1.rest == "call my mom", "smarts: reminder in one minute")
    check(NaturalDate.extract(from: "check the oven in 30 seconds", now: now, calendar: cal).date == now.addingTimeInterval(30), "smarts: seconds")
    check(NaturalDate.extract(from: "ring dad in a minute", now: now, calendar: cal).date == now.addingTimeInterval(60), "smarts: in a minute")
    if case .capture(let c)? = ProIntentRouter.route("Remind me to call my mom in one minute.", now: now, calendar: cal) {
        check(c.kind == .reminder && c.title == "Call my mom" && c.due == now.addingTimeInterval(60), "smarts: spoken reminder end to end")
    } else { check(false, "smarts: spoken reminder end to end") }
    for phrase in ["set a reminder to drink water in 10 minutes", "ping me to stand up in 20 minutes", "don't let me forget to call Sam in an hour"] {
        if case .capture(let c)? = ProIntentRouter.route(phrase, now: now, calendar: cal) { check(c.kind == .reminder && c.due != nil, "smarts: reminder phrasing \(phrase)") } else { check(false, "smarts: reminder phrasing \(phrase)") }
    }
    // Drafting
    for u in ["draft a reply saying I am free after 3 p.m.", "Can you draft me a message or a reply which says I am free after 3 p.m.?", "write a response saying thanks",
              "reply saying I'll be late", "compose an email that says the report is done", "text mom that I'm on my way", "send a message saying I'm outside", "help me reply to this"] {
        check(ProIntentRouter.route(u, now: now, calendar: cal) == .draftReply(u), "smarts: draft request \(u)")
    }
    check(ProIntentRouter.route("explain this message", now: now, calendar: cal) == nil && ProIntentRouter.route("what is an email", now: now, calendar: cal) == nil, "smarts: questions about messages are not drafts")
    check(ReplyRequest.instruction(from: "draft a reply saying I am free after 3 p.m.") == "I am free after 3 p.m", "smarts: instruction after saying")
    check(ReplyRequest.instruction(from: "Can you draft me a message or a reply which says I am free after 3 p.m.?") == "I am free after 3 p.m", "smarts: instruction after which says")
    check(ReplyRequest.instruction(from: "text mom that I'm on my way") == "I'm on my way", "smarts: instruction after that")
    check(ReplyRequest.instruction(from: "help me reply to this") == nil, "smarts: no instruction")
    check(ReplyRequest.literal("i am free after 3 p.m") == "I am free after 3 p.m.", "smarts: literal sentence")
    check(DraftGuard.preserves(instruction: "I am free after 3 p.m.", draft: "Hey! I'm free after 3 PM, does that work?") && !DraftGuard.preserves(instruction: "I am free after 3 p.m.", draft: "Oh, you are free after 3 a.m."), "smarts: guard keeps 3 p.m.")
    check(DraftGuard.preserves(instruction: "meet on friday at 10:30am", draft: "See you Friday at 10:30 AM") && !DraftGuard.preserves(instruction: "meet on friday", draft: "See you Monday"), "smarts: guard keeps days and minutes")
    check(DraftGuard.preserves(instruction: "I'll be late", draft: "Running late, sorry!"), "smarts: nothing to preserve")
    // Spoken confirmations and reminder scheduling
    let rem = QuickCapture(kind: .reminder, title: "Call my mom", due: now.addingTimeInterval(60))
    check(rem.spokenConfirmation(now: now, calendar: cal) == "Okay, I'll remind you to call your mom in 1 minute.", "smarts: spoken confirmation 1 minute")
    check(QuickCapture(kind: .reminder, title: "Stretch", due: now.addingTimeInterval(30)).spokenConfirmation(now: now, calendar: cal) == "Okay, I'll remind you to stretch in 30 seconds.", "smarts: confirmation seconds")
    check(QuickCapture(kind: .reminder, title: "Drink water", due: now.addingTimeInterval(600)).spokenConfirmation(now: now, calendar: cal).hasSuffix("in 10 minutes."), "smarts: confirmation minutes")
    check(QuickCapture(kind: .reminder, title: "Call Sam", due: nil).spokenConfirmation(now: now, calendar: cal) == "Okay, I added a reminder to call Sam.", "smarts: confirmation without a time")
    check(QuickCapture(kind: .note, title: "x").spokenConfirmation() == "Okay, I saved that note.", "smarts: note confirmation")
    var sr = ScheduledReminder(title: "Call my mom", due: now.addingTimeInterval(60))
    check(sr.spoken == "Reminder. Call your mom.", "smarts: reminder spoken form")
    let later = ScheduledReminder(title: "b", due: now.addingTimeInterval(300))
    check(ScheduledReminder.next([later, sr])?.title == "Call my mom", "smarts: next reminder is the earliest")
    sr.fired = true
    check(ScheduledReminder.next([later, sr])?.title == "b" && ScheduledReminder.next([sr]) == nil, "smarts: fired reminders are skipped")
    // Deep work variants
    for u in ["start deep work", "Start deep work mode", "start deepwork", "go into deep-work", "focus mode please", "heads down for a bit"] { check(VoiceMode.match(u) == .deepWork, "smarts: deep work \(u)") }
    // Model classifier (validated JSON)
    let cj = #"{"intent":"remind","task":"call my mom","when":"in 5 minutes","say":""}"#
    if case .capture(let c)? = IntentClassifier.parse(cj, utterance: "ring my mother in 5 minutes", now: now, calendar: cal) {
        check(c.kind == .reminder && c.title == "Call my mom" && c.due == now.addingTimeInterval(300), "smarts: classifier reminder")
    } else { check(false, "smarts: classifier reminder") }
    check(IntentClassifier.parse("Sure! ```json\n{\"intent\":\"deep_work\"}\n```", utterance: "x") == .mode(.deepWork), "smarts: classifier tolerates chatter and fences")
    check(IntentClassifier.parse(#"{"intent":"draft_reply","say":"I am free after 3 pm"}"#, utterance: "x") == .draftReply("draft a reply saying I am free after 3 pm"), "smarts: classifier reply")
    check(IntentClassifier.parse(#"{"intent":"chat"}"#, utterance: "x") == nil && IntentClassifier.parse(#"{"intent":"launch_missiles"}"#, utterance: "x") == nil && IntentClassifier.parse("not json", utterance: "x") == nil, "smarts: classifier rejects chat/unknown/garbage")
    check(IntentClassifier.parse(#"{"intent":"remind","task":"","when":"in 5 minutes"}"#, utterance: "x") == nil, "smarts: classifier needs a task")
    check(IntentClassifier.mightBeCommand("could you set something for later") && !IntentClassifier.mightBeCommand("what is the capital of France") && !IntentClassifier.mightBeCommand("how do I boil an egg"), "smarts: cheap pre-filter")
    check(IntentClassifier.mightBeCommand("I need to concentrate for an hour, no interruptions") && IntentClassifier.mightBeCommand("can you put me in focus mode") && IntentClassifier.mightBeCommand("tell me a joke"), "smarts: statements and commands are classified")
    check(IntentClassifier.mightBeCommand("ring my mother in 5 minutes") && IntentClassifier.mightBeCommand("call dad tomorrow at 9"), "smarts: a time in the request counts")
}

// MARK: Acting on text
do {
    func paste(_ u: String) -> PasteSource? { PasteParser.parse(u) }
    check(paste("paste that into the input") == .lastOutput && paste("paste this") == .lastOutput && paste("paste it where my cursor is") == .lastOutput, "paste: anaphors mean the last output")
    check(paste("type hello world") == .literal("hello world") && paste("Type: LGTM, shipping now") == .literal("LGTM, shipping now"), "paste: literal text")
    check(paste("type \"npm run build\" in the terminal") == .literal("npm run build"), "paste: quoted literal")
    check(paste("paste what I copied") == .clipboard && paste("paste the clipboard into the box") == .clipboard, "paste: clipboard")
    check(paste("can you paste that for me") == .lastOutput && paste("please type this in the box") == .lastOutput, "paste: polite forms")
    check(paste("write a commit message for what I copied") == nil && paste("write a function that adds two numbers") == nil, "paste: write is not paste")
    check(TransformParser.parse("make what I copied more polite and professional")?.replace == true && TransformParser.parse("write a commit message for what I copied")?.replace == false, "transform: what I copied")
    check(paste("write a message to my boss") == nil && paste("what is a paste") == nil && paste("put on some music") == nil, "paste: not triggered by other requests")
    check(paste("put this in the input") == .lastOutput && paste("insert the code into the editor") == .lastOutput, "paste: put/insert with a target")
    // Transform
    for u in ["make this more polite", "rewrite this to sound friendlier", "translate this to Hindi", "fix the grammar", "shorten this", "proofread this", "make it shorter"] {
        check(TransformParser.parse(u)?.replace == true, "transform: replace \(u)")
    }
    for u in ["write a commit message for this", "summarize this", "tldr", "write tests for this function"] { check(TransformParser.parse(u)?.replace == false, "transform: show only \(u)") }
    check(TransformParser.parse("make this work") == nil && TransformParser.parse("summarize this folder") == nil && TransformParser.parse("what is the capital of France") == nil, "transform: not triggered by other requests")
    check(ProIntentRouter.route("make this more polite") == .transform(TransformRequest(instruction: "make this more polite", replace: true)), "transform: routed")
    check(ProIntentRouter.route("type hello world") == .paste(.literal("hello world")) && ProIntentRouter.route("paste that") == .paste(.lastOutput), "paste: routed")
    // "that" follow-ups and timers
    check(LastOutputIntent.isCopyThat("copy that") && LastOutputIntent.isCopyThat("Can you copy the code?") && !LastOutputIntent.isCopyThat("copy the file to the desktop"), "last: copy that")
    check(LastOutputIntent.isRepeat("say that again") && LastOutputIntent.isRepeat("Repeat that.") && !LastOutputIntent.isRepeat("say hello"), "last: repeat")
    check(ProIntentRouter.route("copy that") == .copyLast && ProIntentRouter.route("what did you say") == .repeatLast, "last: routed")
    check(TimerParser.minutes("set a timer for 10 minutes") == 10 && TimerParser.minutes("start a 25 minute focus timer") == 25 && TimerParser.minutes("timer for half an hour") == 30, "timer: durations")
    check(TimerParser.minutes("set a timer for one hour") == 60 && TimerParser.minutes("start a pomodoro") == 25 && TimerParser.minutes("stop the timer") == 0, "timer: hour, pomodoro, stop")
    check(TimerParser.minutes("what is a timer") == nil && TimerParser.minutes("set an alarm") == nil, "timer: not triggered by other requests")
    check(ProIntentRouter.route("set a timer for 15 minutes") == .timer(minutes: 15) && !ProIntent.timer(minutes: 5).requiresPro && ProIntent.paste(.lastOutput).requiresPro, "timer: routed, free")
    // Output cleaning
    check(TransformOutput.clean("Here is the rewritten text:\nHello there.", original: "hi") == "Hello there.", "output: intro removed")
    check(TransformOutput.clean("```\nlet a = 1\n```", original: "a = 1") == "let a = 1" && TransformOutput.clean("```swift\nx\n```", original: "```swift\nx\n```") == "```swift\nx\n```", "output: fence unwrapped unless the original was code")
    check(TransformOutput.clean("\"Quoted answer.\"", original: "plain") == "Quoted answer.", "output: wrapping quotes removed")
    // Unchanged-output guard and hints
    check(TransformGuard.isUnchanged(original: "Shipping HeyKiki today!", result: "shipping heykiki today") && !TransformGuard.isUnchanged(original: "Shipping HeyKiki today!", result: "Big news: HeyKiki ships today 🚀"), "guard: unchanged text detected")
    check(TransformGuard.hints(for: "make this post a bit trendier").contains("hashtags") && TransformGuard.hints(for: "make this post a bit trendier").contains("social media post"), "guard: trendier gets engagement hints")
    check(TransformGuard.hints(for: "fix the grammar").contains("clearly different") && !TransformGuard.hints(for: "fix the grammar").contains("hashtags"), "guard: other requests get the difference reminder only")
    check(!TransformGuard.isUnchanged(original: "", result: ""), "guard: empty is not 'unchanged'")
    // Chat spoken form
    check(ChatPrompt.spoken("Use this regex.\n```\n^\\S+@\\S+$\n```") == "Use this regex. I put the code on screen.", "chat: code stays on screen")
    check(ChatPrompt.spoken("Use `[::-1]` to reverse it.") == "Use [::-1] to reverse it.", "chat: inline code read plainly")
    check(IntentClassifier.parse(#"{"intent":"paste","task":""}"#, utterance: "x") == .paste(.lastOutput) && IntentClassifier.parse(#"{"intent":"paste","task":"hello"}"#, utterance: "x") == .paste(.literal("hello")), "classifier: paste")
    check(IntentClassifier.parse(#"{"intent":"timer","when":"10 minutes"}"#, utterance: "x") == .timer(minutes: 10), "classifier: timer")
}

// MARK: Always allow
do {
    check(ApprovalPolicy.canAlwaysAllow(.capture) && ApprovalPolicy.canAlwaysAllow(.copyReply) && ApprovalPolicy.canAlwaysAllow(.replaceText), "approvals: copy, replace and capture may be always-allowed")
    check(!ApprovalPolicy.canAlwaysAllow(.writeFile) && !ApprovalPolicy.canAlwaysAllow(.sendContext), "approvals: files and cloud sending are never skipped")
    check([ApprovalRequest.Kind.capture, .copyReply, .replaceText, .writeFile, .sendContext].allSatisfy { !ApprovalPolicy.explanation($0).isEmpty }, "approvals: every kind is explained")
}

// MARK: Rules
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let now = cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 25, hour: 10, minute: 0))!   // Wednesday
    func rule(_ u: String) -> ParsedRule? { RuleParser.parse(u, now: now, calendar: cal) }
    func trig(_ u: String) -> RuleTrigger? { rule(u)?.trigger }
    func acts(_ u: String) -> [RuleAction] { rule(u)?.actions ?? [] }

    // Triggers
    check(trig("when my battery hits 30%, tell me to plug in") == .batteryBelow(30), "rules: battery 30%")
    check(trig("whenever my battery is low, remind me to plug in") == .batteryBelow(20), "rules: battery low")
    check(trig("when I plug in my charger, say charging") == .chargerConnected && trig("when I unplug my mac, tell me to take it with me") == .chargerDisconnected, "rules: charger")
    check(trig("when my AirPods connect, resume the music") == .bluetooth(connected: true, nameContains: "airpods"), "rules: airpods connect")
    check(trig("when my airpods disconnect, pause the music") == .bluetooth(connected: false, nameContains: "airpods"), "rules: airpods disconnect")
    check(trig("when any bluetooth device connects, say a device connected") == .bluetooth(connected: true, nameContains: nil), "rules: any bluetooth")
    check(trig("when a dmg finishes downloading, tell me to open it") == .download(ext: "dmg", nameContains: nil), "rules: dmg download")
    check(trig("whenever a .pdf download finishes, say done") == .download(ext: "pdf", nameContains: nil), "rules: .pdf download")
    check(trig("when a download finishes, show done in the notch") == .download(ext: nil, nameContains: nil), "rules: any download")
    check(trig("10 minutes before every meeting, tell me to get ready") == .calendar(minutesBefore: 10), "rules: 10 min before meetings")
    check(trig("when a meeting starts, pause the music") == .calendar(minutesBefore: 0), "rules: meeting starts")
    check(trig("when my focus timer ends, tell me to take a break") == .timerFinished, "rules: timer ends")
    check(trig("when I open Xcode, start a 50 minute timer") == .appOpened("Xcode"), "rules: app opened")
    check(trig("when I open my mac, give me my morning brief") == .wake, "rules: wake")
    // Times
    check(trig("every weekday at 6pm remind me to stretch") == .time(RuleSchedule(days: RuleSchedule.weekdays, hour: 18, minute: 0)), "rules: weekdays 6pm")
    check(trig("every day at 9:30 am tell me to check my email") == .time(RuleSchedule(days: [], hour: 9, minute: 30)), "rules: every day 9:30")
    check(trig("every hour, remind me to drink water") == .time(RuleSchedule(everyMinutes: 60)), "rules: every hour")
    check(trig("every 45 minutes tell me to stand up") == .time(RuleSchedule(everyMinutes: 45)), "rules: every 45 minutes")
    check(trig("every friday at 4pm, tell me to write the weekly update") == .time(RuleSchedule(days: [6], hour: 16, minute: 0)), "rules: every friday")
    check(trig("tell me to stretch every evening") == .time(RuleSchedule(days: [], hour: 18, minute: 0)), "rules: every evening")
    check(trig("at 7am on weekdays give me my morning brief") == .time(RuleSchedule(days: RuleSchedule.weekdays, hour: 7, minute: 0)), "rules: 7am weekdays")
    // Actions and order of clauses
    check(acts("when my battery hits 30%, tell me to plug in") == [.notify("Plug in"), .speak("Plug in")], "rules: tell me")
    check(acts("when my airpods connect, play music and set the volume to 40") == [.media(.play), .volume(40)], "rules: play + volume")
    check(acts("pause the music whenever a meeting starts") == [.media(.pause)] && trig("pause the music whenever a meeting starts") == .calendar(minutesBefore: 0), "rules: action first")
    check(acts("when I open Xcode, start a 50 minute timer") == [.startTimer(50)], "rules: timer action")
    check(acts("every morning open github.com") == [.openURL("https://github.com")], "rules: open url")
    check(acts("when a dmg finishes downloading, open the downloads app") == [.openApp("Downloads")], "rules: open app")
    check(acts("every weekday at 9 run my morning setup shortcut") == [.runShortcut("morning setup")], "rules: shortcut")
    check(acts("when my battery drops to 15% tell me my battery is low") == [.notify("Your battery is low"), .speak("Your battery is low")] || acts("when my battery drops to 15% tell me my battery is low").count == 2, "rules: two-part message")
    check(acts("when I plug in my charger, mute my mac") == [.volume(nil)], "rules: mute")
    // Not rules
    check(rule("what should I do when my battery is low") == nil && rule("remind me to call mom tomorrow at 9") == nil && rule("pause the music") == nil && rule("when is my next meeting") == nil, "rules: ordinary requests are not rules")
    check(RuleParser.parse("when my battery hits 30%", now: now, calendar: cal) == nil && RuleParser.parse("when it rains", now: now, calendar: cal) == nil, "rules: needs a trigger and an action")
    // Routing
    if case .createRule(let p, _)? = ProIntentRouter.route("whenever my battery hits 25% tell me to plug in", now: now, calendar: cal) { check(p.trigger == .batteryBelow(25), "rules: routed create") } else { check(false, "rules: routed create") }
    check(ProIntentRouter.route("what rules do I have", now: now, calendar: cal) == .listRules && ProIntentRouter.route("delete the battery rule", now: now, calendar: cal) == .deleteRule("battery"), "rules: list and delete")
    check(ProIntentRouter.route("turn off the airpods rule", now: now, calendar: cal) == .toggleRule("airpods", enabled: false) && ProIntentRouter.route("turn on the airpods rule", now: now, calendar: cal) == .toggleRule("airpods", enabled: true), "rules: toggle")
    check(ProIntentRouter.route("what should I do when my battery is low", now: now, calendar: cal) == nil, "rules: a question is not a rule")
    if case .ruleRequest? = ProIntentRouter.route("from now on whenever the wind blows I want a hug", now: now, calendar: cal) { check(true, "rules: unreadable rule goes to the model") } else { check(false, "rules: unreadable rule goes to the model") }
    // Control commands
    check(ProIntentRouter.route("pause the music", now: now, calendar: cal) == .control([.media(.pause)]) && ProIntentRouter.route("skip this song", now: now, calendar: cal) == .control([.media(.next)]), "control: music")
    check(ProIntentRouter.route("set the volume to 30", now: now, calendar: cal) == .control([.volume(30)]) && ProIntentRouter.route("mute", now: now, calendar: cal) == .control([.volume(nil)]), "control: volume")
    check(ProIntentRouter.route("open Xcode", now: now, calendar: cal) == .control([.openApp("Xcode")]) && ProIntentRouter.route("open github.com", now: now, calendar: cal) == .control([.openURL("https://github.com")]), "control: open app and link")
    check(ProIntentRouter.route("run my morning setup shortcut", now: now, calendar: cal) == .control([.runShortcut("morning setup")]), "control: shortcut")
    check(ProIntentRouter.route("can you pause the music please", now: now, calendar: cal) == .control([.media(.pause)]), "control: polite")
    check(ProIntentRouter.route("tell me a joke", now: now, calendar: cal) == nil && ProIntentRouter.route("what is a shortcut", now: now, calendar: cal) == nil, "control: not triggered by chat")
    check(ProIntent.control([.media(.pause)]).requiresPro == false && ProIntent.control([.openApp("Xcode")]).requiresPro == false, "control: music and open app are Basic")
    // Matching
    let ev: (Int, Int?, Bool, Bool?) -> RuleEvent = { RuleEvent.battery(percent: $0, previousPercent: $1, onAC: $2, previousOnAC: $3) }
    check(RuleMatcher.matches(.batteryBelow(30), ev(29, 31, false, false)) && !RuleMatcher.matches(.batteryBelow(30), ev(28, 29, false, false)) && !RuleMatcher.matches(.batteryBelow(30), ev(29, 31, true, true)), "match: battery fires once on the way down, never while charging")
    check(RuleMatcher.matches(.chargerConnected, ev(50, 50, true, false)) && !RuleMatcher.matches(.chargerConnected, ev(51, 50, true, true)) && RuleMatcher.matches(.chargerDisconnected, ev(50, 50, false, true)), "match: charger")
    check(RuleMatcher.matches(.bluetooth(connected: true, nameContains: "airpods"), .bluetooth(name: "Misbah's AirPods Pro", connected: true)) && !RuleMatcher.matches(.bluetooth(connected: true, nameContains: "airpods"), .bluetooth(name: "Magic Mouse", connected: true)) && RuleMatcher.matches(.bluetooth(connected: false, nameContains: nil), .bluetooth(name: "X", connected: false)), "match: bluetooth")
    check(RuleMatcher.matches(.download(ext: "dmg", nameContains: nil), .download(filename: "HeyKiki.DMG")) && !RuleMatcher.matches(.download(ext: "dmg", nameContains: nil), .download(filename: "a.pdf")) && RuleMatcher.matches(.download(ext: nil, nameContains: "invoice"), .download(filename: "Invoice-0042.pdf")), "match: downloads")
    check(RuleMatcher.matches(.appOpened("Xcode"), .appOpened(name: "Xcode", bundleID: "com.apple.dt.Xcode")) && !RuleMatcher.matches(.appOpened("Xcode"), .appOpened(name: "Safari", bundleID: nil)), "match: app")
    check(RuleMatcher.matches(.calendar(minutesBefore: 10), .meetingSoon(title: "x", minutesBefore: 10)) && !RuleMatcher.matches(.calendar(minutesBefore: 10), .meetingSoon(title: "x", minutesBefore: 5)), "match: meeting")
    // Schedules
    let weekdays6 = RuleSchedule(days: RuleSchedule.weekdays, hour: 18, minute: 0)
    check(weekdays6.nextFire(after: now, calendar: cal) == cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 25, hour: 18)), "schedule: later today")
    let fri = cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 27, hour: 19))!
    check(weekdays6.nextFire(after: fri, calendar: cal) == cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 30, hour: 18)), "schedule: skips the weekend")
    check(RuleSchedule(everyMinutes: 45).nextFire(after: now, calendar: cal) == now.addingTimeInterval(45 * 60) && RuleSchedule(everyMinutes: 1).nextFire(after: now, calendar: cal) == now.addingTimeInterval(5 * 60), "schedule: intervals (min 5)")
    // Limiter and validation
    check(RuleLimiter.allow(lastFired: nil, recentFires: [], now: now) && !RuleLimiter.allow(lastFired: now.addingTimeInterval(-5), recentFires: [], now: now) && RuleLimiter.allow(lastFired: now.addingTimeInterval(-30), recentFires: [], now: now), "limiter: minimum gap")
    check(!RuleLimiter.allow(lastFired: nil, recentFires: Array(repeating: now.addingTimeInterval(-60), count: 30), now: now), "limiter: hourly cap")
    check(RuleValidator.problem(KikiRule(trigger: .batteryBelow(30), actions: [.notify("hi")])) == nil && RuleValidator.problem(KikiRule(trigger: .batteryBelow(1), actions: [.notify("hi")])) != nil && RuleValidator.problem(KikiRule(trigger: .timerFinished, actions: [])) != nil, "validator: basics")
    check(RuleValidator.problem(KikiRule(trigger: .timerFinished, actions: [.openURL("http://evil.example")])) != nil && RuleValidator.problem(KikiRule(trigger: .timerFinished, actions: [.openURL("https://github.com")])) == nil, "validator: only https links")
    check(RuleValidator.problem(KikiRule(trigger: .time(RuleSchedule(everyMinutes: 2)), actions: [.notify("x")])) != nil, "validator: not more often than 5 minutes")
    // Description and storage
    let r1 = KikiRule(trigger: .batteryBelow(30), actions: [.notify("Plug in"), .speak("Plug in"), .media(.pause)])
    check(r1.description == "When your battery drops to 30%, show “Plug in” in the notch, say “Plug in” and pause the music.", "describe: battery rule")
    check(KikiRule(trigger: .time(RuleSchedule(days: RuleSchedule.weekdays, hour: 18, minute: 0)), actions: [.notify("Stretch")]).description == "When it's 6:00 PM every weekday, show “Stretch” in the notch.", "describe: time rule")
    check(KikiRule(trigger: .bluetooth(connected: true, nameContains: "airpods"), actions: [.media(.play)]).description == "When your airpods connects, play music.", "describe: bluetooth rule")
    let enc = try? JSONEncoder().encode([r1]); check(enc.flatMap { try? JSONDecoder().decode([KikiRule].self, from: $0) } == [r1], "rules: store round-trips")
    check(!RuleAction.notify("x").requiresPro && !RuleAction.media(.play).requiresPro && !RuleAction.openApp("Xcode").requiresPro && RuleAction.runShortcut("x").leavesHeyKiki, "rules: free vs Pro actions")
}

// MARK: App names
do {
    let apps = ["Xcode", "Safari", "Visual Studio Code", "Google Chrome", "Brave Browser", "Spotify", "System Settings", "Notes", "WhatsApp", "Slack"]
    check(AppNameMatcher.best("xcode", in: apps) == "Xcode" && AppNameMatcher.best("Visual Studio Code", in: apps) == "Visual Studio Code", "apps: exact")
    check(AppNameMatcher.best("brave", in: apps) == "Brave Browser" && AppNameMatcher.best("chrome", in: apps) == "Google Chrome" && AppNameMatcher.best("settings", in: apps) == "System Settings", "apps: partial names")
    check(AppNameMatcher.best("x code", in: apps) == "Xcode" && AppNameMatcher.best("spotfy", in: apps) == "Spotify", "apps: small mishearings")
    check(AppNameMatcher.best("photoshop", in: apps) == nil && AppNameMatcher.best("a", in: apps) == nil, "apps: no match")
}

// MARK: Rule classifier
do {
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"battery_below","value":"30"},"actions":[{"type":"notify","value":"plug in"}]}"#) == ParsedRule(trigger: .batteryBelow(30), actions: [.notify("Plug in"), .speak("Plug in")]), "classifier-rule: battery")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"time","days":"weekdays","time":"18:00","every_minutes":0},"actions":[{"type":"notify","value":"Stretch"}]}"#)?.trigger == .time(RuleSchedule(days: RuleSchedule.weekdays, hour: 18, minute: 0)), "classifier-rule: weekdays 18:00")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"bluetooth_connect","value":"AirPods"},"actions":[{"type":"media","value":"play"},{"type":"volume","value":"40"}]}"#) == ParsedRule(trigger: .bluetooth(connected: true, nameContains: "airpods"), actions: [.media(.play), .volume(40)]), "classifier-rule: airpods")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"time","every_minutes":45},"actions":[{"type":"open_url","value":"github.com"}]}"#)?.actions == [.openURL("https://github.com")], "classifier-rule: link normalised")
    check(RuleClassifier.parse(#"{"is_rule":false}"#) == nil && RuleClassifier.parse("nope") == nil, "classifier-rule: not a rule / garbage")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"battery_below","value":"1"},"actions":[{"type":"notify","value":"x"}]}"#) == nil, "classifier-rule: invalid values rejected")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"wake"},"actions":[{"type":"rm_rf","value":"/"}]}"#) == nil, "classifier-rule: unknown actions are dropped, empty rules rejected")
    check(RuleClassifier.parse(#"{"is_rule":true,"trigger":{"type":"wake"},"actions":[{"type":"open_url","value":"http://evil.example"}]}"#) == nil, "classifier-rule: non-https links rejected")
}

// MARK: Examples
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let now = cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 11, day: 25, hour: 10))!
    check(KikiExamples.groups.count >= 6 && KikiExamples.groups.allSatisfy { !$0.items.isEmpty && !$0.blurb.isEmpty }, "examples: groups")
    var routedWell = true
    for g in KikiExamples.groups {
        for e in g.items {
            let r = ProIntentRouter.route(e.text, now: now, calendar: cal)
            switch e.kind {
            case .rule: if case .createRule? = r {} else { routedWell = false; print("example not a rule:", e.text) }
            case .control: if case .control? = r {} else if case .timer? = r {} else { routedWell = false; print("example not control:", e.text) }
            case .pro: if r == nil { routedWell = false; print("example not routed:", e.text) }
            case .needsSelection: if case .transform? = r {} else { routedWell = false; print("example not a transform:", e.text) }
            case .chat: if r != nil || IntentRouter.route(e.text) != nil { routedWell = false; print("example should be chat:", e.text) }
            }
        }
    }
    check(routedWell, "examples: every example does what it says")
    check(KikiExamples.listening.count >= 6 && KikiExamples.groups.flatMap(\.items).filter(\.tryable).count > 15, "examples: rotating lines and tryable examples")
}

// MARK: Pro
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    func d(_ y: Int, _ mo: Int, _ da: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(timeZone: cal.timeZone, year: y, month: mo, day: da, hour: h, minute: mi))!
    }
    let now = d(2026, 11, 18, 10, 0)   // a Wednesday

    // Entitlement: only a licence unlocks Pro (the 7-day free trial is Dodo's, at checkout)
    check(ProEntitlement.status(licenseActive: false) == .locked && ProEntitlement.status(licenseActive: true) == .active, "pro: licence decides")
    check(ProEntitlement.status(licenseActive: true, plan: .basic) == .basic && ProEntitlement.status(licenseActive: true, plan: .pro) == .active, "pro: basic vs pro")
    check(!ProStatus.locked.isUnlocked && ProStatus.active.isUnlocked && ProStatus.basic.hasPlan && !ProStatus.basic.isUnlocked, "pro: unlocked states")
    check(ProStatus.locked.label == "No plan" && ProStatus.basic.label == "Basic" && ProStatus.active.label == "Pro active", "pro: labels")
    check(ProFeature.allCases.count == 9 && ProFeature.allCases.allSatisfy { !$0.title.isEmpty && !$0.summary.isEmpty }, "pro: 9 described features")

    // Voice text
    check(VoiceRequest.speakable("**Done.** See https://example.com/a?b=1 now") == "Done. See a link now", "voice: strips markdown and urls")
    check(VoiceRequest.speakable(String(repeating: "Hello there. ", count: 100)).count <= VoiceRequest.maxCharacters, "voice: capped")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("hk-config-\(UUID().uuidString).json")
    try? Data(#"{"voiceURL":"http://localhost:3000/api/speak"}"#.utf8).write(to: tmp)
    check(NudgeConfig.load(environment: [:], fileURL: tmp).voiceEndpoint.absoluteString == "http://localhost:3000/api/speak", "config: voiceURL from config.json")
    try? Data(#"{"voiceURL":"http://evil.example/api/speak"}"#.utf8).write(to: tmp)
    check(NudgeConfig.load(environment: [:], fileURL: tmp).voiceEndpoint == VoiceRequest.defaultEndpoint, "config: unsafe voiceURL ignored")
    try? FileManager.default.removeItem(at: tmp)
    check(VoiceRequest.serverBase(from: URL(string: "http://localhost:3000/api/speak")!).absoluteString == "http://localhost:3000" && VoiceRequest.serverBase(from: VoiceRequest.defaultEndpoint).absoluteString == "https://www.heykiki.lol", "voice: server base")
    check(VoiceRequest.endpoint(forEnv: "development") == VoiceRequest.developmentEndpoint && VoiceRequest.endpoint(forEnv: "production") == VoiceRequest.defaultEndpoint && VoiceRequest.endpoint(forEnv: "nope") == nil, "voice: env names")
    check(NudgeConfig.load(environment: ["HEYKIKI_ENV": "development"], fileURL: tmp).voiceEndpoint == VoiceRequest.developmentEndpoint, "config: development uses localhost")
    try? Data(#"{"env":"production","voiceURL":"http://localhost:3000/api/speak"}"#.utf8).write(to: tmp)
    check(NudgeConfig.load(environment: [:], fileURL: tmp).voiceEndpoint == VoiceRequest.defaultEndpoint, "config: env production beats a leftover localhost voiceURL")
    check(NudgeConfig.load(environment: ["HEYKIKI_ENV": "development"], fileURL: tmp).voiceEndpoint == VoiceRequest.developmentEndpoint, "config: HEYKIKI_ENV beats config.json")
    check(NudgeConfig.load(environment: ["HEYKIKI_ENV": "production", "HEYKIKI_VOICE_URL": "http://localhost:3000/api/speak"], fileURL: tmp).voiceEndpoint.absoluteString == "http://localhost:3000/api/speak", "config: HEYKIKI_VOICE_URL beats HEYKIKI_ENV")
    check(VoiceRequest.isAllowedEndpoint(URL(string: "https://heykiki.lol/api/speak")!) && VoiceRequest.isAllowedEndpoint(URL(string: "http://localhost:3000/api/speak")!)
          && !VoiceRequest.isAllowedEndpoint(URL(string: "http://evil.example/api/speak")!), "voice: endpoint rules")

    // Focus log & streaks
    var log = FocusLog()
    log.record(FocusEntry(end: d(2026, 11, 16, 9), minutes: 25))
    log.record(FocusEntry(end: d(2026, 11, 17, 9), minutes: 50))
    check(log.streak(now: now, calendar: cal) == 2, "streak: alive through yesterday")
    log.record(FocusEntry(end: d(2026, 11, 18, 9, 30), minutes: 25))
    check(log.streak(now: now, calendar: cal) == 3 && log.minutes(on: now, calendar: cal) == 25, "streak: 3 with today")
    log.record(FocusEntry(end: d(2026, 11, 13, 9), minutes: 2))
    check(log.bestStreak(calendar: cal) == 3, "streak: short sessions do not count")
    check(FocusLog().streak(now: now, calendar: cal) == 0, "streak: empty is zero")
    check(FocusLog(entries: [FocusEntry(end: d(2026, 11, 15, 9), minutes: 30)]).streak(now: now, calendar: cal) == 0, "streak: broken after a missed day")
    check(log.coaching(now: now, calendar: cal).contains("3-day streak"), "coaching mentions streak")

    // Brief & recap
    let m1 = MeetingCandidate(id: "a", title: "Design sync", start: d(2026, 11, 18, 11, 55), end: d(2026, 11, 18, 12, 25), link: URL(string: "https://meet.google.com/x-y-z"))
    let morning = BriefComposer.morning(BriefInput(now: d(2026, 11, 18, 8), name: "Misbah", meetings: [m1], streak: 2, openPromises: ["send Sam the report"]), calendar: cal)
    check(morning.spoken.hasPrefix("Good morning, Misbah.") && morning.spoken.contains("Design sync") && morning.spoken.contains("focus block"), "brief: morning mentions first meeting and focus block")
    check(morning.spoken.contains("promised") && morning.spoken.contains("2-day"), "brief: promises and streak")
    let clear = BriefComposer.morning(BriefInput(now: d(2026, 11, 18, 8)), calendar: cal)
    check(clear.spoken.contains("No meetings today") && clear.spoken.contains("No reminders"), "brief: empty calendar and reminders")
    let weathered = BriefComposer.morning(BriefInput(now: d(2026, 11, 18, 8), weather: "It's currently 22°C and clear in Mumbai."), calendar: cal)
    check(weathered.spoken.contains("22°C") && weathered.spoken.contains("No meetings today"), "brief: weather and no meetings")
    let blind = BriefComposer.morning(BriefInput(now: d(2026, 11, 18, 8), calendarKnown: false), calendar: cal)
    check(!blind.spoken.contains("clear") && blind.spoken.contains("can't see your calendar"), "brief: never claims a clear calendar when Calendar is off")
    check(KikiPersona.intro(name: "Sam").count < 200 && KikiPersona.intro(name: nil).hasPrefix("Hi there!"), "persona: intro is short")
    let rec = BriefComposer.recap(BriefInput(now: d(2026, 11, 18, 18, 30), meetings: [m1], focusMinutesToday: 75, focusSessionsToday: 2, streak: 3), calendar: cal)
    check(rec.spoken.contains("75 minutes") && rec.spoken.contains("1 meeting") && rec.spoken.hasSuffix("Time to wind down."), "recap content")
    var mem = KikiMemory()
    check(BriefComposer.autoKind(now: d(2026, 11, 18, 8), memory: mem, calendar: cal) == .morning, "auto: morning")
    mem.lastMorningBrief = KikiMemory.dayKey(d(2026, 11, 18, 8), calendar: cal)
    check(BriefComposer.autoKind(now: d(2026, 11, 18, 9), memory: mem, calendar: cal) == nil, "auto: once per day")
    check(BriefComposer.autoKind(now: d(2026, 11, 18, 19), memory: mem, calendar: cal) == .recap, "auto: recap in the evening")
    check(BriefComposer.autoKind(now: d(2026, 11, 18, 14), memory: KikiMemory(), calendar: cal) == nil, "auto: nothing mid-afternoon")

    // Modes & spoken alerts
    check(VoiceMode.match("start deep work") == .deepWork && VoiceMode.match("let's wind down") == .windDown && VoiceMode.match("back to normal") == .normal, "mode: phrases")
    check(VoiceMode.match("play some music") == nil && VoiceMode.deepWork.focusMinutes == 50, "mode: unrelated text ignored")
    check(SpokenAlert.shouldSpeak(.battery, mode: .normal, enabled: true) && !SpokenAlert.shouldSpeak(.battery, mode: .deepWork, enabled: true), "alerts: deep work mutes battery")
    check(SpokenAlert.shouldSpeak(.meeting, mode: .deepWork, enabled: true) && !SpokenAlert.shouldSpeak(.meeting, mode: .windDown, enabled: true), "alerts: meetings pass deep work, wind down is silent")
    check(!SpokenAlert.shouldSpeak(.meeting, mode: .normal, enabled: false) && !SpokenAlert.shouldSpeak(.other, mode: .normal, enabled: true), "alerts: toggle and other")
    let lead = IslandNotice(id: "calendar.1", symbol: "video.fill", title: "Design sync", countdownTo: now.addingTimeInterval(300))
    check(SpokenAlert.phrase(for: lead, now: now) == "Heads up. Design sync starts in 5 minutes.", "alerts: meeting phrase")
    check(SpokenAlert.phrase(for: IslandNotice(id: "battery", symbol: "b", title: "Low battery", accessory: "20%")) == "Your battery is at 20%. Plug in soon.", "alerts: low battery phrase")
    check(SpokenAlert.phrase(for: IslandNotice(id: "battery", symbol: "b", title: "Charging", accessory: "76%")) == nil, "alerts: charging is not spoken")
    check(SpokenAlert.phrase(for: IslandNotice(id: "clipboard", symbol: "doc", title: "hello")) == nil, "alerts: clips are never spoken")
    check(SpokenAlert.category(of: IslandNotice(symbol: "x", title: "Focus session complete")) == .timer, "alerts: timer category")
    let brief = MeetingBrief.compose(m1, now: d(2026, 11, 18, 11, 50), openPromises: ["send Sam the report"])
    check(brief.contains("starts in 5 minutes") && brief.contains("30 minutes long") && brief.contains("on Meet") && brief.contains("promised"), "meeting brief")

    // Natural dates & capture
    let tm = NaturalDate.extract(from: "call Sam tomorrow at 9", now: now, calendar: cal)
    check(tm.date == d(2026, 11, 19, 9) && tm.rest == "call Sam", "date: tomorrow at 9")
    check(NaturalDate.extract(from: "buy milk at 5pm", now: now, calendar: cal).date == d(2026, 11, 18, 17), "date: at 5pm today")
    check(NaturalDate.extract(from: "stretch in 30 minutes", now: now, calendar: cal).date == now.addingTimeInterval(1800), "date: in 30 minutes")
    check(NaturalDate.extract(from: "email Lee on friday", now: now, calendar: cal).date == d(2026, 11, 20, 9), "date: weekday")
    check(NaturalDate.extract(from: "water the plants", now: now, calendar: cal).date == nil, "date: none")
    check(NaturalDate.extract(from: "gym at 9am", now: now, calendar: cal).date == d(2026, 11, 19, 9), "date: passed time rolls to tomorrow")
    let c1 = QuickCapture.parse("remind me to call Sam tomorrow at 9", now: now, calendar: cal)
    check(c1 == QuickCapture(kind: .reminder, title: "Call Sam", due: d(2026, 11, 19, 9)), "capture: reminder")
    check(QuickCapture.parse("take a note that the venue code is 4412", now: now, calendar: cal)?.kind == .note, "capture: note")
    let pr = QuickCapture.parse("I promised Priya the deck by friday", now: now, calendar: cal)
    check(pr?.kind == .promise && pr?.title == "Priya the deck" && pr?.due == d(2026, 11, 20, 9), "capture: promise (no dangling 'by')")
    check(QuickCapture.parse("what time is it", now: now, calendar: cal) == nil, "capture: unrelated")
    check(PromiseBook.open([Promise(text: "a", done: true), Promise(text: "b")]).count == 1, "promises: open only")
    check(PromiseBook.nextDue([Promise(text: "x", due: now.addingTimeInterval(-60)), Promise(text: "y", due: now.addingTimeInterval(600))], after: now)?.text == "y", "promises: next due")

    // Clipboard memory
    var clips = ClipMemory()
    check(clips.add("https://github.com/heykiki/app/pull/12", at: d(2026, 11, 18, 8)), "clips: add link")
    check(clips.add("Ship the notch polish tonight", at: d(2026, 11, 18, 9)), "clips: add text")
    check(!clips.add("sk_live_abcdefghijklmnop1234", at: d(2026, 11, 18, 9, 5)), "clips: secrets refused")
    check(!clips.add("Ship the notch polish tonight", at: d(2026, 11, 18, 9, 6)), "clips: duplicate ignored")
    check(clips.recall("what link did I copy earlier", now: now, calendar: cal).first?.isLink == true, "clips: link recall")
    check(clips.recall("what was that thing about the notch", now: now, calendar: cal).first?.text.contains("notch") == true, "clips: keyword recall")
    check(clips.recall("what did I copy yesterday", now: now, calendar: cal).isEmpty, "clips: yesterday window empty")
    check(clips.answer(for: "what did I copy", now: now, calendar: cal).body.contains("•"), "clips: answer lists")
    check(clips.today(now: now, calendar: cal) == 2, "clips: today count")
    var many = ClipMemory()
    for i in 0..<60 { many.add("clip number \(i)", at: now.addingTimeInterval(TimeInterval(i))) }
    check(many.entries.count == ClipMemory.capacity, "clips: capped")
    many.prune(now: now.addingTimeInterval(5 * 86400))
    check(many.entries.isEmpty, "clips: expire after 3 days")
    many.forget(); check(many.entries.isEmpty, "clips: forget")

    // Intent router
    check(ProIntentRouter.route("what did I copy earlier", now: now, calendar: cal) == .recallClipboard("what did I copy earlier"), "intent: recall")
    check(ProIntentRouter.route("what link did I copy earlier", now: now, calendar: cal) == .recallClipboard("what link did I copy earlier"), "intent: recall (link)")
    check(ProIntentRouter.route("find that thing I copied this morning", now: now, calendar: cal) != nil, "intent: recall (morning)")
    check(ProIntentRouter.route("diagnose the error I copied", now: now, calendar: cal) == nil, "intent: diagnose clipboard stays free")
    check(ProIntentRouter.route("explain what I copied", now: now, calendar: cal) == nil, "intent: explain clipboard stays with free path")
    check(ProIntentRouter.route("start deep work", now: now, calendar: cal) == .mode(.deepWork), "intent: mode")
    check(ProIntentRouter.route("give me my morning brief", now: now, calendar: cal) == .brief(.morning), "intent: brief")
    check(ProIntentRouter.route("recap my day", now: now, calendar: cal) == .brief(.recap), "intent: recap")
    check(ProIntentRouter.route("draft a reply to this", now: now, calendar: cal) == .draftReply("draft a reply to this"), "intent: reply")
    check(ProIntentRouter.route("what's my streak", now: now, calendar: cal) == .streak, "intent: streak")
    check(ProIntentRouter.route("summarize this folder", now: now, calendar: cal) == nil, "intent: free actions untouched")
    if case .capture(let c)? = ProIntentRouter.route("remind me to stretch in 30 minutes", now: now, calendar: cal) { check(c.kind == .reminder, "intent: capture") } else { check(false, "intent: capture") }
}

do {
    check(WakeWord.match("Hey Kiki") == "", "wake: plain")
    check(WakeWord.match("hey kiki set a timer for five minutes") == "set a timer for five minutes", "wake: tail")
    check(WakeWord.match("Hey, Kiki!") == "", "wake: punctuation")
    check(WakeWord.match("okay kiki what time is it") == "what time is it", "wake: ok")
    check(WakeWord.match("hey keke pause the music") == "pause the music", "wake: misheard")
    check(WakeWord.match("heykiki") == "", "wake: one word")
    check(WakeWord.match("hey Kiki hey Kiki play music") == "play music", "wake: last wins")
    check(WakeWord.match("hey there how are you") == nil, "wake: not triggered")
    check(WakeWord.match("kiki is a ghost") == nil, "wake: needs greeting")
    check(WakeWord.match("") == nil, "wake: empty")
}

do {
    func c(_ s: String) -> [RuleAction]? { RuleCommands.control(s) }
    check(c("open Spotify and play Blinding Lights") == [.openApp("Spotify"), .playMusic("Blinding Lights", app: "Spotify")], "app: open spotify and play song")
    check(c("play Starboy on Spotify") == [.playMusic("Starboy", app: "Spotify")], "app: play on spotify")
    check(c("play Daft Punk") == [.playMusic("Daft Punk", app: nil)], "app: play artist")
    check(c("open spotify and play some music") == [.openApp("Spotify"), .media(.play)], "app: generic music stays media")
    check(c("play music") == [.media(.play)], "app: play music is media")
    check(c("open Grok and type hello there and send it") == [.openApp("Grok"), .typeText("hello there"), .pressKey("return")], "app: type and send")
    check(c("open Grok and type hello") == [.openApp("Grok"), .typeText("hello")], "app: type only")
    check(c("open ChatGPT and ask what is the weather") == [.openApp("ChatGPT"), .typeText("what is the weather"), .pressKey("return")], "app: ask sends")
    check(c("ask Grok who won the match") == [.openApp("Grok"), .typeText("who won the match"), .pressKey("return")], "app: ask grok")
    check(c("send") == [.pressKey("return")], "app: send alone")
    check(c("press enter") == [.pressKey("return")], "app: press enter")
    check(c("search cats in Brave") == [.webSearch("cats", site: nil, browser: "Brave Browser")], "app: search in brave")
    check(c("open Photos") == [.openApp("Photos")], "app: photos")
    check(c("open App Store") == [.openApp("App Store")], "app: app store")
    check(c("open settings") == [.openApp("System Settings")], "app: settings")
    check(AppCommandParser.needsApproval([.openApp("Grok"), .typeText("hi"), .pressKey("return")]), "app: send needs approval")
    check(!AppCommandParser.needsApproval([.openApp("Grok"), .typeText("hi")]), "app: type alone no approval")
    check(RuleValidator.problem(KikiRule(trigger: .wake, actions: [.typeText("x")], source: "")) != nil, "app: rules can't type")
    check(RuleValidator.problem(KikiRule(trigger: .wake, actions: [.playMusic("Daft Punk", app: nil)], source: "")) == nil, "app: rules may play music")
}

do {
    func c(_ s: String) -> [RuleAction]? { RuleCommands.control(s) }
    func s(_ q: String, _ site: String? = nil, _ b: String? = nil) -> [RuleAction] { [.webSearch(q, site: site, browser: b)] }
    check(c("open a new tab and search for cat videos") == s("cat videos"), "tab: open a new tab and search")
    check(c("Open new tab and search the weather in Pune.") == s("the weather in Pune"), "tab: no article")
    check(c("can you open a new tab and search for Swift concurrency") == s("Swift concurrency"), "tab: polite")
    check(c("hey Kiki, please open another tab, then google best laptops") == s("best laptops"), "tab: google")
    check(c("new tab and look up rust and go") == s("rust and go"), "tab: query keeps 'and'")
    check(c("open a new tap and search for cats") == s("cats"), "tab: misheard tap")
    check(c("open a new tab in Brave and search for cats") == s("cats", nil, "Brave Browser"), "tab: browser in the middle")
    check(c("open a new tab and search for cats on Chrome") == s("cats", nil, "Google Chrome"), "tab: browser at the end")
    check(c("open Brave and open a new tab and search for cats") == s("cats", nil, "Brave Browser"), "tab: open browser first")
    check(c("open Brave and search for cats") == s("cats", nil, "Brave Browser"), "tab: open browser and search")
    check(c("search for cats in a new tab") == s("cats"), "tab: search then new tab")
    check(c("in a new tab, search for cats") == s("cats"), "tab: new tab first")
    check(c("search the web for cheap flights") == s("cheap flights"), "tab: search the web")
    check(c("google how to tie a tie") == s("how to tie a tie"), "tab: bare google")
    check(c("search for lofi beats on YouTube") == s("lofi beats", "youtube"), "tab: on youtube")
    check(c("open YouTube and search for lofi beats") == s("lofi beats", "youtube"), "tab: open youtube and search")
    check(c("open a new tab and search YouTube for lofi beats") == s("lofi beats", "youtube"), "tab: search youtube for")
    check(c("open a new tab and search for cats on Brave") == s("cats", nil, "Brave Browser"), "tab: on brave")
    check(c("open a new tab in Dia and search for cats") == s("cats", nil, "Dia"), "tab: dia")
    check(c("open Zen browser and search for cats") == s("cats", nil, "Zen"), "tab: zen")
    check(c("search for cats using Vivaldi") == s("cats", nil, "Vivaldi"), "tab: vivaldi")
    check(c("search for cats in Edge") == s("cats", nil, "Microsoft Edge"), "tab: edge")
    check(c("search for cats in the Arc browser") == s("cats", nil, "Arc"), "tab: the arc browser")
    check(c("google living on the edge") == s("living on the edge"), "tab: 'the edge' is part of the query")
    check(c("open my browser and search for cats") == s("cats"), "tab: my browser")
    check(c("search for cats in my browser") == s("cats"), "tab: in my browser")
    check(c("open a tab and search for cats") == s("cats"), "tab: a tab")
    check(c("open the new tab and search for cats") == s("cats"), "tab: the new tab")
    check(c("search in a new tab for cats") == s("cats"), "tab: in a new tab for")
    check(c("open a new tab and type cat videos and search") == s("cat videos"), "tab: type and search")
    check(c("open a new tab and find me cheap flights") == s("cheap flights"), "tab: find me")
    check(c("Hey, Kiki, open a new tab and search for cats") == s("cats"), "tab: wake word with comma")
    check(c("open a new tab") == [.newTab(site: nil, browser: nil)], "tab: blank")
    check(c("open a new tab in Safari") == [.newTab(site: nil, browser: "Safari")], "tab: blank in safari")
    check(c("open a new tab and go to GitHub") == [.newTab(site: "GitHub", browser: nil)], "tab: go to site")
    check(c("open GitHub in a new tab") == [.newTab(site: "GitHub", browser: nil)], "tab: site in new tab")
    check(c("google docs") == nil, "tab: google docs is not a search")
    check(c("search this folder for TODOs") == nil, "tab: file search untouched")
    check(c("search for cats") == nil, "tab: bare search stays as before")
    check(c("google it") == nil, "tab: no anaphor search")
    check(ProIntentRouter.route("open a new tab and search for what to do when my mac is slow") == .control(s("what to do when my mac is slow")), "tab: a 'when' query is not a rule")
    check(ProIntentRouter.route("open a new tab and search for pomodoro timer to set") == .control(s("pomodoro timer to set")), "tab: a timer query is not a timer")
    check(ProIntentRouter.route("whenever I plug in, open a new tab") != .control([.newTab(site: nil, browser: nil)]), "tab: rule sentences stay rules")
    check(!AppCommandParser.needsApproval(s("cats")), "tab: no approval, nothing is typed")
    check(!RuleAction.webSearch("x", site: nil, browser: nil).requiresPro, "tab: search is Basic")
    check(WebSearch.url("c++ & swift #1")?.absoluteString == "https://www.google.com/search?q=c%2B%2B%20%26%20swift%20%231", "tab: query is encoded")
    check(WebSearch.url("lofi beats", site: "youtube")?.absoluteString == "https://www.youtube.com/results?search_query=lofi%20beats", "tab: youtube url")
}

do {
    check(!TranscriptStitcher.startsNewStretch(previous: "set a timer for", next: "set a timer for five"), "stitch: growing sentence")
    check(!TranscriptStitcher.startsNewStretch(previous: "set a timer", next: "set a timer for five minutes"), "stitch: extension")
    check(TranscriptStitcher.startsNewStretch(previous: "open spotify and play something", next: "then pause it"), "stitch: new sentence after pause")
    check(TranscriptStitcher.startsNewStretch(previous: "write a note about the meeting tomorrow", next: "Remind"), "stitch: restart with short text")
    check(!TranscriptStitcher.startsNewStretch(previous: "hey", next: "Hey Kiki"), "stitch: short corrections ignored")
    check(!TranscriptStitcher.startsNewStretch(previous: "make this more polite", next: "Make this more polite."), "stitch: punctuation added")
}

do {
    func c(_ s: String) -> [RuleAction]? { RuleCommands.control(s) }
    check(c("open GitHub on Brave") == [.openSite("GitHub", browser: "Brave Browser")], "site: github on brave")
    check(c("open x.com in Chrome") == [.openSite("x.com", browser: "Google Chrome")], "site: domain in chrome")
    check(c("open WhatsApp on Brave browser") == [.openSite("WhatsApp", browser: "Brave Browser")], "site: whatsapp on brave")
    check(c("go to youtube in safari") == [.openSite("youtube", browser: "Safari")], "site: youtube in safari")
    check(c("open discord on brave") == [.openSite("discord", browser: "Brave Browser")], "site: discord")
    check(c("open Telegram in Brave") == [.openSite("Telegram", browser: "Brave Browser")], "site: telegram")
    check(c("open Photos") == [.openApp("Photos")], "site: apps unaffected")
    check(SiteDirectory.resolve("github")?.url == "https://github.com", "site: table")
    check(SiteDirectory.resolve("X")?.hosts.contains("twitter.com") == true, "site: x matches twitter")
    check(SiteDirectory.resolve("github.com")?.url == "https://github.com", "site: domain")
    check(SiteDirectory.resolve("blorptastic") == nil, "site: unknown without guess")
    check(SiteDirectory.resolve("blorptastic", guess: true)?.url == "https://blorptastic.com", "site: guess")
    check(SiteDirectory.resolve("two words here") == nil, "site: multiword unknown")
    // The address goes into an AppleScript string.
    for s in ["a.com?\\", "a.com/\\", "a.com?x=\"y", "a.com/\n\\", "a.com?x\u{2028}y", "evil.com?\\or"] {
        let site = SiteDirectory.resolve(s, guess: true)
        let parts = (site?.hosts ?? []) + [site?.url ?? ""]
        check(parts.allSatisfy { !$0.contains("\\") && !$0.contains("\"") && !$0.contains(where: \.isNewline) }, "site: nothing that could end a script's string (\(s.debugDescription))")
    }
    check(SiteDirectory.resolve("github.com/apple/swift?tab=readme")?.url == "https://github.com/apple/swift?tab=readme", "site: an ordinary address is left as it is")
    check(SiteDirectory.resolve("github.com@evil.com")?.name == "evil.com", "site: named by where it really goes")
}

do {
    func c(_ s: String) -> [RuleAction]? { RuleCommands.control(s) }
    check(c("open Spotify and Brave") == [.openApp("Spotify"), .openApp("Brave Browser")], "multi: two apps")
    check(c("open Spotify, Brave and Notes") == [.openApp("Spotify"), .openApp("Brave Browser"), .openApp("Notes")], "multi: three apps")
    check(c("open Discord and Telegram and WhatsApp and Photos") == [.openApp("Discord"), .openApp("Telegram"), .openApp("WhatsApp"), .openApp("Photos")], "multi: four apps")
    check(c("launch Safari and the App Store") == [.openApp("Safari"), .openApp("App Store")], "multi: the + app store")
    check(c("open Spotify and play Starboy") == [.openApp("Spotify"), .playMusic("Starboy", app: "Spotify")], "multi: not confused with play")
    check(c("open Grok and type hello") == [.openApp("Grok"), .typeText("hello")], "multi: not confused with type")
    check(c("open Spotify and Brave") != nil && c("open Photos") == [.openApp("Photos")], "multi: single still works")
    check(c("open github on brave and discord") == nil || c("open github on brave and discord") != [.openApp("Github on brave"), .openApp("Discord")], "multi: on-browser not an app name")
}

do {
    var short = AISnapshot(); short.stage = .completed; short.result = AIResult(title: "Done", body: "Paused Spotify.")
    var long = AISnapshot(); long.stage = .completed; long.result = AIResult(title: "Summary", body: String(repeating: "A long sentence about the project. ", count: 14))
    var listening = AISnapshot(); listening.stage = .listening
    var heard = AISnapshot(); heard.stage = .transcribing; heard.transcript = String(repeating: "set a timer for ten minutes ", count: 8)
    let hs = AISizing.hint(for: short), hl = AISizing.hint(for: long)
    check(hs.contentHeight < 40 && hs.width <= 400, "size: short answer is small")
    check(hl.contentHeight > hs.contentHeight + 60 && hl.width > hs.width, "size: long answer is bigger")
    check(hl.contentHeight <= 150, "size: long answer is capped (it scrolls)")
    check(AISizing.hint(for: listening).contentHeight < AISizing.hint(for: heard).contentHeight, "size: more words, taller listening card")
    check(AISizing.hint(for: heard).contentHeight <= 36 + 3 * 16, "size: listening capped at 3 lines")
    var appr = AISnapshot(); appr.stage = .needsApproval
    appr.approval = ApprovalRequest(kind: .controlApp, stepID: "do", title: "Type and send this?", subject: "Another app", explanation: "x", diff: [DiffLine(.context, "Open Grok"), DiffLine(.context, "Type hi")], payload: "")
    check(AISizing.hint(for: appr).contentHeight < 110, "size: small approval is small")
    let notch = NotchInfo(hasNotch: true, width: 185, height: 38)
    let a = IslandGeometry.layout(presentation: .expanded, content: .aiSession, notch: notch, style: .attached, floatingTopOffset: 0, ai: hs)
    let b = IslandGeometry.layout(presentation: .expanded, content: .aiSession, notch: notch, style: .attached, floatingTopOffset: 0, ai: hl)
    check(a.size.height < b.size.height && a.size.height < 38 + 176, "size: layout follows the response")
    check(a.size.height + 0 < IslandGeometry.windowSize.height && b.size.height < IslandGeometry.windowSize.height, "size: always fits the panel")
}

do {
    for q in ["Who made you?", "who created you", "Who built you", "who is your creator", "who's your developer", "Who made Kiki?", "which company made you", "who are your creators"] {
        check(KikiIdentity.answer(for: q)?.contains("Misbah Ansari") == true, "identity: \(q)")
    }
    check(KikiIdentity.answer(for: "Are you made by Apple?")?.hasPrefix("No") == true, "identity: not apple")
    check(KikiIdentity.answer(for: "are you chatgpt")?.contains("Misbah Ansari") == true, "identity: not chatgpt")
    check(KikiIdentity.answer(for: "who are you")?.contains("Misbah Ansari") == true, "identity: who are you")
    check(KikiIdentity.answer(for: "what can you do")?.contains("notch") == true, "identity: what can you do")
    check(KikiIdentity.answer(for: "who made the iPhone") == nil, "identity: other questions untouched")
    check(KikiIdentity.answer(for: "who wrote Hamlet") == nil, "identity: general knowledge untouched")
    check(KikiIdentity.answer(for: "what is the capital of France") == nil, "identity: unrelated")
    check(KikiPersona.voiceStyle.contains("Misbah Ansari"), "identity: persona knows its maker")
}

do {
    for (said, want) in [("volume 100%", 100), ("volume 20%", 20), ("Volume 20 percent", 20), ("volume twenty percent", 20), ("volume one hundred percent", 100),
                         ("volume hundred", 100), ("set the volume to 45", 45), ("set volume to twenty five percent", 25), ("turn the volume up to eighty", 80),
                         ("turn down the volume to 10%", 10), ("20% volume", 20), ("full volume", 100), ("max volume", 100), ("volume to the max", 100),
                         ("half volume", 50), ("volume zero", 0), ("increase the volume to 60", 60), ("sound 30", 30), ("volume 150", 100)] {
        check(RuleCommands.control(said) == [.volume(want)], "volume: \(said) → \(RuleCommands.control(said).map { "\($0)" } ?? "nil")")
    }
    check(RuleCommands.control("mute") == [.volume(nil)] && RuleCommands.control("mute the volume") == [.volume(nil)] && RuleCommands.control("mute my Mac") == [.volume(nil)], "volume: mute")
    check(RuleCommands.control("unmute") == [.volume(ActionClauseParser.unmute)] && RuleCommands.control("unmute the sound") == [.volume(ActionClauseParser.unmute)], "volume: unmute")
    check(RuleCommands.control("turn up the volume") == [.volume(70)] && RuleCommands.control("lower the volume") == [.volume(25)], "volume: up and down as before")
    check(VolumePhrases.parse("that sounds great") == nil && VolumePhrases.parse("what is the volume of a sphere") == nil, "volume: unrelated sentences")
    if case .control(let a)? = ProIntentRouter.route("volume 100%", now: Date(), calendar: .current) { check(a == [.volume(100)], "volume: routed") } else { check(false, "volume: routed") }
    check(ProIntentRouter.route("volume 20%", now: Date(), calendar: .current)?.requiresPro == false, "volume: free")
    check(RuleCommands.control("Bollywood 20%") == [.volume(20)] && VolumePhrases.parse("I watched a Bollywood film") == nil && VolumePhrases.parse("column 4 is wrong") == nil, "volume: common mishearing")
    check(VolumePhrases.digits("twenty five, then a hundred.") == "25, then 100.", "volume: number words")

    check(WakeWord.match("Hey Kiki, volume 20%") == "volume 20%", "wake: keeps numbers and percent")
    check(WakeWord.match("Hey Kiki. Volume 100%.") == "Volume 100%", "wake: keeps the command as heard")
    check(WakeWord.match("HeyKiki volume 20") == "volume 20", "wake: one word")
    check(WakeWord.match("hey kitty pause the music") == "pause the music", "wake: kitty")
    check(WakeWord.match("hey key key set a timer for 5 minutes") == "set a timer for 5 minutes", "wake: key key")
    check(WakeWord.match("Play Kiki volume 100%") == "volume 100%" && WakeWord.match("Play kijiye volume 20%") == "volume 20%", "wake: Indian English mishearings")
    check(WakeWord.match("play kitty music") == nil && WakeWord.match("play some music") == nil, "wake: ordinary requests don't wake")
    check(WakeWord.match("Kiki volume 20%") == "volume 20%" && WakeWord.match("Kiki, pause the music") == "pause the music", "wake: name first, then a command")
    check(WakeWord.match("kiki is a ghost") == nil && WakeWord.match("I told kiki to stop") == nil, "wake: talking about Kiki doesn't wake her")
    check(WakeWord.match("KKK volume 30%") == "volume 30%" && WakeWord.match("ki volume 80") == "volume 80" && WakeWord.match("ki baat hai") == nil, "wake: clipped phrase")
    check(WakeWord.match("Play ki ki volume 80") == "volume 80", "wake: heard as two syllables")
    check(WakeWord.match("what's the volume 20") == nil && WakeWord.match("hey siri volume 20") == nil, "wake: needs Kiki")
}

check("hello world".capitalizedFirst == "Hello world" && "".capitalizedFirst == "" && "éclair".capitalizedFirst == "Éclair" && "abc".dropFirst().capitalizedFirst == "Bc", "text: capitalizedFirst")
closedNotchTests()
voiceTests()
await chatRaceTests()
await lookUpTests()
kikiToolTests()
planTests()
screenTests()
assistTests()
activationTests()
themeAppearanceTests()
sparklePublicKeyTests()
placementTests()
islandMorphTests()
otherAudioTests()
wakeMachineTests()
musicChoiceTests()
settingsTests()
responseTests()
redactorParityTests()
testerFixTests()
stabilityTests()
await routingTests()
pointTests()
findTests()
handsTests()
peopleTests()
calendarAccessTests()
personalQueryTests()
fileShelfTests()
windowsFeaturesTests()
builtInTalkTests()
masterPromptTests()

print("HeyKiki self-test: \(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)

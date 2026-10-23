import Foundation
import CoreGraphics
import NudgeCore

// Minimal, dependency-free test runner (Command Line Tools ship without a guaranteed XCTest).
var failures = 0, passes = 0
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
    for c in [IslandContentKind.idle, .media, .mediaBump, .assistant, .timer, .notice] {
        for s in IslandStyle.allCases {
            let l = IslandGeometry.layout(presentation: p, content: c, notch: n, style: s, floatingTopOffset: 39)
            check(l.size.width <= IslandGeometry.windowSize.width && l.size.height + l.topOffset <= IslandGeometry.windowSize.height,
                  "fits window \(p) \(c) \(s)")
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
check(MeetingLinks.timeUntil(Date().addingTimeInterval(299)) == "in 5 min", "calendar: time until")

print("NudgeSelfTest: \(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)

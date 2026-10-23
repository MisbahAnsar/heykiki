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
    for c in [IslandContentKind.idle, .media, .mediaBump, .assistant, .notice] {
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

print("NudgeSelfTest: \(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)

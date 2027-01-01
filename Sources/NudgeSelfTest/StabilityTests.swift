import Foundation
import NudgeCore

/// Session 4: error-log rotation and throttling, crash-report matching, unclean-exit note, single-instance policy,
/// and the placement/lifecycle helpers in `StabilityPolicy`.
func stabilityTests() {
    // MARK: Log rotation
    check(LogRotation.fileName(index: 0) == "heykiki.log" && LogRotation.fileName(index: 2) == "heykiki.2.log", "log: file names")
    check(LogRotation.fileNames() == ["heykiki.log", "heykiki.1.log", "heykiki.2.log"], "log: three files kept")
    check(LogRotation.plan() == [.delete("heykiki.2.log"), .move(from: "heykiki.1.log", to: "heykiki.2.log"),
                                 .move(from: "heykiki.log", to: "heykiki.1.log")], "log: rotation drops the oldest, shifts the rest")
    check(LogRotation.plan(keep: 1) == [.delete("heykiki.log")], "log: keep 1 just starts over")
    check(!LogRotation.needsRotation(currentSize: 0, incoming: 10_000_000), "log: an empty file never rotates")
    check(!LogRotation.needsRotation(currentSize: 1000, incoming: 100), "log: small file stays")
    check(LogRotation.needsRotation(currentSize: LogRotation.maxBytes - 10, incoming: 11), "log: rotates past 512 KB")
    check(!LogRotation.needsRotation(currentSize: LogRotation.maxBytes - 10, incoming: 10), "log: exactly 512 KB is fine")
    check(LogRotation.sanitize("a\nb\tc\r\nd") == "a b c d", "log: one line per message")
    check(LogRotation.sanitize("x\u{0007}y") == "xy", "log: control characters dropped")
    check(LogRotation.sanitize(String(repeating: "z", count: 700)).count == LogRotation.maxMessageLength + 1, "log: long messages cut with an ellipsis")
    check(LogRotation.sanitize("  hi  ") == "hi", "log: trimmed")
    let utc = TimeZone(identifier: "UTC") ?? .current
    let l = LogRotation.line(date: Date(timeIntervalSince1970: 0), level: "error", category: "media",
                             file: "Nudge/Media/MediaCenter.swift", line: 42, message: "boom\nagain", timeZone: utc)
    check(l == "1970-01-01T00:00:00.000+0000 ERROR [media] MediaCenter.swift:42 boom again\n", "log: line format")
    check(LogRotation.line(date: Date(), level: "info", category: "", file: "F.swift", line: 1, message: "m").contains("[app]"), "log: empty category is app")
    check(LogRotation.sizeLabel(bytes: 0) == "0 KB" && LogRotation.sizeLabel(bytes: 1500) == "2 KB", "log: size label KB")
    check(LogRotation.sizeLabel(bytes: 1_572_864) == "1.5 MB", "log: size label MB")

    // MARK: Throttle
    var th = LogThrottle(burst: 3, window: 60)
    let t0 = Date(timeIntervalSince1970: 1000)
    check(th.admit("k", now: t0) == 0 && th.admit("k", now: t0) == 0 && th.admit("k", now: t0) == 0, "throttle: first three pass")
    check(th.admit("k", now: t0.addingTimeInterval(1)) == nil && th.admit("k", now: t0.addingTimeInterval(2)) == nil, "throttle: repeats dropped")
    check(th.admit("other", now: t0.addingTimeInterval(2)) == 0, "throttle: other keys unaffected")
    check(th.admit("k", now: t0.addingTimeInterval(61)) == 2, "throttle: next window reports what was dropped")
    check(th.admit("k", now: t0.addingTimeInterval(62)) == 0, "throttle: counter reset")

    // MARK: Crash reports and unclean exit
    let now = Date()
    let files: [(name: String, modified: Date)] = [
        ("HeyKiki-2026-12-01-101010.ips", now.addingTimeInterval(-3 * 86400)),
        ("HeyKiki-2026-12-04-101010.ips", now.addingTimeInterval(-60)),
        ("HeyKikiHelper-2026-12-04.ips", now),
        ("Safari-2026-12-04.ips", now),
        ("HeyKiki-2026-12-04.cpu_resource.diag", now.addingTimeInterval(-30)),
        ("HeyKiki.txt", now),
    ]
    check(CrashReports.matching(files, app: "HeyKiki") == ["HeyKiki-2026-12-04.cpu_resource.diag", "HeyKiki-2026-12-04-101010.ips",
                                                            "HeyKiki-2026-12-01-101010.ips"], "crash: only HeyKiki reports, newest first")
    check(CrashReports.matching(files, app: "HeyKiki", since: now.addingTimeInterval(-3600)).count == 2, "crash: since filter")
    check(RunMarker.launchMessage(previousMarkerExisted: false, crashReports: ["x.ips"]) == nil, "marker: clean exit says nothing")
    check(RunMarker.launchMessage(previousMarkerExisted: true, crashReports: [])?.contains("did not quit normally") == true, "marker: unclean exit noted")
    check(RunMarker.launchMessage(previousMarkerExisted: true, crashReports: ["HeyKiki-a.ips", "HeyKiki-b.ips"])?.hasSuffix("HeyKiki-a.ips") == true,
          "marker: names the newest report")

    // MARK: Single instance
    let early = Date(timeIntervalSince1970: 100), late = Date(timeIntervalSince1970: 200)
    let me = SingleInstancePolicy.Instance(pid: 500, launched: late)
    check(SingleInstancePolicy.shouldExit(me: me, others: [.init(pid: 900, launched: early)]), "single: newer copy quits")
    check(!SingleInstancePolicy.shouldExit(me: .init(pid: 900, launched: early), others: [me]), "single: older copy stays")
    check(!SingleInstancePolicy.shouldExit(me: me, others: []), "single: alone keeps running")
    check(!SingleInstancePolicy.shouldExit(me: me, others: [me]), "single: itself ignored")
    let a = SingleInstancePolicy.Instance(pid: 10, launched: early), b = SingleInstancePolicy.Instance(pid: 11, launched: early)
    check(SingleInstancePolicy.shouldExit(me: b, others: [a]) != SingleInstancePolicy.shouldExit(me: a, others: [b]),
          "single: two copies started together: exactly one quits")
    let c = SingleInstancePolicy.Instance(pid: 10, launched: nil), d = SingleInstancePolicy.Instance(pid: 11, launched: late)
    check(SingleInstancePolicy.shouldExit(me: d, others: [c]) != SingleInstancePolicy.shouldExit(me: c, others: [d]),
          "single: missing launch date: exactly one quits")

    // MARK: Placement and lifecycle policy
    stabilityPolicyTests()
}

private func stabilityPolicyTests() {
    let builtIn = StabilityPolicy.Screen(id: 1, isBuiltIn: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    let external = StabilityPolicy.Screen(id: 2, isBuiltIn: false, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440))
    check(StabilityPolicy.targetScreenIndex([external, builtIn], preference: .builtIn) == 1, "placement: built-in found when not primary")
    check(StabilityPolicy.targetScreenIndex([external, builtIn], preference: .primary) == 0, "placement: primary preference")
    check(StabilityPolicy.targetScreenIndex([external], preference: .builtIn) == 0, "placement: clamshell falls back to the primary")
    check(StabilityPolicy.targetScreenIndex([], preference: .builtIn) == nil, "placement: no screens, wait")
    check(StabilityPolicy.targetScreenIndex([builtIn], preference: .primary) == 0, "placement: laptop alone")
    check(StabilityPolicy.targetScreenIndex([builtIn, external], preference: .external) == 1, "placement: external monitor when the Mac is main")
    check(StabilityPolicy.targetScreenIndex([external, builtIn], preference: .external) == 0, "placement: external monitor when it is listed first")
    check(StabilityPolicy.targetScreenIndex([builtIn], preference: .external) == 0, "placement: external unplugged falls back to the Mac")
    check(StabilityPolicy.targetScreenIndex([external], preference: .external) == 0, "placement: clamshell keeps the external monitor")
    let second = StabilityPolicy.Screen(id: 3, isBuiltIn: false, frame: CGRect(x: 4072, y: 0, width: 1920, height: 1080))
    check(StabilityPolicy.targetScreenIndex([builtIn, external, second], preference: .display(3)) == 2, "placement: named external monitor")
    check(StabilityPolicy.targetScreenIndex([builtIn, external], preference: .display(3)) == 1, "placement: missing named monitor falls back to the remaining external")
    check(StabilityPolicy.targetScreenIndex([builtIn], preference: .display(3)) == 0, "placement: missing named monitor falls back to the Mac")
    check(StabilityPolicy.canChooseDisplay([builtIn, external]), "placement: picker when Mac and monitor are both connected")
    check(StabilityPolicy.newMonitor(known: [1], screens: [builtIn, external])?.id == 2, "placement: a newly connected monitor is offered")
    check(StabilityPolicy.newMonitor(known: [1, 2], screens: [builtIn, external]) == nil, "placement: a monitor already there is not offered again")
    check(StabilityPolicy.newMonitor(known: [], screens: [builtIn, external])?.id == 2, "placement: a monitor that appears after launch is offered")
    check(StabilityPolicy.newMonitor(known: [2], screens: [external]) == nil, "placement: clamshell with only the monitor asks nothing")
    check(StabilityPolicy.newMonitor(known: [1, 2], screens: [builtIn, external, second])?.id == 3, "placement: a second new monitor is offered")
    check(StabilityPolicy.monitorTitle("  Studio Display ") == "Studio Display" && StabilityPolicy.monitorTitle(" ") == "Monitor",
          "placement: monitor button uses the display name")
    check(!StabilityPolicy.canChooseDisplay([builtIn]) && !StabilityPolicy.canChooseDisplay([external]),
          "placement: no picker with only one kind of display")
    check(StabilityPolicy.preference(fromSaved: "builtIn") == .builtIn, "placement: saved This Mac")
    check(StabilityPolicy.preference(fromSaved: "external") == .external && StabilityPolicy.preference(fromSaved: "primary") == .external,
          "placement: saved external, including the old Primary display value")
    check(StabilityPolicy.preference(fromSaved: "external:2") == .display(2), "placement: saved named monitor")
    check(StabilityPolicy.preference(fromSaved: nil) == .builtIn && StabilityPolicy.preference(fromSaved: "nope") == .builtIn,
          "placement: unknown saved display stays on the Mac")
    let w: CGFloat = 760
    check(StabilityPolicy.clampedOriginX(376, width: w, screen: builtIn.frame) == 376, "placement: centred stays")
    check(StabilityPolicy.clampedOriginX(1200, width: w, screen: builtIn.frame) == 1512 - 760, "placement: right overflow clamped")
    check(StabilityPolicy.clampedOriginX(-90, width: w, screen: builtIn.frame) == 0, "placement: left overflow clamped")
    check(StabilityPolicy.clampedOriginX(100, width: w, screen: external.frame) == 1512, "placement: clamped to a second display's origin")
    check(StabilityPolicy.clampedOriginX(0, width: 3000, screen: builtIn.frame) == ((1512 - 3000) / 2 as CGFloat).rounded(), "placement: wider than screen centres")
    check(StabilityPolicy.signature([builtIn, external]) == "1b@0,0 1512x982; 2@1512,0 2560x1440", "placement: display signature")
    check(StabilityPolicy.signature([]) == "", "placement: empty signature")
    check(StabilityPolicy.pollInterval(2, lowPower: false) == 2 && StabilityPolicy.pollInterval(2, lowPower: true) == 4, "power: low power doubles")
    check(StabilityPolicy.pollInterval(90, lowPower: true) == 120, "power: capped")
    let woke = Date(timeIntervalSince1970: 50)
    check(StabilityPolicy.quietUntilAfterWake(woke) == Date(timeIntervalSince1970: 56), "sleep: quiet after wake")
}

import Foundation
import NudgeCore

/// Session 4: error-log rotation and throttling, crash-report matching, unclean-exit note, single-instance policy,
/// the incremental Claude usage reader, and the placement/lifecycle helpers in `StabilityPolicy`.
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

    // MARK: Claude usage, incremental
    claudeUsageIndexTests()

    // MARK: Placement and lifecycle policy
    stabilityPolicyTests()
}

private func claudeUsageIndexTests() {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("hk-s4-usage-\(UUID().uuidString)", isDirectory: true)
    let project = root.appendingPathComponent("-Users-x-app", isDirectory: true)
    try? fm.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let file = project.appendingPathComponent("s1.jsonl")
    let today = Calendar.current.startOfDay(for: Date())
    let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    func line(_ id: String, _ at: Date, input: Int, output: Int, cwd: String = "/Users/x/app") -> String {
        #"{"type":"assistant","timestamp":"\#(iso.string(from: at))","cwd":"\#(cwd)","message":{"id":"\#(id)","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":5}}}"# + "\n"
    }
    func append(_ s: String) {
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(s.utf8)); try? h.close() }
        else { try? Data(s.utf8).write(to: file) }
    }
    let at = today.addingTimeInterval(3600)
    append(line("m1", at, input: 10, output: 1) + line("m1", at, input: 10, output: 1) + #"{"type":"user","note":"no usage here at all, long enough"}"# + "\n")
    let index = ClaudeUsageIndex()
    let cut = [today]
    var r = index.summarize(root: root, since: cut)
    check(r.first?.messages == 1 && r.first?.inputTokens == 10 && r.first?.cacheTokens == 5, "usage index: first read, repeats counted once")
    check(r.first?.topProject == "app" && r.first?.sessions == 1, "usage index: project and session")
    let firstBytes = index.lastBytesRead
    r = index.summarize(root: root, since: cut)
    check(index.lastBytesRead == 0 && r.first?.messages == 1, "usage index: nothing new, nothing read")
    let more = line("m2", at, input: 20, output: 2)
    append(more)
    r = index.summarize(root: root, since: cut)
    check(index.lastBytesRead == UInt64(more.utf8.count), "usage index: reads only the appended bytes")
    check(r.first?.messages == 2 && r.first?.inputTokens == 30 && r.first?.outputTokens == 3, "usage index: appended message counted")
    // A line still being written (no newline yet) is not counted until it is complete.
    let partial = line("m3", at, input: 40, output: 4)
    append(String(partial.dropLast(20)))
    r = index.summarize(root: root, since: cut)
    check(r.first?.messages == 2, "usage index: half-written line waits")
    append(String(partial.suffix(20)))
    r = index.summarize(root: root, since: cut)
    check(r.first?.messages == 3 && r.first?.inputTokens == 70, "usage index: completed line counted once")
    // Same answer as a fresh one-shot read.
    let fresh = ClaudeUsageReader.summarize(root: root, since: cut)
    check(fresh == r, "usage index: matches a full read")
    // File replaced by a shorter one: start over.
    try? Data(line("n1", at, input: 1, output: 1).utf8).write(to: file)
    r = index.summarize(root: root, since: cut)
    check(r.first?.messages == 1 && r.first?.inputTokens == 1, "usage index: rewritten file read again")
    // Deleted file forgotten.
    try? fm.removeItem(at: file)
    r = index.summarize(root: root, since: cut)
    check(r.first?.messages == 0 && index.trackedFiles == 0, "usage index: deleted file forgotten")
    check(firstBytes > 0, "usage index: first read counted bytes")
    // Old messages outside the window are not counted.
    append(line("old", today.addingTimeInterval(-86400 * 9), input: 99, output: 9) + line("new", at, input: 1, output: 0))
    r = index.summarize(root: root, since: [today, today.addingTimeInterval(-86400 * 7)])
    check(r.count == 2 && r[0].messages == 1 && r[1].messages == 1, "usage index: older than the week ignored")
    check(ClaudeUsageIndex().summarize(root: root.appendingPathComponent("missing"), since: cut).first?.messages == 0, "usage index: missing folder is empty")
    check(ClaudeUsageIndex().summarize(root: root, since: []).isEmpty, "usage index: no cutoffs, no summaries")
}

private func stabilityPolicyTests() {
    let builtIn = StabilityPolicy.Screen(id: 1, isBuiltIn: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    let external = StabilityPolicy.Screen(id: 2, isBuiltIn: false, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440))
    check(StabilityPolicy.targetScreenIndex([external, builtIn], preference: .builtIn) == 1, "placement: built-in found when not primary")
    check(StabilityPolicy.targetScreenIndex([external, builtIn], preference: .primary) == 0, "placement: primary preference")
    check(StabilityPolicy.targetScreenIndex([external], preference: .builtIn) == 0, "placement: clamshell falls back to the primary")
    check(StabilityPolicy.targetScreenIndex([], preference: .builtIn) == nil, "placement: no screens, wait")
    check(StabilityPolicy.targetScreenIndex([builtIn], preference: .primary) == 0, "placement: laptop alone")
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

import Foundation
import NudgeCore

// Claude Code integration. Everything runs against temporary files and a temporary socket:
// nothing here reads or writes the real ~/.claude/settings.json or talks to a running HeyKiki.

private func data(_ s: String) -> Data { Data(s.utf8) }
private func json(_ d: Data?) -> NSDictionary? { d.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? NSDictionary } }

private let stopSample = """
{"session_id":"abc123","transcript_path":"~/.claude/projects/x.jsonl","cwd":"/Users/me/code/billing","permission_mode":"default",
 "hook_event_name":"Stop","stop_hook_active":false,"last_assistant_message":"I've completed the refactoring.","background_tasks":[],"session_crons":[]}
"""
private let notificationSample = """
{"session_id":"abc123","transcript_path":"/Users/me/.claude/projects/x.jsonl","cwd":"/Users/me/code/billing",
 "hook_event_name":"Notification","message":"Claude needs your permission","notification_type":"permission_prompt"}
"""
private let permissionSample = """
{"session_id":"abc123","transcript_path":"/Users/me/.claude/projects/x.jsonl","cwd":"/Users/me/code/billing","permission_mode":"default",
 "hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf node_modules","description":"Remove node_modules directory"},
 "permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"rm -rf node_modules"}],"behavior":"allow","destination":"localSettings"}]}
"""

private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.lock(); defer { lock.unlock() }; return v } set { lock.lock(); v = newValue; lock.unlock() } }
}

func claudeCodeTests() {
    claudeEventTests()
    claudeSettingsTests()
    claudeSocketTests()
    claudeIslandTests()
}

private func claudeEventTests() {
    let stop = ClaudeHookEvent.parse(data(stopSample))
    check(stop?.kind == .stop && stop?.sessionID == "abc123" && stop?.project == "billing", "claude: parse Stop")
    let note = ClaudeHookEvent.parse(data(notificationSample))
    check(note?.kind == .notification && note?.notificationType == "permission_prompt" && note?.message == "Claude needs your permission", "claude: parse Notification")
    let ask = ClaudeHookEvent.parse(data(permissionSample))
    check(ask?.kind == .permissionRequest && ask?.toolName == "Bash" && ask?.detail == "rm -rf node_modules" && ask?.detailTruncated == false, "claude: parse PermissionRequest")
    check(ask?.alwaysDescription == "Bash(rm -rf node_modules) in this project, for you", "claude: always rule described")
    check(ask?.needsTerminalAnswer == false, "claude: Bash can be answered in the notch")
    check(ClaudeHookEvent.parse(data(#"{"hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{}}"#))?.needsTerminalAnswer == true, "claude: questions stay in the terminal")
    check(ClaudeHookEvent.parse(data(#"{"hook_event_name":"PreToolUse","tool_name":"Bash"}"#)) == nil, "claude: other events ignored")
    check(ClaudeHookEvent.parse(data("not json")) == nil && ClaudeHookEvent.parse(Data()) == nil, "claude: bad input ignored")
    check(ClaudeHookEvent.parse(data(#"{"hook_event_name":"PermissionRequest"}"#)) == nil, "claude: request without a tool ignored")
    func detail(_ tool: String, _ input: String) -> ClaudeHookEvent? { ClaudeHookEvent.parse(data(#"{"hook_event_name":"PermissionRequest","tool_name":"\#(tool)","tool_input":\#(input)}"#)) }
    check(detail("Edit", #"{"file_path":"/a/b.swift","old_string":"x","new_string":"y"}"#)?.detail == "/a/b.swift", "claude: edit shows the file")
    check(detail("Write", #"{"file_path":"/a/c.txt","content":"hello"}"#)?.detail == "/a/c.txt", "claude: write shows the file")
    check(detail("WebFetch", #"{"url":"https://example.com","prompt":"read"}"#)?.detail == "https://example.com", "claude: fetch shows the address")
    check(detail("mcp__db__query", #"{"sql":"select 1"}"#)?.detail == #"{"sql":"select 1"}"#, "claude: other tools show their input")
    let long = "echo " + String(repeating: "a", count: 3000) + " && rm -rf ~/important"
    let cut = detail("Bash", #"{"command":"\#(long)"}"#)
    check(cut?.detailTruncated == true && cut?.detail.hasSuffix("rm -rf ~/important") == true && cut?.detail.hasPrefix("echo ") == true && (cut?.detail.count ?? 9999) < 1400,
          "claude: long command keeps its start and its end")
    check(ClaudeText.visible("ls\u{202E}gpj\u{200B}\u{1B}") == "ls<U+202E>gpj<U+200B><U+001B>", "claude: hidden characters are shown")

    // Suggestions: only allow rules count.
    let mode = #"{"hook_event_name":"PermissionRequest","tool_name":"Edit","tool_input":{"file_path":"/a"},"permission_suggestions":[{"type":"setMode","mode":"bypassPermissions","destination":"session"},{"type":"addDirectories","directories":["/"],"destination":"userSettings"},{"type":"addRules","rules":[{"toolName":"Bash"}],"behavior":"deny","destination":"session"}]}"#
    check(ClaudeHookEvent.parse(data(mode))?.alwaysDescription == nil, "claude: mode and folder suggestions are not 'always allow'")

    // The documented response format.
    let allow = ClaudeHookOutput.permission(.allow, payload: data(permissionSample))
    check(String(decoding: allow ?? Data(), as: UTF8.self) == #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#, "claude: allow output")
    let deny = json(ClaudeHookOutput.permission(.deny, payload: data(permissionSample)))
    check(deny == ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "deny", "message": "Denied by the user in HeyKiki."]]] as NSDictionary, "claude: deny output")
    let always = json(ClaudeHookOutput.permission(.always, payload: data(permissionSample)))
    let expected: NSDictionary = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow", "updatedPermissions": [
        ["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "rm -rf node_modules"]], "behavior": "allow", "destination": "localSettings"]]]]]
    check(always == expected, "claude: always echoes the suggested rule")
    check(json(ClaudeHookOutput.permission(.always, payload: data(mode))) == ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]] as NSDictionary,
          "claude: always without a rule is a one-time allow")
    check(ClaudeHookOutput.permission(.none, payload: data(permissionSample)) == nil, "claude: no decision prints nothing")

    // Wire format.
    let big = #"{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","transcript_path":"/secret.jsonl","tool_name":"Write","tool_input":{"file_path":"/p/x","content":"\#(String(repeating: "z", count: 200_000))"}}"#
    let wire = ClaudeWire.message(payload: data(big), terminal: "com.apple.Terminal")
    check(wire != nil && wire!.count < 10_000 && wire!.last == 10 && wire!.dropLast().firstIndex(of: 10) == nil, "claude: message is one small line")
    let line = String(decoding: wire?.dropLast() ?? Data(), as: UTF8.self)
    check(!line.contains("secret.jsonl"), "claude: transcript path is not sent")
    check(ClaudeWire.read(line)?.event.detail == "/p/x" && ClaudeWire.read(line)?.terminal == "com.apple.Terminal", "claude: message round trip")
}

private func claudeSettingsTests() {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("heykiki-claude-\(UUID().uuidString.prefix(8))")
    defer { try? fm.removeItem(at: root) }
    var n = 0
    let helper = "/Applications/Hey Kiki's.app/Contents/Helpers/heykiki-hook"
    func make(_ contents: String?, helperPath: String = "/Applications/HeyKiki.app/Contents/Helpers/heykiki-hook") -> ClaudeHookInstaller {
        n += 1
        let dir = root.appendingPathComponent("case\(n)")
        let i = ClaudeHookInstaller(settingsURL: dir.appendingPathComponent(".claude/settings.json"), stateURL: dir.appendingPathComponent("state.json"), helperPath: helperPath)
        if let contents { try? fm.createDirectory(at: i.settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true); try? data(contents).write(to: i.settingsURL) }
        return i
    }
    func read(_ u: URL) -> String? { (try? Data(contentsOf: u)).map { String(decoding: $0, as: UTF8.self) } }
    func hooks(_ i: ClaudeHookInstaller, _ event: String) -> [[String: Any]] { ((json(try? Data(contentsOf: i.settingsURL))?["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? [] }

    // No file at all.
    let none = make(nil)
    check(none.status() == .notConnected, "claude settings: no file")
    check((try? none.connect()) != nil && none.status() == .connected, "claude settings: connect creates the file")
    check(hooks(none, "Stop").count == 1 && hooks(none, "Notification").count == 1 && hooks(none, "PermissionRequest").count == 1, "claude settings: three events")
    let handler = (hooks(none, "PermissionRequest").first?["hooks"] as? [[String: Any]])?.first
    check(handler?["type"] as? String == "command" && handler?["timeout"] as? Int == 75 && (handler?["command"] as? String)?.contains("heykiki-hook") == true, "claude settings: documented hook shape")
    check((hooks(none, "Notification").first?["matcher"] as? String) == "permission_prompt|idle_prompt|agent_needs_input|elicitation_dialog|elicitation_url_dialog", "claude settings: notification matcher")
    check((try? none.disconnect()) != nil && !fm.fileExists(atPath: none.settingsURL.path), "claude settings: disconnect removes the file it created")

    // Empty file.
    for empty in ["", "\n", "{}", "{}\n"] {
        let i = make(empty)
        check((try? i.connect()) != nil && i.status() == .connected, "claude settings: connect to empty \(empty.debugDescription)")
        check((try? i.disconnect()) != nil && read(i.settingsURL) == empty, "claude settings: restore empty \(empty.debugDescription)")
    }

    // A file with existing hooks and unusual formatting.
    let existing = "{\n\t\"model\": \"opus\",\n\t\"permissions\": {\"allow\": [\"Bash(ls)\"], \"deny\": []},\n\t\"hooks\": {\n\t\t\"PreToolUse\": [ {\"matcher\":\"Bash\",\"hooks\":[{\"type\":\"command\",\"command\":\"~/guard.sh \\\"x\\\"\"}]} ],\n\t\t\"Stop\": [\n\t\t\t{ \"hooks\": [ { \"type\": \"command\", \"command\": \"say done\" } ] }\n\t\t]\n\t},\n\t\"env\": { \"A\": \"1\" }\n}\n"
    let i = make(existing)
    try? fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: i.settingsURL.path)
    check((try? i.connect()) != nil && i.status() == .connected, "claude settings: connect with existing hooks")
    check(read(i.backupURL) == existing && i.backupURL.lastPathComponent == "settings.json.heykiki-backup", "claude settings: backup made first")
    let after = json(try? Data(contentsOf: i.settingsURL)), before = json(data(existing))
    check(after?["model"] as? String == "opus" && (after?["permissions"] as? NSDictionary) == (before?["permissions"] as? NSDictionary) && (after?["env"] as? NSDictionary) == (before?["env"] as? NSDictionary), "claude settings: other keys unchanged")
    check(hooks(i, "PreToolUse").count == 1 && hooks(i, "Stop").count == 2 && ((hooks(i, "Stop").first?["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "say done", "claude settings: existing hooks kept, ours appended")
    check(read(i.settingsURL)?.contains("\t\"permissions\": {\"allow\": [\"Bash(ls)\"], \"deny\": []},") == true, "claude settings: formatting kept")
    check((try? fm.attributesOfItem(atPath: i.settingsURL.path))?[.posixPermissions] as? Int == 0o640, "claude settings: permissions kept")
    check((try? i.connect()) != nil && hooks(i, "Stop").count == 2 && read(i.backupURL) == existing, "claude settings: connecting twice adds nothing and keeps the first backup")
    check((try? i.disconnect()) != nil && read(i.settingsURL) == existing && i.status() == .notConnected, "claude settings: disconnect restores exactly")

    // Edited while connected: only our entries come out.
    let e = make(existing)
    try? e.connect()
    let edited = read(e.settingsURL)!.replacingOccurrences(of: "\"model\": \"opus\"", with: "\"model\": \"sonnet\"")
    try? data(edited).write(to: e.settingsURL)
    check((try? e.disconnect()) != nil && read(e.settingsURL) == existing.replacingOccurrences(of: "\"model\": \"opus\"", with: "\"model\": \"sonnet\""),
          "claude settings: later edits survive disconnect, nothing else changes")

    // Surgical removal alone is the exact inverse of adding, for many shapes.
    let command = ClaudeSettingsEditor.command(helperPath: helper)
    for original in [existing, "{\"a\":1}", "{\n  \"a\": 1\n}\n", "{\"hooks\":{}}", "{\"hooks\":{\"Stop\":[]}}", "{\n  \"hooks\": {\n    \"Other\": []\n  }\n}", "\u{FEFF}{\"a\":[1,2,{\"b\":\"}]\"}]}",
                     "{\"hooks\":{\"Notification\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"x\"}]}],\"PermissionRequest\":[]}}"] {
        let added = try? ClaudeSettingsEditor.addingHooks(to: data(original), command: command)
        let removed = added.flatMap { try? ClaudeSettingsEditor.removingHooks(from: $0, keeping: data(original)) }
        check(added != nil && json(added) != nil && removed == data(original), "claude settings: add then remove is exact for \(original.prefix(30).debugDescription)")
    }

    // The user added their own handler inside our group.
    let g = make("{}")
    try? g.connect()
    var shared = read(g.settingsURL)!
    if let t = shared.range(of: "\"timeout\": 75"), let close = shared.range(of: "}", range: t.upperBound..<shared.endIndex) {
        shared.insert(contentsOf: ", { \"type\": \"command\", \"command\": \"mine.sh\" }", at: close.upperBound)
    }
    check(json(data(shared)) != nil && shared.contains("mine.sh"), "claude settings: (setup) hand-added handler")
    try? data(shared).write(to: g.settingsURL)
    try? g.disconnect()
    check(read(g.settingsURL)?.contains("mine.sh") == true && read(g.settingsURL)?.contains("heykiki-hook") == false, "claude settings: a hand-added handler is kept")

    // Malformed or unexpected files are never touched.
    for bad in ["{ \"a\": 1, }", "not json", "{\"a\":1} trailing", "[1,2]", "{\"hooks\": []}", "{\"hooks\": {\"Stop\": {}}}", "{// comment\n}", "{\"a\": tru}"] {
        let b = make(bad)
        var threw = false
        do { try b.connect() } catch { threw = true }
        var isError = false
        if case .error = b.status() { isError = true }
        check(threw && isError && read(b.settingsURL) == bad && !fm.fileExists(atPath: b.backupURL.path), "claude settings: malformed left alone \(bad.debugDescription)")
        _ = try? b.disconnect()
        check(read(b.settingsURL) == bad, "claude settings: disconnect leaves malformed alone \(bad.debugDescription)")
    }

    // Another copy of the app / a moved app.
    let old = make("{}", helperPath: "/old/heykiki-hook")
    try? old.connect()
    var moved = old; moved.command = ClaudeSettingsEditor.command(helperPath: "/new/heykiki-hook")
    var needsRepair = false
    if case .error = moved.status() { needsRepair = true }
    check(needsRepair, "claude settings: moved app shows an error")
    check((try? moved.connect()) != nil && moved.status() == .connected && read(moved.settingsURL)?.contains("/old/") == false, "claude settings: connect repairs the path")
    check((try? moved.disconnect()) != nil && read(moved.settingsURL) == "{}", "claude settings: repair then disconnect restores the original")

    // A symlinked settings.json (dotfiles) stays a link.
    let l = make(nil)
    let real = root.appendingPathComponent("dotfiles-settings.json")
    try? fm.createDirectory(at: l.settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data("{\"a\": 1}").write(to: real)
    try? fm.createSymbolicLink(at: l.settingsURL, withDestinationURL: real)
    try? l.connect()
    check((try? fm.destinationOfSymbolicLink(atPath: l.settingsURL.path)) != nil && read(real)?.contains("heykiki-hook") == true, "claude settings: symlink kept")
    try? l.disconnect()
    check(read(real) == "{\"a\": 1}", "claude settings: symlink target restored")

    // The command survives spaces and quotes, and is silent if the app is gone.
    func shell(_ c: String) -> (Int32, String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", c]; p.standardOutput = out; p.standardError = out
        do { try p.run() } catch { return (-1, "") }
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }
    check(shell(ClaudeSettingsEditor.command(helperPath: "/nope/Hey Kiki's/heykiki-hook")) == (0, ""), "claude settings: missing app is silent")
    let odd = root.appendingPathComponent("it's here")
    try? fm.createDirectory(at: odd, withIntermediateDirectories: true)
    let script = odd.appendingPathComponent("heykiki-hook")
    try? data("#!/bin/sh\necho ran\n").write(to: script)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    check(shell(ClaudeSettingsEditor.command(helperPath: script.path)) == (0, "ran\n"), "claude settings: path with spaces and a quote runs")
}

private func claudeSocketTests() {
    let path = NSTemporaryDirectory() + "hk-\(UUID().uuidString.prefix(8)).sock"
    func timed(_ f: () -> Data?) -> (Data?, TimeInterval) { let t = Date(); let r = f(); return (r, Date().timeIntervalSince(t)) }
    func ask(_ payload: String = permissionSample, ack: Double = 1, decision: Double = 3) -> (Data?, TimeInterval) {
        timed { ClaudeHookClient.run(payload: data(payload), socketPath: path, acknowledgeTimeout: ack, decisionTimeout: decision) }
    }

    // HeyKiki not running.
    let off = ask()
    check(off.0 == nil && off.1 < 0.5, "claude socket: app not running returns at once")
    FileManager.default.createFile(atPath: path, contents: nil)
    let stale = ask()
    check(stale.0 == nil && stale.1 < 0.5, "claude socket: leftover socket file returns at once")
    try? FileManager.default.removeItem(atPath: path)

    let mode = Box("answer")
    let answer = Box(ClaudeDecision.allow)
    let got = Box<[String]>([])
    let kept = Box<[ClaudeReply]>([])
    let wentAway = Box(false)
    let server = ClaudeHookServer(path: path) { event, terminal, reply in
        got.value = got.value + ["\(event.kind.rawValue):\(event.project):\(terminal ?? "-")"]
        guard let reply else { return }
        switch mode.value {
        case "answer": reply.hold(onDisconnect: {}); reply.send(answer.value)
        case "silent": kept.value = kept.value + [reply]                                    // a stuck app: never even acknowledges
        case "slow": reply.hold(onDisconnect: { wentAway.value = true }); kept.value = kept.value + [reply]
        case "late": reply.hold(onDisconnect: {}); DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { reply.send(.deny) }
        default: break                                                                       // dropped without an answer
        }
    }
    check((try? server.start()) != nil, "claude socket: server starts")
    defer { server.stop() }
    check((try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int == 0o600, "claude socket: only this user can open it")
    var secondRefused = false
    do { try ClaudeHookServer(path: path) { _, _, _ in }.start() } catch { secondRefused = true }
    check(secondRefused, "claude socket: a second server doesn't steal the socket")

    for d in [ClaudeDecision.allow, .always, .deny] {
        answer.value = d
        check(ask().0 == ClaudeHookOutput.permission(d, payload: data(permissionSample)), "claude socket: \(d.rawValue) comes back as documented output")
    }
    answer.value = .none
    let nothing = ask()
    check(nothing.0 == nil && nothing.1 < 1, "claude socket: 'none' prints nothing, at once")
    mode.value = "late"
    check(ask().0 == ClaudeHookOutput.permission(.deny, payload: data(permissionSample)), "claude socket: an answer given later arrives")
    mode.value = "silent"
    let stuck = ask(ack: 0.5, decision: 5)
    check(stuck.0 == nil && stuck.1 >= 0.45 && stuck.1 < 2, "claude socket: a stuck app falls back quickly")
    mode.value = "slow"
    let timeout = ask(ack: 1, decision: 0.6)
    check(timeout.0 == nil && timeout.1 >= 0.55 && timeout.1 < 2, "claude socket: no answer falls back after the timeout")
    for _ in 0..<40 where !wentAway.value { usleep(25_000) }
    check(wentAway.value, "claude socket: the app learns the hook went away")
    mode.value = "drop"
    let dropped = ask()
    check(dropped.0 == nil && dropped.1 < 1.5, "claude socket: a dropped request falls back")
    kept.value = []

    got.value = []
    let finished = ask(stopSample)
    check(finished.0 == nil && finished.1 < 0.5, "claude socket: Stop never waits")
    _ = ClaudeHookClient.run(payload: data(notificationSample), socketPath: path, terminal: "com.apple.Terminal")
    for _ in 0..<80 where got.value.count < 2 { usleep(25_000) }
    check(got.value.sorted() == ["Notification:billing:com.apple.Terminal", "Stop:billing:-"], "claude socket: events reach the app")
    got.value = []
    check(ClaudeHookClient.run(payload: data("{}"), socketPath: path) == nil && ClaudeHookClient.run(payload: data("junk"), socketPath: path) == nil, "claude socket: junk is not sent")
    server.stop()
    check(!FileManager.default.fileExists(atPath: path), "claude socket: stopping removes the socket")
    check(ClaudeSocketPath.standard.hasSuffix("Application Support/HeyKiki/claude-hook.sock"), "claude socket: lives in HeyKiki's folder")
}

private func claudeIslandTests() {
    let ask = ClaudeHookEvent.parse(data(permissionSample))!
    var other = ask; other.sessionID = "zzz"; other.cwd = "/x/web-app"
    var q = ClaudePermissionQueue()
    q.add(ClaudePermissionCard(id: "1", event: ask, expires: Date()))
    q.add(ClaudePermissionCard(id: "2", event: other, expires: Date()))
    q.add(ClaudePermissionCard(id: "3", event: ask, expires: Date()))
    check(q.current?.id == "1" && q.current?.waiting == 2, "claude queue: first in, shown first")
    check(q.remove("1") && q.current?.id == "2" && q.current?.project == "web-app" && q.current?.waiting == 1, "claude queue: next one, labelled by project")
    check(q.hasRequest(session: "abc123") && q.removeSession("abc123") == ["3"] && q.items.count == 1, "claude queue: a finished session's requests leave")
    check(!q.remove("nope"), "claude queue: unknown id")

    let card = ClaudePermissionCard(id: "c", event: ask, expires: Date())
    let notice = ClaudeMessages.notice(finished: true, event: ClaudeHookEvent.parse(data(stopSample))!, terminal: nil)
    check(notice.title == "Claude Code · billing" && notice.subtitle == "Done" && notice.buttonTitle == "Open Terminal" && notice.action == .openTerminal(bundleID: nil), "claude: finished notice")
    check(ClaudeMessages.notice(finished: false, event: ask, terminal: "t").subtitle == "Needs you", "claude: needs-you notice")
    check(SpokenAlert.category(of: notice) == .other, "claude: Pro spoken alerts leave these notices alone")
    check(ClaudeMessages.spoken(.finished, project: "billing") == "Claude finished in billing." && ClaudeMessages.spoken(.permission, project: "web-app") == "Claude needs permission in web app.", "claude: spoken lines")
    check(IslandActivity.resolve(media: nil, assistant: .idle, notice: notice, claude: card) == .claudePermission(card), "claude: a request outranks notices")
    var listening = AISnapshot(); listening.stage = .listening
    check(IslandActivity.resolve(media: nil, assistant: .session(listening), notice: nil, claude: card) == .assistant(.session(listening)), "claude: never interrupts talking to Kiki")
    check(IslandActivity.resolve(media: nil, assistant: .idle, notice: notice) == .notice(notice), "claude: nothing changes without a request")
    var done = AISnapshot(); done.stage = .completed
    check(IslandActivity.resolve(media: nil, assistant: .session(done), notice: nil, claude: card) == .claudePermission(card), "claude: a finished Kiki card doesn't hide a waiting request")
    check(IslandActivity.resolve(media: nil, assistant: .session(done), notice: nil) == .assistant(.session(done)), "claude: finished Kiki cards behave as before")
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
    let layout = IslandGeometry.layout(presentation: .expanded, content: .aiApproval, notch: notch, style: .attached, floatingTopOffset: 0, ai: card.sizeHint)
    check(layout.size.height < IslandGeometry.windowSize.height && layout.size.width <= IslandGeometry.windowSize.width, "claude: the card fits the panel")
}

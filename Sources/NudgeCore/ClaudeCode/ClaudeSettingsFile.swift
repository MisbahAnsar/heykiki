import Foundation

// Adds and removes HeyKiki's hooks in Claude Code's settings.json without reformatting anything else.
// The file is edited as text: only our own entries are inserted or cut out; every other byte stays where it was.

public enum ClaudeSettingsError: Error, CustomStringConvertible, Equatable {
    case malformed
    case unexpectedShape(String)
    case unreadable(String)
    case unwritable(String)

    public var description: String {
        switch self {
        case .malformed: return "settings.json isn't valid JSON, so HeyKiki left it untouched. Fix the file, then try again."
        case .unexpectedShape(let what): return "settings.json has an unexpected structure (\(what)), so HeyKiki left it untouched."
        case .unreadable(let m): return "HeyKiki couldn't read settings.json: \(m)"
        case .unwritable(let m): return "HeyKiki couldn't write settings.json: \(m)"
        }
    }
}

// MARK: - A small JSON reader that remembers where everything is

struct JSONNode {
    struct Member { var key: String; var start: Int; var value: JSONNode }
    enum Value { case object([Member]), array([JSONNode]), string(String), other }
    var value: Value
    var range: Range<Int>

    var members: [Member]? { if case .object(let m) = value { return m } else { return nil } }
    var elements: [JSONNode]? { if case .array(let a) = value { return a } else { return nil } }
    var string: String? { if case .string(let s) = value { return s } else { return nil } }
    subscript(_ key: String) -> JSONNode? { members?.first { $0.key == key }?.value }
}

struct JSONSpanParser {
    let b: [UInt8]
    var i = 0
    var depth = 0

    static func parse(_ bytes: [UInt8]) throws -> JSONNode {
        var p = JSONSpanParser(b: bytes)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { p.i = 3 }
        p.skip()
        let node = try p.value()
        p.skip()
        guard p.i == bytes.count else { throw ClaudeSettingsError.malformed }
        return node
    }

    mutating func skip() { while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 } }

    mutating func value() throws -> JSONNode {
        depth += 1; defer { depth -= 1 }
        guard depth < 200, i < b.count else { throw ClaudeSettingsError.malformed }
        let start = i
        switch b[i] {
        case UInt8(ascii: "{"):
            i += 1; skip()
            var members: [JSONNode.Member] = []
            if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return JSONNode(value: .object([]), range: start..<i) }
            while true {
                skip()
                let keyStart = i
                guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw ClaudeSettingsError.malformed }
                let key = try stringValue()
                skip()
                guard i < b.count, b[i] == UInt8(ascii: ":") else { throw ClaudeSettingsError.malformed }
                i += 1; skip()
                members.append(.init(key: key, start: keyStart, value: try value()))
                skip()
                guard i < b.count else { throw ClaudeSettingsError.malformed }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                if b[i] == UInt8(ascii: "}") { i += 1; break }
                throw ClaudeSettingsError.malformed
            }
            return JSONNode(value: .object(members), range: start..<i)
        case UInt8(ascii: "["):
            i += 1; skip()
            var items: [JSONNode] = []
            if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return JSONNode(value: .array([]), range: start..<i) }
            while true {
                skip()
                items.append(try value())
                skip()
                guard i < b.count else { throw ClaudeSettingsError.malformed }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                if b[i] == UInt8(ascii: "]") { i += 1; break }
                throw ClaudeSettingsError.malformed
            }
            return JSONNode(value: .array(items), range: start..<i)
        case UInt8(ascii: "\""):
            let s = try stringValue()
            return JSONNode(value: .string(s), range: start..<i)
        default:
            while i < b.count, !([32, 9, 10, 13] + Array(",]}".utf8)).contains(b[i]) { i += 1 }
            let token = Data(b[start..<i])
            guard i > start, (try? JSONSerialization.jsonObject(with: token, options: .fragmentsAllowed)) != nil else { throw ClaudeSettingsError.malformed }
            return JSONNode(value: .other, range: start..<i)
        }
    }

    mutating func stringValue() throws -> String {
        let start = i
        i += 1
        while i < b.count {
            if b[i] == UInt8(ascii: "\\") { i += 2; continue }
            if b[i] == UInt8(ascii: "\"") {
                i += 1
                guard let s = (try? JSONSerialization.jsonObject(with: Data(b[start..<i]), options: .fragmentsAllowed)) as? String else { throw ClaudeSettingsError.malformed }
                return s
            }
            i += 1
        }
        throw ClaudeSettingsError.malformed
    }
}

// MARK: - Editing

/// Ordered JSON we write ourselves.
indirect enum OrderedJSON {
    case object([(String, OrderedJSON)]), array([OrderedJSON]), string(String), int(Int)

    static func quote(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data("\"\"".utf8)
        return String(decoding: d, as: UTF8.self)
    }

    func render(indent: String, unit: String) -> String {
        let inner = indent + unit
        switch self {
        case .string(let s): return Self.quote(s)
        case .int(let n): return String(n)
        case .array(let a):
            if a.isEmpty { return "[]" }
            return "[\n" + a.map { inner + $0.render(indent: inner, unit: unit) }.joined(separator: ",\n") + "\n" + indent + "]"
        case .object(let o):
            if o.isEmpty { return "{}" }
            return "{\n" + o.map { inner + Self.quote($0.0) + ": " + $0.1.render(indent: inner, unit: unit) }.joined(separator: ",\n") + "\n" + indent + "}"
        }
    }
}

public enum ClaudeSettingsEditor {
    /// Any hook command containing this belongs to HeyKiki.
    public static let marker = "heykiki-hook"
    public static let events = ["Stop", "Notification", "PermissionRequest"]
    /// Seconds Claude Code waits. The permission hook gives up on its own after 60 s, before this.
    public static let permissionTimeout = 75
    public static let quickTimeout = 5

    /// The shell command written into settings.json: quoted path, and silent if HeyKiki has been moved or deleted.
    public static func command(helperPath: String) -> String {
        let q = "'" + helperPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "[ -x \(q) ] && \(q) || true"
    }

    static func group(event: String, command: String) -> OrderedJSON {
        let timeout = event == "PermissionRequest" ? permissionTimeout : quickTimeout
        let handler = OrderedJSON.object([("type", .string("command")), ("command", .string(command)), ("timeout", .int(timeout))])
        var members: [(String, OrderedJSON)] = []
        if event == "Notification" { members.append(("matcher", .string(ClaudeHookEvent.waitingNotificationTypes.joined(separator: "|")))) }
        members.append(("hooks", .array([handler])))
        return .object(members)
    }

    // MARK: Reading

    private static func isBlank(_ data: Data) -> Bool { data.allSatisfy { [32, 9, 10, 13].contains($0) } }

    /// Parses and checks the shape we rely on. Throws without changing anything.
    static func root(_ bytes: [UInt8]) throws -> JSONNode {
        let node = try JSONSpanParser.parse(bytes)
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) != nil else { throw ClaudeSettingsError.malformed }
        guard let members = node.members else { throw ClaudeSettingsError.unexpectedShape("the top level isn't an object") }
        let hookMembers = members.filter { $0.key == "hooks" }
        guard hookMembers.count <= 1 else { throw ClaudeSettingsError.unexpectedShape("\"hooks\" appears twice") }
        if let hooks = hookMembers.first?.value {
            guard let byEvent = hooks.members else { throw ClaudeSettingsError.unexpectedShape("\"hooks\" isn't an object") }
            guard Set(byEvent.map(\.key)).count == byEvent.count else { throw ClaudeSettingsError.unexpectedShape("an event appears twice in \"hooks\"") }
            for e in byEvent where events.contains(e.key) && e.value.elements == nil {
                throw ClaudeSettingsError.unexpectedShape("hooks.\(e.key) isn't a list")
            }
        }
        return node
    }

    private static func isOurs(_ handler: JSONNode) -> Bool { handler["command"]?.string?.contains(marker) == true }

    /// The events that currently have a HeyKiki hook, with the commands found.
    public static func installed(in data: Data) throws -> [String: [String]] {
        if isBlank(data) { return [:] }
        var found: [String: [String]] = [:]
        for e in try root([UInt8](data))["hooks"]?.members ?? [] {
            for g in e.value.elements ?? [] {
                for h in g["hooks"]?.elements ?? [] where isOurs(h) { found[e.key, default: []].append(h["command"]?.string ?? "") }
            }
        }
        return found
    }

    // MARK: Changing

    private static func indentUnit(_ b: [UInt8]) -> String {
        for line in String(decoding: b, as: UTF8.self).split(separator: "\n") {
            let ws = line.prefix { $0 == " " || $0 == "\t" }
            if !ws.isEmpty, ws.count < line.count { return String(ws) }
        }
        return "  "
    }

    private static func lineIndent(_ b: [UInt8], at index: Int) -> String {
        var start = index
        while start > 0, b[start - 1] != 10 { start -= 1 }
        var end = start
        while end < b.count, b[end] == 32 || b[end] == 9 { end += 1 }
        return String(decoding: b[start..<end], as: UTF8.self)
    }

    /// Appends one item (an array element, or `"key": value`) at the end of a container.
    private static func append(_ b: inout [UInt8], into container: JSONNode, key: String?, value: OrderedJSON) {
        let unit = indentUnit(b)
        let childStarts = container.members?.map(\.start) ?? container.elements?.map(\.range.lowerBound) ?? []
        let childEnds = container.members?.map(\.value.range.upperBound) ?? container.elements?.map(\.range.upperBound) ?? []
        let prefix = key.map { OrderedJSON.quote($0) + ": " } ?? ""
        if let lastStart = childStarts.last, let lastEnd = childEnds.last {
            let indent = lineIndent(b, at: lastStart)
            let text = ",\n" + indent + prefix + value.render(indent: indent, unit: unit)
            b.insert(contentsOf: Array(text.utf8), at: lastEnd)
        } else {
            let outer = lineIndent(b, at: container.range.lowerBound)
            let inner = outer + unit
            let text = "\n" + inner + prefix + value.render(indent: inner, unit: unit) + "\n" + outer
            b.replaceSubrange((container.range.lowerBound + 1)..<(container.range.upperBound - 1), with: Array(text.utf8))
        }
    }

    /// Cuts child `index` out of a container, together with the comma that belonged to it.
    private static func cut(_ b: inout [UInt8], from container: JSONNode, index: Int) {
        let starts = container.members?.map(\.start) ?? container.elements?.map(\.range.lowerBound) ?? []
        let ends = container.members?.map(\.value.range.upperBound) ?? container.elements?.map(\.range.upperBound) ?? []
        if starts.count == 1 { b.removeSubrange((container.range.lowerBound + 1)..<(container.range.upperBound - 1)) }
        else if index == starts.count - 1 { b.removeSubrange(ends[index - 1]..<ends[index]) }
        else { b.removeSubrange(starts[index]..<starts[index + 1]) }
    }

    /// Removes every HeyKiki hook. A list or object that becomes empty is removed too, unless `keeping` says the
    /// user already had it before HeyKiki connected.
    public static func removingHooks(from data: Data, keeping original: Data? = nil) throws -> Data {
        if isBlank(data) { return data }
        var b = [UInt8](data)
        var originalEvents = Set<String>(), originalHadHooks = false
        if let original, !isBlank(original), let o = try? root([UInt8](original)), let hooks = o["hooks"] {
            originalHadHooks = true
            originalEvents = Set(hooks.members?.map(\.key) ?? [])
        }
        while true {
            let top = try root(b)
            guard let hooksIndex = top.members?.firstIndex(where: { $0.key == "hooks" }), let hooks = top.members?[hooksIndex].value,
                  let byEvent = hooks.members else { break }
            var changed = false
            search: for (ei, event) in byEvent.enumerated() {
                let groups = event.value.elements ?? []
                for (gi, g) in groups.enumerated() {
                    let handlers = g["hooks"]?.elements ?? []
                    guard let hi = handlers.firstIndex(where: isOurs) else { continue }
                    if handlers.count > 1 { cut(&b, from: g["hooks"]!, index: hi) }   // the user added their own to our group
                    else if groups.count > 1 || originalEvents.contains(event.key) { cut(&b, from: event.value, index: gi) }
                    else if byEvent.count > 1 || originalHadHooks { cut(&b, from: hooks, index: ei) }
                    else { cut(&b, from: top, index: hooksIndex) }
                    changed = true
                    break search
                }
            }
            if !changed { break }
        }
        return Data(b)
    }

    /// The settings with HeyKiki's three hooks added (any earlier HeyKiki entries are replaced). Other keys and hooks are untouched.
    public static func addingHooks(to data: Data, command: String) throws -> Data {
        if isBlank(data) {
            let hooks = OrderedJSON.object(events.map { ($0, OrderedJSON.array([group(event: $0, command: command)])) })
            return Data((OrderedJSON.object([("hooks", hooks)]).render(indent: "", unit: "  ") + "\n").utf8)
        }
        var b = [UInt8](try removingHooks(from: data))
        for event in events {
            let top = try root(b)
            let item = group(event: event, command: command)
            if let hooks = top["hooks"] {
                if let list = hooks[event] { append(&b, into: list, key: nil, value: item) }
                else { append(&b, into: hooks, key: event, value: .array([item])) }
            } else {
                append(&b, into: top, key: "hooks", value: .object([(event, .array([item]))]))
            }
        }
        _ = try root(b)   // what we are about to write must still be valid
        return Data(b)
    }
}

// MARK: - The file on disk

public struct ClaudeHookInstaller: Sendable {
    public enum Status: Equatable, Sendable {
        case notConnected
        case connected
        case error(String)
    }

    public var settingsURL: URL
    /// HeyKiki's own record of what the file looked like before, so disconnecting can put it back byte for byte.
    public var stateURL: URL
    public var command: String

    public init(settingsURL: URL, stateURL: URL, helperPath: String) {
        self.settingsURL = settingsURL
        self.stateURL = stateURL
        self.command = ClaudeSettingsEditor.command(helperPath: helperPath)
    }

    public var backupURL: URL { settingsURL.deletingLastPathComponent().appendingPathComponent(settingsURL.lastPathComponent + ".heykiki-backup") }

    private struct State: Codable { var settingsPath: String; var original: Data?; var installed: Data }

    /// Follows a symlinked settings.json (dotfiles) so the link itself survives.
    private var target: URL { settingsURL.resolvingSymlinksInPath() }

    private func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        do { return try Data(contentsOf: target) } catch { throw ClaudeSettingsError.unreadable(error.localizedDescription) }
    }

    private func write(_ data: Data, to url: URL, permissions: Any?) throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: permissions ?? 0o600], ofItemAtPath: url.path)
        } catch { throw ClaudeSettingsError.unwritable(error.localizedDescription) }
    }

    private var permissions: Any? { (try? FileManager.default.attributesOfItem(atPath: target.path))?[.posixPermissions] }

    private func loadState() -> State? {
        guard let d = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(State.self, from: d), s.settingsPath == settingsURL.path else { return nil }
        return s
    }

    public func status() -> Status {
        do {
            guard let data = try read() else { return .notConnected }
            let found = try ClaudeSettingsEditor.installed(in: data)
            if found.isEmpty { return .notConnected }
            let complete = ClaudeSettingsEditor.events.allSatisfy { found[$0]?.contains(command) == true }
            return complete ? .connected : .error("HeyKiki's hooks are incomplete or point to another copy of the app. Tap Connect to repair them.")
        } catch { return .error(String(describing: error)) }
    }

    public func connect() throws {
        let current = try read()
        let data = current ?? Data()
        let alreadyOurs = try !ClaudeSettingsEditor.installed(in: data).isEmpty   // throws on a malformed file, before anything is written
        let updated = try ClaudeSettingsEditor.addingHooks(to: data, command: command)
        let perms = permissions
        // What "before HeyKiki" looked like: the file as it is now, or what we recorded when first connecting.
        var original = current
        if alreadyOurs {
            if let saved = loadState() { original = saved.original } else { original = try ClaudeSettingsEditor.removingHooks(from: data) }
        }
        if !alreadyOurs, let current { try write(current, to: backupURL, permissions: perms) }
        let state = State(settingsPath: settingsURL.path, original: original, installed: updated)
        try write(try JSONEncoder().encode(state), to: stateURL, permissions: 0o600)
        try write(updated, to: target, permissions: perms)
    }

    public func disconnect() throws {
        guard let current = try read() else { try? FileManager.default.removeItem(at: stateURL); return }
        let state = loadState()
        if let state, current == state.installed {
            // Untouched since we connected: put back exactly what was there (or remove the file we created).
            if let original = state.original { try write(original, to: target, permissions: permissions) }
            else { do { try FileManager.default.removeItem(at: target) } catch { throw ClaudeSettingsError.unwritable(error.localizedDescription) } }
        } else {
            // Edited since: cut out only our entries and leave every other change in place.
            if try ClaudeSettingsEditor.installed(in: current).isEmpty { try? FileManager.default.removeItem(at: stateURL); return }
            try write(try ClaudeSettingsEditor.removingHooks(from: current, keeping: state?.original), to: target, permissions: permissions)
        }
        try? FileManager.default.removeItem(at: stateURL)
    }
}

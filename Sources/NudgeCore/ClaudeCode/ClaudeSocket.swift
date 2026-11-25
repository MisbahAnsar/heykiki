import Foundation
#if canImport(Darwin)
import Darwin
#endif

// The local channel between the hook command and the running app: a Unix domain socket in HeyKiki's own folder.
// Nothing listens on the network.
//
// Hook → app: one line of JSON.
// App → hook (permission requests only): "ack" as soon as the app takes the request, then the decision.

public enum ClaudeSocketPath {
    public static let fileName = "claude-hook.sock"
    public static var standard: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory() + "/Library/Application Support"
        return base + "/" + AppIdentity.supportFolderName + "/" + fileName
    }
}

enum UnixSocket {
    static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let room = MemoryLayout.size(ofValue: a.sun_path)
        guard !bytes.isEmpty, bytes.count < room else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { p in
            for (i, c) in bytes.enumerated() { p[i] = c }
        }
        a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return a
    }

    static func make() -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd >= 0 {
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        }
        return fd
    }

    static func setTimeout(_ fd: Int32, _ option: Int32, seconds: Double) {
        var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, option, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    static func connect(_ path: String) -> Int32? {
        guard var a = address(path) else { return nil }
        let fd = make()
        guard fd >= 0 else { return nil }
        let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        if r != 0 { close(fd); return nil }
        return fd
    }

    @discardableResult
    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(fd, raw.baseAddress! + sent, raw.count - sent)
                if n <= 0 { if n < 0 && errno == EINTR { continue }; return false }
                sent += n
            }
            return true
        }
    }

    /// Reads newline-terminated lines, each within a deadline.
    struct LineReader {
        let fd: Int32
        var buffer = Data()
        var limit = 2_000_000

        mutating func line(within seconds: Double) -> String? {
            let deadline = Date().addingTimeInterval(seconds)
            while true {
                if let i = buffer.firstIndex(of: 10) {
                    let line = buffer[buffer.startIndex..<i]
                    buffer = Data(buffer[buffer.index(after: i)...])
                    return String(decoding: line, as: UTF8.self)
                }
                let left = deadline.timeIntervalSinceNow
                if left <= 0 || buffer.count > limit { return nil }
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                let ready = poll(&p, 1, Int32(min(left * 1000 + 1, 120_000)))
                if ready < 0 && errno == EINTR { continue }
                if ready <= 0 { return nil }
                var chunk = [UInt8](repeating: 0, count: 65_536)
                let n = Darwin.read(fd, &chunk, chunk.count)
                if n <= 0 { return nil }
                buffer.append(contentsOf: chunk[0..<n])
            }
        }
    }
}

// MARK: - Wire format

public enum ClaudeWire {
    /// Cuts very long strings (a file being written, say) so the message stays small. Beginning and end are kept.
    static func trimmed(_ value: Any) -> Any {
        if let s = value as? String { return ClaudeText.middleCut(s, head: 4000, tail: 2000).0 }
        if let a = value as? [Any] { return a.prefix(100).map(trimmed) }
        if let d = value as? [String: Any] { return d.mapValues(trimmed) }
        return value
    }

    /// The one line sent to the app: the event, minus anything the app doesn't need (transcript paths, replies).
    public static func message(payload: Data, terminal: String?) -> Data? {
        guard let o = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any], ClaudeHookEvent.parse(o) != nil else { return nil }
        var event: [String: Any] = [:]
        for k in ["hook_event_name", "session_id", "cwd", "notification_type", "message", "tool_name"] { if let v = o[k] { event[k] = trimmed(v) } }
        if let v = o["tool_input"] { event["tool_input"] = trimmed(v) }
        if let v = o["permission_suggestions"] { event["permission_suggestions"] = v }
        var envelope: [String: Any] = ["v": 1, "event": event]
        if let terminal, !terminal.isEmpty { envelope["terminal"] = terminal }
        guard var d = try? JSONSerialization.data(withJSONObject: envelope, options: [.withoutEscapingSlashes]) else { return nil }
        d.append(10)
        return d
    }

    public static func read(_ line: String) -> (event: ClaudeHookEvent, terminal: String?)? {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let e = o["event"] as? [String: Any], let event = ClaudeHookEvent.parse(e) else { return nil }
        return (event, o["terminal"] as? String)
    }
}

// MARK: - Hook side

public enum ClaudeHookClient {
    public static let acknowledgeTimeout = 2.0
    public static let decisionTimeout = 60.0

    /// Forwards one event to the app. Returns what the hook should print, or nil to print nothing.
    /// Never blocks Claude Code for long: no app → returns at once; a stuck app → 2 s; no answer → 60 s.
    public static func run(payload: Data, socketPath: String, terminal: String? = nil,
                           acknowledgeTimeout: Double = acknowledgeTimeout, decisionTimeout: Double = decisionTimeout) -> Data? {
        guard let message = ClaudeWire.message(payload: payload, terminal: terminal), let event = ClaudeHookEvent.parse(payload),
              let fd = UnixSocket.connect(socketPath) else { return nil }
        defer { close(fd) }
        UnixSocket.setTimeout(fd, SO_SNDTIMEO, seconds: 2)
        guard UnixSocket.writeAll(fd, message), event.kind == .permissionRequest else { return nil }
        var reader = UnixSocket.LineReader(fd: fd)
        guard reader.line(within: acknowledgeTimeout) == "ack",
              let answer = reader.line(within: decisionTimeout), let decision = ClaudeDecision(rawValue: answer) else { return nil }
        return ClaudeHookOutput.permission(decision, payload: payload)
    }
}

// MARK: - App side

/// The open connection of one permission request. Answer it once.
public final class ClaudeReply: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32
    private var watch: DispatchSourceRead?
    private var gone: (@Sendable () -> Void)?

    init(fd: Int32) { self.fd = fd }
    deinit { finish(nil) }

    /// "I have it and will answer." `onDisconnect` runs if the hook goes away first (Claude Code stopped it).
    public func hold(onDisconnect: @escaping @Sendable () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard fd >= 0, watch == nil else { return }
        gone = onDisconnect
        let descriptor = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            var byte: UInt8 = 0
            if recv(descriptor, &byte, 1, MSG_DONTWAIT) == 0 { self?.disconnected() }   // end of stream
        }
        source.setCancelHandler { close(descriptor) }
        watch = source
        source.resume()
        UnixSocket.writeAll(descriptor, Data("ack\n".utf8))
    }

    public func send(_ decision: ClaudeDecision) { finish(decision) }

    private func disconnected() {
        lock.lock(); let callback = fd >= 0 ? gone : nil; lock.unlock()
        finish(nil)
        callback?()
    }

    private func finish(_ decision: ClaudeDecision?) {
        lock.lock(); defer { lock.unlock() }
        guard fd >= 0 else { return }
        if let decision {
            if watch == nil { UnixSocket.writeAll(fd, Data("ack\n".utf8)) }
            UnixSocket.writeAll(fd, Data((decision.rawValue + "\n").utf8))
        }
        if let watch { watch.cancel() } else { close(fd) }
        watch = nil; gone = nil; fd = -1
    }
}

public final class ClaudeHookServer: @unchecked Sendable {
    /// `reply` is non-nil for permission requests only.
    public typealias Handler = @Sendable (_ event: ClaudeHookEvent, _ terminal: String?, _ reply: ClaudeReply?) -> Void

    public enum Failure: Error { case pathTooLong, inUse, system(Int32) }

    public let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "lol.heykiki.app.claude-hook", qos: .userInitiated)
    private var source: DispatchSourceRead?

    public init(path: String, handler: @escaping Handler) { self.path = path; self.handler = handler }

    /// Event driven: the kernel wakes us when a hook connects. No timers, no polling.
    public func start() throws {
        guard source == nil else { return }
        guard var a = UnixSocket.address(path) else { throw Failure.pathTooLong }
        if let other = UnixSocket.connect(path) { close(other); throw Failure.inUse }
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        unlink(path)   // left over from a previous run
        let fd = UnixSocket.make()
        guard fd >= 0 else { throw Failure.system(errno) }
        let bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 32) == 0 else { let e = errno; close(fd); throw Failure.system(e) }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in self?.acceptPending(fd) }
        s.setCancelHandler { close(fd) }
        source = s
        s.resume()
    }

    public func stop() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        unlink(path)
    }

    private func acceptPending(_ listener: Int32) {
        while true {
            let c = accept(listener, nil, nil)
            if c < 0 { return }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }   // this user only
            _ = fcntl(c, F_SETFL, 0)
            _ = fcntl(c, F_SETFD, FD_CLOEXEC)
            var on: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            UnixSocket.setTimeout(c, SO_SNDTIMEO, seconds: 2)
            let handler = self.handler
            DispatchQueue.global(qos: .userInitiated).async {
                var reader = UnixSocket.LineReader(fd: c)
                guard let line = reader.line(within: 3), let m = ClaudeWire.read(line) else { close(c); return }
                if m.event.kind == .permissionRequest { handler(m.event, m.terminal, ClaudeReply(fd: c)) }
                else { close(c); handler(m.event, m.terminal, nil) }
            }
        }
    }
}

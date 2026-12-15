import Foundation

/// HeyKiki's own chat server (holds the OpenAI key). What it answers is counted against the plan; small talk and
/// commands Apple's on-device model can take never get here (see `ChatRouting`).
public enum ChatRequest {
    public static let defaultEndpoint = URL(string: "https://www.heykiki.lol/api/chat")!
    public static let developmentEndpoint = URL(string: "http://localhost:3000/api/chat")!
    /// Give up on the cloud and use Apple's on-device model if the first token takes longer than this.
    /// The first line through /api/chat can take a few seconds, so a short wait would always lose to Apple.
    public static let firstTokenTimeout: TimeInterval = 8
    /// With no on-device model to fall back to, giving up early only turns a slow answer into an error.
    public static let firstTokenTimeoutWithoutFallback: TimeInterval = 20

    public static func firstTokenTimeout(onDeviceFallback: Bool) -> TimeInterval {
        onDeviceFallback ? firstTokenTimeout : firstTokenTimeoutWithoutFallback
    }

    public static let slowMessage = "Kiki's server is slow to answer right now. Press Retry in a moment."

    public static func endpoint(besideVoice voice: URL) -> URL {
        VoiceRequest.serverBase(from: voice).appendingPathComponent("api/chat")
    }

    /// `context` and `image` go only with a question that points at something; tools never go with them.
    public static func body(prompt: String, tools: Bool = false, context: [String: String] = [:], image: String? = nil) -> Data {
        var o: [String: Any] = ["prompt": prompt]
        if tools { o["tools"] = KikiTool.catalogObjects() }
        if !context.isEmpty { o["context"] = context }
        if let image { o["image"] = image }
        return (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
    }
}

/// Pull complete spoken sentences out of a growing buffer so the first one can go to Kiki's voice
/// while the rest of the reply is still arriving.
public enum SentenceSplitter {
    public static func pull(from buffer: inout String, flush: Bool) -> [String] {
        var out: [String] = []
        while let r = buffer.range(of: #"[.!?](?:\s+|$)"#, options: .regularExpression) {
            let atEnd = r.upperBound == buffer.endIndex
            let trailedBySpace = buffer[r].contains(where: \.isWhitespace)
            if atEnd && !trailedBySpace && !flush { break }
            let sentence = buffer[..<r.upperBound].trimmingCharacters(in: .whitespacesAndNewlines)
            buffer.removeSubrange(..<r.upperBound)
            buffer = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { out.append(sentence) }
        }
        if flush {
            let rest = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { out.append(rest) }
            buffer = ""
        }
        return out
    }
}

/// Races a streamed cloud reply against a first-token timer.
/// - Returns the whole streamed text as soon as the stream ends (the timer never delays a reply).
/// - Returns nil if no token arrives within `firstTokenTimeout`, or the stream fails before its first token,
///   so the caller can fall back to the on-device model.
/// - If the stream fails after tokens arrived, returns what arrived (a cut-off answer beats none).
public enum ChatRace {
    private enum Outcome: Sendable { case timerPassed, finished(String) }
    private enum PieceOutcome: Sendable { case timerPassed, finished(ChatTurn) }
    private struct FirstTokenTimeout: Error {}

    public static func collect(firstTokenTimeout: TimeInterval,
                               stream makeStream: @escaping @Sendable () -> AsyncThrowingStream<String, Error>) async -> String? {
        let turn = await collectTurn(firstTokenTimeout: firstTokenTimeout) {
            AsyncThrowingStream { cont in
                let inner = makeStream()
                let t = Task {
                    do {
                        for try await s in inner { cont.yield(.text(s)) }
                        cont.finish()
                    } catch { cont.finish(throwing: error) }
                }
                cont.onTermination = { _ in t.cancel() }
            }
        }
        return turn.map(\.text)
    }

    /// Same race as `collect`, but keeps tool calls. A tool fragment counts as the first token.
    /// `onPiece` runs as each piece arrives so an action can start before the spoken line exists.
    public static func collectTurn(firstTokenTimeout: TimeInterval,
                                   onPiece: (@Sendable (ChatStreamPiece) async -> Void)? = nil,
                                   stream makeStream: @escaping @Sendable () -> AsyncThrowingStream<ChatStreamPiece, Error>) async -> ChatTurn? {
        let flag = FirstTokenFlag()
        do {
            return try await withThrowingTaskGroup(of: PieceOutcome.self) { group in
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(max(0, firstTokenTimeout) * 1_000_000_000))
                    if flag.expire() { throw FirstTokenTimeout() }
                    return .timerPassed
                }
                group.addTask {
                    var turn = ChatTurn()
                    do {
                        for try await part in makeStream() {
                            try Task.checkCancellation()
                            if !flag.mark() { throw FirstTokenTimeout() }
                            switch part {
                            case .text(let s): turn.text += s
                            case .tool(let c): turn.toolCalls.append(c)
                            }
                            if let onPiece { await onPiece(part) }
                        }
                    } catch {
                        if !flag.seen { throw error }
                    }
                    return .finished(turn)
                }
                while let outcome = try await group.next() {
                    if case .finished(let turn) = outcome {
                        group.cancelAll()
                        return turn
                    }
                }
                return nil
            }
        } catch {
            return nil
        }
    }
}

public struct ChatTurn: Sendable {
    public var text: String = ""
    public var toolCalls: [KikiRawCall] = []
    public init(text: String = "", toolCalls: [KikiRawCall] = []) {
        self.text = text
        self.toolCalls = toolCalls
    }
}

/// First token vs. timeout: whichever claims it first wins, exactly once.
final class FirstTokenFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var seenFlag = false
    private var expired = false

    /// Cloud won. False if the timeout already claimed the fallback.
    func mark() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if expired { return false }
        seenFlag = true
        return true
    }

    /// Timeout won. False if a token already arrived.
    func expire() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if seenFlag { return false }
        expired = true
        return true
    }

    var seen: Bool {
        lock.lock(); defer { lock.unlock() }
        return seenFlag
    }
}

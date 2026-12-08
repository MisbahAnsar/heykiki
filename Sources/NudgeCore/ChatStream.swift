import Foundation

/// HeyKiki's own chat server (holds the free.ai key). Conversational replies only; timers and the other
/// actions stay on the Mac.
public enum ChatRequest {
    public static let defaultEndpoint = URL(string: "https://www.heykiki.lol/api/chat")!
    public static let developmentEndpoint = URL(string: "http://localhost:3000/api/chat")!
    /// Give up on the cloud and use Apple's on-device model if the first token takes longer than this.
    /// free.ai's first SSE line is often 1.5–4s through /api/chat, so 2.5s always lost to Apple.
    public static let firstTokenTimeout: TimeInterval = 6

    public static func endpoint(besideVoice voice: URL) -> URL {
        VoiceRequest.serverBase(from: voice).appendingPathComponent("api/chat")
    }

    public static func body(prompt: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["prompt": prompt])) ?? Data()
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
    private struct FirstTokenTimeout: Error {}

    public static func collect(firstTokenTimeout: TimeInterval,
                               stream makeStream: @escaping @Sendable () -> AsyncThrowingStream<String, Error>) async -> String? {
        let flag = FirstTokenFlag()
        do {
            return try await withThrowingTaskGroup(of: Outcome.self) { group in
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(max(0, firstTokenTimeout) * 1_000_000_000))
                    if flag.expire() { throw FirstTokenTimeout() }
                    return .timerPassed
                }
                group.addTask {
                    var full = ""
                    do {
                        for try await part in makeStream() {
                            try Task.checkCancellation()
                            if !flag.mark() { throw FirstTokenTimeout() }
                            full += part
                        }
                    } catch {
                        if !flag.seen { throw error }
                    }
                    return .finished(full)
                }
                // The reply wins the moment it ends; the timer only matters until the first token.
                while let outcome = try await group.next() {
                    if case .finished(let full) = outcome {
                        group.cancelAll()
                        return full
                    }
                }
                return nil
            }
        } catch {
            return nil
        }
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

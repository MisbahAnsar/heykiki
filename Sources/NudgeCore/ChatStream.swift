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

import Foundation

/// Raw Cartesia PCM: 24 kHz, 16-bit little-endian, mono (`container: raw`, `pcm_s16le`).
public enum VoicePCM {
    public static let sampleRate = 24_000
    public static let bytesPerSample = 2
    /// Start playback once we have ~20 ms of audio (480 samples).
    public static let minBytesToStart = 960
    /// A successful reply is at least this long. Tiny bodies are errors, not speech.
    public static let minCompleteBytes = 200
    /// Extra silence after the last speech buffer so the engine isn't stopped while the tail is still in the output.
    public static let tailSilenceMilliseconds = 120
    public static var tailSilence: Data {
        Data(count: (sampleRate * tailSilenceMilliseconds / 1000) * bytesPerSample)
    }

    /// Cartesia's WAV container is a 44-byte header then the same PCM. Strip it so a mixed deploy still plays.
    public static func stripLeadingWavHeader(_ data: Data) -> Data {
        guard data.count >= 44, data.starts(with: Data("RIFF".utf8)) else { return data }
        return Data(data.dropFirst(44))
    }

    /// Drop a leading WAV header once `buffer` has enough bytes. Leaves raw PCM alone.
    /// Returns false while waiting for the rest of a RIFF header (keep accumulating).
    public static func consumeWavHeader(buffer: inout Data, decided: inout Bool) -> Bool {
        guard !decided else { return true }
        if buffer.count < 4 { return false }
        if !buffer.starts(with: Data("RIFF".utf8)) {
            decided = true
            return true
        }
        if buffer.count < 44 { return false }
        buffer = Data(buffer.dropFirst(44))
        decided = true
        return true
    }

    /// Pull complete 16-bit frames out of `incoming`, keeping a trailing odd byte in `leftover`.
    public static func frames(from incoming: Data, leftover: inout Data) -> Data {
        if leftover.isEmpty {
            let n = incoming.count & ~1
            if n == incoming.count { return incoming }
            leftover = incoming.suffix(incoming.count - n)
            return incoming.prefix(n)
        }
        leftover.append(incoming)
        let n = leftover.count & ~1
        let out = leftover.prefix(n)
        leftover = leftover.count > n ? Data(leftover.suffix(leftover.count - n)) : Data()
        return Data(out)
    }

    public static func duration(_ pcm: Data) -> Double {
        Double(pcm.count / bytesPerSample) / Double(sampleRate)
    }

    /// 0…1 loudness from a PCM chunk (RMS → the same dB map as AVAudioPlayer metering).
    public static func level(_ s16le: Data) -> Double {
        let n = s16le.count / bytesPerSample
        guard n > 0 else { return 0 }
        var sum = 0.0
        s16le.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            while i + 1 < bytes.count {
                let sample = Int16(bitPattern: UInt16(bytes[i]) | (UInt16(bytes[i + 1]) << 8))
                let s = Double(sample)
                sum += s * s
                i += 2
            }
        }
        let rms = sqrt(sum / Double(n))
        let db = rms > 0 ? 20 * log10(rms / 32768.0) : -160
        return VoiceLevels.fromDecibels(Float(db))
    }
}

/// Whether stopping should resume music (`onFinished`). A replace must not.
public struct VoiceSpeakGate: Equatable, Sendable {
    public var isSpeaking = false
    public var replacing = false

    public init() {}

    public mutating func beginReplace() { replacing = true }

    /// Returns true when the user (or a new listen) cut her off, so music should come back.
    public mutating func stop() -> Bool {
        let cut = isSpeaking && !replacing
        isSpeaking = false
        return cut
    }

    public mutating func beginSpeaking() {
        replacing = false
        isSpeaking = true
    }

    public mutating func finished() {
        isSpeaking = false
        replacing = false
    }
}

import Foundation

/// Detects sustained user speech over Kiki's own audio output, with an echo margin so speaker bleed
/// does not falsely interrupt her. Ported from KikiforWindows BargeIn.cs.
public struct BargeIn: Sendable {
    public static let baselineWindowMs: Int64 = 400
    public static let speechWindowMs: Int64 = 500
    public static let speechRequiredMs: Int64 = 250
    public static let maximumFrameMs: Int64 = 50
    public static let minimumThreshold: Double = 0.05
    public static let echoMinimumThreshold: Double = 0.03
    public static let baselineMultiplier: Double = 2.5
    public static let echoMargin: Double = 2.0
    public static let smoothing: Double = 0.2
    public static let audible: Double = 0.01

    private var startMs: Int64?
    private var lastMs: Int64?
    private var baseline: Double = 0
    private var speechFrames: [(endMs: Int64, durationMs: Int64)] = []

    public init() {}

    public mutating func reset() {
        startMs = nil
        lastMs = nil
        baseline = 0
        speechFrames.removeAll()
    }

    /// Feeds one microphone RMS level sample (0…1) and optional speaker output level (0…1) at `nowMs`.
    /// Returns true once sustained user speech exceeds both the noise baseline and the speaker echo margin.
    public mutating func feed(micLevel: Double, speakerLevel: Double = 0, nowMs: Int64) -> Bool {
        let start = startMs ?? nowMs
        if startMs == nil { startMs = nowMs }
        let dt = lastMs.map { max(1, min(Self.maximumFrameMs, nowMs - $0)) } ?? 20
        lastMs = nowMs

        let elapsed = nowMs - start
        if elapsed < Self.baselineWindowMs {
            baseline = baseline == 0 ? micLevel : (baseline * (1 - Self.smoothing) + micLevel * Self.smoothing)
            return false
        }

        let floorThreshold = speakerLevel >= Self.audible
            ? max(Self.echoMinimumThreshold, speakerLevel * Self.echoMargin)
            : Self.minimumThreshold
        let threshold = max(floorThreshold, baseline * Self.baselineMultiplier)

        if micLevel >= threshold {
            speechFrames.append((endMs: nowMs, durationMs: dt))
        } else {
            baseline = baseline * (1 - Self.smoothing) + micLevel * Self.smoothing
        }

        let cutoff = nowMs - Self.speechWindowMs
        speechFrames.removeAll { $0.endMs < cutoff }
        let speechMs = speechFrames.reduce(Int64(0)) { $0 + $1.durationMs }
        return speechMs >= Self.speechRequiredMs
    }
}

import Foundation

/// Turning raw audio levels into calm, lively bar heights. Pure, so the feel can be tested and tuned.
public enum VoiceLevels {
    /// Rises fast (a syllable shows at once), falls slowly (no flicker between words).
    /// `attack` / `release` are time constants in seconds; `dt` is the time since the last value.
    public static func smooth(previous: Double, input: Double, dt: TimeInterval, attack: TimeInterval = 0.05, release: TimeInterval = 0.22) -> Double {
        let x = clamp(input)
        guard dt > 0 else { return clamp(previous) }
        let tau = x > previous ? attack : release
        let k = 1 - exp(-dt / max(tau, 0.001))
        return clamp(previous + (x - previous) * k)
    }

    /// AVAudioPlayer's average power (dBFS, about -160…0) as 0…1, matching how the microphone level is scaled
    /// (-50 dB silent, -8 dB full), so listening and speaking bars look alike.
    public static func fromDecibels(_ db: Float) -> Double {
        guard db.isFinite else { return 0 }
        return clamp((Double(db) + 50) / 42)
    }

    /// Heights (0…1 of the available height) for `count` bars showing `level`: tallest in the middle, never flat,
    /// with a little per-bar variation from `phase` so a steady level still looks like a voice.
    /// `variation` is how much bars differ from each other (0.18 for a few notch bars, more for a wide waveform).
    public static func barHeights(level: Double, count: Int, phase: Double = 0, floor: Double = 0.18, variation: Double = 0.18) -> [Double] {
        guard count > 0 else { return [] }
        let l = clamp(level)
        let mid = Double(count - 1) / 2
        return (0..<count).map { i in
            let d = mid == 0 ? 0 : abs(Double(i) - mid) / mid          // 0 centre … 1 edge
            let shape = 1 - 0.45 * d * d                               // centre bars reach higher
            let v = min(0.45, max(0, variation))
            let wobble = (1 - v) + v * sin(phase * 7.3 + Double(i) * 1.9)   // 1 − 2v … 1
            return max(floor, min(1, floor + (1 - floor) * l * shape * wobble))
        }
    }

    /// Kiki's voice before (or without) real metering: a soft speech-like envelope over time, 0.25…0.75.
    public static func speakingEnvelope(at t: TimeInterval) -> Double {
        let syllable = 0.5 + 0.5 * sin(t * 2 * .pi * 3.1)
        let phrase = 0.5 + 0.5 * sin(t * 2 * .pi * 0.45 + 1.2)
        return 0.25 + 0.5 * (0.65 * syllable + 0.35 * phrase)
    }

    /// Start offsets (0…1 of one cycle) for the "thinking" shimmer: a wave travelling left to right.
    public static func shimmerOffsets(count: Int) -> [Double] {
        guard count > 1 else { return count == 1 ? [0] : [] }
        return (0..<count).map { Double($0) / Double(count) }
    }

    /// The "armed" breathing: bars rest at this share of the height and rise to `breathPeak` very slowly.
    public static let breathRest = 0.22
    public static let breathPeak = 0.42
    /// Seconds per breath. Slow on purpose: it should say "ready", not "listening".
    public static let breathPeriod: TimeInterval = 3.2

    /// How often a visible notch may redraw from levels (Hz). Above this the eye gains nothing.
    public static let maxUpdateRate = 30.0

    static func clamp(_ x: Double) -> Double { x.isFinite ? min(1, max(0, x)) : 0 }
}

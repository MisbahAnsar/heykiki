import CoreGraphics
import Foundation

/// Size of the compact listening panel (listening → transcribing → thinking). One width for all three, so the Island
/// only grows downward as words arrive and never jumps sideways when Kiki starts thinking.
public enum ListeningLayout {
    public static let width: CGFloat = 380
    /// One line of live transcript (15 pt).
    public static let lineHeight: CGFloat = 19
    /// Transcript characters per line at `width`.
    public static let perLine = 44
    public static let maxListeningLines = 3
    public static let maxThinkingLines = 2

    /// The panel's own rows (waveform 30, gaps 8 + 10, actions 22, padding) come to 2 pt less than `AISizing.chrome`
    /// plus the transcript lines, so the body height is the lines minus that difference.
    public static let bodyAdjust: CGFloat = -2

    /// Stages the listening panel draws (a typed request keeps today's card).
    public static func handles(_ s: AISnapshot) -> Bool {
        switch s.stage {
        case .listening: return !s.typing
        case .transcribing, .thinking: return true
        default: return false
        }
    }

    /// Lines of transcript the panel shows for this snapshot (at least one: the hint or "Thinking").
    public static func lines(for s: AISnapshot) -> Int {
        let cap = s.stage == .thinking ? maxThinkingLines : maxListeningLines
        let t = s.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? 1 : AISizing.lines(t, perLine: perLine, max: cap)
    }

    /// nil = let `AISizing` decide.
    public static func hint(for s: AISnapshot) -> AISizeHint? {
        guard handles(s) else { return nil }
        let text = CGFloat(lines(for: s)) * lineHeight + bodyAdjust
        // Listening for which one you want: the list stays under the words.
        if !s.listed.isEmpty { return AISizeHint(contentHeight: text + 10 + AISizing.choicesHeight(s.listed.count), width: 460) }
        return AISizeHint(contentHeight: text, width: width)
    }
}

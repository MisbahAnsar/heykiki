import CoreGraphics
import Foundation

/// How big the Island should be for what Kiki is showing right now: a short answer gets a small card, a long one a
/// bigger card, listening a slim one. Pure so it can be tested; the sizes are estimates of the text laid out at the
/// card's font sizes, with generous clamps so nothing is ever cut off (long text scrolls).
public struct AISizeHint: Equatable, Sendable {
    /// Height of the body between the header row and the buttons.
    public var contentHeight: CGFloat
    /// Overall width of the card.
    public var width: CGFloat

    public init(contentHeight: CGFloat, width: CGFloat) { self.contentHeight = contentHeight; self.width = width }
}

public enum AISizing {
    /// Header (26) + gaps and padding + buttons (26): everything in the card that isn't the body.
    public static let chrome: CGFloat = 86

    static func lines(_ text: String, perLine: Int, max cap: Int = 99) -> Int {
        var n = 0
        for para in text.split(separator: "\n", omittingEmptySubsequences: false) {
            n += Swift.max(1, Int((Double(para.count) / Double(perLine)).rounded(.up)))
        }
        return Swift.min(cap, Swift.max(1, n))
    }

    public static func hint(for s: AISnapshot) -> AISizeHint {
        switch s.stage {
        case .idle:
            return AISizeHint(contentHeight: 40, width: 420)
        case .listening where s.typing:
            return AISizeHint(contentHeight: 76, width: 470)
        case .listening, .transcribing:
            let l = s.transcript.isEmpty ? 1 : lines(s.transcript, perLine: 58, max: 3)
            return AISizeHint(contentHeight: 36 + CGFloat(l) * 16, width: 440)
        case .thinking:
            let q = lines(s.transcript, perLine: 52, max: 2)
            return AISizeHint(contentHeight: CGFloat(q) * 18 + 10 + 16, width: 440)
        case .planning, .running:
            let plan: CGFloat = s.plan.isEmpty ? 0 : 20
            let steps = CGFloat(Swift.max(1, Swift.min(5, s.steps.count)))
            return AISizeHint(contentHeight: plan + steps * 20 + 11, width: 440)
        case .needsApproval:
            guard let a = s.approval else { return AISizeHint(contentHeight: 150, width: 490) }
            let expl = CGFloat(lines(a.explanation, perLine: 70, max: 2)) * 14
            let diff = CGFloat(Swift.min(7, Swift.max(1, a.diff.count))) * 15 + 10
            let longest = a.diff.map { $0.text.count }.max() ?? 0
            return AISizeHint(contentHeight: Swift.min(200, 16 + 6 + expl + 6 + diff), width: longest > 60 ? 500 : 460)
        case .completed:
            let body = s.result?.body ?? ""
            let l = lines(body, perLine: 66)
            let h = Swift.min(150, Swift.max(22, CGFloat(l) * 15.5 + 4))
            let w: CGFloat = body.count <= 60 && !body.contains("\n") ? 400 : (body.count <= 150 ? 450 : 490)
            return AISizeHint(contentHeight: h, width: w)
        case .failed:
            let l = lines(s.errorMessage ?? "", perLine: 64, max: 5)
            return AISizeHint(contentHeight: (s.failedStep == nil ? 0 : 22) + CGFloat(l) * 15.5 + 4, width: 450)
        case .cancelled:
            return AISizeHint(contentHeight: 24, width: 400)
        }
    }
}

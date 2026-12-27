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

    /// A row of the options list, and the space between rows.
    public static let choiceRow: CGFloat = 30
    public static let choiceGap: CGFloat = 4
    public static func choicesHeight(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(n) * choiceRow + CGFloat(n - 1) * choiceGap }

    /// The row of links under an answer from the web, with the space above it.
    public static let sourceRow: CGFloat = 22
    static let sourcesHeight: CGFloat = sourceRow + 8

    static func lines(_ text: String, perLine: Int, max cap: Int = 99) -> Int {
        var n = 0
        for para in text.split(separator: "\n", omittingEmptySubsequences: false) {
            n += Swift.max(1, Int((Double(para.count) / Double(perLine)).rounded(.up)))
        }
        return Swift.min(cap, Swift.max(1, n))
    }

    /// `showAll`: the user pressed "Show more" on a very long answer.
    public static func hint(for s: AISnapshot, showAll: Bool = false) -> AISizeHint {
        if let h = ListeningLayout.hint(for: s) { return h }
        return cardHint(for: s, showAll: showAll)
    }

    /// The general AI card's size, without the listening panel (contract 5.3) taking over.
    public static func cardHint(for s: AISnapshot, showAll: Bool = false) -> AISizeHint {
        switch s.stage {
        case .idle:
            return AISizeHint(contentHeight: 40, width: 420)
        case .listening where s.typing:
            return AISizeHint(contentHeight: 76 + (s.listed.isEmpty ? 0 : choicesHeight(s.listed.count) + 8), width: 470)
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
            if let choices = s.result?.choices, !choices.isEmpty {
                let intro = CGFloat(lines(s.result?.body ?? "", perLine: 62, max: 3)) * 17
                return AISizeHint(contentHeight: intro + 8 + choicesHeight(choices.count), width: 460)
            }
            var hint = answer(s.result?.body ?? "", showAll: showAll)
            // Room for Copy / Insert / Save note, and for the Screen Recording prompt.
            if s.result?.isAnswer == true { hint.width = Swift.max(hint.width, 450) }
            if s.result?.sources.isEmpty == false {
                hint.width = Swift.max(hint.width, 450)
                hint.contentHeight += sourcesHeight
            }
            if s.result?.needsScreenAccess == true { hint.contentHeight += s.result?.screenAccessNote == nil ? 40 : 54 }
            return hint
        case .failed:
            let l = lines(s.errorMessage ?? "", perLine: 64, max: 5)
            return AISizeHint(contentHeight: (s.failedStep == nil ? 0 : 22) + CGFloat(l) * 15.5 + 4, width: 450)
        case .cancelled:
            return AISizeHint(contentHeight: 24, width: 400)
        }
    }

    /// Horizontal padding of the AI card (18 on each side).
    public static let cardPadding: CGFloat = 36
    /// Font sizes of the answer card: short replies read as Kiki speaking, longer ones as a document.
    public static let shortAnswerFont: CGFloat = 14.5
    public static let longAnswerFont: CGFloat = 12.5
    /// Tallest body asked for; the Island's max size (`IslandGeometry.maxExpandedSize`) usually clamps it first,
    /// and the rest scrolls.
    public static let maxAnswerHeight: CGFloat = 640

    /// A finished answer: short replies get a card just big enough for them; long ones a wide card whose body scrolls;
    /// very long ones open on their summary until `showAll`.
    public static func answer(_ body: String, showAll: Bool) -> AISizeHint {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return AISizeHint(contentHeight: 22, width: 400) }
        if AnswerFormatting.isShort(text) {
            let w: CGFloat = text.count <= 60 && !text.contains("\n") ? 400 : (text.count <= 150 ? 450 : 490)
            let h = AnswerFormatting.estimatedHeight(AnswerFormatting.blocks(text), width: w - cardPadding,
                                                     fontSize: shortAnswerFont, weight: TextMeasure.medium)
            return AISizeHint(contentHeight: Swift.max(22, h), width: w)
        }
        let w: CGFloat = 500
        let all = AnswerFormatting.blocks(text)
        let shown = !showAll && AnswerFormatting.needsSummary(text) ? AnswerFormatting.summary(all) : all
        let h = AnswerFormatting.estimatedHeight(shown, width: w - cardPadding - 8, fontSize: longAnswerFont)
        return AISizeHint(contentHeight: Swift.min(maxAnswerHeight, Swift.max(40, h)), width: w)
    }
}

/// When the Island follows a Kiki session on its own: while she works it shows only the closed notch's spinner (no
/// expanded "Thinking…" or step card), and it opens again for what needs the user: the answer, an approval, an error.
public enum AIIslandFollow {
    /// The expanded Island closes (and refuses to open) in this stage.
    public static func staysClosed(_ stage: AIStage?) -> Bool { stage?.isBusy == true }

    /// Moving from `was` to `now` opens the Island again.
    public static func reopens(from was: AIStage?, to now: AIStage?) -> Bool {
        guard let now, was?.isBusy == true else { return false }
        return now == .completed || now == .failed || now == .needsApproval
    }

    /// After the answer card starts opening, wait this long before Kiki's voice so the reply is on screen first.
    public static let speakAfterOpen: TimeInterval = 0.20
}

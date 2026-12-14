import CoreGraphics
import Foundation

/// One block of a Kiki answer, parsed from a small, forgiving subset of Markdown. Inline syntax (bold, italics, inline
/// code, links) stays in the text and is styled by `AnswerFormatting.inline(_:)`.
public enum AnswerBlock: Equatable, Sendable {
    var isQuote: Bool { if case .quote = self { return true } else { return false } }

    /// Lines of ordinary text. Single line breaks are kept (answers often use them on purpose).
    case paragraph(String)
    case heading(String, level: Int)
    case bullet(String, depth: Int)
    /// `number` is the label as written ("1.", "2)").
    case numbered(String, number: String, depth: Int)
    /// Fenced code, or a Markdown table (shown monospaced so its columns line up).
    case code(String, language: String?)
    case quote(String)
    case rule
}

/// Pure helpers behind the answer card: Markdown-lite blocks, the summary shown before "Show more", size estimates and
/// how long an answer stays on screen (contract 5.5).
public enum AnswerFormatting {

    // MARK: Blocks

    public static func blocks(_ text: String) -> [AnswerBlock] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [AnswerBlock] = []
        var para: [String] = []
        var quote: [String] = []
        var table: [String] = []
        func flushPara() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] }
        }
        func flushQuote() {
            if !quote.isEmpty { out.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }
        func flushTable() {
            if !table.isEmpty { out.append(.code(table.joined(separator: "\n"), language: "table")); table = [] }
        }
        func flushAll() { flushPara(); flushQuote(); flushTable() }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            i += 1

            // Fenced code: everything up to the closing fence (or the end, when it never closes) is kept verbatim.
            if let fence = codeFence(trimmed) {
                flushAll()
                let lang = String(trimmed.dropFirst(fence.count)).trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                while i < lines.count {
                    let l = lines[i]; i += 1
                    if l.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { break }
                    body.append(l)
                }
                while let last = body.last, last.trimmingCharacters(in: .whitespaces).isEmpty { body.removeLast() }
                out.append(.code(body.joined(separator: "\n"), language: lang.isEmpty ? nil : lang))
                continue
            }
            if trimmed.isEmpty { flushAll(); continue }

            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count > 1 {
                flushPara(); flushQuote(); table.append(trimmed); continue
            }
            flushTable()

            if trimmed.hasPrefix(">") {
                flushPara()
                var q = trimmed.dropFirst()
                if q.hasPrefix(" ") { q = q.dropFirst() }
                quote.append(String(q)); continue
            }
            flushQuote()

            if isRule(trimmed) { flushPara(); out.append(.rule); continue }
            if let (level, title) = heading(trimmed) { flushPara(); out.append(.heading(title, level: level)); continue }
            let depth = min(3, indent / 2)
            if let item = bullet(trimmed) { flushPara(); out.append(.bullet(item, depth: depth)); continue }
            if let (num, item) = numbered(trimmed) { flushPara(); out.append(.numbered(item, number: num, depth: depth)); continue }

            // An indented line straight after a list item continues it.
            if indent >= 2, para.isEmpty, let last = out.last {
                switch last {
                case .bullet(let t, let d): out[out.count - 1] = .bullet(t + " " + trimmed, depth: d); continue
                case .numbered(let t, let n, let d): out[out.count - 1] = .numbered(t + " " + trimmed, number: n, depth: d); continue
                default: break
                }
            }
            para.append(trimmed)
        }
        flushAll()
        return out
    }

    private static func codeFence(_ trimmed: String) -> String? {
        if trimmed.hasPrefix("```") { return "```" }
        if trimmed.hasPrefix("~~~") { return "~~~" }
        return nil
    }

    private static func isRule(_ t: String) -> Bool {
        let s = t.replacingOccurrences(of: " ", with: "")
        guard s.count >= 3, let c = s.first, c == "-" || c == "*" || c == "_" else { return false }
        return s.allSatisfy { $0 == c }
    }

    private static func heading(_ t: String) -> (Int, String)? {
        let hashes = t.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = t.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : (hashes, title)
    }

    private static func bullet(_ t: String) -> String? {
        for m in ["- ", "* ", "+ ", "• ", "– ", "· "] where t.hasPrefix(m) {
            let rest = t.dropFirst(m.count).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    private static func numbered(_ t: String) -> (String, String)? {
        let digits = t.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let after = t.dropFirst(digits.count)
        guard let mark = after.first, mark == "." || mark == ")", after.dropFirst().first == " " else { return nil }
        let rest = after.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : (String(digits) + String(mark), rest)
    }

    // MARK: Inline

    /// Inline Markdown (bold, italics, `code`, links) as an attributed string; the raw text when it can't be parsed.
    /// Runs keep `inlinePresentationIntent` / `link` so the view can style them.
    public static func inline(_ text: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: false,
                                                           interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                           failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: text, options: opts)) ?? AttributedString(text)
    }

    /// The text a reader sees (Markdown markers removed).
    public static func plain(_ text: String) -> String {
        blocks(text).map { b -> String in
            switch b {
            case .paragraph(let t), .quote(let t): return String(inline(t).characters)
            case .heading(let t, _), .bullet(let t, _): return String(inline(t).characters)
            case .numbered(let t, let n, _): return n + " " + String(inline(t).characters)
            case .code(let t, _): return t
            case .rule: return ""
            }
        }.joined(separator: "\n")
    }

    /// Text direction of a paragraph from its first strong character (Hebrew, Arabic, Syriac, Thaana, N'Ko …).
    public static func isRightToLeft(_ text: String) -> Bool {
        for u in text.unicodeScalars {
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
            default:
                if u.properties.isAlphabetic { return false }
            }
        }
        return false
    }

    // MARK: Short, long and very long answers

    /// Fits on the card as one spoken-style reply, in the larger font (the "Kiki speaking" look).
    public static func isShort(_ body: String) -> Bool {
        let breaks = body.split(separator: "\n", omittingEmptySubsequences: false).count
        return body.count <= 280 && breaks <= 4 && !body.contains("```")
    }

    /// Characters of visible text above which an answer opens as a summary with "Show more".
    public static let summaryCharThreshold = 600
    /// Estimated rows (at the long-answer width) above which an answer opens as a summary.
    public static let summaryRowThreshold = 14
    /// Characters the summary aims for.
    public static let summaryLength = 240

    public static func needsSummary(_ body: String) -> Bool {
        let b = blocks(body)
        return plainCount(b) > summaryCharThreshold || estimatedRows(b, charsPerLine: 62) > summaryRowThreshold
    }

    /// Lines of a paragraph, quote or code block the summary keeps.
    public static let summaryLines = 4

    static func plainCount(_ blocks: [AnswerBlock]) -> Int {
        blocks.reduce(0) { n, b in
            switch b {
            case .paragraph(let t), .quote(let t), .heading(let t, _), .bullet(let t, _), .numbered(let t, _, _):
                return n + inline(t).characters.count
            case .code(let t, _): return n + t.count
            case .rule: return n
            }
        }
    }

    /// The opening of a very long answer: whole blocks while they fit `maxChars`, the paragraph that doesn't fit cut at
    /// a sentence (or word) with "…", at most three list items and four code lines. Always at least one block.
    public static func summary(_ blocks: [AnswerBlock], maxChars: Int = summaryLength) -> [AnswerBlock] {
        var out: [AnswerBlock] = []
        var left = maxChars
        var items = 0
        for b in blocks {
            guard left > 0 else { break }
            switch b {
            case .paragraph(let t), .quote(let t):
                let n = inline(t).characters.count
                let lines = t.components(separatedBy: "\n")
                if n <= left && lines.count <= summaryLines { out.append(b); left -= n; continue }
                var cut = lines.count > summaryLines ? lines.prefix(summaryLines).joined(separator: "\n") : t
                cut = cut.count > left ? cutText(cut, to: left) : cut + " …"
                if case .quote = b { out.append(.quote(cut)) } else { out.append(.paragraph(cut)) }
                left = 0
            case .heading(let t, _):
                out.append(b); left -= t.count
            case .bullet(let t, _), .numbered(let t, _, _):
                guard items < 3 else { left = 0; break }
                let n = inline(t).characters.count
                if n > left && !out.isEmpty { left = 0; break }
                out.append(n <= left ? b : relabel(b, cutText(t, to: max(40, left)))); left -= n; items += 1
            case .code(let t, let lang):
                guard out.isEmpty || left > 60 else { left = 0; break }
                let lines = t.components(separatedBy: "\n")
                out.append(.code(lines.prefix(summaryLines).joined(separator: "\n") + (lines.count > summaryLines ? "\n…" : ""), language: lang))
                left = 0
            case .rule:
                continue
            }
        }
        if out.isEmpty, let first = blocks.first { out = [first] }
        return out
    }

    private static func relabel(_ b: AnswerBlock, _ text: String) -> AnswerBlock {
        switch b {
        case .bullet(_, let d): return .bullet(text, depth: d)
        case .numbered(_, let n, let d): return .numbered(text, number: n, depth: d)
        default: return b
        }
    }

    /// `text` shortened to about `limit` visible characters: at the last sentence end past a third of the way, else at
    /// the last space, else hard; "…" added when anything was dropped.
    static func cutText(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = String(text.prefix(max(1, limit)))
        let ends: [Character] = [".", "!", "?", "。", "！", "？", "؟"]
        if let i = head.lastIndex(where: { ends.contains($0) }), head.distance(from: head.startIndex, to: i) >= limit / 3 {
            return String(head[...i]) + " …"
        }
        if let s = head.lastIndex(where: { $0 == " " || $0 == "\n" }), head.distance(from: head.startIndex, to: s) >= limit / 3 {
            return String(head[..<s]).trimmingCharacters(in: .whitespaces) + "…"
        }
        return head + "…"
    }

    // MARK: Size estimates

    /// Rows the blocks take at `charsPerLine` (code is monospaced, so fewer characters fit).
    public static func estimatedRows(_ blocks: [AnswerBlock], charsPerLine: Int) -> Int {
        let cpl = max(8, charsPerLine)
        func rows(_ t: String, _ perLine: Int) -> Int {
            t.components(separatedBy: "\n").reduce(0) { $0 + max(1, Int((Double($1.count) / Double(max(4, perLine))).rounded(.up))) }
        }
        return blocks.reduce(0) { n, b in
            switch b {
            case .paragraph(let t), .quote(let t): return n + rows(String(inline(t).characters), cpl)
            case .heading(let t, _): return n + rows(t, cpl * 9 / 10)
            case .bullet(let t, let d), .numbered(let t, _, let d): return n + rows(String(inline(t).characters), cpl - 3 - 3 * d)
            case .code(let t, _): return n + rows(t, cpl * 8 / 10)
            case .rule: return n + 1
            }
        }
    }

    /// Estimated height of the blocks laid out `width` points wide at `fontSize` (the card's renderer: block gap 6,
    /// code padding 8, line spacing `lineSpacing`). Errs high, never low, so nothing is cut off; long text scrolls.
    public static func estimatedHeight(_ blocks: [AnswerBlock], width: CGFloat, fontSize: CGFloat,
                                       lineSpacing: CGFloat = 2, weight: CGFloat = TextMeasure.regular) -> CGFloat {
        guard !blocks.isEmpty else { return ceil(fontSize * 1.3) }
        // SF Pro averages about half the point size per character; 0.5 keeps the estimate on the generous side.
        let cpl = Int(width / (fontSize * 0.5))
        let line = fontSize * 1.25 + lineSpacing
        // Text rows as macOS wraps them, never fewer than the character estimate.
        func measured(_ b: AnswerBlock) -> CGFloat {
            let estimate = estimatedRows([b], charsPerLine: cpl)
            let real: Int
            switch b {
            case .paragraph(let t), .quote(let t):
                real = TextMeasure.lines(String(inline(t).characters), width: width - (b.isQuote ? 10 : 0), fontSize: fontSize, weight: weight)
            case .heading(let t, let level):
                real = TextMeasure.lines(String(inline(t).characters), width: width, fontSize: fontSize + (level <= 2 ? 1 : 0), weight: TextMeasure.semibold)
            case .bullet(let t, let d), .numbered(let t, _, let d):
                real = TextMeasure.lines(String(inline(t).characters), width: width - fontSize - 10 - CGFloat(d) * 14, fontSize: fontSize, weight: weight)
            case .code, .rule:
                real = estimate
            }
            return CGFloat(max(estimate, real))
        }
        var h: CGFloat = 0
        for b in blocks {
            let r = measured(b)
            switch b {
            case .code: h += r * ((fontSize - 1.5) * 1.25 + 1) + 16
            case .heading: h += r * (line + 2)
            case .rule: h += 9
            default: h += r * line
            }
        }
        return ceil(h + CGFloat(blocks.count - 1) * 6)
    }

    // MARK: Auto-dismiss

    /// How long a finished answer stays open: about 0.3 s per word on top of 3.5 s (≈ 200 words a minute), a little
    /// extra for code, never less than 5 s or more than 30 s. Characters count too, for text without spaces.
    public static func dismissDelay(forAnswer body: String) -> TimeInterval {
        let t = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return 4 }
        let words = t.split(whereSeparator: { $0.isWhitespace }).count
        let units = max(Double(words), Double(t.count) / 6)
        let code = Double(t.components(separatedBy: "```").count - 1) / 2
        return min(30, max(5, 3.5 + units * 0.3 + code.rounded(.down) * 2))
    }

    /// Floor for the time left after the user stops hovering or scrolling.
    public static let minimumResumeDelay: TimeInterval = 2.5
}

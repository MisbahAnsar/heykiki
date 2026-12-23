import CoreGraphics
import Foundation

/// "How old is she?" with her Wikipedia page open, "what's the price here", "where does it say the deadline": Kiki
/// reads the words in the front window (Accessibility, else on-device text recognition), answers from them and rings
/// the words that hold the answer. The reading and the answer stay on this Mac.
public struct FindRequest: Equatable, Sendable {
    /// The question as asked, for the model.
    public var question: String
    /// They said "on screen", "on this page", "here", "where does it say": the screen is meant even when the page
    /// title doesn't match.
    public var explicit: Bool

    public init(question: String, explicit: Bool) { self.question = question; self.explicit = explicit }

    /// Controls are found by name instead (PointRequest).
    private static let controls = #"\b(button|buttons|icon|menu|menus|tab|tabs|field|checkbox|check box|toggle|switch|slider|dropdown|drop down|toolbar|scroll ?bar)\b"#
    /// Reading the whole thing, or acting on it: the screen-question path.
    private static let notAFact = #"\bwhat('s| is| are)? (on|in) (my|the|this) (screen|page|window)$|\bwhat do you see\b|\b(summari[sz]e|explain|translate|rewrite|rephrase|proofread|fix|debug|describe|reply|respond|draft|tldr|mean|meaning|looking at|see on|read (it|this|that|me))\b|^(copy|paste|save|close|open|scroll|go to|click)\b"#
    /// Questions after one fact.
    private static let fact = #"^(how (old|much|many|long|tall|big|far|heavy|fast|often)|what('s| is| was| are| were| does it say| did) |whats |what [a-z]+ (is|was|are|were|does|do|did|has|have)\b|what (time|day|date|year|price|size|number|percentage|score)\b|when |who('s| is| was| wrote| made| directed| founded| owns| plays| played| won)\b|which |where ('s|is|was|were|are|did|does) .*\b(born|from|based|located|held|made|live|lives|lived|headquartered)\b|is there |are there |does it (say|mention|show)|did (he|she|they|it) )"#
    private static let place = #"\b(on|in) (the |this |my |that )?(screen|page|web ?page|site|window|document|doc|pdf|article|image|picture|screenshot|note|email)\b|\b(here|on here|over here)$"#
    private static let pointAtAnswer = #"^(find|point (at|to|out)|highlight|show me|circle) (where (it|they|he|she) (says?|mentions?|shows?)|the (answer|part|line|bit|place|spot|sentence|number|date|price|figure|total|amount)\b|(his|her|their|its) )"#
    private static let whereSays = #"\bwhere (does|do) (it|they|the (page|article|document|pdf|text)) (say|mention|show|talk about|list)\b"#
    private static let titleStop: Set<String> = ["wikipedia", "google", "search", "home", "page", "safari", "brave", "chrome", "notes", "preview", "untitled",
                                                 "about", "what", "which", "where", "when", "with", "that", "this", "there", "their", "they", "from", "have",
                                                 "does", "your", "much", "many", "long", "old", "the", "and", "for", "price", "cost", "inbox", "mail", "new", "tab"]

    /// - Parameter windowTitle: the front window's title. A plain question names what's on screen when its words are in
    ///   the title ("how old is Taylor Swift" with "Taylor Swift - Wikipedia" open).
    public static func parse(_ utterance: String, windowTitle: String? = nil) -> FindRequest? {
        let u = utterance.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^((please|so|ok|okay|um|uh|can you|could you|tell me|do you know) )+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.,")))
        guard u.count >= 6, u.count <= 160, !has(u, controls), !has(u, notAFact) else { return nil }
        let question = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        if has(u, pointAtAnswer) || has(u, whereSays) { return FindRequest(question: question, explicit: true) }
        if u.hasPrefix("find "), has(u, place) { return FindRequest(question: question, explicit: true) }
        // Any question, when it says where to look: "who said the first quote on this page?"
        if has(u, place), has(u, #"^(what|whats|who|whom|whose|when|where|which|how|is|are|does|do|did|was|were)\b"#) {
            return FindRequest(question: question, explicit: true)
        }
        guard has(u, fact) else { return nil }
        guard let title = windowTitle?.lowercased(), !title.isEmpty else { return nil }
        let titleWords = Set(words(title))
        let shared = words(u).filter { titleWords.contains($0) && $0.count >= 3 && !titleStop.contains($0) }
        // One long word is enough only from a title that says more than an app's name ("Weather").
        let named = titleWords.filter { $0.count >= 3 && !titleStop.contains($0) }
        guard shared.count >= 2 || (shared.contains(where: { $0.count >= 6 }) && named.count >= 2) else { return nil }
        return FindRequest(question: question, explicit: false)
    }

    static func words(_ s: String) -> [String] {
        s.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func has(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
}

// MARK: - The model's reply

public enum FindPrompt {
    /// Apple's on-device model holds about 4,000 tokens: what's on screen goes first, then the rest of the page.
    public static let maxText = 8_000

    public static let instructions = """
    You answer a question using only the text from the user's screen that you are given. Reply in exactly two lines, \
    each starting with its label:
    ANSWER: the answer in one short, complete sentence
    QUOTE: the shortest exact copy of the words in the text that give the answer, character for character, with digits and punctuation exactly as written
    For example:
    ANSWER: The Eiffel Tower is 330 metres tall.
    QUOTE: 330 m (1,083 ft)
    Answer the kind of thing asked: "where" wants a place, "when" a date or time, "how old" an age, "how much" an \
    amount, "who" a person or organisation. The quote must contain that thing.
    If the text does not contain the answer, reply with the single line: ANSWER: NONE
    """

    /// - Parameter title: the window's title, so "he" and "she" have someone to mean.
    public static func prompt(question: String, onScreen: String, offScreen: String, today: String, title: String? = nil) -> String {
        var text = String(onScreen.prefix(maxText))
        let room = maxText - text.count
        if room > 200, !offScreen.isEmpty { text += "\n\n[More of the page, not on screen right now]\n" + offScreen.prefix(room) }
        let window = title.map { $0.isEmpty ? "" : " The window is titled \"\($0)\"." } ?? ""
        return "Today is \(today).\(window) My question: \(question)\n\nText on my screen:\n\"\"\"\n\(text)\n\"\"\"\n\nAnswer exactly this question from the text: \(question)"
    }

    public struct Reply: Equatable, Sendable {
        public var answer: String?
        public var quote: String?
    }

    public static func parse(_ raw: String) -> Reply {
        var answer: String?, quote: String?
        for line in raw.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            if let r = t.range(of: #"^answer\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) { answer = String(t[r.upperBound...]) }
            else if let r = t.range(of: #"^quote\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) { quote = String(t[r.upperBound...]) }
            // The model sometimes leaves out the "QUOTE:" label: the line after the answer is the quote.
            else if answer != nil, quote == nil, !t.isEmpty { quote = t }
        }
        func tidy(_ s: String?) -> String? {
            guard var v = s?.trimmingCharacters(in: .whitespaces) else { return nil }
            if v.count >= 2, let f = v.first, let l = v.last, "\"“'‘".contains(f), "\"”'’".contains(l) { v = String(v.dropFirst().dropLast()) }
            v = v.trimmingCharacters(in: .whitespaces)
            return v.isEmpty || v.uppercased().hasPrefix("NONE") ? nil : v
        }
        let a = tidy(answer)
        return Reply(answer: a, quote: a == nil ? nil : tidy(quote))
    }
}

// MARK: - Finding the quote among the words on screen

/// Where a quote sits in a list of text pieces (one per Accessibility element or recognised line), read in order.
public struct NeedleHit: Equatable, Sendable {
    public enum Kind: String, Sendable { case exact, caseInsensitive, loose, number }
    /// Each piece the match touches, with the characters of that piece it covers.
    public var parts: [(piece: Int, range: Range<Int>)]
    public var kind: Kind

    public static func == (a: NeedleHit, b: NeedleHit) -> Bool {
        a.kind == b.kind && a.parts.map(\.piece) == b.parts.map(\.piece) && a.parts.map(\.range) == b.parts.map(\.range)
    }
}

public enum TextNeedle {
    /// Words that tell which "42" is meant.
    private static let cues = ["age", "aged", "born", "years", "year", "old", "price", "cost", "total", "£", "$", "€", "₹", "height", "population"]

    /// The quote, cheapest first: exact, then ignoring case, then ignoring spacing, quotes and dashes, then the number
    /// in it on its own (a whole number, never the "42" inside "1942", and only when one place is clearly meant).
    /// Then the answer itself ("Lebanon"), and last the answer's number on its own; the quote's numbers only when the
    /// answer has none, since a quote that isn't on screen may be the model's own words.
    ///
    /// - Parameter weights: how much room each piece takes on screen. When the same words are in two places, a piece
    ///   with less than half the room of the biggest one is left out (the note itself, not its line in the list).
    public static func find(_ quote: String, answer: String? = nil, in pieces: [String], weights: [Double]? = nil) -> NeedleHit? {
        let q = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !pieces.isEmpty else { return nil }
        let joined = Joined(pieces, weights: weights)
        let context = cueWords(q + " " + (answer ?? ""))
        if let hit = text(q, in: joined, pieces: pieces, cues: context) { return hit }
        if let a = answer?.trimmingCharacters(in: CharacterSet(charactersIn: " .")), a != q, a.count >= 3, a.count <= 80,
           let hit = text(a, in: joined, pieces: pieces, cues: context) { return hit }
        // "Geeta Pandey, BBC Correspondent, Delhi" over two lines of a byline: its first part.
        for s in [q, answer ?? ""] {
            let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count > 1, parts[0].count >= 5, parts[0].range(of: #"^[\d.,]+$"#, options: .regularExpression) == nil,
               let hit = text(parts[0], in: joined, pieces: pieces, cues: context) { return hit }
        }
        let digits = #"\d"#
        let numberSource = answer.map { $0.range(of: digits, options: .regularExpression) != nil ? $0 : q } ?? q
        return number(in: joined, quote: numberSource, answer: nil, cues: context)
    }

    /// A long quote (a whole paragraph) narrowed to the answer's words inside it: "Beirut" in "Born in Beirut and raised
    /// in Toronto, …", so the ring goes round the answer, not the paragraph. Nil when the quote is short or the answer
    /// isn't in it.
    public static func narrow(_ hit: NeedleHit, answer: String, in pieces: [String]) -> NeedleHit? {
        let joined = Joined(pieces)
        guard let first = hit.parts.first, let last = hit.parts.last else { return nil }
        let lo = joined.starts[first.piece] + first.range.lowerBound, hi = joined.starts[last.piece] + last.range.upperBound
        guard hi - lo > 60 else { return nil }
        let a = answer.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let parts = a.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 3 }
        for c in [a] + (parts.count > 1 ? parts : []) where c.count >= 3 {
            if let r = occurrences(c, in: joined.text, caseInsensitive: true).first(where: { $0.lowerBound >= lo && $0.upperBound <= hi }) {
                return joined.hit(r, hit.kind)
            }
        }
        // The answer's numbers in order ("828 m (2,717 ft)": the 828).
        for n in matches(#"\d[\d,.]*\d|\d"#, in: a) {
            guard let re = try? NSRegularExpression(pattern: #"(?<![\d.,])"# + NSRegularExpression.escapedPattern(for: n) + #"(?![\d]|[.,]\d)"#) else { continue }
            for m in re.matches(in: joined.text, range: NSRange(joined.text.startIndex..., in: joined.text)) {
                guard let r = Range(m.range, in: joined.text) else { continue }
                let l = joined.text.distance(from: joined.text.startIndex, to: r.lowerBound), u = l + joined.text[r].count
                if l >= lo, u <= hi { return joined.hit(l..<u, .number) }
            }
        }
        return nil
    }

    private static func text(_ q: String, in joined: Joined, pieces: [String], cues context: [String]) -> NeedleHit? {
        // A bare number goes straight to the number rules, so "42" never lands in "1942".
        if q.range(of: #"^[\d.,]+$"#, options: .regularExpression) == nil {
            if let r = pick(occurrences(q, in: joined.text, caseInsensitive: false), in: joined, quote: q, cues: context) { return joined.hit(r, .exact) }
            if let r = pick(occurrences(q, in: joined.text, caseInsensitive: true), in: joined, quote: q, cues: context) { return joined.hit(r, .caseInsensitive) }
            // Spacing aside: pages split "(age 37)" into "(", "age 37", ")" and add spaces between the pieces.
            let (lt, lmap) = loose(joined.text)
            let (lq, _) = loose(q)
            let original = Array(joined.text)
            let found = lq.count >= 4 ? occurrences(lq, in: lt, caseInsensitive: false, bounded: false).map { lmap[$0.lowerBound]..<(lmap[$0.upperBound - 1] + 1) }
                .filter { bounded($0, in: original) } : []
            if let r = pick(found, in: joined, quote: q, cues: context) { return joined.hit(r, .loose) }
            // Without its brackets or a trailing full stop: "(age 42)" for "age 42".
            let trimmed = q.trimmingCharacters(in: CharacterSet(charactersIn: "()[]\"“”'‘’.,;: "))
            if trimmed != q, trimmed.count >= 3 { return text(trimmed, in: joined, pieces: pieces, cues: context) }
        }
        return nil
    }

    /// Every place `q` appears that doesn't start or end inside a word or a number, in characters.
    static func occurrences(_ q: String, in text: String, caseInsensitive: Bool, bounded check: Bool = true) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var from = text.startIndex
        let chars = Array(text)
        while from < text.endIndex, let r = text.range(of: q, options: caseInsensitive ? .caseInsensitive : [], range: from..<text.endIndex) {
            let lo = text.distance(from: text.startIndex, to: r.lowerBound), hi = text.distance(from: text.startIndex, to: r.upperBound)
            if !check || bounded(lo..<hi, in: chars) { out.append(lo..<hi) }
            from = text.index(after: r.lowerBound)
        }
        return out
    }

    /// Doesn't start or end inside a word or a number.
    static func bounded(_ r: Range<Int>, in chars: [Character]) -> Bool {
        func word(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        let lo = r.lowerBound, hi = r.upperBound
        guard lo < hi, hi <= chars.count else { return false }
        let startOK = lo == 0 || !word(chars[lo - 1]) || !word(chars[lo])
        let endOK = hi >= chars.count || !word(chars[hi]) || !word(chars[hi - 1])
        return startOK && endOK
    }

    /// One place: the only one, a long quote's first, else the only one beside the words of the question and answer.
    private static func pick(_ all: [Range<Int>], in joined: Joined, quote: String, cues: [String]) -> Range<Int>? {
        let found = joined.biggest(all)
        guard let first = found.first else { return nil }
        if found.count == 1 || quote.count >= 16 { return first }
        return unique(found, in: joined, cues: cues)
    }

    private static func unique(_ all: [Range<Int>], in joined: Joined, cues: [String]) -> Range<Int>? {
        let found = joined.biggest(all)
        let chars = Array(joined.text.lowercased())
        func score(_ r: Range<Int>) -> Int {
            let around = String(chars[max(0, r.lowerBound - 50)..<min(chars.count, r.upperBound + 50)])
            return cues.filter { around.contains($0) }.count
        }
        let scored = found.map { ($0, score($0)) }.sorted { $0.1 > $1.1 }
        guard let top = scored.first, top.1 > 0 else { return found.count == 1 ? found[0] : nil }
        return scored.count > 1 && scored[1].1 == top.1 ? nil : top.0
    }

    private static func cueWords(_ s: String) -> [String] {
        let lower = s.lowercased()
        let named = FindRequest.words(lower).filter { $0.count >= 4 && Int($0) == nil && !["that", "this", "with", "from", "they", "their", "there", "years", "about"].contains($0) }
        return Array(Set(cues.filter { lower.contains($0) } + named))
    }

    private static func number(in joined: Joined, quote: String, answer: String?, cues: [String]) -> NeedleHit? {
        let digits = #"\d[\d,.]*\d|\d"#
        let numbers = matches(digits, in: quote)
        // One number to look for: several in the source ("born September 2, 1964, age 62") is too vague.
        guard numbers.count == 1 || Set(numbers).count == 1, let n = numbers.first else { return nil }
        let pattern = #"(?<![\d.,])"# + NSRegularExpression.escapedPattern(for: n) + #"(?![\d]|[.,]\d)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let found = re.matches(in: joined.text, range: NSRange(joined.text.startIndex..., in: joined.text)).compactMap { m -> Range<Int>? in
            guard let r = Range(m.range, in: joined.text) else { return nil }
            return joined.text.distance(from: joined.text.startIndex, to: r.lowerBound)..<joined.text.distance(from: joined.text.startIndex, to: r.upperBound)
        }
        guard !found.isEmpty, let r = unique(found, in: joined, cues: cues) else { return nil }
        return joined.hit(r, .number)
    }

    private static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }

    /// Lowercased, without spacing, straight quotes and hyphens. `map[i]`: the character in the
    /// original text that the i-th loose character came from.
    static func loose(_ s: String) -> (String, [Int]) {
        var out = "", map: [Int] = []
        for (i, ch) in s.enumerated() {
            var c = ch
            if c.isWhitespace || c == "\u{00A0}" { continue }
            switch c {
            case "“", "”", "„": c = "\""
            case "‘", "’", "′": c = "'"
            case "–", "—", "‐", "−": c = "-"
            default: break
            }
            for l in String(c).lowercased() { out.append(l); map.append(i) }
        }
        return (out, map)
    }

    /// The pieces read as one text, a space between them.
    struct Joined {
        let text: String
        let starts: [Int]
        let lengths: [Int]
        let weights: [Double]?
        init(_ pieces: [String], weights: [Double]? = nil) {
            var t = "", s: [Int] = [], l: [Int] = []
            for p in pieces { s.append(t.count); l.append(p.count); t += p + " " }
            text = t; starts = s; lengths = l
            self.weights = weights?.count == pieces.count ? weights : nil
        }
        func piece(at i: Int) -> Int? { starts.lastIndex { $0 <= i } }
        /// The places in pieces with at least half the room of the biggest one among them.
        func biggest(_ found: [Range<Int>]) -> [Range<Int>] {
            guard let weights, found.count > 1 else { return found }
            let w = found.map { piece(at: $0.lowerBound).map { weights[$0] } ?? 0 }
            let top = w.max() ?? 0
            return zip(found, w).filter { $0.1 >= top / 2 }.map(\.0)
        }
        func hit(_ r: Range<Int>, _ kind: NeedleHit.Kind) -> NeedleHit? {
            var parts: [(Int, Range<Int>)] = []
            for (i, start) in starts.enumerated() {
                let lo = max(r.lowerBound, start), hi = min(r.upperBound, start + lengths[i])
                if lo < hi { parts.append((i, (lo - start)..<(hi - start))) }
            }
            return parts.isEmpty ? nil : NeedleHit(parts: parts.map { (piece: $0.0, range: $0.1) }, kind: kind)
        }
    }
}

// MARK: - Recognised text, back on the screen

public enum OCRGeometry {
    /// A Vision box (0–1, origin at the bottom left of the picture) on screen, in Accessibility coordinates (origin at
    /// the top left of the main display), for a picture of `capture`. The picture's pixel scale doesn't matter.
    public static func screenRect(_ box: CGRect, capture: CGRect) -> CGRect {
        CGRect(x: capture.minX + box.minX * capture.width, y: capture.minY + (1 - box.maxY) * capture.height,
               width: box.width * capture.width, height: box.height * capture.height)
    }

    /// Part of a line's box for some of its characters, when the recogniser can't say: shared out by character count.
    public static func part(of line: CGRect, characters r: Range<Int>, of count: Int) -> CGRect {
        guard count > 0 else { return line }
        let w = line.width / CGFloat(count)
        return CGRect(x: line.minX + CGFloat(r.lowerBound) * w, y: line.minY, width: CGFloat(r.count) * w, height: line.height)
    }
}

// MARK: - What she says

public enum FindAnswer {
    public static func found(_ answer: String) -> String { ensureStop(answer) + " I've circled it on screen." }
    public static func notSpotted(_ answer: String, value: String?) -> String {
        let v = value.map { " (\($0))" } ?? ""
        return ensureStop(answer) + "\n\nI found the answer\(v) but couldn't spot it on screen, so I haven't circled anything."
    }
    public static func offScreen(_ answer: String) -> String {
        ensureStop(answer) + "\n\nIt's on this page but not on screen right now. Scroll and ask again, and I'll circle it."
    }
    /// Before the usual answer when the window doesn't hold it.
    public static let notOnPage = "That isn't on your screen, so I haven't circled anything."
    public static func cantRead(app: String, screenRecording: Bool) -> String {
        screenRecording
            ? "I couldn't read any text in \(app)'s window, so I can't point at an answer."
            : "\(app) doesn't show its text to other apps, and reading it from the screen needs Screen Recording for HeyKiki, so I can't point at an answer."
    }
    public static let modelFailed = "Apple's on-device model didn't answer in time, so I couldn't read the page for you. Please ask again."
    public static let needsModel = "Reading the page to point at an answer needs Apple's on-device model, which isn't available on this Mac."

    static func ensureStop(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = t.first, f.isLowercase { t = f.uppercased() + t.dropFirst() }
        guard let l = t.last else { return t }
        return ".!?)\"”".contains(l) ? t : t + "."
    }
}

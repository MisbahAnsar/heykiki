import CoreGraphics
import Foundation
import NudgeCore

/// Session 3: Island max size (contract 5.4) and answer formatting, summary, sizing and dismiss timing (contract 5.5).
func responseTests() {
    maxSizeTests()
    clampTests()
    answerBlockTests()
    answerInlineTests()
    answerSummaryTests()
    answerSizingTests()
    answerDismissTests()
    answerFitsEveryScreenTests()
    followTests()
}

/// Kiki working never shows an expanded card; the result, an approval or an error opens the Island again.
private func followTests() {
    let all: [AIStage] = [.idle, .listening, .transcribing, .thinking, .planning, .running, .needsApproval, .completed, .failed, .cancelled]
    for st in all {
        check(AIIslandFollow.staysClosed(st) == [.thinking, .planning, .running].contains(st), "follow: closed while working (\(st))")
    }
    check(!AIIslandFollow.staysClosed(nil), "follow: no session")
    for busy in [AIStage.thinking, .planning, .running] {
        check(AIIslandFollow.reopens(from: busy, to: .completed) && AIIslandFollow.reopens(from: busy, to: .failed)
              && AIIslandFollow.reopens(from: busy, to: .needsApproval), "follow: result, error and approval reopen (\(busy))")
        check(!AIIslandFollow.reopens(from: busy, to: .cancelled) && !AIIslandFollow.reopens(from: busy, to: .running),
              "follow: cancel (Esc) and more work stay closed (\(busy))")
    }
    check(!AIIslandFollow.reopens(from: .listening, to: .completed) && !AIIslandFollow.reopens(from: nil, to: .completed)
          && !AIIslandFollow.reopens(from: .completed, to: .completed), "follow: only after work")
    check(AIIslandFollow.speakAfterOpen > 0.15 && AIIslandFollow.speakAfterOpen < 0.5, "follow: voice waits until the card is opening")
}

/// Screens the Island must handle: 13", 14" and 16" notch MacBooks (default and "larger text"), notch-less Macs and
/// external displays, small and huge.
private struct TestScreen {
    let name: String
    let size: CGSize
    let notch: NotchInfo
    var visible: CGRect { CGRect(x: 0, y: 0, width: size.width, height: size.height - notch.height - 70) }
}

private let testScreens: [TestScreen] = [
    TestScreen(name: "13in", size: CGSize(width: 1470, height: 956), notch: NotchInfo(hasNotch: true, width: 198, height: 32)),
    TestScreen(name: "13in-large", size: CGSize(width: 1280, height: 832), notch: NotchInfo(hasNotch: true, width: 172, height: 32)),
    TestScreen(name: "14in", size: CGSize(width: 1512, height: 982), notch: NotchInfo(hasNotch: true, width: 185, height: 32)),
    TestScreen(name: "16in", size: CGSize(width: 1728, height: 1117), notch: NotchInfo(hasNotch: true, width: 185, height: 38)),
    TestScreen(name: "no-notch", size: CGSize(width: 1440, height: 900), notch: NotchInfo(hasNotch: false, width: 0, height: 24)),
    TestScreen(name: "external", size: CGSize(width: 2560, height: 1440), notch: NotchInfo(hasNotch: false, width: 0, height: 25)),
    TestScreen(name: "small", size: CGSize(width: 1024, height: 640), notch: NotchInfo(hasNotch: false, width: 0, height: 24)),
]

private func offset(_ style: IslandStyle, _ s: TestScreen) -> CGFloat {
    style == .attached ? 0 : (style == .floating ? s.notch.height + 8 : 8)
}

private func maxSizeTests() {
    for s in testScreens {
        for style in IslandStyle.allCases {
            let m = IslandGeometry.maxExpandedSize(style: style, screen: s.size, visible: s.visible, notch: s.notch,
                                                   topOffset: offset(style, s))
            let fit = IslandGeometry.panelFit(style: style, topOffset: offset(style, s))
            let name = "\(s.name) \(style)"
            check(m.width > 0 && m.height > 0, "max size: positive (\(name))")
            check(m.width <= fit.width && m.height <= fit.height, "max size: fits the panel with room for the shadow (\(name))")
            if !style.isSide {
                check(m.width <= IslandGeometry.maxExpandedWidth && m.width <= s.size.width * IslandGeometry.maxWidthShare + 0.5,
                      "max size: never wider than 40 % of the screen or 560 pt (\(name))")
                let below = style == .attached ? m.height - s.notch.height : m.height
                check(below <= s.size.height * IslandGeometry.maxHeightShare + 0.5, "max size: never taller than 36 % of the screen (\(name))")
                // Still room for a real answer card on every screen.
                check(m.width >= 340 && below >= 200, "max size: big enough for an answer (\(name))")
            } else {
                check(m.width >= IslandGeometry.sideCardWidth || m.width == fit.width, "max size: side card keeps its width (\(name))")
                check(m.height <= IslandGeometry.maxSideHeight && m.height <= s.visible.height, "max size: side card within the screen (\(name))")
            }
        }
    }
    // Defaults: nil offset is estimated; a screen that reports nothing falls back to the panel.
    let n14 = testScreens[2]
    check(IslandGeometry.maxExpandedSize(style: .attached, screen: n14.size, visible: n14.visible, notch: n14.notch)
          == IslandGeometry.maxExpandedSize(style: .attached, screen: n14.size, visible: n14.visible, notch: n14.notch, topOffset: 0),
          "max size: attached default offset is 0")
    let zero = IslandGeometry.maxExpandedSize(style: .floating, screen: .zero, visible: .zero, notch: n14.notch, topOffset: 40)
    check(zero.width <= IslandGeometry.maxExpandedWidth && zero.height == IslandGeometry.panelFit(style: .floating, topOffset: 40).height,
          "max size: unknown screen is limited by the panel")
    // A bigger gap leaves less room below it.
    let near = IslandGeometry.maxExpandedSize(style: .floating, screen: n14.size, visible: n14.visible, notch: n14.notch, topOffset: 30)
    let far = IslandGeometry.maxExpandedSize(style: .floating, screen: n14.size, visible: n14.visible, notch: n14.notch, topOffset: 80)
    check(far.height < near.height, "max size: a larger gap leaves less height")
}

private func clampTests() {
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
    let hints: [AISizeHint?] = [nil, AISizeHint(contentHeight: 40, width: 420), AISizeHint(contentHeight: 2000, width: 1400)]
    for s in testScreens {
        for style in IslandStyle.allCases {
            let off = offset(style, s)
            let bounds = IslandGeometry.maxExpandedSize(style: style, screen: s.size, visible: s.visible, notch: s.notch, topOffset: off)
            for p in [IslandPresentation.compact, .hovered, .expanded] {
                for c in [IslandContentKind.idle, .idleLive, .media, .mediaBump, .assistant, .aiSession, .aiApproval, .timer, .notice] {
                    for h in hints {
                        let l = IslandGeometry.layout(presentation: p, content: c, notch: s.notch, style: style,
                                                      floatingTopOffset: off, ai: h, bounds: bounds)
                        let r = IslandGeometry.islandRect(l, style: style)
                        let ws = IslandGeometry.windowSize(for: style)
                        let name = "\(s.name) \(style) \(p) \(c) \(h?.contentHeight ?? 0)"
                        check(l.size.width <= max(bounds.width, 2 * l.earRadius + 24) && l.size.height <= max(bounds.height, l.notchInset + 24),
                              "clamp: within the max size (\(name))")
                        check(r.minX >= 0 && r.minY >= 0 && r.maxX <= ws.width && r.maxY <= ws.height, "clamp: inside the panel (\(name))")
                        check(l.bottomRadius <= l.size.height / 2 + 0.01 && l.bottomRadius <= l.bodyWidth / 2 + 0.01, "clamp: radius fits (\(name))")
                    }
                }
            }
            // Hovering never shrinks, expanding never shrinks below hovered (with the max size applied).
            for c in [IslandContentKind.idle, .media, .aiSession, .timer] {
                func size(_ p: IslandPresentation) -> CGSize {
                    IslandGeometry.layout(presentation: p, content: c, notch: s.notch, style: style, floatingTopOffset: off,
                                          ai: AISizeHint(contentHeight: 400, width: 600), bounds: bounds).size
                }
                check(size(.hovered).height >= size(.compact).height, "clamp: hovering never shrinks (\(s.name) \(style) \(c))")
                if !style.isSide {
                    check(size(.expanded).height >= size(.hovered).height && size(.expanded).width >= size(.hovered).width,
                          "clamp: expanded is never smaller than hovered (\(s.name) \(style) \(c))")
                }
            }
        }
    }
    // Ordinary states are unchanged by the clamp (rule 1: preserve what works).
    for style in IslandStyle.allCases {
        for p in [IslandPresentation.compact, .hovered, .expanded] {
            for c in [IslandContentKind.idle, .media, .mediaBump, .assistant, .aiSession, .timer, .notice] {
                let a = IslandGeometry.layout(presentation: p, content: c, notch: notch, style: style, floatingTopOffset: 40)
                let b = IslandGeometry.layout(presentation: p, content: c, notch: notch, style: style, floatingTopOffset: 40,
                                              bounds: IslandGeometry.maxExpandedSize(style: style, screen: CGSize(width: 1512, height: 982),
                                                                                     visible: CGRect(x: 0, y: 0, width: 1512, height: 880),
                                                                                     notch: notch, topOffset: style == .attached ? 0 : 40))
                check(a == b, "clamp: \(style) \(p) \(c) keeps today's size on a 14-inch screen")
            }
        }
    }
    // The clamp itself.
    let l = IslandLayout(size: CGSize(width: 600, height: 400), bottomRadius: 30, earRadius: 14, topOffset: 0, notchInset: 32, wingWidth: 40)
    check(IslandGeometry.clamped(l, to: CGSize(width: 800, height: 800)) == l, "clamp: nothing to do")
    let c = IslandGeometry.clamped(l, to: CGSize(width: 500, height: 260))
    check(c.size == CGSize(width: 500, height: 260) && c.earRadius == 14 && c.notchInset == 32 && c.topOffset == 0 && c.bottomRadius == 30,
          "clamp: size only, ears and notch row kept")
    let tiny = IslandGeometry.clamped(l, to: CGSize(width: 10, height: 10))
    check(tiny.size.width >= 2 * 14 && tiny.size.height >= 32 && tiny.bottomRadius <= tiny.size.height / 2, "clamp: never squeezes away the notch row")
    let cap = IslandLayout(size: CGSize(width: 300, height: 60), bottomRadius: 30, earRadius: 0, topOffset: 30, notchInset: 0, wingWidth: 40)
    check(IslandGeometry.clamped(cap, to: CGSize(width: 300, height: 40)).bottomRadius == 20, "clamp: capsule radius follows the height")
}

private func answerBlockTests() {
    typealias B = AnswerBlock
    check(AnswerFormatting.blocks("").isEmpty && AnswerFormatting.blocks("  \n\n ").isEmpty, "answer: empty has no blocks")
    check(AnswerFormatting.blocks("Hello") == [.paragraph("Hello")], "answer: one word")
    check(AnswerFormatting.blocks("one\ntwo") == [.paragraph("one\ntwo")], "answer: single line breaks are kept")
    check(AnswerFormatting.blocks("one\n\ntwo") == [.paragraph("one"), .paragraph("two")], "answer: blank line splits paragraphs")
    check(AnswerFormatting.blocks("one\r\ntwo") == [.paragraph("one\ntwo")], "answer: CRLF")
    check(AnswerFormatting.blocks("- a\n- b\n* c\n• d") == [.bullet("a", depth: 0), .bullet("b", depth: 0), .bullet("c", depth: 0), .bullet("d", depth: 0)],
          "answer: bullets")
    check(AnswerFormatting.blocks("**Bold** start") == [.paragraph("**Bold** start")], "answer: bold at the start isn't a bullet")
    check(AnswerFormatting.blocks("1. one\n2) two\n10. ten") == [.numbered("one", number: "1.", depth: 0), .numbered("two", number: "2)", depth: 0), .numbered("ten", number: "10.", depth: 0)],
          "answer: numbered lists")
    check(AnswerFormatting.blocks("2024. was a year") == [.paragraph("2024. was a year")], "answer: a year isn't a list")
    check(AnswerFormatting.blocks("- top\n  - sub\n    - deeper") == [.bullet("top", depth: 0), .bullet("sub", depth: 1), .bullet("deeper", depth: 2)],
          "answer: nested lists")
    check(AnswerFormatting.blocks("- item\n  continues here") == [.bullet("item continues here", depth: 0)], "answer: list item continuation")
    check(AnswerFormatting.blocks("# Title\n## Sub ##") == [.heading("Title", level: 1), .heading("Sub", level: 2)], "answer: headings")
    check(AnswerFormatting.blocks("#hashtag") == [.paragraph("#hashtag")], "answer: a hashtag isn't a heading")
    check(AnswerFormatting.blocks("a\n---\nb") == [.paragraph("a"), .rule, .paragraph("b")], "answer: rule")
    check(AnswerFormatting.blocks("> quoted\n> more\nafter") == [.quote("quoted\nmore"), .paragraph("after")], "answer: quote")
    check(AnswerFormatting.blocks("Run:\n```swift\nlet x = 1\n  indented\n```\nDone.")
          == [.paragraph("Run:"), .code("let x = 1\n  indented", language: "swift"), .paragraph("Done.")], "answer: fenced code keeps indentation")
    check(AnswerFormatting.blocks("```\n- not a list\n# not a heading\n```") == [.code("- not a list\n# not a heading", language: nil)],
          "answer: nothing is parsed inside code")
    check(AnswerFormatting.blocks("```py\nprint(1)\n\n") == [.code("print(1)", language: "py")], "answer: unclosed fence runs to the end")
    check(AnswerFormatting.blocks("| a | b |\n|---|---|\n| 1 | 2 |") == [.code("| a | b |\n|---|---|\n| 1 | 2 |", language: "table")],
          "answer: tables are kept monospaced")
    let mixed = AnswerFormatting.blocks("Steps:\n1. Open it\n2. Save\n\n```\nmake\n```\nThat's all.")
    check(mixed.count == 5, "answer: mixed document")
    if mixed.count == 5, case .numbered = mixed[1], case .code = mixed[3], case .paragraph = mixed[4] {} else {
        check(false, "answer: mixed document order")
    }
    let url = "https://example.com/" + String(repeating: "verylongpathsegment", count: 20) + "?q=1&r=2"
    check(AnswerFormatting.blocks(url) == [.paragraph(url)], "answer: long URL stays one paragraph")
    check(AnswerFormatting.estimatedRows([.paragraph(url)], charsPerLine: 60) >= url.count / 60, "answer: long URL wraps onto rows")
    check(AnswerFormatting.blocks("Nice work 🎉🎉 see you") == [.paragraph("Nice work 🎉🎉 see you")], "answer: emoji text")
}

private func answerInlineTests() {
    let b = AnswerFormatting.inline("say **hello** now")
    check(String(b.characters) == "say hello now", "inline: bold markers removed")
    check(b.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true && String(b[$0.range].characters) == "hello" },
          "inline: bold run")
    let c = AnswerFormatting.inline("run `ls -la` here")
    check(c.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true }, "inline: code run")
    let l = AnswerFormatting.inline("see [the docs](https://example.com)")
    check(String(l.characters) == "see the docs" && l.runs.contains { $0.link?.absoluteString == "https://example.com" }, "inline: link")
    check(String(AnswerFormatting.inline("**unclosed").characters).contains("unclosed"), "inline: broken Markdown keeps the text")
    check(String(AnswerFormatting.inline("2 * 3 * 4").characters) == "2 * 3 * 4", "inline: lone asterisks stay")
    check(AnswerFormatting.plain("**Hi** there\n- *one*") == "Hi there\none", "plain: markers removed")
    // Direction
    check(AnswerFormatting.isRightToLeft("مرحبا، كيف حالك؟"), "rtl: Arabic")
    check(AnswerFormatting.isRightToLeft("שלום עולם"), "rtl: Hebrew")
    check(AnswerFormatting.isRightToLeft("123 – مرحبا"), "rtl: digits and dashes are neutral")
    check(!AnswerFormatting.isRightToLeft("Hello مرحبا"), "rtl: first strong letter wins")
    check(!AnswerFormatting.isRightToLeft("") && !AnswerFormatting.isRightToLeft("🎉 ok") && !AnswerFormatting.isRightToLeft("日本語"), "rtl: others are left to right")
}

private func answerSummaryTests() {
    let long = (1...40).map { "Sentence number \($0) explains one more detail of the answer." }.joined(separator: " ")
    check(long.count > 2000, "summary: fixture is a 2,000+ character answer")
    check(AnswerFormatting.needsSummary(long), "summary: 2,000 characters need one")
    let sum = AnswerFormatting.summary(AnswerFormatting.blocks(long))
    if case .paragraph(let t)? = sum.first, sum.count == 1 {
        check(t.count <= AnswerFormatting.summaryLength + 2 && t.hasSuffix("…") && t.contains("answer."), "summary: cut at a sentence")
    } else { check(false, "summary: one paragraph") }
    check(!AnswerFormatting.needsSummary("Paris."), "summary: one word doesn't")
    check(!AnswerFormatting.needsSummary("It's 3:42 pm in London, and sunny."), "summary: one line doesn't")
    check(!AnswerFormatting.needsSummary("Line one of three.\nLine two of three.\nLine three of three."), "summary: three lines don't")
    let thirty = (1...30).map { "Line \($0)" }.joined(separator: "\n")
    check(AnswerFormatting.needsSummary(thirty), "summary: 30 lines need one")
    let list = (1...10).map { "- Point \($0) with a little detail" }.joined(separator: "\n")
    let ls = AnswerFormatting.summary(AnswerFormatting.blocks("Here's the list:\n" + list))
    check(ls.count <= 4 && ls.count >= 2, "summary: list keeps the intro and at most three items")
    let code = "```\n" + (1...20).map { "line \($0)" }.joined(separator: "\n") + "\n```"
    if case .code(let t, _)? = AnswerFormatting.summary(AnswerFormatting.blocks(code)).first {
        check(t.components(separatedBy: "\n").count <= 5 && t.hasSuffix("…"), "summary: code opens on four lines")
    } else { check(false, "summary: code-only answer keeps its code") }
    for text in [long, thirty, "Here's the list:\n" + list, code, "x"] {
        let all = AnswerFormatting.blocks(text), s = AnswerFormatting.summary(all)
        check(!s.isEmpty, "summary: never empty")
        check(zip(s.dropLast(), all).allSatisfy { $0 == $1 }, "summary: a prefix of the answer")
    }
    check(AnswerFormatting.summary([]).isEmpty, "summary: nothing in, nothing out")
    // A word without spaces still gets cut.
    let blob = String(repeating: "a", count: 900)
    if case .paragraph(let t)? = AnswerFormatting.summary(AnswerFormatting.blocks(blob)).first {
        check(t.count <= AnswerFormatting.summaryLength + 1 && t.hasSuffix("…"), "summary: hard cut for text without spaces")
    } else { check(false, "summary: blob") }
}

private func answerSizingTests() {
    let empty = AISizing.answer("", showAll: false)
    check(empty.contentHeight == 22 && empty.width == 400, "sizing: empty answer is one small line")
    let word = AISizing.answer("Yes.", showAll: false)
    check(word.width == 400 && word.contentHeight >= 18 && word.contentHeight <= 30, "sizing: one word is one line")
    let three = AISizing.answer("First line here.\nSecond line here.\nThird line here.", showAll: false)
    check(three.contentHeight > word.contentHeight * 2.5, "sizing: three lines are three lines tall")
    let thirty = (1...30).map { "Line \($0)" }.joined(separator: "\n")
    let tShort = AISizing.answer(thirty, showAll: false), tAll = AISizing.answer(thirty, showAll: true)
    check(tAll.contentHeight > tShort.contentHeight, "sizing: Show more grows the card")
    check(tAll.contentHeight <= AISizing.maxAnswerHeight, "sizing: never above the cap")
    let long = String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 50)
    check(AISizing.answer(long, showAll: false).contentHeight < AISizing.answer(long, showAll: true).contentHeight, "sizing: summary is shorter than the whole")
    check(AISizing.answer(long, showAll: false) == AISizing.answer(long, showAll: false), "sizing: deterministic (no jumps)")
    // Estimates grow with the text.
    var last: CGFloat = 0
    for n in [1, 5, 20, 60] {
        let h = AnswerFormatting.estimatedHeight(AnswerFormatting.blocks(String(repeating: "word ", count: n * 10)), width: 450, fontSize: 12.5)
        check(h >= last, "sizing: height grows with length (\(n))")
        last = h
    }
    // The snapshot path uses the same rules.
    var m = TaskMachine()
    try? m.apply(.submitText("q", activeApp: nil))
    try? m.apply(.plan(summary: "", steps: [TaskStep(id: "a", title: "Answer")], provider: "x"))
    try? m.apply(.stepStarted("a", detail: ""))
    try? m.apply(.stepCompleted("a", detail: ""))
    try? m.apply(.complete(AIResult(title: "Kiki", body: thirty)))
    check(AISizing.hint(for: m.snapshot) == AISizing.answer(thirty, showAll: false)
          && AISizing.hint(for: m.snapshot, showAll: true) == AISizing.answer(thirty, showAll: true), "sizing: snapshot hint matches")
    check(AnswerFormatting.isShort("Paris is the capital of France.") && !AnswerFormatting.isShort(thirty)
          && !AnswerFormatting.isShort("Use:\n```\nls\n```") && !AnswerFormatting.isShort(long), "sizing: short answers")
}

private func answerDismissTests() {
    check(AnswerFormatting.dismissDelay(forAnswer: "") == 4, "dismiss: empty answer goes quickly")
    check(AnswerFormatting.dismissDelay(forAnswer: "Yes.") == 5, "dismiss: one word gets the minimum")
    let line = AnswerFormatting.dismissDelay(forAnswer: "It's 3:42 pm in London and it is sunny and warm today.")
    check(line > 5 && line < 10, "dismiss: one line is a few seconds")
    let para = AnswerFormatting.dismissDelay(forAnswer: String(repeating: "word ", count: 60))
    check(para > line && para < 30, "dismiss: longer answers stay longer")
    check(AnswerFormatting.dismissDelay(forAnswer: String(repeating: "word ", count: 1000)) == 30, "dismiss: capped at 30 s")
    check(AnswerFormatting.dismissDelay(forAnswer: "https://" + String(repeating: "x", count: 120)) > 5, "dismiss: text without spaces counts by characters")
    check(AnswerFormatting.dismissDelay(forAnswer: "Run\n```\nls\n```") > AnswerFormatting.dismissDelay(forAnswer: "Run ls"), "dismiss: code adds time")
    var prev: TimeInterval = 0
    for n in stride(from: 1, through: 400, by: 13) {
        let d = AnswerFormatting.dismissDelay(forAnswer: String(repeating: "w ", count: n))
        check(d >= prev && d >= 5 && d <= 30, "dismiss: monotonic and bounded (\(n))")
        prev = d
    }
    check(AnswerFormatting.minimumResumeDelay >= 2, "dismiss: a moment is left after hover or scroll")
}

/// Every test answer from the brief, on every screen and style: the card stays inside the max size and the panel, and
/// the body keeps room for at least two lines (the rest scrolls).
private func answerFitsEveryScreenTests() {
    let long = (1...40).map { "Sentence number \($0) explains one more detail of the answer." }.joined(separator: " ")
    let answers: [String] = [
        "", "Yes.", "It's 3:42 pm in London and sunny.",
        "First line here.\nSecond line here.\nThird line here.",
        (1...30).map { "Line \($0)" }.joined(separator: "\n"),
        long,
        "https://example.com/" + String(repeating: "verylongpathsegment", count: 20),
        "Try this:\n```swift\nlet x = [1, 2, 3].map { $0 * 2 }\nprint(x)\n```\nThen run it.",
        "Great job 🎉 You finished all 3 tasks 💪",
        "مرحبا! الساعة الآن الثالثة وأربعون دقيقة.",
    ]
    for s in testScreens {
        for style in IslandStyle.allCases {
            let off = offset(style, s)
            let bounds = IslandGeometry.maxExpandedSize(style: style, screen: s.size, visible: s.visible, notch: s.notch, topOffset: off)
            for text in answers {
                for showAll in [false, true] {
                    let hint = AISizing.answer(text, showAll: showAll)
                    let l = IslandGeometry.layout(presentation: .expanded, content: .aiSession, notch: s.notch, style: style,
                                                  floatingTopOffset: off, ai: hint, bounds: bounds)
                    let r = IslandGeometry.islandRect(l, style: style)
                    let ws = IslandGeometry.windowSize(for: style)
                    let name = "\(s.name) \(style) \(text.prefix(12)) all=\(showAll)"
                    check(l.size.width <= bounds.width && l.size.height <= bounds.height, "answer fits: max size (\(name))")
                    check(r.maxX <= ws.width && r.maxY <= ws.height && r.minX >= 0 && r.minY >= 0, "answer fits: panel (\(name))")
                    let chrome = style == .attached ? l.notchInset + AISizing.chrome : AISizing.chrome + 8
                    check(l.size.height - chrome >= min(hint.contentHeight, 34), "answer fits: body keeps two lines (\(name))")
                }
            }
        }
    }
}

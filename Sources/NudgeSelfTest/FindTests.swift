import CoreGraphics
import Foundation
import NudgeCore

/// "How old is she?" with her page open: which requests read the screen for an answer, how the model's quote is found
/// among the words on screen, and how a recognised line's box lands back on the screen.
func findTests() {
    let wiki = "Taylor Swift - Wikipedia"
    let found: [(String, String?, Bool)] = [
        ("how old is Taylor Swift?", wiki, false),
        ("When was Taylor Swift born", wiki, false),
        ("how old is she on this page?", nil, true),
        ("what's the price here", nil, true),
        ("what is the total on screen", nil, true),
        ("where does it say the deadline", nil, true),
        ("find the delivery date on this page", nil, true),
        ("point at her age", nil, true),
        ("highlight the answer", nil, true),
        ("show me where it says the refund policy", nil, true),
        ("who directed it, on this page", nil, true),
        ("how many albums are in this article", nil, true),
        ("what time does the flight leave, on screen?", nil, true),
        ("what's the booking reference in this note?", nil, true),
        ("what year did it open, on this page", nil, true),
        ("what time does the pool open on Saturday, in this image?", nil, true),
        ("who said the first quote on this page?", nil, true),
        ("what does this page say SwiftUI lets you do, on this page?", nil, true),
    ]
    for (said, title, explicit) in found {
        let r = FindRequest.parse(said, windowTitle: title)
        check(r != nil && r?.explicit == explicit, "find: “\(said)” (got \(String(describing: r)))")
    }
    let notFind: [(String, String?)] = [
        ("how old is Barack Obama", wiki),            // the page is about someone else
        ("how old is Taylor Swift", nil),             // no page to read: chat
        ("what time is it", wiki),
        ("where's the export button", nil),           // a control: PointRequest
        ("point at the share button", nil),
        ("what does this button do", nil),
        ("summarize this page", nil),                 // reading it all: the screen-question path
        ("explain the error on screen", nil),
        ("what am I looking at", nil),
        ("find my files", nil),
        ("find a restaurant nearby", nil),
        ("open safari", wiki),
        ("what's the weather", "Weather"),
        ("who is she", nil),
        ("what's on my screen", nil),
        ("what is on the screen", nil),
        ("what do you see on my screen", nil),
    ]
    for (said, title) in notFind {
        check(FindRequest.parse(said, windowTitle: title) == nil, "find: not “\(said)”")
    }

    // The model's reply.
    let r1 = FindPrompt.parse("ANSWER: Taylor Swift is 36 years old.\nQUOTE: (age 36)")
    check(r1.answer == "Taylor Swift is 36 years old." && r1.quote == "(age 36)", "find reply: answer and quote")
    let r2 = FindPrompt.parse("**Answer:** £1,299\n**Quote:** \"£1,299.00\"")
    check(r2.answer == "£1,299" && r2.quote == "£1,299.00", "find reply: markdown and quotes stripped")
    check(FindPrompt.parse("ANSWER: NONE").answer == nil && FindPrompt.parse("ANSWER: NONE").quote == nil, "find reply: none")
    check(FindPrompt.parse("I don't know").answer == nil, "find reply: no format")
    let r3 = FindPrompt.parse("ANSWER: 37  \n\"December 13, 1989 (age\u{00A0}37)\"")
    check(r3.answer == "37" && r3.quote == "December 13, 1989 (age\u{00A0}37)", "find reply: a quote without its label (got \(r3))")
    let p = FindPrompt.prompt(question: "how old?", onScreen: String(repeating: "a", count: 9000), offScreen: "zzz", today: "23 December 2026")
    check(p.contains("Today is 23 December 2026") && !p.contains("zzz") && p.count < 8_200, "find prompt: on-screen text capped, no room for the rest")
    let p2 = FindPrompt.prompt(question: "how old?", onScreen: "born 1989", offScreen: "zzz", today: "x")
    check(p2.contains("not on screen right now") && p2.contains("zzz"), "find prompt: the rest of the page after it")
    let p3 = FindPrompt.prompt(question: "where was he born?", onScreen: "Born Beirut", offScreen: "", today: "x", title: "Keanu Reeves - Wikipedia")
    check(p3.contains("titled \"Keanu Reeves - Wikipedia\"") && !p2.contains("titled"), "find prompt: the window's title, for he and she")

    // Exact, then case, then spacing and punctuation.
    let pieces = ["Taylor Swift", "Born", "Taylor Alison Swift", "December 13, 1989 (age 36)", "West Reading, Pennsylvania, U.S.", "Occupations", "Singer-songwriter"]
    var h = TextNeedle.find("December 13, 1989 (age 36)", in: pieces)
    check(h?.kind == .exact && h?.parts.map(\.piece) == [3] && h?.parts.first?.range == 0..<26, "needle: exact, whole piece")
    h = TextNeedle.find("(age 36)", in: pieces)
    check(h?.kind == .exact && h?.parts.first?.piece == 3 && h?.parts.first?.range == 18..<26, "needle: exact, part of a piece")
    h = TextNeedle.find("december 13, 1989", in: pieces)
    check(h?.kind == .caseInsensitive && h?.parts.first?.range == 0..<17, "needle: ignoring case")
    h = TextNeedle.find("Singer–songwriter", in: pieces)
    check(h?.kind == .loose && h?.parts.first?.piece == 6, "needle: an en dash for a hyphen")
    h = TextNeedle.find("December  13,\u{00A0}1989", in: pieces)
    check(h?.kind == .loose && h?.parts.first?.range == 0..<17, "needle: extra spacing and a no-break space")
    h = TextNeedle.find("(age 37)", in: ["Born", "December 13, 1989", "(", "age", "37", ")"])
    check(h?.kind == .loose && h?.parts.map(\.piece) == [2, 3, 4, 5], "needle: a quote split into pieces with spaces between")
    check(TextNeedle.find("Taylors wift", in: ["Taylor Swiftly"]) == nil, "needle: spacing aside, still never inside a word")
    h = TextNeedle.find("Born Taylor Alison Swift", in: pieces)
    check(h?.parts.map(\.piece) == [1, 2] && h?.parts[1].range == 0..<19, "needle: across two pieces")
    h = TextNeedle.find("age 36.", in: pieces)
    check(h?.parts.first?.piece == 3 && h?.parts.first?.range == 19..<25, "needle: a trailing full stop dropped")
    check(TextNeedle.find("Grammy Awards", in: pieces) == nil, "needle: not there")
    check(TextNeedle.find("Swift", in: ["Swift", "Taylor Swift"]) == nil, "needle: a short quote in two places is a guess")
    check(TextNeedle.find("Swift", in: ["Swift", "Taylor"])?.parts.first?.piece == 0, "needle: a short quote in one place")
    check(TextNeedle.find("Swiftly", in: ["Taylor Swift"]) == nil && TextNeedle.find("Swif", in: ["Taylor Swift"]) == nil, "needle: never inside a word")

    // The number on its own.
    let years = ["Founded 1942", "Employees 42,000", "Chief executive", "Age 42", "Revenue £1.42 bn"]
    h = TextNeedle.find("42", answer: "She is 42 years old", in: years)
    check(h?.kind == .number && h?.parts.first?.piece == 3 && h?.parts.first?.range == 4..<6, "needle: 42 beside 'age', not 1942, 42,000 or 1.42")
    h = TextNeedle.find("42 years old", answer: "She's 42", in: ["born 1942", "she is 42"])
    check(h?.kind == .number && h?.parts.first?.piece == 1, "needle: the quote's number when the quote isn't there")
    check(TextNeedle.find("42", in: ["Room 42", "Seat 42"]) == nil, "needle: two equal 42s is a guess")
    check(TextNeedle.find("42", in: ["Founded 1942", "42,000 staff"]) == nil, "needle: no whole 42")
    h = TextNeedle.find("£1,299", answer: "It costs £1,299", in: ["Was £1,499", "Now £1,299.00", "Save £200"])
    check(h != nil && h?.parts.first?.piece == 1, "needle: a price")
    h = TextNeedle.find("1,299", answer: "It costs £1,299", in: ["Model 1299", "Price: 1,299", "Ships in 2 days"])
    check(h?.parts.first?.piece == 1, "needle: digits with a comma")

    // A quote in the model's own words: the answer, never a number from the paraphrase.
    let keanu = ["Born", "Keanu Charles Reeves", "September 2, 1964 (age 62)", "Beirut, Lebanon", "Occupation", "Actor",
                 "Early life", "His family moved from Lebanon to Australia and later to New York, and then to Toronto."]
    let said = "Keanu Charles Reeves was born in , Lebanon, on September 2, 1964"
    h = TextNeedle.find(said, answer: "Lebanon", in: keanu)
    check(h?.parts.first?.piece == 3, "needle: a paraphrased quote falls back to the answer beside its words (got \(String(describing: h)))")
    check(TextNeedle.find(said, answer: "Lebanon", in: Array(keanu.prefix(3))) == nil, "needle: never the year from a paraphrase")
    h = TextNeedle.find("Keanu Charles Reeves was born on September 2, 1964, (age 62)", answer: "62", in: keanu)
    check(h?.kind == .number && h?.parts.first?.piece == 2 && h?.parts.first?.range == 23..<25, "needle: the answer's number, not the quote's year")

    // The same words twice: the note itself, not its line in the list.
    let notes = ["HeyKiki test trip plan", "Flight BA 142 departs at 7:45 am on 14 Jan…", "HeyKiki test trip plan", "Flight BA 142 departs at 7:45 am on 14 January."]
    let roomy: [Double] = [155 * 17, 155 * 17, 600 * 30, 600 * 400]
    check(TextNeedle.find("7:45 am", in: notes, weights: roomy)?.parts.first?.piece == 3, "needle: the bigger of two places")
    check(TextNeedle.find("7:45 am", in: notes) == nil, "needle: without sizes, two places is a guess")
    check(TextNeedle.find("7:45 am", in: notes, weights: [1, 1, 1, 1]) == nil, "needle: two places the same size is a guess")

    // A paragraph for a quote: the ring goes round the answer inside it.
    let para = ["Early life", "Born in Beirut and raised in Toronto, Reeves made his acting debut in the Canadian television series Hangin' In (1984)."]
    let whole = TextNeedle.find("Born in Beirut and raised in Toronto, Reeves made his acting debut in the Canadian television series Hangin' In (1984).", answer: "Beirut, Lebanon", in: para)!
    let tight = TextNeedle.narrow(whole, answer: "Beirut, Lebanon", in: para)
    check(tight?.parts.first?.piece == 1 && tight?.parts.first?.range == 8..<14, "narrow: Beirut in its paragraph (got \(String(describing: tight)))")
    let debut = TextNeedle.narrow(whole, answer: "He debuted in 1984.", in: para)
    check(debut?.kind == .number && debut?.parts.first?.range == 113..<117, "narrow: the answer's number in its paragraph (got \(String(describing: debut)))")
    check(TextNeedle.narrow(whole, answer: "Toronto, Canada", in: para)?.parts.first?.range == 29..<36, "narrow: the first part of the answer that's there")
    check(TextNeedle.narrow(TextNeedle.find("(age 36)", in: pieces)!, answer: "36", in: pieces) == nil, "narrow: a short quote stays as it is")
    check(TextNeedle.narrow(whole, answer: "Paris", in: para) == nil, "narrow: an answer not in the paragraph")

    h = TextNeedle.find("Geeta Pandey, BBC Correspondent, Delhi", answer: "Geeta Pandey, BBC Correspondent, Delhi", in: ["4 December 2025", "Geeta Pandey", "BBC Correspondent, Delhi"])
    check(h?.parts.first?.piece == 1 && h?.parts.count == 1, "needle: a byline over two lines, by its first part (got \(String(describing: h)))")
    let caption = ["The 828-metre-tall (2,717 ft) Burj Khalifa in Dubai has been the tallest building since 2009."]
    let tall = TextNeedle.narrow(TextNeedle.find(caption[0], in: caption)!, answer: "The Burj Khalifa is 828 m (2,717 ft) tall.", in: caption)
    check(tall?.parts.first?.range == 4..<7, "narrow: the answer's first number in its sentence (got \(String(describing: tall)))")

    // Recognised text back on screen.
    let capture = CGRect(x: 100, y: 50, width: 800, height: 600)
    let r = OCRGeometry.screenRect(CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.1), capture: capture)
    check(r == CGRect(x: 300, y: 50 + 0.4 * 600, width: 400, height: 60), "ocr: a box from the bottom left to the screen's top left (got \(r))")
    check(OCRGeometry.screenRect(CGRect(x: 0, y: 0, width: 1, height: 1), capture: capture) == capture, "ocr: the whole picture is the capture")
    let top = OCRGeometry.screenRect(CGRect(x: 0, y: 0.9, width: 0.1, height: 0.1), capture: CGRect(x: -1440, y: -200, width: 1440, height: 900))
    check(top.minX == -1440 && abs(top.minY - (-200)) < 0.001, "ocr: a display left of and above the main one")
    let part = OCRGeometry.part(of: CGRect(x: 10, y: 20, width: 200, height: 16), characters: 5..<10, of: 20)
    check(part == CGRect(x: 60, y: 20, width: 50, height: 16), "ocr: part of a line by its characters")

    check(FindAnswer.found("She's 36") == "She's 36. I've circled it on screen.", "find answer: found")
    check(FindAnswer.found("the budget is £1,250") == "The budget is £1,250. I've circled it on screen.", "find answer: a capital to start")
    check(FindAnswer.notSpotted("She's 36.", value: "36").contains("I found the answer (36) but couldn't spot it on screen"), "find answer: not spotted")
    check(!FindAnswer.offScreen("x").contains("circled it"), "find answer: off screen draws nothing")
}

import CoreGraphics
import Foundation
import NudgeCore

/// "Where's the export button?": what is read as a pointing request, how a control is matched, what Kiki says.
func pointTests() {
    pointParseTests()
    pointMatchTests()
    pointAnswerTests()
    pointGeometryTests()
    pointAppTests()
}

private func pointAppTests() {
    let grok = PointApp(name: "Grok Build", bundleID: "com.example.grok", running: true)
    let notes = PointApp(name: "Notes", bundleID: "com.apple.Notes", running: true)
    let terminal = PointApp(name: "Terminal", bundleID: "com.apple.Terminal", running: true)
    let safari = PointApp(name: "Safari", bundleID: "com.apple.Safari", running: true)
    let chrome = PointApp(name: "Google Chrome", bundleID: "com.google.Chrome", running: true)
    let code = PointApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode", running: false)
    let mail = PointApp(name: "Mail", bundleID: "com.apple.mail", running: false)
    let apps = [grok, notes, terminal, safari, chrome, code, mail]
    check(grok.aliases == ["grok build", "grok"] && chrome.aliases.contains("chrome") && code.aliases.contains("vs code") && !code.aliases.contains("visual"), "apps: aliases")
    let cases: [(String, String?, PointApp?)] = [
        ("where's the new chat button in grok build", "new chat", grok),
        ("Where's the new chat button in Grok Build?", "new chat", grok),
        ("where's the new chat button in grok", "new chat", grok),
        ("in Notes, where's the new note button", "new note", notes),
        ("in notes where is the new note button", "new note", notes),
        ("Terminal, where's the close button", "close", terminal),
        ("terminal where's the close button", "close", terminal),
        ("where's grok's new chat button", "new chat", grok),
        ("where's the new tab button in safari's toolbar", "new tab", safari),
        ("where's the new tab button in chrome", "new tab", chrome),
        ("what do I click to open a new window in terminal", "open a new window", terminal),
        ("where is the compose button in mail", "compose", mail),
        ("where's the run button in vs code", "run", code),
        ("where's the export button", "export", nil),
        ("where's the notes button", "notes", nil),
        ("what do I click to export in the dialog", "export", nil),
        ("where's the export button in the toolbar", "export", nil),
        ("what should I click on to print", "print", nil),
        ("where's the share button in figma", "share", PointApp(name: "Figma", running: false)),
        ("where's the new frobnicate button in grok build", "new frobnicate", grok),
    ]
    for (said, target, app) in cases {
        let r = PointRequest.parse(said, apps: apps)
        check(r?.target == target && r?.app == app, "apps: “\(said)” (got \(String(describing: r)))")
    }
    for said in ["open grok build", "where is grok build", "terminal", "is notes open", "what's in my notes", "close terminal"] {
        check(PointRequest.parse(said, apps: apps) == nil, "apps: not pointing: “\(said)”")
    }
    // Two apps answer to "grok": the one listed first (the caller lists apps with a window on screen first) wins.
    let bot = PointApp(name: "Grok Bot", bundleID: "com.example.bot", running: true)
    check(PointRequest.parse("where's grok's new chat button", apps: [grok, bot])?.app == grok, "apps: shared first word, first listed")
    check(PointRequest.parse("where's grok's new chat button", apps: [bot, grok])?.app == bot, "apps: shared first word, order decides")
    check(PointRequest.parse("where's the new chat button in grok build", apps: [bot, grok])?.app == grok, "apps: the full name beats a shared first word")
    check(PointRequest.parse("where's the compose button in mail", apps: [PointApp(name: "Mail", running: false), PointApp(name: "Mail", bundleID: "x", running: true)])?.app?.running == true,
          "apps: a running app beats an installed one by the same name")
    check(PointAnswer.miss(.appNotOpen(app: "Grok Build", installed: true)) == "Grok Build isn't open. Open it, then ask me again.", "apps: not open")
    check(PointAnswer.miss(.minimized(app: "Grok Build")).hasPrefix("Grok Build's window is minimised to the Dock") && !PointAnswer.Miss.minimized(app: "x").isNothingExposed,
          "apps: a minimised window is said plainly")
    check(PointAnswer.miss(.appNotOpen(app: "Figma", installed: false)).contains("can't find an app called Figma"), "apps: not on this Mac")
    check(PointAnswer.miss(.notFound(target: "new chat", role: .button, app: "Grok Build")) == "I couldn't find a “new chat” button in Grok Build's windows, so I'm not pointing at anything.",
          "apps: a miss says where she looked")
    check(!PointAnswer.miss(.notFound(target: "new chat", role: .button, app: "Grok Build")).contains("is open"), "apps: a miss never says the app is open")

    // Which window is read first.
    let left = CGRect(x: 0, y: 0, width: 1512, height: 982), right = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
    let a = CGRect(x: 100, y: 100, width: 600, height: 400), b = CGRect(x: 1600, y: 100, width: 800, height: 600), big = CGRect(x: 50, y: 50, width: 1400, height: 900)
    check(PointGeometry.windowOrder([a, b], focused: 0, cursorScreen: left) == [0, 1], "windows: the key window on the cursor's screen")
    check(PointGeometry.windowOrder([a, b], focused: 0, cursorScreen: right) == [1, 0], "windows: the cursor's screen beats a key window elsewhere")
    check(PointGeometry.windowOrder([a, big], focused: nil, cursorScreen: nil) == [1, 0], "windows: else the largest")
    check(PointGeometry.windowOrder([b, a], focused: 1, cursorScreen: CGRect(x: 5000, y: 0, width: 10, height: 10)) == [1, 0], "windows: else the key window")
    check(PointGeometry.windowOrder([], focused: nil, cursorScreen: left).isEmpty, "windows: none")
}

private func pointParseTests() {
    let found: [(String, String?, PointRole?, Bool)] = [
        ("Where's the export button?", "export", .button, false),
        ("where is the export button", "export", .button, false),
        ("Hey Kiki, where is the Share icon?", "share", .button, false),
        ("where is the search field", "search", .field, false),
        ("Where's the bookmarks menu?", "bookmarks", .menu, false),
        ("where is the dark mode toggle", "dark mode", .checkbox, false),
        ("tell me where the export button is", "export", .button, false),
        ("where's export on my screen", "export", nil, false),
        ("What do I click to export?", "export", nil, false),
        ("what do i click to export this", "export", nil, false),
        ("which button do I press to share", "share", .button, false),
        ("where do I click to add a bookmark", "add a bookmark", nil, false),
        ("what should I click on to print", "print", nil, false),
        ("how do I find the settings button", "settings", .button, false),
        ("show me the export button", "export", .button, false),
        ("point at the save button", "save", .button, false),
        ("point to export", "export", nil, false),
        ("What does this button do?", nil, .button, true),
        ("what does that icon do", nil, .button, true),
        ("What does the export button do?", "export", .button, true),
        ("what does the reader toggle do", "reader", .checkbox, true),
    ]
    for (said, target, role, explain) in found {
        let r = PointRequest.parse(said)
        check(r == PointRequest(target: target, role: role, explain: explain), "point: parses “\(said)” (got \(String(describing: r)))")
    }
    for said in ["where is paris", "where are my keys", "where is the nearest pizza place", "what does this word mean", "what does this code do",
                 "what does this do", "what tabs do I have open", "what should I watch tonight", "where is it", "where's the button",
                 "what do i click", "show me something funny", "explain this", "paste that into the box", "Type LGTM, shipping now",
                 "open the settings", "turn on dark mode", "where is my phone", "point", "where did I save the file",
                 "what's the weather tomorrow", "where is the eiffel tower", "how do I undo my last git commit but keep my changes?"] {
        check(PointRequest.parse(said) == nil, "point: not a pointing request: “\(said)”")
    }
    for example in KikiExamples.groups.flatMap(\.items) {
        check(PointRequest.parse(example.text) == nil, "point: example “\(example.text)” isn't read as pointing")
    }
    check(PointRequest.parse(String(repeating: "where is the export button ", count: 8)) == nil, "point: very long sentences are left alone")
}

private let toolbar = CGRect(x: 900, y: 60, width: 28, height: 28)
private func c(_ role: String, title: String? = nil, desc: String? = nil, help: String? = nil, value: String? = nil, id: String? = nil,
               menu: [String] = [], enabled: Bool = true) -> PointCandidate {
    PointCandidate(role: role, title: title, description: desc, help: help, value: value, identifier: id, frame: toolbar, menuPath: menu, enabled: enabled)
}

private func pointMatchTests() {
    let export = PointRequest(target: "export", role: .button)
    check(PointMatcher.score(export, c("AXButton", title: "Export")) >= 0.99, "match: exact title")
    check(PointMatcher.score(export, c("AXButton", desc: "export")) >= 0.99, "match: description, any case")
    check(PointMatcher.score(export, c("AXButton", title: "Export…")) >= 0.99, "match: ellipsis ignored")
    check(PointMatcher.score(export, c("AXButton", title: "Export as PDF")) >= PointMatcher.threshold, "match: longer label")
    check(PointMatcher.score(export, c("AXButton", title: "Exprot")) >= PointMatcher.threshold, "match: a typo in the label")
    check(PointMatcher.score(PointRequest(target: "exporting"), c("AXButton", title: "Export")) >= PointMatcher.threshold, "match: word forms")
    check(PointMatcher.score(export, c("AXButton", help: "Export this document")) >= PointMatcher.threshold, "match: help text")
    check(PointMatcher.score(export, c("AXButton", id: "exportButton")) >= 0.6, "match: identifier counts a little")
    check(PointMatcher.score(export, c("AXButton", title: "Import")) < PointMatcher.threshold, "match: a different word is no match")
    check(PointMatcher.score(PointRequest(target: "back"), c("AXButton", title: "Feedback")) < PointMatcher.threshold, "match: not inside another word")
    check(PointMatcher.score(export, c("AXWindow", title: "Export")) == 0, "match: never the window")
    check(PointMatcher.score(PointRequest(target: nil), c("AXButton", title: "Export")) == 0, "match: nothing to look for")
    check(PointMatcher.score(PointRequest(target: "new tab"), c("AXButton", desc: "New Tab")) > PointMatcher.score(PointRequest(target: "new tab"), c("AXButton", desc: "New Private Tab")),
          "match: the closer label wins")
    check(PointMatcher.score(PointRequest(target: "add a bookmark"), c("AXMenuItem", title: "Add Bookmark…", menu: ["Bookmarks"])) >= PointMatcher.threshold, "match: filler words")
    check(PointMatcher.score(PointRequest(target: "dark mode", role: .checkbox), c("AXCheckBox", title: "Dark Mode"))
          > PointMatcher.score(PointRequest(target: "dark mode", role: .checkbox), c("AXStaticText", value: "Dark Mode")), "match: the control beats its label")
    check(PointMatcher.score(PointRequest(target: "Ünïcode"), c("AXButton", title: "unicode")) >= 0.99, "match: accents ignored")

    // On screen beats inside a closed menu; a button beats text that says the same thing.
    let list = [c("AXMenuItem", title: "Export…", menu: ["File"]), c("AXStaticText", value: "Export"), c("AXButton", title: "Export")]
    check(PointMatcher.best(export, in: list)?.candidate.role == "AXButton", "match: the on-screen button wins")
    check(PointMatcher.best(PointRequest(target: "export as pdf"), in: [c("AXMenuItem", title: "Export as PDF…", menu: ["File"])])?.candidate.menuPath == ["File"],
          "match: a menu item when nothing on screen matches")
    check(PointMatcher.best(export, in: [c("AXButton", title: "Share"), c("AXButton", title: "Print")]) == nil, "match: no guess when nothing matches")
    check(PointMatcher.best(export, in: []) == nil, "match: nothing exposed")
    check(PointMatcher.best(PointRequest(target: "print"), in: [c("AXButton", title: "Print"), c("AXButton", title: "Print")])?.score ?? 0 >= 0.99, "match: duplicates are fine")
    check(PointMatcher.score(PointRequest(target: "open a new window"), c("AXMenuItem", title: "New Window", menu: ["Shell"])) >= PointMatcher.threshold, "match: the verb isn't in the label")
    check(PointMatcher.score(PointRequest(target: "open recent"), c("AXMenuItem", title: "Open Recent", menu: ["File"])) >= 0.9, "match: a verb that is in the label")
    let close = PointCandidate(role: "AXButton", subrole: "AXCloseButton", frame: toolbar)
    check(close.label == "Close" && PointMatcher.score(PointRequest(target: "close", role: .button), close) >= 0.95, "match: a window's close button")
    check(PointMatcher.best(PointRequest(target: "close", role: .button), in: [c("AXMenuItem", title: "Close All", menu: ["Shell"]), close])?.candidate.subrole == "AXCloseButton",
          "match: the close button beats Close All in a menu")
    check(PointMatcher.editDistance("kitten", "sitting") == 3 && PointMatcher.editDistance("", "abc") == 3 && PointMatcher.editDistance("abc", "abc") == 0, "match: edit distance")
}

private func pointAnswerTests() {
    check(PointAnswer.found(c("AXButton", title: "Export"), explain: false, app: "Safari") == "Here it is: the “Export” button. I've circled it.", "answer: found")
    check(PointAnswer.found(c("AXMenuItem", title: "Export as PDF…", menu: ["File"]), explain: false, app: "Safari")
          == "It's in the File menu: File › Export as PDF…. I've circled File.", "answer: in a closed menu")
    check(PointAnswer.found(c("AXButton", desc: "Share", help: "Share this page"), explain: true, app: "Safari") == "That's the “Share” button. It says: “Share this page”", "answer: what it does, from its help")
    check(PointAnswer.found(c("AXButton", title: "Go"), explain: true, app: "Terminal") == "That's the “Go” button, circled. Terminal doesn't describe what it does.", "answer: no description")
    check(PointAnswer.found(c("AXCheckBox", title: "Dark Mode"), explain: false, app: nil).contains("“Dark Mode” checkbox"), "answer: kind of control")
    check(PointAnswer.found(c("AXImage"), explain: false, app: nil) == "Here it is: that control. I've circled it.", "answer: unnamed")
    check(PointAnswer.found(c("AXButton", title: String(repeating: "x", count: 90)), explain: false, app: nil).contains("…"), "answer: long names are cut")
    check(PointAnswer.miss(.notTrusted).contains("Choose it for HeyKiki"), "answer: needs the chosen app")
    check(PointAnswer.miss(.nothingExposed(app: "Figma")) == "Figma doesn't show its buttons to other apps, so I can't point at them.", "answer: nothing exposed")
    check(PointAnswer.miss(.notFound(target: "export", role: nil, app: "Safari")) == "I couldn't find “export” in Safari's windows, so I'm not pointing at anything.", "answer: not found")
    check(PointAnswer.miss(.nothingUnderPointer).contains("pointer"), "answer: nothing under the pointer")
}

private func pointGeometryTests() {
    let r = PointGeometry.appKitRect(CGRect(x: 100, y: 50, width: 40, height: 20), primaryScreenHeight: 982)
    check(r == CGRect(x: 100, y: 912, width: 40, height: 20), "geometry: Accessibility to AppKit")
    check(PointGeometry.appKitRect(CGRect(x: 1600, y: -200, width: 10, height: 10), primaryScreenHeight: 982).minY == 1172, "geometry: a display above the main one")
    let ring = PointGeometry.ring(around: CGRect(x: 10, y: 10, width: 100, height: 24))
    check(ring == CGRect(x: 4, y: 4, width: 112, height: 36), "geometry: ring a little outside")
    let small = PointGeometry.ring(around: CGRect(x: 50, y: 50, width: 8, height: 8))
    check(small.width >= 30 && small.height >= 30 && abs(small.midX - 54) <= 1 && abs(small.midY - 54) <= 1, "geometry: small things get a ring you can see, centred")
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    check(PointGeometry.isPointable(CGRect(x: 0, y: 0, width: 28, height: 28), screen: screen), "geometry: a button is pointable")
    check(!PointGeometry.isPointable(CGRect(x: 0, y: 0, width: 1400, height: 900), screen: screen), "geometry: a whole page isn't")
    check(!PointGeometry.isPointable(CGRect(x: 0, y: 0, width: 1, height: 40), screen: screen), "geometry: a sliver isn't")
}

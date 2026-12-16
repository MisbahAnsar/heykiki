import Foundation
import NudgeCore

extension AISessionController {
    /// Developer: show a transcript produced from an audio file (proves on-device recognition).
    func devShowTranscript(_ text: String) {
        cancel()
        var m = TaskMachine()
        try? m.apply(.startListening(activeApp: "audio file"))
        try? m.apply(.partialTranscript(text))
        showDeveloperState(m)
    }

    // MARK: Developer previews (screenshots) - real events applied to a fresh machine.

    func devPreview(_ name: String) {
        if let body = Self.devAnswers[name] { devShowAnswer(body); return }
        if name == "answer-web" {   // looked up on the web: the links under the answer
            devShowAnswer("It's 14 degrees and cloudy in London right now, with rain from about 6 this evening.", sources: Self.devSources)
            return
        }
        if name == "screen-blind" {   // an answer given without Screen Recording: the honest note and "Turn on"
            devShowAnswer("This looks like a GitHub pull request page titled \"Fix the notch wings\".", needsScreen: true)
            return
        }
        // "<answer>-all": the same answer with "Show more" pressed.
        if name.hasSuffix("-all"), let body = Self.devAnswers[String(name.dropLast(4))] {
            devShowAnswer(body)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                NotificationCenter.default.post(name: IslandViewModel.devShowMore, object: nil)
            }
            return
        }
        cancel()
        var m = TaskMachine()
        let steps = [TaskStep(id: "pick", title: "Choose a folder"), TaskStep(id: "scan", title: "Scan files (read-only)"),
                     TaskStep(id: "ask", title: "Summarize with On-device model")]
        func go(_ e: TaskEvent) { try? m.apply(e) }
        go(.startListening(activeApp: "Xcode"))
        switch name {
        case "looking":   // the closed-notch banner while Kiki takes a picture, without taking one
            go(.finalTranscript("What's on my screen?"))
            go(.plan(summary: "Look and answer", steps: [TaskStep(id: "look", title: "Look at your screen")], provider: "Kiki"))
            go(.stepStarted("look", detail: AISnapshot.lookingDetail))
        case "looking-up":   // the same while the server searches the web
            go(.finalTranscript("What's the weather today?"))
            go(.plan(summary: "Answer your question", steps: [TaskStep(id: "answer", title: "Think it over")], provider: "Kiki"))
            go(.stepStarted("answer", detail: "Thinking…"))
            go(.stepProgress("answer", detail: AISnapshot.lookingUpDetail))
        case "listening": go(.level(0.62))
        case "typing": go(.beginTyping(activeApp: "Xcode"))
        case "transcribing": go(.level(0.48)); go(.partialTranscript("Summarize the structure of this project"))
        default:
            go(.finalTranscript("Summarize the structure of this project"))
            if name == "thinking" { break }
            go(.plan(summary: "Read the folder you pick and summarize how it's organised", steps: steps, provider: "On-device model"))
            if name == "planning" { break }
            go(.stepStarted("pick", detail: "Read-only access")); go(.stepCompleted("pick", detail: "nudge-mac"))
            go(.stepStarted("scan", detail: "Skipping .git, node_modules, secrets"))
            if name == "running" || name == "background" { break }
            go(.stepCompleted("scan", detail: "58 files · skipped .build, .git"))
            go(.stepStarted("ask", detail: "Thinking…"))
            if name == "error" { go(.stepFailed("ask", message: "Apple Intelligence is off. Turn it on in System Settings › Apple Intelligence & Siri, then press Retry.", recoverable: true)); break }
            if name == "approval" {
                let old = "# Notes\n\nBuild with scripts/build-app.sh\n"
                let new = "# Notes\n\nBuild with scripts/build-app.sh\n\n## Fix: Cannot find 'SystemLanguageModel' in scope\nAdd `import FoundationModels` and guard with `if #available(macOS 26, *)`.\n"
                go(.requestApproval(ApprovalRequest(kind: .writeFile, stepID: "ask", title: "Update KIKI_FIX.md?", subject: "KIKI_FIX.md",
                                                    explanation: "Changes an existing file (a backup is kept). +3 −0 lines.",
                                                    diff: LineDiff.diff(old: old, new: new), payload: "/tmp/KIKI_FIX.md")))
                break
            }
            go(.stepCompleted("ask", detail: "Done"))
            go(.complete(AIResult(title: "nudge-mac summary", body: "• A native macOS Dynamic Island app (Swift 6, SwiftUI + AppKit), built with SwiftPM.\n• Sources/NudgeCore: pure logic - geometry, activities, AI actions and validation.\n• Sources/HeyKiki: the app - Island window, media sources, activities, AI session.\n• Sources/NudgeSelfTest: dependency-free test runner.\n• scripts/: build, run and smoke-test helpers. Start with README.md.")))
        }
        showDeveloperState(m)
        if name != "background" { onNeedsAttention?() }
    }

    // MARK: Answer previews (heykiki://dev/ai/preview/answer-<case>): the response cases from the brief.

    /// A finished spoken-style answer, built from real events like a chat reply.
    func devShowAnswer(_ body: String, title: String = "Kiki", needsScreen: Bool = false, sources: [WebSource] = []) {
        cancel()
        var m = TaskMachine()
        func go(_ e: TaskEvent) { try? m.apply(e) }
        go(.submitText("Preview question", activeApp: "Xcode"))
        go(.plan(summary: "", steps: [TaskStep(id: "answer", title: "Answer")], provider: "On-device model"))
        go(.stepStarted("answer", detail: ""))
        go(.stepCompleted("answer", detail: ""))
        var result = AIResult(title: title, body: body)
        result.isAnswer = true
        result.sources = sources
        if needsScreen {
            result.needsScreenAccess = true
            result.screenAccessNote = ScreenPlan.blindNotice(context: ["title": "Fix the notch wings", "url": "https://github.com"])
        }
        go(.complete(result))
        showDeveloperState(m)
        onNeedsAttention?()
    }

    /// Long and short names, as they come.
    static let devSources = [
        WebSource(title: "London - BBC Weather", url: "https://www.bbc.com/weather/2643743"),
        WebSource(title: "London weather - Met Office", url: "https://weather.metoffice.gov.uk/forecast/gcpvj0v07"),
        WebSource(title: "London hourly forecast", url: "https://www.timeanddate.com/weather/uk/london/hourly"),
    ].compactMap { $0 }

    static let devAnswers: [String: String] = {
        let long = (1...40).map { "Sentence number \($0) explains one more detail of the answer, so the text keeps going." }
            .joined(separator: " ")
        return [
            "answer-empty": "",
            "answer-word": "Yes.",
            "answer-line": "It's 3:42 pm in London, and it's sunny.",
            "answer-3lines": "Your next meeting is Design review at 4 pm.\nIt's in the Blue room, with Priya and Sam.\nYou have 18 minutes to get there.",
            "answer-30lines": (1...30).map { "Line \($0): a short note that fills one row" }.joined(separator: "\n"),
            "answer-2000": String(long.prefix(2000)),
            "answer-url": "Here's the link: https://developer.apple.com/documentation/swiftui/scrollview/" + String(repeating: "averyveryverylongpathsegment/", count: 8) + "?query=notch&page=2&utm_source=heykiki",
            "answer-code": "Use a guard so it returns early:\n```swift\nguard let url = URL(string: text) else {\n    return nil\n}\nlet (data, _) = try await URLSession.shared.data(from: url)\n```\nThen call it with `await load(text)`. **Tip:** keep it on a background task.",
            "answer-emoji": "Nice work 🎉 You finished all 3 focus sessions today 💪 Time for a break ☕️",
            "answer-rtl": "مرحبا! الساعة الآن الثالثة وأربعون دقيقة مساءً، والطقس مشمس في لندن.",
            "answer-markdown": "## Three ways to speed it up\n1. **Cache** the parsed blocks.\n2. Avoid *repeated* layout passes.\n3. Use `LazyVStack` for long lists.\n\n> Measure before and after.\n\n- Short answers stay small\n  - nested points indent\n---\nThat's all.",
        ]
    }()
}

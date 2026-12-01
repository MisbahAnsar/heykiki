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

    // MARK: Developer previews (screenshots) — real events applied to a fresh machine.

    func devPreview(_ name: String) {
        cancel()
        var m = TaskMachine()
        let steps = [TaskStep(id: "pick", title: "Choose a folder"), TaskStep(id: "scan", title: "Scan files (read-only)"),
                     TaskStep(id: "ask", title: "Summarize with On-device model")]
        func go(_ e: TaskEvent) { try? m.apply(e) }
        go(.startListening(activeApp: "Xcode"))
        switch name {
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
            go(.complete(AIResult(title: "nudge-mac summary", body: "• A native macOS Dynamic Island app (Swift 6, SwiftUI + AppKit), built with SwiftPM.\n• Sources/NudgeCore: pure logic — geometry, activities, AI actions and validation.\n• Sources/HeyKiki: the app — Island window, media sources, activities, AI session.\n• Sources/NudgeSelfTest: dependency-free test runner.\n• scripts/: build, run and smoke-test helpers. Start with README.md.")))
        }
        showDeveloperState(m)
        if name != "background" { onNeedsAttention?() }
    }
}

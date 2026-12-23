import AppKit
import NudgeCore

// MARK: - "How old is she?" with her page open: Kiki answers from the words on screen and rings them

extension AISessionController {
    /// Reads the front window, answers with Apple's on-device model and rings the words that hold the answer. Nothing
    /// read here leaves the Mac. False when the model isn't there, so the question goes on to the usual answer.
    func runFind(_ ask: FindRequest, app: ContextReader.FrontApp, provider: LLMProvider, availability: ProviderAvailability) async -> Bool {
        let model = AppleOnDeviceProvider()
        guard (await model.availability()).isAvailable else {
            if ask.explicit { data.answerNote = FindAnswer.needsModel }
            return false
        }
        let question = data.utterance
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        let (said, ring) = await Self.find(ask, app: app, model: model)
        guard !Task.isCancelled else { return true }
        guard let line = said else {
            // Not on the page: the usual answer, saying so.
            data.answerNote = FindAnswer.notOnPage
            await runChat(provider: provider, availability: availability)
            return true
        }
        plan = [PlannedStep(step: TaskStep(id: "find", title: "Find it on screen"), startDetail: app.name) { s in
            if let ring { PointerOverlay.shared.show(axFrame: ring, hold: 6) }
            s.remember(question: question, answer: line)
            s.data.output = line
            var result = AIResult(title: "Kiki", body: line)
            result.isAnswer = true
            s.data.result = result
            s.answerApp = s.front
            s.data.spoken = speakAloud ? ChatPrompt.spoken(line) : ""
            return ring == nil ? "Answered" : "Circled"
        }]
        send(.plan(summary: "Find it on screen", steps: plan.map(\.step), provider: "This Mac"))
        await runSteps()
        return true
    }

    /// The model's reply, or nil when it fails or takes longer than `seconds`.
    private static func complete(_ model: AppleOnDeviceProvider, prompt: String, within seconds: Double) async -> String? {
        final class Once: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
        }
        let once = Once()
        var work: Task<Void, Never>?
        let reply: String? = await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            work = Task {
                let r = try? await model.complete(instructions: FindPrompt.instructions, prompt: prompt, maxTokens: 150)
                if once.claim() { c.resume(returning: r) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if once.claim() { c.resume(returning: nil) }
            }
        }
        if reply == nil { work?.cancel() }
        return reply
    }

    /// What she says and the box to ring. No line: the answer isn't in the window.
    private static func find(_ ask: FindRequest, app: ContextReader.FrontApp, model: AppleOnDeviceProvider) async -> (String?, CGRect?) {
        let started = Date()
        var debug: [String: Any] = ["question": ask.question, "explicit": ask.explicit, "app": app.name, "screenRecording": ScreenTextFinder.mayCapture]
        defer { debug["ms"] = Int(Date().timeIntervalSince(started) * 1000); ScreenTextFinder.lastDebug = debug }
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let screens = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: mainHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        let pid = app.pid
        let chromium = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]
            .contains(app.bundleID ?? "")
        var reading = await Task.detached { ScreenTextFinder.readText(pid: pid, screens: screens, chromium: chromium) }.value
        // Chromium builds the page's tree once asked: read again for a couple of seconds.
        // A page that's still being built (a tab just opened) keeps growing: read until it stops, about 2 s at most.
        for _ in 0..<(chromium ? 4 : 1) where reading.visibleCharacters < 200 || (chromium && reading.nodes < 3_000) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let again = await Task.detached { ScreenTextFinder.readText(pid: pid, screens: screens, chromium: chromium) }.value
            let grew = again.visibleCharacters > reading.visibleCharacters + 20
            if again.visibleCharacters > reading.visibleCharacters { reading = again }
            if !grew, reading.visibleCharacters >= 200 { break }
        }
        debug["ax"] = ["pieces": reading.pieces.count, "visibleChars": reading.visibleCharacters, "nodes": reading.nodes, "ms": reading.ms]
        // Nothing to read through Accessibility (a PDF, an image, a canvas): recognise the window's text on this Mac.
        var recognised: ScreenTextFinder.Reading?
        if reading.visibleCharacters < 200 {
            recognised = await ScreenTextFinder.recognise(pid: pid)
            debug["ocr"] = recognised.map { ["lines": $0.pieces.count, "ms": $0.ms] as [String: Any] } ?? "unavailable"
        }
        let source = (recognised?.pieces.isEmpty == false) ? recognised! : reading
        let onScreen = ScreenTextFinder.text(source.pieces.filter(\.onScreen))
        let offScreen = ScreenTextFinder.text(source.pieces.filter { !$0.onScreen })
        debug["route"] = recognised?.pieces.isEmpty == false ? "ocr" : "ax"
        guard onScreen.count >= 3 else { return (FindAnswer.cantRead(app: app.name, screenRecording: ScreenTextFinder.mayCapture), nil) }

        let f = DateFormatter()
        f.dateFormat = "d MMMM yyyy"
        let prompt = FindPrompt.prompt(question: ask.question, onScreen: onScreen, offScreen: offScreen, today: f.string(from: Date()),
                                       title: ScreenTextFinder.windowTitle(pid: pid))
        // The on-device model now and then stalls for minutes: give it a fair while, then say so.
        guard let raw = await Self.complete(model, prompt: prompt, within: 20) else {
            debug["reply"] = "(no reply from the on-device model)"
            return (FindAnswer.modelFailed, nil)
        }
        let reply = FindPrompt.parse(raw)
        debug["reply"] = Redactor.redact(String(raw.prefix(300)))
        // Hardly any words to read (an image, with no way to read it): say that, not that the answer isn't there.
        let thin = source.visibleCharacters < 200 && recognised?.pieces.isEmpty != false
        guard let answer = reply.answer else {
            return thin ? (FindAnswer.cantRead(app: app.name, screenRecording: ScreenTextFinder.mayCapture), nil) : (nil, nil)
        }
        // Without a quote, the answer itself may be the words on screen ("West Reading, Pennsylvania").
        let quote = reply.quote ?? answer

        // On screen through Accessibility, then off screen, then the window's recognised text.
        let visible = source.pieces.enumerated().filter { $0.element.onScreen }
        if let found = TextNeedle.find(quote, answer: answer, in: visible.map(\.element.text), weights: visible.map { Double($0.element.frame.width * $0.element.frame.height) }) {
            let hit = TextNeedle.narrow(found, answer: answer, in: visible.map(\.element.text)) ?? found
            var mapped = hit
            mapped.parts = hit.parts.map { (piece: visible[$0.piece].offset, range: $0.range) }
            if let box = ScreenTextFinder.box(mapped, in: source, capture: recognised?.window),
               screens.contains(where: { $0.intersects(box) }), source.window.map({ $0.intersects(box) }) ?? true {
                debug["match"] = ["kind": hit.kind.rawValue, "box": [box.minX, box.minY, box.width, box.height], "text": quote]
                return (FindAnswer.found(answer), box)
            }
        }
        if TextNeedle.find(quote, answer: answer, in: source.pieces.filter { !$0.onScreen }.map(\.text)) != nil {
            debug["match"] = ["kind": "offScreen", "text": quote]
            return (FindAnswer.offScreen(answer), nil)
        }
        if recognised == nil, let ocr = await ScreenTextFinder.recognise(pid: pid),
           let hit = TextNeedle.find(quote, answer: answer, in: ocr.pieces.map(\.text)),
           let box = ScreenTextFinder.box(hit, in: ocr, capture: ocr.window) {
            debug["match"] = ["kind": "ocr-" + hit.kind.rawValue, "box": [box.minX, box.minY, box.width, box.height], "text": quote]
            return (FindAnswer.found(answer), box)
        }
        debug["match"] = ["kind": "none", "text": quote]
        let number = quote.range(of: #"\d[\d,.]*"#, options: .regularExpression).map { String(quote[$0]) }
        return (FindAnswer.notSpotted(answer, value: number ?? (quote.count <= 40 ? quote : nil)), nil)
    }
}

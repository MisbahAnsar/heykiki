import AppKit
import NudgeCore

// MARK: - Questions about this Mac (open tabs, open apps), answered from the Mac itself

extension AISessionController {
    func runMacQuery(_ query: MacQuery) async {
        let question = data.utterance
        let speakAloud = requestWasSpoken || prefs.aiSpeakResponses
        let title: String
        switch query {
        case .openTabs: title = "Read your tabs"
        case .openApps: title = "List your open apps"
        case .activeTab, .frontApp: title = "See what's in front"
        case .watching: title = "Look for your video"
        }
        plan = [PlannedStep(step: TaskStep(id: "mac", title: title), startDetail: "This Mac") { s in
            let body: String, spoken: String
            switch query {
            case .openApps:
                let names = MacInspector.openApps()
                body = MacQuery.appsAnswer(names)
                spoken = MacQuery.appsSpoken(names)
            case .openTabs(let named):
                do {
                    let found = try await MacInspector.tabs(browser: named)
                    body = MacQuery.tabsAnswer(browser: found.browser, windows: found.windows)
                    spoken = MacQuery.tabsSpoken(browser: found.browser, count: found.windows.flatMap { $0 }.count)
                } catch let e as MacInspector.Failure {
                    throw StepFailure(message: e.message, recoverable: e.retryable)
                }
            case .activeTab(let named):
                body = await MacInspector.inFront(browser: named)
                spoken = body
            case .frontApp:
                body = MacQuery.frontAppAnswer(ContextReader.frontApp()?.name)
                spoken = body
            case .watching(let named):
                body = await MacInspector.watching(browser: named)
                spoken = body
            }
            try Task.checkCancellation()
            s.remember(question: question, answer: body)
            s.data.output = body
            var result = AIResult(title: "Kiki", body: body)
            result.isAnswer = true
            s.data.result = result
            s.answerApp = s.front
            s.data.spoken = speakAloud ? spoken : ""
            return "Done"
        }]
        send(.plan(summary: title, steps: plan.map(\.step), provider: "This Mac"))
        await runSteps()
    }
}

/// Reads what is open on this Mac. Tabs need the user's Automation permission for that browser; macOS asks the first
/// time, because the user just asked for them.
@MainActor
enum MacInspector {
    struct Failure: Error {
        let message: String
        var retryable = false
        /// macOS hasn't allowed HeyKiki to read that browser.
        var needsAccess = false
    }

    /// Browsers whose tabs can be read with AppleScript, and the word their tabs use for a title.
    private static let readable: [(bundle: String, titleKey: String)] = [
        ("com.google.Chrome", "title"), ("com.brave.Browser", "title"), ("company.thebrowser.Browser", "title"),
        ("com.microsoft.edgemac", "title"), ("com.apple.Safari", "name"), ("com.vivaldi.Vivaldi", "title"),
        ("com.operasoftware.Opera", "title"), ("org.chromium.Chromium", "title"),
    ]

    /// Apps with a Dock icon that are running now, the one you're in first. HeyKiki itself is left out.
    static func openApps() -> [String] {
        let front = ContextReader.frontApp()?.pid
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !$0.isTerminated
        }
        let sorted = apps.sorted { a, b in
            if a.processIdentifier == front { return true }
            if b.processIdentifier == front { return false }
            return (a.launchDate ?? .distantPast) < (b.launchDate ?? .distantPast)
        }
        var seen = Set<String>()
        return sorted.compactMap(\.localizedName).filter { seen.insert($0).inserted }
    }

    private struct Browser {
        let name: String
        let bundle: String
        let titleKey: String
    }

    /// The browser asked about, else the one you're in, else the first one running.
    private static func pick(_ named: String?) throws -> Browser {
        let running = NSWorkspace.shared.runningApplications
        func isRunning(_ bundle: String) -> NSRunningApplication? { running.first { $0.bundleIdentifier == bundle && !$0.isTerminated } }
        var target: (app: NSRunningApplication, titleKey: String)?
        if let named {
            if named == "Firefox" { throw Failure(message: "Firefox doesn't let other apps read its tabs. Chrome, Brave, Arc, Edge and Safari do.") }
            let short = named.replacingOccurrences(of: " Browser", with: "").replacingOccurrences(of: "Google ", with: "")
            let candidates = readable.compactMap { r in isRunning(r.bundle).map { (app: $0, titleKey: r.titleKey) } }
            target = candidates.first { ($0.app.localizedName ?? "").localizedCaseInsensitiveContains(short) }
            if target == nil { throw Failure(message: "\(short) isn't open right now.") }
        } else if let front = ContextReader.frontApp()?.bundleID, let r = readable.first(where: { $0.bundle == front }), let app = isRunning(front) {
            target = (app, r.titleKey)
        } else {
            target = readable.lazy.compactMap { r in isRunning(r.bundle).map { (app: $0, titleKey: r.titleKey) } }.first
        }
        guard let target, let bundle = target.app.bundleIdentifier else {
            throw Failure(message: "No browser I can read is open. Kiki can read tabs in Chrome, Brave, Arc, Edge and Safari.")
        }
        return Browser(name: target.app.localizedName ?? "your browser", bundle: bundle, titleKey: target.titleKey)
    }

    /// Runs a script in a browser. macOS may ask the user to allow it, because they just asked for this.
    private static func run(_ source: String, in browser: Browser) async throws -> String {
        let result: Result<String, AppleScriptFailure> = await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(source, target: browser.bundle, allowPrompt: true) { c.resume(returning: $0) }
        }
        switch result {
        case .success(let out): return out
        case .failure(let e) where e.isPermissionDenied || e.needsConsent:
            throw Failure(message: "I need your OK to read \(browser.name)'s tabs. Turn on \(browser.name) for HeyKiki in System Settings › Privacy & Security › Automation, then ask again.", needsAccess: true)
        case .failure:
            throw Failure(message: "\(browser.name) didn't answer. Try again in a moment.", retryable: true)
        }
    }

    /// The tab titles by window.
    static func tabs(browser named: String?) async throws -> (browser: String, windows: [[String]]) {
        let browser = try pick(named)
        let out = try await run("""
        tell application id "\(browser.bundle)"
            set out to ""
            repeat with w in windows
                set out to out & "@@WINDOW@@" & linefeed
                repeat with t in tabs of w
                    set out to out & (\(browser.titleKey) of t) & linefeed
                end repeat
            end repeat
            return out
        end tell
        """, in: browser)
        let windows = out.components(separatedBy: "@@WINDOW@@").map { chunk in
            chunk.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }.filter { !$0.isEmpty }
        return (browser.name, windows)
    }

    /// The tab showing in the browser's front window. Nil: no window is open.
    private static func activePage(in browser: Browser) async throws -> MacQuery.Page? {
        MacQuery.Page(scriptOutput: try await run(MacQuery.activeTabScript(bundle: browser.bundle, titleKey: browser.titleKey), in: browser))
    }

    /// One line for "what tab am I on" and "what's on my screen": the tab when a browser is in front, else the app.
    static func inFront(browser named: String? = nil) async -> String {
        let front = ContextReader.frontApp()
        if named == nil {
            guard let front, let bundle = front.bundleID, readable.contains(where: { $0.bundle == bundle }) else { return MacQuery.frontAppAnswer(front?.name) }
        }
        do {
            let browser = try pick(named)
            return MacQuery.activeTabAnswer(try await activePage(in: browser), browser: browser.name)
        } catch let e as Failure {
            // The app in front is known anyway; only which tab isn't.
            if named == nil { return MacQuery.frontAppAnswer(front?.name) + (e.needsAccess ? " " + e.message : "") }
            return e.message
        } catch { return MacQuery.frontAppAnswer(front?.name) }
    }

    /// "What was I watching?": the tab in front if it is a video, else the videos open in the other tabs. Never a web search.
    static func watching(browser named: String?) async -> String {
        do {
            let browser = try pick(named)
            let isFront = ContextReader.frontApp()?.bundleID == browser.bundle
            let active = try await activePage(in: browser)
            let all = try await run(MacQuery.allPagesScript(bundle: browser.bundle, titleKey: browser.titleKey), in: browser)
            return MacQuery.watchingAnswer(front: isFront ? active : nil, others: MacQuery.pages(scriptOutput: all), browser: browser.name)
        } catch let e as Failure { return e.message } catch { return "I couldn't look at your tabs. Try again in a moment." }
    }
}

import AppKit
import NudgeCore

extension AISessionController {
    // MARK: Steps per action

    func steps(for kind: ActionKind, provider: LLMProvider) -> [PlannedStep] {
        let app = front?.name ?? "the front app"
        var out: [PlannedStep] = []
        let remote = !provider.kind.isLocal
        func review(_ prompt: @escaping @MainActor (AISessionController) -> String) -> PlannedStep {
            PlannedStep(step: TaskStep(id: "review", title: "Review what will be sent"), startDetail: "To \(provider.destination)") { s in
                try await s.confirmSend(prompt(s), to: provider)
            }
        }
        switch kind {
        case .explainSelection, .explainClipboard:
            let fromClipboard = kind == .explainClipboard
            out.append(PlannedStep(step: TaskStep(id: "read", title: fromClipboard ? "Read copied text" : "Read selected text"),
                                   startDetail: fromClipboard ? "Clipboard (you asked)" : "From \(app)") { s in try await s.readInput(kind) })
            let prompt: @MainActor (AISessionController) -> String = { s in "Text:\n" + Redactor.redact(s.data.action?.input ?? "") }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Explain with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.explain, prompt: prompt(s))
                s.data.result = AIResult(title: fromClipboard ? "Copied text, explained" : "Selection, explained",
                                         body: reply.trimmingCharacters(in: .whitespacesAndNewlines))
                return "Done"
            })
        case .summarizeFolder:
            out.append(PlannedStep(step: TaskStep(id: "pick", title: "Choose a folder"), startDetail: "Read-only access") { s in try await s.pickFolder() })
            out.append(PlannedStep(step: TaskStep(id: "scan", title: "Scan files (read-only)"), startDetail: "Skipping .git, node_modules, secrets") { s in
                try await s.scanFolder()
            })
            let prompt: @MainActor (AISessionController) -> String = { s in s.data.folder?.promptText() ?? "" }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Summarize with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.summarize, prompt: prompt(s))
                let f = s.data.folder
                var footer = ""
                if let f {
                    footer = "\n\n- Read \(f.fileCount) files in \(f.directoryCount) folders (read-only)."
                    if !f.skippedDirectories.isEmpty { footer += " Skipped \(f.skippedDirectories.sorted().joined(separator: ", "))." }
                    if f.skippedSecrets > 0 { footer += " Ignored \(f.skippedSecrets) secret-looking file\(f.skippedSecrets == 1 ? "" : "s")." }
                }
                s.data.result = AIResult(title: "\(f?.rootName ?? "Folder") summary", body: reply.trimmingCharacters(in: .whitespacesAndNewlines) + footer)
                return "Done"
            })
        case .diagnoseError:
            out.append(PlannedStep(step: TaskStep(id: "read", title: "Read the error"), startDetail: "Text you provided") { s in try await s.readInput(kind) })
            let prompt: @MainActor (AISessionController) -> String = { s in
                var p = "Error:\n" + Redactor.redact(s.data.action?.input ?? "")
                // The project outline only goes along when the error is about that project: a file it names is in there.
                if let root = s.projectForDraft, s.isAboutProject(root), let sum = try? FolderScanner.scan(root, maxDepth: 2) {
                    p += "\n\nProject outline:\n" + sum.promptText(maxChars: 1_500)
                }
                return p
            }
            if remote { out.append(review(prompt)) }
            out.append(PlannedStep(step: TaskStep(id: "ask", title: "Diagnose with \(provider.displayName)"), startDetail: "Thinking…") { s in
                let reply = try await provider.complete(instructions: Prompts.diagnose, prompt: prompt(s))
                let d = DiagnosisReply.parse(reply)
                s.data.diagnosis = d
                var body = d.diagnosis
                if !d.fix.isEmpty { body += "\n\nFix:\n" + d.fix }
                s.data.result = AIResult(title: "Diagnosis", body: body)
                return "Done"
            })
            // A fix note is only offered when asked for ("write up a fix", "save a note"); a plain "what does this error mean" just answers.
            if projectForDraft != nil, ["fix", "write", "save", "note", "draft", "kiki_fix"].contains(where: { data.utterance.lowercased().contains($0) }) {
                out.append(PlannedStep(step: TaskStep(id: "write", title: "Write a draft fix note (needs approval)"), startDetail: "Preparing diff") { s in
                    try await s.writeDraft()
                })
            }
        case .writeDraftFile, .deleteFile, .runShell:
            break
        }
        return out
    }

    /// Project the user already chose (folder picker) - the only place a draft may be written.
    var projectForDraft: URL? {
        if let o = devProjectOverride { return o }
        guard let p = prefs.aiLastProject, !p.isEmpty else { return nil }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue ? URL(fileURLWithPath: p) : nil
    }

    func isAboutProject(_ root: URL) -> Bool {
        if ["project", "folder", "repo", "codebase"].contains(where: data.utterance.lowercased().contains) { return true }
        return ErrorText.files(in: data.action?.input ?? "").contains { name in
            let path = name.hasPrefix("/") ? name : root.appendingPathComponent(name).path
            return path.hasPrefix(root.path) && FileManager.default.fileExists(atPath: path)
        }
    }

    // MARK: Step bodies

    private func readInput(_ kind: ActionKind) async throws -> String {
        var ctx = data.context
        let app = front?.name ?? "the front app"
        if kind == .explainClipboard || (kind == .diagnoseError && ctx.clipboardConsent) {
            if ctx.clipboardConsent { ctx.clipboardText = ContextReader.clipboardText() }
        }
        if kind == .explainSelection || (kind == .diagnoseError && ctx.pastedText == nil && !ErrorText.looksLikeError(ctx.utterance) && ctx.clipboardText == nil) {
            if let pid = front?.pid {
                switch await ContextReader.selection(pid: pid, bundleID: front?.bundleID) {
                case .text(let t): ctx.selectedText = t
                case .notTrusted:
                    if kind == .explainSelection {
                        ContextReader.promptForAccessibility()
                        throw StepFailure(message: "HeyKiki needs Accessibility access to read selected text. Allow HeyKiki in System Settings › Privacy & Security › Accessibility, then press Retry - or copy the text and say “explain what I copied”.", recoverable: true)
                    }
                case .empty, .unsupported:
                    if kind == .explainSelection {
                        throw StepFailure(message: "No selected text found in \(app). Select some text and press Retry, or copy it and say “explain what I copied”.", recoverable: true)
                    }
                }
            } else if kind == .explainSelection {
                throw StepFailure(message: "Couldn't tell which app you were in. Select text in an app, then press Retry.", recoverable: true)
            }
        }
        data.context = ctx
        let action = try ActionValidator.validate(ActionProposal(action: kind.rawValue), context: ctx).get()
        data.action = action
        let n = action.input?.count ?? 0
        return "\(n) character\(n == 1 ? "" : "s")"
    }

    private func pickFolder() async throws -> String {
        let url: URL?
        if let o = devProjectOverride { url = o } else { url = await chooseFolder() }
        try Task.checkCancellation()
        guard let url else { throw StepFailure(message: "No folder chosen. Press Retry to pick one.", recoverable: true) }
        data.context.projectRoot = url
        prefs.aiLastProject = url.path
        data.action = try ActionValidator.validate(ActionProposal(action: ActionKind.summarizeFolder.rawValue), context: data.context).get()
        return url.lastPathComponent
    }

    private func chooseFolder() async -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Summarize"
        p.message = "Choose a project folder. Kiki reads it read-only and skips .git, node_modules and secret files."
        if let last = prefs.aiLastProject { p.directoryURL = URL(fileURLWithPath: last) }
        openPanel = p
        NSApp.activate(ignoringOtherApps: true)
        let r = await withCheckedContinuation { (c: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            p.begin { c.resume(returning: $0) }
        }
        openPanel = nil
        return r == .OK ? p.url : nil
    }

    private func scanFolder() async throws -> String {
        guard let root = data.context.projectRoot else { throw ActionValidationError.needsProject }
        let job = Task.detached(priority: .userInitiated) { try FolderScanner.scan(root) }
        let summary = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        data.folder = summary
        var d = "\(summary.fileCount) files"
        if !summary.skippedDirectories.isEmpty { d += " · skipped \(summary.skippedDirectories.prefix(3).joined(separator: ", "))" }
        return d
    }

    func confirmSend(_ prompt: String, to provider: LLMProvider, stepID: String = "review") async throws -> String {
        let preview = String(prompt.prefix(1_800)) + (prompt.count > 1_800 ? "\n…" : "")
        let req = ApprovalRequest(kind: .sendContext, stepID: stepID, title: "Send this to \(provider.destination)?",
                                  subject: provider.destination,
                                  explanation: "This provider is not on your Mac. Only the text below (secrets redacted) will be sent.",
                                  diff: preview.components(separatedBy: "\n").map { DiffLine(.context, $0) }, payload: preview)
        guard try await awaitApproval(req) else { throw Aborted() }
        return "Approved"
    }

    private func writeDraft() async throws -> String {
        guard let root = projectForDraft else { throw ActionValidationError.needsProject }
        let d = data.diagnosis ?? DiagnosisReply(diagnosis: data.result?.body ?? "", fix: "", draftPath: nil, draft: nil)
        // Draft notes are markdown only, at the project root - never source edits applied blindly,
        // and never an overwrite of one of the user's own notes (only our KIKI_FIX.md is updated, with a backup).
        var rel = (d.draftPath.map { ($0 as NSString).lastPathComponent } ?? "").trimmingCharacters(in: .whitespaces)
        if !rel.lowercased().hasSuffix(".md") || rel.hasPrefix(".") { rel = "KIKI_FIX.md" }
        if rel != "KIKI_FIX.md", FileManager.default.fileExists(atPath: root.appendingPathComponent(rel).path) { rel = "KIKI_FIX.md" }
        let content = d.draftNote(errorText: Redactor.redact(data.action?.input ?? ""))
        var ctx = data.context
        ctx.projectRoot = root
        let action = try ActionValidator.validate(ActionProposal(action: ActionKind.writeDraftFile.rawValue, arguments: ["path": rel, "content": content]),
                                                  context: ctx).get()
        guard let target = action.target, action.requiresApproval else { throw StepFailure(message: "Invalid draft target.", recoverable: false) }
        let existing = (try? String(contentsOf: target, encoding: .utf8)) ?? ""
        let exists = FileManager.default.fileExists(atPath: target.path)
        let diff = LineDiff.diff(old: existing, new: content)
        let relDisplay = String(target.path.dropFirst(root.standardizedFileURL.resolvingSymlinksInPath().path.count + 1))
        let st = LineDiff.stats(diff)
        let req = ApprovalRequest(kind: .writeFile, stepID: "write", title: exists ? "Update \(relDisplay)?" : "Create \(relDisplay)?",
                                  subject: relDisplay,
                                  explanation: (exists ? "Changes an existing file (a backup is kept). " : "New file in \(root.lastPathComponent). ") + "+\(st.added) −\(st.removed) lines.",
                                  diff: diff, payload: target.path)
        guard try await awaitApproval(req) else { throw Aborted() }
        try Task.checkCancellation()
        let backup = try FileWriter.write(content, to: target)
        data.result?.filePath = target.path
        if let b = backup { data.result?.body += "\n\nBackup of the original: \(b.lastPathComponent)" }
        data.result?.body += "\n\nWrote \(relDisplay)."
        return backup == nil ? "Created \(relDisplay)" : "Updated (backup kept)"
    }
}

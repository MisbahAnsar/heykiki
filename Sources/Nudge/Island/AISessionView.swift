import SwiftUI
import NudgeCore

/// Controls the Island's AI views call into (implemented by AISessionController via AppDelegate).
struct AIControls {
    var startVoice: () -> Void = {}
    var finishListening: () -> Void = {}
    var startTyping: () -> Void = {}
    var openPlan: () -> Void = {}
    var submit: (String) -> Void = { _ in }
    var cancel: () -> Void = {}
    var approve: () -> Void = {}
    var alwaysAllow: () -> Void = {}
    var reject: () -> Void = {}
    var retry: () -> Void = {}
    var dismiss: () -> Void = {}
    var viewResult: () -> Void = {}
    /// Under an answer: copy it, type it into the app you came from, keep it as a note.
    var reply = ReplyActions()
    /// Open the tapped option, or answer "Do you want a reminder?".
    var pickChoice: (Int) -> Void = { _ in }
    var answerOffer: (Bool) -> Void = { _ in }
    var openScreenSettings: () -> Void = {}
    /// A link under an answer from the web.
    var openSource: (WebSource) -> Void = { _ in }
    /// The open answer is hovered or being scrolled (true) or let go (false): holds the controller's auto-reset (5.5).
    var holdDismiss: (Bool) -> Void = { _ in }
}

let aiAccent = Color(red: 0.62, green: 0.55, blue: 1.0)

extension AIStage {
    var symbol: String {
        switch self {
        case .idle, .listening: return "mic.fill"
        case .transcribing: return "waveform"
        case .thinking, .planning: return "sparkles"
        case .running: return "gearshape.2.fill"
        case .needsApproval: return "hand.raised.fill"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .completed: return .green
        case .failed: return .orange
        case .needsApproval: return Color(red: 1, green: 0.78, blue: 0.3)
        case .cancelled: return Color.white.opacity(0.5)
        default: return aiAccent
        }
    }
}

/// One stable view for every AI stage (identity never changes between stages, so content morphs
/// in place with the Island's spring instead of cross-fading).
struct AISessionView: View {
    let s: AISnapshot
    let topInset: CGFloat
    let ai: AIControls
    var voiceEnabled = false
    /// A very long answer is showing in full ("Show more" pressed).
    var showAll = false
    var reduceMotion = false
    var toggleShowMore: () -> Void = {}
    /// The answer body was scrolled (holds the auto-dismiss).
    var answerScrolled: () -> Void = {}

    var body: some View {
        if ListeningPanelView.handles(s) {
            // Listening, transcribing and thinking: Session 2's compact panel (contract 5.3).
            ListeningPanelView(s: s, topInset: topInset, ai: ai)
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset > 0 ? topInset + 6 : 14)
        .padding(.bottom, 12)
        .animation(.easeInOut(duration: 0.2), value: s.stage)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 9) {
            if let symbol = isProLock ? "lock.fill" : s.doing?.symbol {
                KikiIcon(symbol: symbol, size: 18)
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
            } else {
                replyMark
            }
            VStack(alignment: .leading, spacing: 1) {
                if answerFits {
                    if let replyTitle {
                        Text(replyTitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                    }
                } else {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                    if !subtitle.isEmpty && !isProLock {
                        Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            if s.stage.isBusy || s.stage == .listening || s.stage == .transcribing {
                Text("esc to cancel").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.white.opacity(0.35))
            }
            Button(action: s.stage.isTerminal ? ai.dismiss : ai.cancel) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(IslandButtonStyle(diameter: 24))
            .accessibilityLabel(s.stage.isTerminal ? "Close" : "Cancel")
        }
    }

    /// Asking for something that is in Pro isn't an error.
    private var isProLock: Bool { s.stage == .failed && ProLock.isLock(s.errorMessage ?? "") }

    private var isLimit: Bool { s.stage == .failed && ServerRefusal.isLimit(s.errorMessage ?? "") }

    /// Kiki asked you something: the card offers to take your answer.
    private var asksYou: Bool { s.stage == .completed && HandsFreePolicy.asksQuestion(answerText) }

    /// A short answer already fits on the card. It should read as Kiki speaking, not as a finished task.
    private var answerFits: Bool {
        guard s.stage == .completed, let body = s.result?.body, s.result?.filePath == nil else { return false }
        return AnswerFormatting.isShort(body.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var answerText: String { (s.result?.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var answerHasSummary: Bool { !answerFits && AnswerFormatting.needsSummary(answerText) }

    /// "Kiki" and "Done" don't add anything next to the sentence itself.
    private var replyTitle: String? {
        guard let t = s.result?.title, t != "Kiki", t != "Done" else { return nil }
        return t
    }

    private var replyMark: some View {
        Group {
            if let img = KikiGhost.image {
                Image(nsImage: img)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .foregroundStyle(Color.white)
            } else {
                KikiIcon(symbol: "sparkles", size: 16).foregroundStyle(Color.white)
            }
        }
        .frame(width: 18, height: 18)
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    private var title: String {
        switch s.stage {
        case .idle: return "Kiki"
        case .listening: return s.typing ? "Ask Kiki" : "Listening"
        case .transcribing: return "Listening"
        case .thinking: return "Thinking"
        case .planning: return "Plan"
        case .running: return s.doing?.line ?? s.currentStep?.title ?? "Working"
        case .needsApproval: return s.approval?.title ?? "Approval needed"
        case .completed: return s.result?.title ?? "Done"
        case .failed: return isProLock ? "That one is in Pro" : (isLimit ? "Limit reached" : "Something went wrong")
        case .cancelled: return "Cancelled"
        }
    }

    private var subtitle: String {
        // Before a plan there is no provider yet: name none rather than say "On-device", since most requests go to
        // Kiki's server.
        let parts = [s.provider, s.activeApp ?? ""].filter { !$0.isEmpty }
        let app = s.activeApp.map { " · \($0)" } ?? ""
        switch s.stage {
        case .listening where !s.typing: return "On-device speech\(app)"
        case .transcribing: return "On-device speech\(app)"
        case .running:
            let n = s.steps.count, i = min(n, s.completedSteps + 1)
            return (["Step \(i) of \(n)"] + parts).joined(separator: " · ")
        case .completed: return ""
        default: return parts.joined(separator: " · ")
        }
    }

    // MARK: Body

    @ViewBuilder private var content: some View {
        switch s.stage {
        case .idle: EmptyView()
        case .listening where s.typing:
            VStack(alignment: .leading, spacing: 8) {
                TypingField(submit: ai.submit)
                if !s.listed.isEmpty { ChoiceList(choices: s.listed, pick: ai.pickChoice) }
            }
        case .listening, .transcribing:
            VStack(alignment: .leading, spacing: 8) {
                VoiceWaveform(level: s.level, tint: aiAccent, bars: 34, height: 28).frame(maxWidth: .infinity)
                ListeningHint(transcript: s.transcript)
                    .font(.system(size: s.transcript.isEmpty ? 11.5 : 13, weight: s.transcript.isEmpty ? .regular : .medium))
                    .foregroundStyle(Color.white.opacity(s.transcript.isEmpty ? 0.45 : 0.92))
                    .lineLimit(3)
                    .contentTransition(.opacity)
            }
        case .thinking:
            VStack(alignment: .leading, spacing: 10) {
                quote
                HStack(spacing: 8) {
                    ThinkingIndicator(tint: .white, size: 14)
                    Text("Choosing an action…").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.6))
                }
            }
        case .planning, .running:
            VStack(alignment: .leading, spacing: 6) {
                if !s.plan.isEmpty {
                    Text(s.plan).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.62)).lineLimit(1)
                }
                Timeline(steps: s.steps)
                Spacer(minLength: 0)
                ProgressBar(value: s.progress ?? 0)
            }
        case .needsApproval:
            if let a = s.approval { ApprovalBody(a: a) }
        case .completed:
            // Short replies read as Kiki speaking; longer ones wrap, scroll inside the Island's max size and fade at
            // the edges; very long ones open on a summary.
            VStack(alignment: .leading, spacing: 8) {
                if let choices = s.result?.choices, !choices.isEmpty {
                    Text(answerText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    ChoiceList(choices: choices, pick: ai.pickChoice)
                } else {
                    AnswerView(text: answerText, large: answerFits, showAll: showAll, reduceMotion: reduceMotion,
                               onScroll: answerScrolled)
                }
                if let sources = s.result?.sources, !sources.isEmpty { SourceLinks(sources: sources, open: ai.openSource) }
                if s.result?.needsScreenAccess == true { ScreenAccessPrompt(text: s.result?.screenAccessNote, open: ai.openScreenSettings) }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 6) {
                if let f = s.failedStep {
                    Text(f.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.45))
                }
                Text(s.errorMessage ?? "Unknown error")
                    .font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .cancelled:
            Text(s.errorMessage ?? "Cancelled. Nothing was changed.")
                .font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.7))
        }
    }

    private var quote: some View {
        Text("“\(s.transcript)”")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.9))
            .lineLimit(2)
    }

    static func approveTitle(_ a: ApprovalRequest?) -> String {
        switch a?.kind {
        case .sendContext?: return "Send"
        case .capture?: return "Add"
        case .copyReply?: return a?.title.hasPrefix("Copy this result") == true ? "Copy" : "Copy reply"
        case .replaceText?: return "Replace"
        case .saveRule?: return a?.title.hasPrefix("Delete") == true ? "Delete" : "Save rule"
        case .runShortcut?: return "Run it"
        case .controlApp?: return "Do it"
        case .addEvent?: return "Add"
        case .sendMail?: return "Send"
        default: return a?.title.hasPrefix("Update") == true ? "Approve & write" : "Create file"
        }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        HStack(spacing: 8) {
            switch s.stage {
            case .listening where s.typing:
                if voiceEnabled {
                    PillButton(title: "Speak", symbol: "mic.fill", action: ai.startVoice)
                }
                Spacer()
            case .listening, .transcribing:
                PillButton(title: "Type", symbol: "keyboard", action: ai.startTyping)
                Spacer()
                PillButton(title: "Done", symbol: "checkmark", prominent: true, action: ai.finishListening)
            case .needsApproval:
                Spacer()
                PillButton(title: "Cancel", symbol: nil, action: ai.reject)
                if let k = s.approval?.kind, ApprovalPolicy.canAlwaysAllow(k) {
                    PillButton(title: "Always allow", symbol: nil, action: ai.alwaysAllow)
                        .help(ApprovalPolicy.explanation(k) + ". Change it any time in Settings › Pro.")
                }
                PillButton(title: Self.approveTitle(s.approval),
                           symbol: "checkmark", prominent: true, action: ai.approve)
            case .completed:
                // Narrow cards (side placement) drop the labels of the secondary buttons rather than overflowing.
                ViewThatFits(in: .horizontal) {
                    answerFooter(compact: false)
                    answerFooter(compact: true)
                }
            case .failed where isProLock:
                PillButton(title: "Type", symbol: "keyboard", action: ai.startTyping)
                Spacer()
                PillButton(title: "Close", symbol: nil, action: ai.dismiss)
                PillButton(title: "See Pro", symbol: "sparkles", prominent: true, action: ai.openPlan)
            case .failed where isLimit && (s.errorMessage ?? "").contains("Upgrade to Pro"):
                Spacer()
                PillButton(title: "Close", symbol: nil, action: ai.dismiss)
                PillButton(title: "See Pro", symbol: "sparkles", prominent: true, action: ai.openPlan)
            case .failed:
                PillButton(title: "Type", symbol: "keyboard", action: ai.startTyping)
                Spacer()
                PillButton(title: "Close", symbol: nil, action: ai.dismiss)
                if s.retryable { PillButton(title: "Retry", symbol: "arrow.clockwise", prominent: true, action: ai.retry) }
            case .cancelled:
                Spacer()
                PillButton(title: "Done", symbol: nil, prominent: true, action: ai.dismiss)
            default:
                Spacer()
                PillButton(title: "Cancel", symbol: nil, action: ai.cancel)
            }
        }
        .frame(height: 26)
    }
}

extension AISessionView {
    @ViewBuilder fileprivate func answerFooter(compact: Bool) -> some View {
        if s.result?.offer != nil {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                PillButton(title: "No thanks", symbol: nil) { ai.answerOffer(false) }
                PillButton(title: "Set reminder", symbol: "checkmark", prominent: true) { ai.answerOffer(true) }
            }
        } else {
            answerButtons(compact: compact)
        }
    }

    @ViewBuilder private func answerButtons(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if s.result?.isAnswer == true {
                ReplyButtons(actions: ai.reply, compact: compact)
            } else if !answerText.isEmpty && (!answerFits || answerText.contains("`")) {
                CopyAnswerButton(text: answerText, compact: compact)
            }
            if answerHasSummary {
                PillButton(title: showAll ? "Show less" : "Show more", symbol: showAll ? "chevron.up" : "chevron.down",
                           action: toggleShowMore)
                    .accessibilityHint(showAll ? "Shows the summary again" : "Shows the whole answer")
            }
            Spacer(minLength: 0)
            if !answerFits && !(compact && s.result?.isAnswer == true) {
                let title = s.result?.filePath != nil ? "Show in Finder" : "View result"
                if compact {
                    Button(action: ai.viewResult) {
                        Image(systemName: "arrow.up.forward.square").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 24))
                    .accessibilityLabel(title)
                    .help(title)
                } else {
                    PillButton(title: title, symbol: "arrow.up.forward.square", action: ai.viewResult)
                }
            }
            PillButton(title: "Done", symbol: nil, prominent: !asksYou, action: ai.dismiss)
            // Any answer can be followed up, not only one that ends with a question.
            if asksYou || s.result?.isAnswer == true {
                PillButton(title: "Reply", symbol: "keyboard", prominent: asksYou, action: ai.startTyping)
            }
        }
    }
}

/// Copies the answer as written (Markdown included), with a short "Copied" confirmation.
private struct CopyAnswerButton: View {
    let text: String
    let compact: Bool
    @LocalState private var copied = false

    var body: some View {
        Group {
            if compact {
                Button(action: copy) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IslandButtonStyle(diameter: 24))
                .help(copied ? "Copied" : "Copy")
            } else {
                PillButton(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", action: copy)
            }
        }
        .accessibilityLabel(copied ? "Copied" : "Copy answer")
    }

    private func copy() {
        NSPasteboard.general.replaceContents(with: text)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
    }
}

private struct TypingField: View {
    let submit: (String) -> Void
    @LocalState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Ask Kiki or tell her what to do", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white)
                    .focused($focused)
                    .onSubmit { send() }
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(IslandButtonStyle(diameter: 24))
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Send")
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
            Text("Explain selected text · look at my screen · summarize a folder · diagnose an error")
                .font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.4)).lineLimit(2)
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        submit(t)
    }
}

private struct Timeline: View {
    let steps: [TaskStep]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(steps) { step in
                HStack(spacing: 8) {
                    icon(step.status).frame(width: 14, height: 14)
                    Text(step.title)
                        .font(.system(size: 12, weight: step.status == .running ? .semibold : .regular))
                        .foregroundStyle(Color.white.opacity(step.status == .pending ? 0.4 : 0.9))
                        .lineLimit(1)
                    if !step.detail.isEmpty && step.status != .pending {
                        Text(step.detail).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.42)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder private func icon(_ st: StepStatus) -> some View {
        switch st {
        case .pending: Circle().stroke(Color.white.opacity(0.25), lineWidth: 1.5).frame(width: 10, height: 10)
        case .running: ThinkingIndicator(tint: .white, size: 12)
        case .completed: KikiIcon(symbol: "checkmark", size: 12, weight: 2.4).foregroundStyle(Color.white.opacity(0.9))
        case .failed: KikiIcon(symbol: "xmark", size: 11, weight: 2.4).foregroundStyle(Color.white.opacity(0.9))
        case .awaitingApproval: Circle().fill(Color.white).frame(width: 8, height: 8)
        case .cancelled: Circle().stroke(Color.white.opacity(0.4), lineWidth: 1.5).frame(width: 10, height: 10)
        }
    }
}

private struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(Color.white.opacity(0.9)).frame(width: max(4, g.size.width * value))
            }
        }
        .frame(height: 4)
        .animation(.easeInOut(duration: 0.3), value: value)
    }
}

private struct ApprovalBody: View {
    let a: ApprovalRequest
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: a.kind == .sendContext ? "network" : (a.kind == .capture ? "checklist" : (a.kind == .copyReply ? "arrowshape.turn.up.left.fill" : (a.kind == .replaceText ? "arrow.left.arrow.right" : (a.kind == .saveRule ? "bolt.fill" : (a.kind == .runShortcut ? "play.square.fill" : (a.kind == .controlApp ? "keyboard" : (a.kind == .addEvent ? "calendar" : (a.kind == .sendMail ? "paperplane.fill" : "doc.text"))))))))).font(.system(size: 11))
                Text(a.subject).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            }
            .foregroundStyle(Color.white.opacity(0.85))
            Text(a.explanation).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(a.diff.enumerated()), id: \.offset) { _, line in
                        Text(prefix(line.kind) + line.text)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(color(line.kind))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .background(background(line.kind))
                    }
                }
                .padding(.vertical, 4)
                .textSelection(.enabled)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
    private func prefix(_ k: DiffLine.Kind) -> String { k == .added ? "+ " : (k == .removed ? "− " : "  ") }
    private func color(_ k: DiffLine.Kind) -> Color {
        switch k {
        case .added: return Color(red: 0.55, green: 0.95, blue: 0.6)
        case .removed: return Color(red: 1, green: 0.55, blue: 0.55)
        case .context: return Color.white.opacity(0.6)
        }
    }
    private func background(_ k: DiffLine.Kind) -> Color {
        switch k {
        case .added: return Color.green.opacity(0.12)
        case .removed: return Color.red.opacity(0.12)
        case .context: return .clear
        }
    }
}

struct PillButton: View {
    let title: String
    let symbol: String?
    var prominent = false
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { KikiIcon(symbol: symbol, size: 12, weight: 2.2) }
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 11).frame(height: 24)
            .foregroundStyle(prominent ? Color.black : Color.white)
            .background(Capsule().fill(prominent ? Color.white.opacity(hovering ? 1 : 0.9) : Color.white.opacity(hovering ? 0.2 : 0.12)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Collapsed AI session: the task keeps running; shows a mic/waveform, spinner, progress ring or result badge.
struct AICompactLeading: View {
    let s: AISnapshot
    var body: some View {
        if let now = s.doing {
            KikiIcon(symbol: now.symbol, size: 14, weight: 2).foregroundStyle(Color.white)
        } else {
            Image(systemName: s.stage.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(s.stage.tint)
                .symbolRenderingMode(.hierarchical)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

struct AICompactTrailing: View {
    let s: AISnapshot
    var body: some View {
        switch s.stage {
        case .listening where s.typing: Image(systemName: "keyboard").font(.system(size: 11)).foregroundStyle(aiAccent)
        case .listening, .transcribing: VoiceWaveform(level: s.level, tint: aiAccent, bars: 4, height: 14)
        case .thinking, .planning: ThinkingIndicator(tint: aiAccent, size: 13)
        case .running: ThinkingIndicator(tint: aiAccent, size: 13)
        case .needsApproval: Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(AIStage.needsApproval.tint)
        case .completed: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.green)
        case .failed: Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.orange)
        case .cancelled, .idle: Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.white.opacity(0.5))
        }
    }
}

/// The line under the listening orb: what you're saying, or a rotating example of what you could say.
struct ListeningHint: View {
    let transcript: String
    var body: some View {
        if transcript.isEmpty {
            TimelineView(.periodic(from: .now, by: 4)) { ctx in
                let lines = KikiExamples.listening
                let i = lines.isEmpty ? 0 : Int(ctx.date.timeIntervalSince1970 / 4) % lines.count
                Text(lines.isEmpty ? "" : lines[i]).id(i).transition(.opacity)
            }
        } else {
            Text(transcript)
        }
    }
}

import SwiftUI
import NudgeCore

/// What the Claude Code card can do.
struct ClaudeActions {
    var decide: (_ id: String, _ decision: ClaudeDecision) -> Void = { _, _ in }
    var openTerminal: (_ bundleID: String?) -> Void = { _ in }
}

/// The expanded Island while Claude Code waits for a permission decision.
struct ClaudePermissionView: View {
    let card: ClaudePermissionCard
    let topInset: CGFloat
    let actions: ClaudeActions

    private let tint = Color(red: 1, green: 0.78, blue: 0.3)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            VStack(alignment: .leading, spacing: 4) {
                ScrollView {
                    Text(card.detail.isEmpty ? "No further details." : card.detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                if let rule = card.alwaysDescription {
                    Text("Always allow saves: \(rule)").font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("⌘Y allow\(card.alwaysDescription == nil ? "" : " · ⇧⌘Y always") · ⌘N deny · terminal asks in \(max(0, Int(card.expires.timeIntervalSince(context.date))))s")
                        .font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.white.opacity(0.4)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset > 0 ? topInset + 6 : 14)
        .padding(.bottom, 12)
    }

    private var header: some View {
        HStack(spacing: 9) {
            ZStack {
                Circle().fill(tint.opacity(0.18)).frame(width: 26, height: 26)
                Image(systemName: "hand.raised.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Claude Code · \(card.project)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1).truncationMode(.middle)
                Text("Wants to use \(card.tool)\(card.waiting > 0 ? " · \(card.waiting) more waiting" : "")")
                    .font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { actions.decide(card.id, .none) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(IslandButtonStyle(diameter: 24))
                .help("Answer in the terminal instead")
                .accessibilityLabel("Answer in the terminal instead")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            PillButton(title: "Open Terminal", symbol: "terminal") { actions.openTerminal(card.terminal) }
            Spacer()
            PillButton(title: "Deny", symbol: nil) { actions.decide(card.id, .deny) }
            if card.alwaysDescription != nil {
                PillButton(title: "Always allow", symbol: nil) { actions.decide(card.id, .always) }
            }
            PillButton(title: "Allow", symbol: "checkmark", prominent: true) { actions.decide(card.id, .allow) }
        }
        .frame(height: 26)
    }
}

/// Settings › Claude Code.
struct ClaudeCodeTab: View {
    @ObservedObject var claude: ClaudeCodeController

    private var connected: Bool { claude.status == .connected }

    var body: some View {
        Form {
            Section {
                header
                steps
                actions
                if case .error(let why) = claude.status { Text(why).font(.caption).foregroundStyle(.red) }
                if let problem = claude.problem { Text(problem).font(.caption).foregroundStyle(.red) }
                Text("Connect adds a hook to \(claude.settingsDisplayPath) (a backup is saved first). Disconnect removes it and puts the file back exactly as it was.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if connected {
                Section("Your Claude Code usage") { usage }
            }
            Section("In the notch") {
                Toggle("Tell me when Claude finishes", isOn: $claude.finishedAlerts)
                Toggle("Tell me when Claude needs me", isOn: $claude.needsYouAlerts)
                Toggle("Answer permission requests in the notch", isOn: $claude.permissionCards)
                Text("While a request is on screen: ⌘Y allows, ⇧⌘Y always allows, ⌘N denies. Unanswered after a minute, Claude Code asks in the terminal as usual.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Voice") {
                Toggle("Spoken updates", isOn: $claude.spokenUpdates)
                Text("A short sentence in the macOS system voice, made on this Mac.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .animation(.easeInOut(duration: 0.2), value: claude.status)
        .animation(.easeInOut(duration: 0.2), value: claude.eventCount)
        .onAppear { claude.refreshStatus(); if claude.status == .connected { claude.refreshUsage() } }
    }

    // MARK: Connection

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(connected ? Color.green : Color.gray.opacity(0.55)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude Code").font(.system(size: 14, weight: .semibold))
                Text(headline).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            pill
        }
        .padding(.vertical, 2)
    }

    private var headline: String {
        if claude.connecting { return "Adding the hook…" }
        if !connected { return "Connect once, then see Claude Code in your notch." }
        if let last = claude.lastEvent { return "Last heard from Claude Code \(last.formatted(.relative(presentation: .named)))." }
        return "Ready. Start or restart a Claude Code session to see it here."
    }

    private var pill: some View {
        let (text, color): (String, Color) = claude.connecting ? ("Connecting…", .orange) : connected ? ("Connected", .green) : ("Not connected", .secondary)
        return HStack(spacing: 5) {
            if claude.connecting { ProgressView().controlSize(.mini) } else { Circle().fill(color).frame(width: 7, height: 7) }
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 7) {
            step("Hook added to Claude Code", done: connected, busy: claude.connecting)
            step("HeyKiki is listening on this Mac", done: claude.listening && connected, busy: false)
            step(claude.eventCount > 0 || claude.test == .passed ? "Claude Code reached HeyKiki" : "Waiting for Claude Code: start or restart a session",
                 done: claude.eventCount > 0 || claude.test == .passed, busy: connected && claude.eventCount == 0 && claude.test != .passed && claude.test != .failed)
            if claude.test == .failed { Text("The test didn't arrive. Quit and reopen HeyKiki, then try again.").font(.caption).foregroundStyle(.red).padding(.leading, 24) }
        }
        .padding(.vertical, 2)
    }

    private func step(_ text: String, done: Bool, busy: Bool) -> some View {
        HStack(spacing: 8) {
            Group {
                if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                else if busy { ProgressView().controlSize(.mini) }
                else { Image(systemName: "circle").foregroundStyle(.tertiary) }
            }
            .frame(width: 16, height: 16)
            Text(text).font(.system(size: 12)).foregroundStyle(done ? Color.primary : Color.secondary)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if connected {
                Button(claude.test == .sending ? "Testing…" : "Send a test") { claude.sendTest() }
                    .disabled(claude.test == .sending)
                Button("Disconnect", role: .destructive) { claude.disconnect() }
            } else {
                Button { claude.beginConnect() } label: { Text(claude.connecting ? "Connecting…" : "Connect Claude Code") }
                    .buttonStyle(.borderedProminent).disabled(claude.connecting)
            }
        }
    }

    // MARK: Usage

    @ViewBuilder private var usage: some View {
        if let u = claude.usage {
            HStack(alignment: .top, spacing: 12) {
                tile("Today", u.today)
                tile("Last 7 days", u.week)
            }
            Text("Read from Claude Code's own logs on this Mac. Only counts are used; nothing is uploaded.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Reading usage…").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func tile(_ title: String, _ s: ClaudeUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(s.isEmpty ? "–" : ClaudeUsageSummary.short(s.totalTokens)).font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(s.isEmpty ? "No activity" : "tokens · \(s.messages) replies · \(s.sessions) session\(s.sessions == 1 ? "" : "s")")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if let p = s.topProject { Text("Most in \(p)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

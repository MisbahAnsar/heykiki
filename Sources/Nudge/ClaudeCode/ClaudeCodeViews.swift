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

    private var statusText: String {
        switch claude.status {
        case .notConnected: return "Not connected"
        case .connected: return "Connected"
        case .error: return "Error"
        }
    }

    var body: some View {
        Form {
            Section("Connection") {
                LabeledContent("Status") { Text(statusText).foregroundStyle(.secondary) }
                if case .error(let why) = claude.status { Text(why).font(.caption).foregroundStyle(.red) }
                if let problem = claude.problem { Text(problem).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Connect") { claude.connect() }.disabled(claude.status == .connected)
                    Button("Disconnect") { claude.disconnect() }.disabled(claude.status == .notConnected)
                }
                Text("Connect adds a hook to \(claude.settingsDisplayPath) (a backup is saved first); Disconnect removes it at any time.")
                    .font(.caption).foregroundStyle(.secondary)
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
        .onAppear { claude.refreshStatus() }
    }
}

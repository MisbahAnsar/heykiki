import SwiftUI
import NudgeCore

/// Settings › Pro: plan status, licence key, hear Kiki, the nine Pro features with their switches, and Kiki's memory.
struct ProTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var pro: ProController
    @ObservedObject var license: LicenseManager
    @LocalState private var keyField = ""
    @LocalState private var yearly = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                header
                if !pro.hasPlan || pro.isBasic {
                    PlanCards(yearly: yearly, onYearly: { yearly = $0 }, current: pro.planTier)
                }
                licenseCard
                row(.voice, tint: .purple, on: $prefs.proVoice) {
                    HStack(spacing: 8) {
                        Button { pro.hearKiki() } label: { Label("Hear Kiki", systemImage: "play.fill") }
                            .buttonStyle(KikiSecondaryButton(compact: true))
                        if pro.voice.isSpeaking { Button("Stop") { pro.voice.stop() }.buttonStyle(KikiSecondaryButton(compact: true)) }
                    }
                    .padding(.top, 2)
                }
                row(.spokenAlerts, tint: .orange, on: $prefs.proSpokenAlerts)
                row(.briefs, tint: .yellow, on: $prefs.proBriefs) {
                    HStack(spacing: 8) {
                        Button("Morning brief") { pro.deliver(.morning, markDone: false) }.buttonStyle(KikiSecondaryButton(compact: true))
                        Button("Daily recap") { pro.deliver(.recap, markDone: false) }.buttonStyle(KikiSecondaryButton(compact: true))
                    }
                    .disabled(!pro.isUnlocked).padding(.top, 2)
                }
                row(.clipboardMemory, tint: .pink, on: $prefs.proClipboardMemory) {
                    HStack(spacing: 8) {
                        Text("\(pro.clips.entries.count) remembered").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink2)
                        Button("Forget all") { pro.forgetClips() }.buttonStyle(KikiSecondaryButton(compact: true)).disabled(pro.clips.entries.isEmpty)
                    }
                    .padding(.top, 2)
                }
                approvalsCard
                info(.capture, tint: .green, hint: "Say “remind me to call Sam tomorrow at 9”, “take a note that…” or “I promised Priya the deck by Friday”. Kiki does it right away (change this under “Always allow”).")
                info(.modes, tint: .teal, hint: "Say “start deep work” or “wind down”. Now: \(pro.mode.title).")
                row(.coaching, tint: .red, on: $prefs.proCoaching) {
                    Text("Streak: \(pro.focus.streak()) day\(pro.focus.streak() == 1 ? "" : "s") · best \(pro.focus.bestStreak()) · today \(pro.focus.minutes(on: Date())) min")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink2).padding(.top, 2)
                }
                row(.meetingBriefs, tint: .blue, on: $prefs.proMeetingBriefs) {
                    let open = PromiseBook.open(pro.promises)
                    Text(open.isEmpty ? "No open promises" : "\(open.count) open promise\(open.count == 1 ? "" : "s"): \(open.prefix(2).map(\.text).joined(separator: "; "))")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink2).lineLimit(2).padding(.top, 2)
                }
                info(.replies, tint: .sky, hint: "Select a message and say “draft a reply”. Kiki shows the draft; approve to copy it. Nothing is ever sent for you.")
                HStack {
                    Text("Kiki's memory stays on this Mac. Your voice server only ever sees the sentence Kiki is about to say.")
                        .font(.system(size: 11.5)).foregroundStyle(Kiki.ink3)
                    Spacer()
                    Button("Erase Kiki's memory") { pro.eraseMemory() }.buttonStyle(KikiSecondaryButton(compact: true))
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    /// "Always allow": which Allow cards Kiki may skip. Writing files and cloud sending always ask.
    private var approvalsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Always allow").font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
            Text("Kiki asks with an Allow card before she changes anything. Turn a switch on to let her skip that card. The “Always allow” button on a card does the same.")
                .font(.system(size: 11.5)).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
            approvalToggle(ApprovalPolicy.explanation(.capture), isOn: Binding(get: { !prefs.proConfirmCapture }, set: { prefs.proConfirmCapture = !$0 }))
            approvalToggle(ApprovalPolicy.explanation(.copyReply), isOn: $prefs.autoAllowCopy)
            approvalToggle(ApprovalPolicy.explanation(.replaceText), isOn: $prefs.autoAllowReplace)
            approvalToggle(ApprovalPolicy.explanation(.runShortcut), isOn: $prefs.autoAllowShortcut)
            approvalToggle(ApprovalPolicy.explanation(.controlApp), isOn: $prefs.autoAllowAppControl)
            Text("Typing into a field with “type …” never asks and never presses Return. Writing files, sending text to a cloud model and saving a rule always ask.")
                .font(.system(size: 11)).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private func approvalToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(.switch).tint(Kiki.sun)
            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Kiki.ink2)
    }

    private var licenseCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let r = license.record, license.isActive {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Kiki.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("License \(r.masked)").font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
                        Text(r.email.map { "Activated for \($0)" } ?? "Activated on this Mac").font(.system(size: 11.5)).foregroundStyle(Kiki.ink2)
                    }
                    Spacer()
                    Button("Deactivate on this Mac") { Task { await license.deactivate() } }
                        .buttonStyle(KikiSecondaryButton(compact: true)).disabled(license.busy)
                }
            } else {
                Text("Have a license key?").font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
                HStack(spacing: 8) {
                    TextField("Paste your license key", text: $keyField)
                        .textFieldStyle(.plain).font(.system(size: 12.5, design: .monospaced))
                        .padding(.horizontal, 10).frame(height: 30)
                        .kikiField()
                        .onSubmit { activate() }
                        .onChange(of: keyField) { _, new in
                            let t = LicensePolicy.normalize(new)
                            if t != new { keyField = t }
                        }
                    Button(license.busy ? "Checking…" : "Activate") { activate() }
                        .buttonStyle(KikiPrimaryButton(compact: true)).disabled(license.busy || LicensePolicy.normalize(keyField).isEmpty)
                }
                Text("You get the key by email after buying Pro on heykiki.lol.").font(.system(size: 11.5)).foregroundStyle(Kiki.ink3)
            }
            if let m = license.message {
                Text(m).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.amber).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private func activate() {
        let k = LicensePolicy.normalize(keyField)
        if k != keyField { keyField = k }
        Task { await license.activate(k); if license.isActive { keyField = "" } }
    }

    private var header: some View {
        HStack(spacing: 14) {
            KikiGhost(size: 44, style: .tile)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(pro.hasPlan ? "HeyKiki \(pro.planTier.label)" : "Choose a plan").font(Kiki.heading(16)).foregroundStyle(Kiki.ink)
                    Text(pro.status.label)
                        .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(pro.isUnlocked ? AnyShapeStyle(Kiki.green) : (pro.hasPlan ? AnyShapeStyle(Kiki.blue) : AnyShapeStyle(Kiki.amber))))
                }
                Text(pro.isUnlocked ? "Kiki talks back, remembers and helps with your day."
                     : (pro.isBasic ? "Command panel, typed chat and music. Voice is in Pro."
                                    : "Pick Basic or Pro to unlock the command panel. The notch stays visible until you do."))
                    .font(.system(size: 12)).foregroundStyle(Kiki.ink2)
                if !pro.isUnlocked {
                    let left = max(0, FreeTier.monthlyVoiceLimit - pro.freeVoice.usedThisMonth())
                    Text(left > 0 ? "Kiki's voice this month: \(left.formatted()) of \(FreeTier.monthlyVoiceLimit.formatted()) characters left"
                                  : "Kiki's voice allowance is used up. It resets next month.")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(left > 0 ? Kiki.ink3 : Kiki.amber)
                }
                if let t = pro.trialInfo(), t.inTrial {
                    let left = max(0, TrialPolicy.voiceLimit - t.used)
                    Text(left > 0 ? "Free trial: \(left.formatted()) of \(TrialPolicy.voiceLimit.formatted()) natural-voice characters left · ends \(t.endsAt.formatted(date: .abbreviated, time: .omitted))"
                                  : "Free trial: natural-voice characters used up (she is quiet until \(t.endsAt.formatted(date: .abbreviated, time: .omitted)))")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(left > 0 ? Kiki.ink3 : Kiki.amber)
                }
            }
            Spacer()
            if case .active = pro.status {} else {
                Button("Start free trial") { NSWorkspace.shared.open(URL(string: "https://heykiki.lol/#pricing")!) }.buttonStyle(KikiPrimaryButton(compact: true))
            }
        }
        .padding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private func row<Extra: View>(_ f: ProFeature, tint: KikiTint, on: Binding<Bool>, @ViewBuilder extra: @escaping () -> Extra = { EmptyView() }) -> some View {
        ActivityRowPublic(symbol: f.symbol, tint: tint, title: f.title, on: on, text: f.summary, locked: !pro.isUnlocked, extra: extra)
    }

    private func info(_ f: ProFeature, tint: KikiTint, hint: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            KikiIconTile(symbol: f.symbol, tint: tint, size: 38, dimmed: !pro.isUnlocked)
            VStack(alignment: .leading, spacing: 5) {
                Text(f.title).font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                Text(f.summary).font(.system(size: 12)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                Text(hint).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
        }
        .padding(15).kikiGlass(radius: 16, opacity: 0.72, shadow: pro.isUnlocked)
    }
}

private struct ActivityRowPublic<Extra: View>: View {
    let symbol: String, tint: KikiTint, title: String
    @Binding var on: Bool
    let text: String
    var locked = false
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            KikiIconTile(symbol: symbol, tint: tint, size: 38, dimmed: !on || locked)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                Text(text).font(.system(size: 12)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                extra()
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden().tint(Kiki.sun).disabled(locked)
        }
        .padding(15)
        .kikiGlass(radius: 16, opacity: on && !locked ? 0.72 : 0.55, shadow: on && !locked)
    }
}

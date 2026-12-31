import SwiftUI
import NudgeCore

/// Settings › Pro: plan status, licence key, hear Kiki, the nine Pro features with their switches, and Kiki's memory.
struct ProTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var pro: ProController
    @ObservedObject var license: LicenseManager
    @LocalState private var yearly = false
    /// Set when the app unlocks while this page is open.
    @LocalState private var unlocked: PlanTier?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let unlocked { UnlockedCard(tier: unlocked) }
                if pro.hasPlan {
                    header
                    if license.isActive { UsageCard(license: license) }
                    if pro.isBasic {
                        PlanCards(yearly: yearly, onYearly: { yearly = $0 }, current: pro.planTier)
                    }
                    licenseCard
                } else {
                    // No plan: the activation card has the buttons and the key field; the cards only compare.
                    ActivationCard(license: license, yearly: yearly)
                    PlanCards(yearly: yearly, onYearly: { yearly = $0 }, current: pro.planTier, showsButtons: false)
                }
                KikiColumns {
                    row(.voice, tint: .purple, on: $prefs.proVoice) {
                        HStack(spacing: 8) {
                            Button { pro.hearKiki() } label: { HStack(spacing: 5) { KikiIcon(symbol: "play.fill", size: 11); Text("Hear Kiki") } }
                                .buttonStyle(KikiSecondaryButton(compact: true))
                            if pro.voice.isSpeaking { Button("Stop") { pro.voice.stop() }.buttonStyle(KikiSecondaryButton(compact: true)) }
                        }
                        .kpadding(.top, 2)
                    }
                    row(.spokenAlerts, tint: .orange, on: $prefs.proSpokenAlerts)
                    row(.briefs, tint: .yellow, on: $prefs.proBriefs) {
                        HStack(spacing: 8) {
                            Button("Morning brief") { pro.deliver(.morning, markDone: false) }.buttonStyle(KikiSecondaryButton(compact: true))
                            Button("Daily recap") { pro.deliver(.recap, markDone: false) }.buttonStyle(KikiSecondaryButton(compact: true))
                        }
                        .disabled(!pro.isUnlocked).kpadding(.top, 2)
                    }
                    row(.clipboardMemory, tint: .pink, on: $prefs.proClipboardMemory) {
                        HStack(spacing: 8) {
                            Text("\(pro.clips.entries.count) remembered").kfont(11.5, .medium).foregroundStyle(Kiki.ink2)
                            Button("Forget all") { pro.forgetClips() }.buttonStyle(KikiSecondaryButton(compact: true)).disabled(pro.clips.entries.isEmpty)
                        }
                        .kpadding(.top, 2)
                    }
                }
                approvalsCard
                peopleCard
                KikiColumns {
                    info(.capture, tint: .green, hint: "Say “remind me to call Sam tomorrow at 9”, “take a note that…” or “I promised Priya the deck by Friday”. Kiki does it right away (change this under “Always allow”).")
                    info(.modes, tint: .teal, hint: "Say “start deep work” or “wind down”. Now: \(pro.mode.title).")
                    row(.coaching, tint: .red, on: $prefs.proCoaching) {
                        Text("Streak: \(pro.focus.streak()) day\(pro.focus.streak() == 1 ? "" : "s") · best \(pro.focus.bestStreak()) · today \(pro.focus.minutes(on: Date())) min")
                            .kfont(11.5, .medium).foregroundStyle(Kiki.ink2).kpadding(.top, 2)
                    }
                    row(.meetingBriefs, tint: .blue, on: $prefs.proMeetingBriefs) {
                        let open = PromiseBook.open(pro.promises)
                        Text(open.isEmpty ? "No open promises" : "\(open.count) open promise\(open.count == 1 ? "" : "s"): \(open.prefix(2).map(\.text).joined(separator: "; "))")
                            .kfont(11.5, .medium).foregroundStyle(Kiki.ink2).lineLimit(2).kpadding(.top, 2)
                    }
                    info(.replies, tint: .sky, hint: "Select a message and say “draft a reply”. Kiki shows the draft; approve to copy it. Nothing is ever sent for you.")
                }
                HStack {
                    Text("Kiki's memory stays on this Mac. What Kiki can't answer here goes to HeyKiki's server, which asks OpenAI, and searches the web for live things like the weather. We don't store it.")
                        .kfont(11.5).foregroundStyle(Kiki.ink3)
                    Spacer()
                    Button("Erase Kiki's memory") { pro.eraseMemory() }.buttonStyle(KikiSecondaryButton(compact: true))
                }
                .kpadding(.top, 4)
            }
            .kpadding(.horizontal, 28).kpadding(.top, 6).kpadding(.bottom, 28)
        }
        .scrollIndicators(.never)
        .onChange(of: pro.planTier) { old, new in
            if Activation.justUnlocked(from: old, to: new) { unlocked = new }
            else if Activation.isRequired(new) { unlocked = nil }
        }
    }

    /// "Always allow": which Allow cards Kiki may skip. Writing files and cloud sending always ask.
    private var approvalsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Always allow").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
            Text("Kiki asks with an Allow card before she changes anything. Turn a switch on to let her skip that card. The “Always allow” button on a card does the same.")
                .kfont(11.5).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
            approvalToggle(ApprovalPolicy.explanation(.capture), isOn: Binding(get: { !prefs.proConfirmCapture }, set: { prefs.proConfirmCapture = !$0 }))
            approvalToggle(ApprovalPolicy.explanation(.copyReply), isOn: $prefs.autoAllowCopy)
            approvalToggle(ApprovalPolicy.explanation(.replaceText), isOn: $prefs.autoAllowReplace)
            approvalToggle(ApprovalPolicy.explanation(.runShortcut), isOn: $prefs.autoAllowShortcut)
            approvalToggle(ApprovalPolicy.explanation(.controlApp), isOn: $prefs.autoAllowAppControl)
            approvalToggle(ApprovalPolicy.explanation(.addEvent), isOn: $prefs.autoAllowEvent)
            approvalToggle(ApprovalPolicy.explanation(.sendMail), isOn: $prefs.autoAllowMailSend)
            Text("Typing into a field with “type …” never asks and never presses Return. Writing files, sending text to a cloud model and saving a rule always ask.")
                .kfont(11).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
        }
        .kpadding(15).frame(maxWidth: .infinity, alignment: .leading).kikiGlass(radius: 16, opacity: 0.72)
    }

    /// People and projects Kiki remembers: see them, forget one, or forget them all.
    private var peopleCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("People and projects").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                Spacer()
                Button("Forget all") { pro.forgetPeople() }.buttonStyle(KikiSecondaryButton(compact: true)).disabled(pro.people.entries.isEmpty)
            }
            Text("Say “Sam is my flatmate, he's on 07911 123456” or “remember the deck for the Lisbon trip is in Dropbox”. Kiki uses it when you mention them. Phone numbers and email addresses never leave this Mac; the rest goes with a question that mentions them.")
                .kfont(11.5).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
            if pro.people.entries.isEmpty {
                Text("Nothing remembered yet.").kfont(11.5, .medium).foregroundStyle(Kiki.ink2)
            }
            ForEach(pro.people.entries) { e in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    KikiIcon(symbol: e.kind == .person ? "person.fill" : "folder.fill", size: 11).foregroundStyle(Kiki.ink2)
                    Text(e.line).kfont(12, .medium).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Forget") { pro.forgetPerson(id: e.id) }.buttonStyle(KikiSecondaryButton(compact: true))
                }
            }
        }
        .kpadding(15).frame(maxWidth: .infinity, alignment: .leading).kikiGlass(radius: 16, opacity: 0.72)
    }

    private func approvalToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        // The label takes the spare width, so the switches line up down the right edge.
        Toggle(isOn: isOn) { Text(title).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).tint(Kiki.sun)
            .kfont(12.5, .medium).foregroundStyle(Kiki.ink2)
    }

    private var licenseCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let r = license.record, license.isActive {
                HStack(spacing: 10) {
                    KikiIcon(symbol: "checkmark.seal.fill", size: 22).foregroundStyle(Kiki.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("License \(r.masked)").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                        Text(r.email.map { "Activated for \($0)" } ?? "Activated on this Mac").kfont(11.5).foregroundStyle(Kiki.ink2)
                    }
                    Spacer()
                    Button("Deactivate on this Mac") { Task { await license.deactivate() } }
                        .buttonStyle(KikiSecondaryButton(compact: true)).disabled(license.busy)
                }
            } else {
                Text("Have a license key?").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                LicenseKeyField(license: license)
                Text("You get the key by email after buying Pro on heykiki.lol.").kfont(11.5).foregroundStyle(Kiki.ink3)
            }
            if license.isActive, let m = license.message {
                Text(m).kfont(11.5, .medium).foregroundStyle(Kiki.amber).fixedSize(horizontal: false, vertical: true)
            }
        }
        .kpadding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private var header: some View {
        HStack(spacing: 14) {
            KikiGhost(size: 44, style: .tile)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(pro.hasPlan ? "HeyKiki \(pro.planTier.label)" : "Choose a plan").kfont(16, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                    Text(pro.status.label)
                        .kfont(11, .bold, design: .rounded).foregroundStyle(.white)
                        .kpadding(.horizontal, 9).kframe(height: 20)
                        .background(Capsule().fill(pro.isUnlocked ? AnyShapeStyle(Kiki.green) : (pro.hasPlan ? AnyShapeStyle(Kiki.blue) : AnyShapeStyle(Kiki.amber))))
                }
                Text(pro.isUnlocked ? "Kiki talks back, remembers and helps with your day."
                     : "Command panel, typed chat and music, with \(PlanCatalog.basicChatPerDay) AI chats a day, \(PlanCatalog.basicChatPerMonth.formatted()) a month, on Basic. Voice is in Pro.")
                    .kfont(12).foregroundStyle(Kiki.ink2)
                if !pro.isUnlocked {
                    Text("Without Pro, only Kiki's introduction is spoken.")
                        .kfont(11.5, .medium).foregroundStyle(Kiki.ink3)
                }
                if pro.licenseIsUnlimited {
                    Text("This licence is unlimited for voice and AI.")
                        .kfont(11.5, .medium).foregroundStyle(Kiki.ink3)
                } else if let t = pro.trialInfo(), t.inTrial {
                    let left = max(0, TrialPolicy.voiceLimit - t.used)
                    Text(left > 0 ? "Free trial: \(left.formatted()) of \(TrialPolicy.voiceLimit.formatted()) natural-voice characters left · ends \(t.endsAt.formatted(date: .abbreviated, time: .omitted))"
                                  : "Free trial: natural-voice characters used up (she is quiet until \(t.endsAt.formatted(date: .abbreviated, time: .omitted)))")
                        .kfont(11.5, .medium).foregroundStyle(left > 0 ? Kiki.ink3 : Kiki.amber)
                }
            }
            Spacer()
            if case .active = pro.status {} else {
                Button("Start free trial") { NSWorkspace.shared.open(URL(string: "https://heykiki.lol/#pricing")!) }.buttonStyle(KikiPrimaryButton(compact: true))
            }
        }
        .kpadding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private func row<Extra: View>(_ f: ProFeature, tint: KikiTint, on: Binding<Bool>, @ViewBuilder extra: @escaping () -> Extra = { EmptyView() }) -> some View {
        ActivityRowPublic(symbol: f.symbol, tint: tint, title: f.title, on: on, text: f.summary, locked: !pro.isUnlocked, extra: extra)
    }

    private func info(_ f: ProFeature, tint: KikiTint, hint: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            KikiIconTile(symbol: f.symbol, tint: tint, size: 38, dimmed: !pro.isUnlocked)
            VStack(alignment: .leading, spacing: 5) {
                Text(f.title).kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                Text(f.summary).kfont(12).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                Text(hint).kfont(11.5, .medium).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
        }
        .kpadding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kikiGlass(radius: 16, opacity: 0.72, shadow: pro.isUnlocked)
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
                Text(title).kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                Text(text).kfont(12).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                extra()
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden().tint(Kiki.sun).disabled(locked)
        }
        .kpadding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .kikiGlass(radius: 16, opacity: on && !locked ? 0.72 : 0.55, shadow: on && !locked)
    }
}

/// Today's and this month's use of the plan, from the server.
private struct UsageCard: View {
    @ObservedObject var license: LicenseManager
    @LocalState private var report: UsageReport?
    @LocalState private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Usage").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                Spacer()
                if let report, report.unlimited {
                    Text("Unlimited").kfont(11, .medium).foregroundStyle(Kiki.ink3)
                } else if let report, report.trial {
                    Text("Free trial limits").kfont(11, .medium).foregroundStyle(Kiki.ink3)
                }
            }
            if let report {
                ForEach(report.rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.title).kfont(12.5, .medium).foregroundStyle(Kiki.ink2)
                        HStack(alignment: .top, spacing: 16) {
                            meter(row.today, "today")
                            meter(row.month, "this month")
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("A new day starts at \(Self.nextReset.formatted(date: .omitted, time: .shortened)), a new month on \(Self.nextMonth.formatted(date: .abbreviated, time: .omitted)).")
                    .kfont(11).foregroundStyle(Kiki.ink3)
            } else {
                Text(loaded ? "Usage isn't available right now." : "Loading\u{2026}")
                    .kfont(11.5).foregroundStyle(Kiki.ink3)
            }
        }
        .kpadding(15).frame(maxWidth: .infinity, alignment: .leading).kikiGlass(radius: 16, opacity: 0.72)
        .task(id: license.record?.instanceID) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        let fresh = await license.usage()
        if fresh != nil || report == nil { report = fresh }
        loaded = true
    }

    private func meter(_ count: UsageReport.Count, _ period: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kiki.ink.opacity(0.08))
                    Capsule().fill(count.fraction >= 0.9 ? Kiki.amber : Kiki.ink.opacity(0.75))
                        .frame(width: count.used == 0 ? 0 : max(5, g.size.width * count.fraction))
                }
            }
            .kframe(height: 5)
            Text(count.limit >= 1_000_000_000 ? "\(count.used.formatted()) \(period) · unlimited" : "\(count.used.formatted()) of \(count.limit.formatted()) \(period)")
                .kfont(11).foregroundStyle(Kiki.ink3).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The server counts days in UTC.
    private static var nextReset: Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.startOfDay(for: Date()).addingTimeInterval(86_400)
    }

    /// The first moment of the next month, in UTC.
    private static var nextMonth: Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.dateInterval(of: .month, for: Date())?.end ?? Date()
    }
}

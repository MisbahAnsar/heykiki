import SwiftUI
import NudgeCore

/// Settings › Pro: trial status, hear Kiki, the nine Pro features with their switches, and Kiki's memory.
struct ProTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var pro: ProController

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                header
                row(.voice, tint: .purple, on: $prefs.proVoice) {
                    HStack(spacing: 8) {
                        Button { pro.hearKiki() } label: { Label("Hear Kiki", systemImage: "play.fill") }
                            .buttonStyle(KikiSecondaryButton(compact: true)).disabled(!pro.isUnlocked)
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
                info(.capture, tint: .green, hint: "Say “remind me to call Sam tomorrow at 9”, “take a note that…” or “I promised Priya the deck by Friday”. Kiki always asks first.")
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

    private var header: some View {
        HStack(spacing: 14) {
            KikiGhost(size: 44, style: .tile)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("HeyKiki Pro").font(Kiki.heading(16)).foregroundStyle(Kiki.ink)
                    Text(pro.status.label)
                        .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(pro.isUnlocked ? AnyShapeStyle(Kiki.green) : AnyShapeStyle(Kiki.amber)))
                }
                Text(pro.isUnlocked ? "Kiki talks back, remembers and helps with your day." : "Your trial is over. Get Pro to bring Kiki's voice and helpers back.")
                    .font(.system(size: 12)).foregroundStyle(Kiki.ink2)
            }
            Spacer()
            if case .active = pro.status {} else {
                Button("Get Pro") { NSWorkspace.shared.open(URL(string: "https://heykiki.lol/#pricing")!) }.buttonStyle(KikiPrimaryButton(compact: true))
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

import SwiftUI
import NudgeCore

/// Settings › Rules: every rule Kiki is running, with an on/off switch, "Try it" and delete.
struct RulesTab: View {
    @ObservedObject var rules: RuleEngine
    @ObservedObject var pro: ProController

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                intro
                if rules.rules.isEmpty { empty } else { ForEach(rules.rules) { row($0) } }
            }
            .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill").foregroundStyle(Kiki.sun)
                Text("Say a rule once. The notch does it forever.").font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
            }
            Text("Hold ⌃Space, say it and let go, for example “when my battery hits 30%, tell me to plug in” or “every weekday at 6pm, remind me to stretch”. Kiki repeats the rule back and asks before saving. Rules run only on this Mac, only while Pro is active, and never run commands.")
                .font(.system(size: 12)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
            if !pro.isUnlocked {
                Text("Rules are part of Pro. Yours are paused until you start your trial.").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Kiki.amber)
            }
        }
        .padding(15).kikiGlass(radius: 16, opacity: 0.72)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("No rules yet").font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
            Text("Try saying: “when my AirPods connect, play music”.").font(.system(size: 12)).foregroundStyle(Kiki.ink3)
        }
        .frame(maxWidth: .infinity).padding(22).kikiGlass(radius: 16, opacity: 0.55, shadow: false)
    }

    private func row(_ r: KikiRule) -> some View {
        HStack(alignment: .top, spacing: 14) {
            KikiIconTile(symbol: symbol(r.trigger), tint: .yellow, size: 38, dimmed: !r.enabled)
            VStack(alignment: .leading, spacing: 5) {
                Text(r.description).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Kiki.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(r.fireCount == 0 ? "Hasn't run yet" : "Ran \(r.fireCount) time\(r.fireCount == 1 ? "" : "s")" + (r.lastFired.map { " · last \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
                        .font(.system(size: 11)).foregroundStyle(Kiki.ink3)
                }
                HStack(spacing: 8) {
                    Button("Try it") { rules.execute(r, force: true) }.buttonStyle(KikiSecondaryButton(compact: true))
                    Button("Delete") { rules.remove(r.id) }.buttonStyle(KikiSecondaryButton(compact: true))
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { r.enabled }, set: { rules.setEnabled(r.id, $0) })).toggleStyle(.switch).labelsHidden().tint(Kiki.sun)
        }
        .padding(15).kikiGlass(radius: 16, opacity: r.enabled ? 0.72 : 0.55, shadow: r.enabled)
    }

    private func symbol(_ t: RuleTrigger) -> String {
        switch t {
        case .batteryBelow: return "battery.25"
        case .chargerConnected, .chargerDisconnected: return "bolt.fill"
        case .bluetooth: return "headphones"
        case .download: return "arrow.down.circle.fill"
        case .calendar: return "calendar"
        case .timerFinished: return "timer"
        case .appOpened: return "app.fill"
        case .wake: return "sun.max.fill"
        case .time: return "clock.fill"
        }
    }
}

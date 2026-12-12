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
                if rules.rules.isEmpty { empty } else { KikiColumns { ForEach(rules.rules) { row($0) } } }
            }
            .kpadding(.horizontal, 28).kpadding(.top, 6).kpadding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KikiIcon(symbol: "bolt.fill", size: 17).foregroundStyle(Kiki.sun)
                Text("Say a rule once. The notch does it forever.").kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
            }
            Text("Hold ⌃Space, say it and let go, for example “when my battery hits 30%, tell me to plug in” or “every weekday at 6pm, remind me to stretch”. Kiki repeats the rule back and asks before saving. Rules run only on this Mac, only while Pro is active, and never run commands.")
                .kfont(12).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
            if !pro.isUnlocked {
                Text("Rules are part of Pro. Yours are paused until you start your trial.").kfont(11.5, .medium).foregroundStyle(Kiki.amber)
            }
        }
        .kpadding(15).frame(maxWidth: .infinity, alignment: .leading).kikiGlass(radius: 16, opacity: 0.72)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("No rules yet").kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
            Text("Try saying: “when my AirPods connect, play music”.").kfont(12).foregroundStyle(Kiki.ink3)
        }
        .frame(maxWidth: .infinity).kpadding(22).kikiGlass(radius: 16, opacity: 0.55, shadow: false)
    }

    private func row(_ r: KikiRule) -> some View {
        HStack(alignment: .top, spacing: 14) {
            KikiIconTile(symbol: symbol(r.trigger), tint: .yellow, size: 38, dimmed: !r.enabled)
            VStack(alignment: .leading, spacing: 5) {
                Text(r.description).kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(r.fireCount == 0 ? "Hasn't run yet" : "Ran \(r.fireCount) time\(r.fireCount == 1 ? "" : "s")" + (r.lastFired.map { " · last \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
                        .kfont(11).foregroundStyle(Kiki.ink3)
                }
                HStack(spacing: 8) {
                    Button("Try it") { rules.execute(r, force: true) }.buttonStyle(KikiSecondaryButton(compact: true))
                    Button("Delete") { rules.remove(r.id) }.buttonStyle(KikiSecondaryButton(compact: true))
                }
                .kpadding(.top, 2)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { r.enabled }, set: { rules.setEnabled(r.id, $0) })).toggleStyle(.switch).labelsHidden().tint(Kiki.sun)
        }
        .kpadding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kikiGlass(radius: 16, opacity: r.enabled ? 0.72 : 0.55, shadow: r.enabled)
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

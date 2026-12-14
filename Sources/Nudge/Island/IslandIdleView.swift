import SwiftUI
import NudgeCore

struct ExpandedIdleView: View {
    let topInset: CGFloat
    let actions: IslandActions
    var voiceEnabled = false
    @Binding var choosingTimer: Bool
    @LocalState private var custom: Int? = nil

    var body: some View {
        Group {
            if choosingTimer { presets } else { clock }
        }
        .padding(.horizontal, 22)
        .padding(.top, topInset > 0 ? topInset + 4 : 14)
        .padding(.bottom, 12)
    }

    private static func greeting(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Late night"
        }
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let meeting = actions.nextMeeting()
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.greeting(ctx.date))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(Color.white)
                        .lineLimit(1).fixedSize()
                    detail(ctx.date, meeting: meeting)
                }
                Spacer(minLength: 4)
                HStack(spacing: 7) {
                    if let m = meeting, let link = m.link, m.start.timeIntervalSince(ctx.date) <= 15 * 60 {
                        Button { actions.openURL(link) } label: { Image(systemName: "video.fill").font(.system(size: 12, weight: .semibold)) }
                            .buttonStyle(IslandButtonStyle(diameter: 30))
                            .help("Join \(m.title) (\(m.service ?? "link"))")
                            .accessibilityLabel("Join \(m.title)")
                    }
                    if voiceEnabled {
                        PillButton(title: "Ask Kiki", symbol: "mic.fill", prominent: true, action: actions.ai.startVoice)
                            .fixedSize()
                            .help("Hold ⌃Space to talk, let go to send")
                    }
                    // Typing works on every plan and in places where talking doesn't.
                    Button(action: actions.ai.startTyping) {
                        Image(systemName: "keyboard").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 30))
                    .help("Type to Kiki")
                    .accessibilityLabel("Type to Kiki")
                    if actions.timerAvailable() {
                        Button { withAnimation(.easeInOut(duration: 0.18)) { choosingTimer = true } } label: {
                            Image(systemName: "timer").font(.system(size: 13, weight: .semibold))
                        }
                        .buttonStyle(IslandButtonStyle(diameter: 30))
                        .help("Start a focus timer")
                        .accessibilityLabel("Start a focus timer")
                    }
                }
            }
        }
    }

    /// The third line: your next meeting, or the date with the battery level.
    @ViewBuilder private func detail(_ now: Date, meeting: MeetingCandidate?) -> some View {
        if let m = meeting {
            HStack(spacing: 4) {
                Image(systemName: m.service == nil ? "calendar" : "video.fill").font(.system(size: 9.5, weight: .semibold))
                Text(m.title).lineLimit(1).truncationMode(.tail)
                Text("· \(CalendarLogic.relative(to: m.start, now: now))").fixedSize()
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(m.start.timeIntervalSince(now) <= 5 * 60 ? Color.orange : Color.white.opacity(0.6))
            .frame(maxWidth: 170, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Next meeting \(m.title), \(CalendarLogic.relative(to: m.start, now: now))")
        } else {
            HStack(spacing: 6) {
                Text(now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                if let b = BatteryMonitor.read() {
                    HStack(spacing: 2) {
                        Image(systemName: BatteryLogic.symbol(percent: b.percent, charging: b.isCharging))
                        Text("\(b.percent)%")
                    }
                    .foregroundStyle(b.percent <= 20 && !b.onAC ? Color.orange : Color.white.opacity(0.5))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Battery \(b.percent) percent\(b.isCharging ? ", charging" : "")")
                }
            }
            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1).fixedSize()
        }
    }

    private var presets: some View {
        let minutes = custom ?? actions.customMinutes()
        return HStack(spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.18)) { choosingTimer = false } } label: {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
            }
            .buttonStyle(IslandButtonStyle(diameter: 28))
            .accessibilityLabel("Back")
            preset("25", "Focus") { actions.startTimer(.focus, 25) }
            preset("5", "Break") { actions.startTimer(.rest, 5) }
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                stepper("minus", "Fewer minutes") { custom = max(1, minutes - (minutes > 10 ? 5 : 1)) }
                VStack(spacing: 0) {
                    Text("\(minutes)").font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                    Text("min").font(.system(size: 9, weight: .medium)).foregroundStyle(Color.white.opacity(0.5))
                }
                .frame(width: 34)
                stepper("plus", "More minutes") { custom = min(180, minutes + (minutes >= 10 ? 5 : 1)) }
            }
            Button { actions.startTimer(.focus, minutes) } label: {
                Image(systemName: "play.fill").font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(IslandButtonStyle(diameter: 32))
            .accessibilityLabel("Start \(minutes) minute timer")
        }
        .foregroundStyle(Color.white)
        .frame(maxHeight: .infinity)
    }

    private func preset(_ value: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(value).font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.6))
            }
            .frame(width: 54, height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(value) minutes")
    }

    private func stepper(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            .buttonStyle(IslandButtonStyle(diameter: 22))
            .accessibilityLabel(label)
    }
}

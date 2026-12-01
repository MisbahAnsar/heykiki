import SwiftUI
import NudgeCore

struct ExpandedIdleView: View {
    let topInset: CGFloat
    let actions: IslandActions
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

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    if let m = actions.nextMeeting() {
                        // Next meeting replaces the date line: "Design sync · in 25 min".
                        HStack(spacing: 5) {
                            Image(systemName: m.service == nil ? "calendar" : "video.fill").font(.system(size: 9.5, weight: .semibold))
                            Text(m.title).lineLimit(1).truncationMode(.tail)
                            Text("· \(CalendarLogic.relative(to: m.start, now: ctx.date))").fixedSize()
                            if actions.laterMeetings() > 0 { Text("· +\(actions.laterMeetings()) later").fixedSize().opacity(0.7) }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(m.start.timeIntervalSince(ctx.date) <= 5 * 60 ? Color.orange : Color.white.opacity(0.6))
                        .frame(maxWidth: 230, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Next meeting \(m.title), \(CalendarLogic.relative(to: m.start, now: ctx.date))")
                    } else {
                        Text(ctx.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.5))
                    }
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.white)
                }
                Spacer(minLength: 8)
                if actions.nextMeeting() != nil {
                    // The meeting line needs the room; battery stays in the menu bar and Battery notices.
                    EmptyView()
                } else if let battery = BatteryMonitor.read() {
                    VStack(alignment: .trailing, spacing: 2) {
                        Image(systemName: BatteryLogic.symbol(percent: battery.percent, charging: battery.isCharging))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(battery.percent <= 20 && !battery.onAC ? Color.orange : Color.white.opacity(0.7))
                        Text("\(battery.percent)%")
                            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Battery \(battery.percent) percent\(battery.isCharging ? ", charging" : "")")
                    .padding(.trailing, 4)
                } else {
                    VStack(alignment: .trailing, spacing: 3) {
                        Image(systemName: "music.note")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.4))
                        Text("Nothing playing")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                if let m = actions.nextMeeting(), let link = m.link, m.start.timeIntervalSince(ctx.date) <= 15 * 60 {
                    Button { actions.openURL(link) } label: {
                        Image(systemName: "video.fill").font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 34))
                    .padding(.leading, 8)
                    .help("Join \(m.title) (\(m.service ?? "link"))")
                    .accessibilityLabel("Join \(m.title)")
                }
                Button(action: actions.ai.startVoice) {
                    Image(systemName: "mic.fill").font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 34))
                .padding(.leading, 8)
                .help("Ask Kiki (hold ⌃Space to talk, let go to send)")
                .accessibilityLabel("Ask Kiki")
                if actions.timerAvailable() {
                    Button { withAnimation(.easeInOut(duration: 0.18)) { choosingTimer = true } } label: {
                        Image(systemName: "timer").font(.system(size: 15, weight: .semibold))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 34))
                    .padding(.leading, 6)
                    .accessibilityLabel("Start a focus timer")
                }
            }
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

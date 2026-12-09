import SwiftUI
import NudgeCore

// The expanded Island of the side style: a tall card that grows out of the screen edge. Music, the clock and the
// timer are laid out for a narrow column; Kiki sessions and notices reuse the existing cards.

struct SideExpandedContent: View {
    @ObservedObject var model: IslandViewModel
    let actions: IslandActions

    var body: some View {
        switch model.activity {
        case .notice(let n)?:
            NoticeView(notice: n, layout: model.layout, attached: false, actions: actions)
        case .media(let m)?:
            SideMediaView(item: m, actions: actions)
        case .assistant(.session(let s))?:
            AISessionView(s: s, topInset: 0, ai: actions.ai, voiceEnabled: model.isPro,
                          showAll: model.expandedAnswerID == s.id,
                          reduceMotion: model.reduceMotion, toggleShowMore: { model.toggleShowMore(s.id) },
                          answerScrolled: { model.answerScrolled() })
        case .assistant(let a)?:
            ExpandedAssistantView(phase: a, topInset: 0, cancel: actions.cancelAssistant)
        case .timer(let t)?:
            SideTimerView(timer: t, actions: actions)
        case .none:
            SideIdleView(actions: actions, voiceEnabled: model.isPro, choosingTimer: $model.timerPicker)
        }
    }
}

/// Full-width button for the narrow cards.
private struct SideActionButton: View {
    let title: String
    let symbol: String
    var prominent = false
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11.5, weight: .bold))
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .foregroundStyle(prominent ? Color.black : Color.white)
            .background(Capsule().fill(prominent ? Color.white.opacity(hovering ? 1 : 0.92) : Color.white.opacity(hovering ? 0.2 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// 30 pt round-rect icon button next to the full-width one.
private struct SideSquareButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.white.opacity(configuration.isPressed ? 0.6 : 0.95))
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.white.opacity(configuration.isPressed ? 0.22 : 0.12)))
            .contentShape(Circle())
    }
}

// MARK: - Music

struct SideMediaView: View {
    let item: NowPlaying
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ArtworkView(url: item.artworkURL, source: item.source, size: 50, cornerRadius: 12)
                    .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.58))
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 12)
                    .frame(width: 18, alignment: .trailing)
            }
            if item.duration != nil {
                PlaybackProgress(item: item, tint: item.source.tint) { actions.perform(.seek($0)) }
            } else {
                Color.clear.frame(height: 16)
            }
            HStack(spacing: 20) {
                Button { actions.perform(.previous) } label: { Image(systemName: "backward.fill").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(IslandButtonStyle(diameter: 30))
                    .disabled(!item.canSkip)
                    .accessibilityLabel("Previous track")
                Button { actions.perform(.togglePlayPause) } label: {
                    Image(systemName: item.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IslandButtonStyle(diameter: 36))
                .accessibilityLabel(item.isPlaying ? "Pause" : "Play")
                Button { actions.perform(.next) } label: { Image(systemName: "forward.fill").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(IslandButtonStyle(diameter: 30))
                    .disabled(!item.canSkip)
                    .accessibilityLabel("Next track")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity)
    }

    private var subtitle: String {
        if item.isAdvertisement { return "Advertisement" }
        let parts = [item.artist, item.album].filter { !$0.isEmpty && $0 != item.title }
        return parts.isEmpty ? item.source.displayName : parts.joined(separator: " - ")
    }
}

// MARK: - Timer

struct SideTimerView: View {
    let timer: FocusTimerState
    let actions: IslandActions

    var body: some View {
        TimelineView(.periodic(from: .now, by: timer.isRunning ? 1 : 3600)) { ctx in
            let now = timer.isRunning ? ctx.date : Date()
            VStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.13), lineWidth: 5)
                    Circle().trim(from: 0, to: max(0.01, timer.progress(at: now)))
                        .stroke(timer.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(FocusTimerState.clock(timer.remaining(at: now)))
                            .font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(timer.isRunning ? timer.title : "Paused")
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(timer.tint.opacity(0.9)).lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                }
                .frame(width: 104, height: 104)
                HStack(spacing: 12) {
                    Button { actions.extendTimer(5) } label: { Text("+5").font(.system(size: 11.5, weight: .bold, design: .rounded)) }
                        .buttonStyle(IslandButtonStyle(diameter: 30))
                        .accessibilityLabel("Add five minutes")
                    Button(action: actions.toggleTimer) {
                        Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 36))
                    .accessibilityLabel(timer.isRunning ? "Pause timer" : "Resume timer")
                    Button(action: actions.stopTimer) { Image(systemName: "stop.fill").font(.system(size: 12, weight: .semibold)) }
                        .buttonStyle(IslandButtonStyle(diameter: 30))
                        .accessibilityLabel("Stop timer")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Idle: clock, next meeting, quick actions

struct SideIdleView: View {
    let actions: IslandActions
    var voiceEnabled = false
    @Binding var choosingTimer: Bool
    @LocalState private var custom: Int? = nil

    var body: some View {
        Group {
            if choosingTimer { presets } else { clock }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 14)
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
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.greeting(ctx.date))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 32, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(Color.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 1)
                detail(ctx.date, meeting: meeting).padding(.top, 5)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if voiceEnabled {
                        SideActionButton(title: "Ask Kiki", symbol: "mic.fill", prominent: true, action: actions.ai.startVoice)
                            .help("Hold ⌃Space to talk, let go to send")
                    }
                    if let m = meeting, let link = m.link, m.start.timeIntervalSince(ctx.date) <= 15 * 60 {
                        Button { actions.openURL(link) } label: { Image(systemName: "video.fill").font(.system(size: 12, weight: .semibold)) }
                            .buttonStyle(SideSquareButton())
                            .help("Join \(m.title) (\(m.service ?? "link"))")
                            .accessibilityLabel("Join \(m.title)")
                    }
                    if actions.timerAvailable() {
                        Button { withAnimation(.easeInOut(duration: 0.18)) { choosingTimer = true } } label: {
                            Image(systemName: "timer").font(.system(size: 13, weight: .semibold))
                        }
                        .buttonStyle(SideSquareButton())
                        .help("Start a focus timer")
                        .accessibilityLabel("Start a focus timer")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func detail(_ now: Date, meeting: MeetingCandidate?) -> some View {
        if let m = meeting {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: m.service == nil ? "calendar" : "video.fill").font(.system(size: 10, weight: .semibold))
                    Text(m.title).lineLimit(1).truncationMode(.tail)
                }
                Text(CalendarLogic.relative(to: m.start, now: now)).opacity(0.8)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(m.start.timeIntervalSince(now) <= 5 * 60 ? Color.orange : Color.white.opacity(0.65))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Next meeting \(m.title), \(CalendarLogic.relative(to: m.start, now: now))")
        } else {
            HStack(spacing: 8) {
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
            .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
        }
    }

    private var presets: some View {
        let minutes = custom ?? actions.customMinutes()
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { withAnimation(.easeInOut(duration: 0.18)) { choosingTimer = false } } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 28))
                .accessibilityLabel("Back")
                Text("Focus timer").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                preset("25", "Focus") { actions.startTimer(.focus, 25) }
                preset("5", "Break") { actions.startTimer(.rest, 5) }
            }
            HStack(spacing: 4) {
                stepper("minus", "Fewer minutes") { custom = max(1, minutes - (minutes > 10 ? 5 : 1)) }
                VStack(spacing: 0) {
                    Text("\(minutes) min").font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                }
                .frame(maxWidth: .infinity)
                stepper("plus", "More minutes") { custom = min(180, minutes + (minutes >= 10 ? 5 : 1)) }
            }
            Spacer(minLength: 0)
            SideActionButton(title: "Start \(minutes) min", symbol: "play.fill", prominent: true) { actions.startTimer(.focus, minutes) }
        }
        .foregroundStyle(Color.white)
    }

    private func preset(_ value: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(value).font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.1)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(value) minutes")
    }

    private func stepper(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
            .buttonStyle(IslandButtonStyle(diameter: 28))
            .accessibilityLabel(label)
    }
}

import SwiftUI
import NudgeCore

// MARK: - Focus timer

extension FocusTimerState {
    var tint: Color { kind == .focus ? Color(red: 1.0, green: 0.62, blue: 0.26) : Color(red: 0.35, green: 0.85, blue: 0.75) }
}

/// Re-renders once per second only while the timer is running; a paused timer is static.
private struct TimerTicker<Content: View>: View {
    let running: Bool
    @ViewBuilder var content: (Date) -> Content
    var body: some View {
        if running {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in content(ctx.date) }
        } else {
            content(Date())
        }
    }
}

struct CompactTimerView: View {
    let timer: FocusTimerState
    let layout: IslandLayout
    let attached: Bool

    var body: some View {
        TimerTicker(running: timer.isRunning) { now in
            Wings(layout: layout, attached: attached) {
                ProgressRing(progress: timer.progress(at: now), tint: timer.tint, size: attached ? 16 : 18)
            } trailing: {
                Text(FocusTimerState.clock(timer.remaining(at: now)))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(timer.isRunning ? timer.tint : Color.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .overlay {
                if !attached {
                    Text(timer.isRunning ? timer.title : "\(timer.title) · Paused")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                        .padding(.horizontal, layout.wingWidth + 4)
                }
            }
        }
    }
}

struct ExpandedTimerView: View {
    let timer: FocusTimerState
    let topInset: CGFloat
    let actions: IslandActions

    var body: some View {
        TimerTicker(running: timer.isRunning) { now in
            VStack(spacing: 10) {
                HStack(alignment: .center, spacing: 14) {
                    ZStack {
                        ProgressRing(progress: timer.progress(at: now), tint: timer.tint, size: 40)
                        Image(systemName: timer.kind == .focus ? "brain.head.profile" : "cup.and.saucer.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(timer.tint)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(timer.isRunning ? timer.title : "\(timer.title) · Paused")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.6))
                        Text(FocusTimerState.clock(timer.remaining(at: now)))
                            .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 10) {
                        Button { actions.extendTimer(5) } label: {
                            Text("+5").font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .buttonStyle(IslandButtonStyle(diameter: 34))
                        .accessibilityLabel("Add five minutes")
                        Button(action: actions.toggleTimer) {
                            Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(IslandButtonStyle(diameter: 38))
                        .accessibilityLabel(timer.isRunning ? "Pause timer" : "Resume timer")
                        Button(action: actions.stopTimer) {
                            Image(systemName: "stop.fill").font(.system(size: 14, weight: .semibold))
                        }
                        .buttonStyle(IslandButtonStyle(diameter: 34))
                        .accessibilityLabel("Stop timer")
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(timer.tint).frame(width: max(4, g.size.width * timer.progress(at: now)))
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, topInset > 0 ? topInset + 8 : 16)
        .padding(.bottom, 12)
    }
}

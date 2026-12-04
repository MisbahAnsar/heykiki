import SwiftUI
import NudgeCore

/// The closed Island while "Show Kiki in the closed notch" is on: ghost in the left wing, camera area empty,
/// one signal in the right wing.
struct ClosedIslandView: View {
    let activity: IslandActivity?
    @ObservedObject var closed: ClosedNotchModel
    let layout: IslandLayout
    let attached: Bool
    let reduceMotion: Bool
    /// The side pill: ghost on top, the signal below, instead of one on each side of the notch.
    var vertical = false
    /// Kiki off: the vertical pill shows just the signal.
    var showGhost = true

    private var session: AISnapshot? {
        if case .assistant(let a)? = activity { return a.session }
        return nil
    }

    private var phase: AssistantPhase? {
        if case .assistant(let a)? = activity, a.session == nil { return a }
        return nil
    }

    private var inputs: ClosedNotchInputs {
        var i = ClosedNotchInputs()
        if closed.speaking { i.kiki = .speaking }
        switch activity {
        case .claudePermission(let c)?: i.claudeWaiting = c.waiting + 1
        case .assistant?:
            if let s = session {
                switch s.stage {
                case .listening, .transcribing: i.kiki = .listening
                case .thinking, .planning, .running: i.kiki = .thinking
                default: i.kiki = closed.speaking ? .speaking : .idle   // waiting on you, or just finished
                }
            } else if let p = phase {
                switch p {
                case .listening: i.kiki = .listening
                case .speaking: i.kiki = .speaking
                case .idle: break
                default: i.kiki = .thinking
                }
            }
        case .timer(let t)?: i.timer = t
        case .media(let m)?: i.music = m.isPlaying ? m.source : nil
        case .notice?, nil: break
        }
        i.meetingStart = closed.meetingStart
        i.lowBattery = closed.lowBattery
        i.voice = closed.voice
        return i
    }

    var body: some View {
        let signal = ClosedNotch.signal(inputs)
        if vertical { column(signal) } else { row(signal) }
    }

    /// Ghost at the top, a hairline, then the one signal; centred when there is no ghost.
    private func column(_ signal: ClosedSignal) -> some View {
        VStack(spacing: 0) {
            if showGhost {
                ClosedGhost(mood: mood(signal), reduceMotion: reduceMotion)
                    .frame(width: 22, height: 16)
                    .frame(height: 22)
                    .padding(.top, 13)
                    .accessibilityHidden(true)
                Capsule().fill(Color.white.opacity(0.14)).frame(width: 14, height: 1).padding(.vertical, 6)
                Spacer(minLength: 0)
            }
            trailing(signal)
                .frame(maxWidth: .infinity, minHeight: 22)
                .padding(.horizontal, 3)
            if showGhost { Spacer(minLength: 0).frame(maxHeight: 12) }
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ signal: ClosedSignal) -> some View {
        HStack(spacing: 0) {
            ClosedGhost(mood: mood(signal), reduceMotion: reduceMotion)
                .frame(width: 22, height: 16)
                .frame(width: layout.wingWidth, alignment: .center)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            trailing(signal)
                .frame(width: layout.wingWidth, alignment: .center)
        }
        .padding(.horizontal, attached ? 2 : 6)
        .frame(height: attached ? layout.notchInset : min(layout.size.height, 34))
        // Without a notch there is room in the middle: keep today's title there.
        .overlay {
            if !attached, let title = floatingTitle {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, layout.wingWidth + 4)
            }
        }
    }

    private var floatingTitle: String? {
        switch activity {
        case .media(let m)?: return m.title
        case .timer(let t)?: return t.isRunning ? t.title : "\(t.title) · Paused"
        default: return nil
        }
    }

    /// The microphone level while listening: the session's (hotkey or hands-free), or the demo assistant's.
    private var listeningLevel: Double {
        if let s = session { return s.level }
        if case .listening(let level)? = phase { return level }
        return 0
    }

    private func mood(_ signal: ClosedSignal) -> KikiMood {
        if case .kiki(let m) = signal { return m }
        return .idle
    }

    @ViewBuilder private func trailing(_ signal: ClosedSignal) -> some View {
        switch signal {
        case .permission(let n):
            HStack(spacing: 3) {
                Image(systemName: "hand.raised.fill").font(.system(size: 10, weight: .semibold))
                Text("\(n)").font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Color.orange)
        case .kiki(let mood):
            if let s = session, s.typing {
                AICompactTrailing(s: s)
            } else if mood == .listening {
                VoiceBars(mode: .listening, level: listeningLevel, reduceMotion: reduceMotion)
            } else if mood == .speaking {
                VoiceBars(mode: .speaking, output: closed.outputLevel, reduceMotion: reduceMotion)
            } else if case .working(let t)? = phase {
                ProgressRing(progress: t.status == .running ? t.progress : 1, tint: t.status == .failed ? .red : aiAccent, size: 15)
            } else if mood == .thinking {
                ProcessingSpinner(reduceMotion: reduceMotion)
            } else if let s = session {
                AICompactTrailing(s: s)
            } else if case .error? = phase {
                Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.orange)
            } else {
                VoiceBars(mode: .speaking, output: closed.outputLevel, reduceMotion: reduceMotion)
            }
        case .armed:
            VoiceBars(mode: .armed, reduceMotion: reduceMotion)
        case .voiceError:
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.orange)
                .accessibilityLabel(VoiceState.error.accessibilityLabel)
        case .timer(let t):
            TimelineView(.periodic(from: .now, by: 1)) { context in clock(t, at: context.date, color: t.tint) }
        case .pausedTimer(let t):
            clock(t, at: Date(), color: Color.white.opacity(0.55))
        case .meeting(let minutes):
            HStack(spacing: 2.5) {
                Image(systemName: "calendar").font(.system(size: 9.5, weight: .semibold))
                Text("\(minutes)m").font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(minutes <= 1 ? Color.orange : Color.white.opacity(0.9))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Meeting in \(minutes) minute\(minutes == 1 ? "" : "s")")
        case .music(let source):
            EqualizerBars(playing: true, tint: source.tint, height: 13)
        case .lowBattery(let percent):
            // Stacked: glyph and number side by side don't fit a wing.
            VStack(spacing: 0) {
                Image(systemName: "battery.25").font(.system(size: 9, weight: .semibold))
                Text("\(percent)%").font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit()).fixedSize()
            }
            .foregroundStyle(Color.orange)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Device battery \(percent) percent")
        case .ready:
            ReadyDot(reduceMotion: reduceMotion)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
        }
    }

    private func clock(_ t: FocusTimerState, at now: Date, color: Color) -> some View {
        Text(FocusTimerState.clock(t.remaining(at: now)))
            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.trailing, 1)
    }
}

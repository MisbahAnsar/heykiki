import SwiftUI
import NudgeCore

/// Actions the Island can trigger; implemented by the app delegate.
struct IslandActions {
    var perform: (MediaCommand) -> Void = { _ in }
    var openPreferences: () -> Void = {}
    var cancelAssistant: () -> Void = {}
    var quit: () -> Void = {}
    /// Tapping a notice that carries an action (e.g. reveal a download) or its button ("Join").
    var noticeAction: (IslandNotice) -> Void = { _ in }
    var timerAvailable: () -> Bool = { false }
    var startTimer: (FocusTimerState.Kind, _ minutes: Int) -> Void = { _, _ in }
    var toggleTimer: () -> Void = {}
    var stopTimer: () -> Void = {}
    var extendTimer: (_ minutes: Int) -> Void = { _ in }
    var customMinutes: () -> Int = { 15 }
    /// Next meeting for the expanded Island (Calendar activity), nil when none or not allowed.
    var nextMeeting: () -> MeetingCandidate? = { nil }
    /// Meetings after the next one, later today (0 when unknown).
    var laterMeetings: () -> Int = { 0 }
    var openURL: (URL) -> Void = { _ in }
    var ai = AIControls()
    var claude = ClaudeActions()
}

/// Root of the transparent panel. Only the Island itself is drawn; everything else is clear.
struct IslandRootView: View {
    @ObservedObject var model: IslandViewModel
    let actions: IslandActions

    var body: some View {
        let layout = model.layout
        VStack(spacing: 0) {
            IslandSurface(model: model, layout: layout, actions: actions)
                .frame(width: layout.size.width, height: layout.size.height)
                .padding(.top, layout.topOffset)
            Spacer(minLength: 0)
        }
        .frame(width: IslandGeometry.windowSize.width, height: IslandGeometry.windowSize.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

private struct IslandSurface: View {
    @ObservedObject var model: IslandViewModel
    let layout: IslandLayout
    let actions: IslandActions

    private var shape: IslandShape { IslandShape(bottomRadius: layout.bottomRadius, earRadius: layout.earRadius) }
    private var expanded: Bool { model.presentation == .expanded }
    private var floating: Bool { model.style == .floating }

    var body: some View {
        ZStack(alignment: .top) {
            // Pitch black — must match the hardware notch / bezel exactly when attached.
            shape.fill(Color.black)
            if floating {
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
                shape.stroke(Color.white.opacity(0.08), lineWidth: 0.75)
            }
            IslandContent(model: model, layout: layout, actions: actions)
                .padding(.horizontal, layout.earRadius)
                .id(contentID)
                .transition(.islandContent(reduceMotion: model.reduceMotion))
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.5 : (floating ? 0.25 : 0)),
                radius: expanded ? 22 : 8, x: 0, y: expanded ? 10 : 3)
        .scaleEffect(model.isPressed ? 0.975 : 1, anchor: .top)
        .animation(.easeOut(duration: 0.12), value: model.isPressed)
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !model.isPressed { model.isPressed = true } }
            .onEnded { v in
                model.isPressed = false
                guard abs(v.translation.width) < 8 && abs(v.translation.height) < 8 else { return }
                if case .notice(let n)? = model.activity, n.action != nil, n.buttonTitle == nil {
                    actions.noticeAction(n)
                } else {
                    model.click()
                }
            })
        .contextMenu {
            Button("Preferences…", action: actions.openPreferences)
            Divider()
            Button("Quit HeyKiki", action: actions.quit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: expanded ? "Collapse" : "Expand") { model.click() }
    }

    /// Changes only when the kind of content changes (never on progress ticks).
    private var contentID: String {
        let p: String
        switch model.presentation {
        case .expanded: p = "x"
        default: p = "c"
        }
        // The closed ghost layout keeps one identity, so the ghost stays put while only the right wing changes.
        if model.usesLiveView { return "c.live" }
        // AI session and its approval step share one identity so the Island morphs instead of cross-fading.
        let kind = model.contentKind == .aiApproval ? IslandContentKind.aiSession : model.contentKind
        return "\(p).\(kind).\(model.activity?.transitionKey ?? "idle")"
    }

    private var accessibilityLabel: String {
        if model.usesLiveView && model.activity == nil { return "Kiki is running" }
        switch model.activity {
        case .media(let m)?: return "HeyKiki. \(m.isPlaying ? "Playing" : "Paused"): \(m.title)\(m.artist.isEmpty ? "" : " by \(m.artist)")"
        case .assistant(let a)?: return "Kiki. \(a.label)"
        case .notice(let n)?: return "HeyKiki. \(n.title)\(n.subtitle.isEmpty ? "" : ". \(n.subtitle)")"
        case .timer(let t)?: return "HeyKiki \(t.title) timer, \(FocusTimerState.clock(t.remaining())) left\(t.isRunning ? "" : ", paused")"
        case .claudePermission(let c)?: return "Claude Code, \(c.project). Permission needed for \(c.tool)"
        case .none: return "HeyKiki"
        }
    }
}

private struct IslandContent: View {
    @ObservedObject var model: IslandViewModel
    let layout: IslandLayout
    let actions: IslandActions

    var body: some View {
        let attached = model.style == .attached
        Group {
            if model.usesLiveView {
                ClosedIslandView(activity: model.activity, closed: model.closed, layout: layout, attached: attached, reduceMotion: model.reduceMotion)
            } else {
            switch (model.presentation, model.activity) {
            case (.expanded, .claudePermission(let c)?):
                ClaudePermissionView(card: c, topInset: attached ? layout.notchInset : 0, actions: actions.claude)
            case (_, .claudePermission(let c)?):
                Wings(layout: layout, attached: attached) {
                    Image(systemName: "hand.raised.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.orange)
                } trailing: {
                    Text("\(c.waiting + 1)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Color.orange)
                }
            case (.expanded, .media(let m)?):
                ExpandedMediaView(item: m, topInset: attached ? layout.notchInset : 0, actions: actions)
            case (.expanded, .assistant(let a)?) where a.session != nil:
                AISessionView(s: a.session!, topInset: attached ? layout.notchInset : 0, ai: actions.ai)
            case (.expanded, .assistant(let a)?):
                ExpandedAssistantView(phase: a, topInset: attached ? layout.notchInset : 0, cancel: actions.cancelAssistant)
            case (_, .notice(let n)?):
                NoticeView(notice: n, layout: layout, attached: attached, actions: actions)
            case (.expanded, .timer(let t)?):
                ExpandedTimerView(timer: t, topInset: attached ? layout.notchInset : 0, actions: actions)
            case (_, .timer(let t)?):
                CompactTimerView(timer: t, layout: layout, attached: attached)
            case (.expanded, .none):
                ExpandedIdleView(topInset: attached ? layout.notchInset : 0, actions: actions, choosingTimer: $model.timerPicker)
            case (_, .media(let m)?):
                if model.contentKind == .mediaBump {
                    MediaBumpView(item: m, layout: layout, attached: attached)
                } else {
                    CompactMediaView(item: m, layout: layout, attached: attached)
                }
            case (_, .assistant(let a)?) where a.session != nil:
                Wings(layout: layout, attached: attached) { AICompactLeading(s: a.session!) } trailing: { AICompactTrailing(s: a.session!) }
            case (_, .assistant(let a)?):
                CompactAssistantView(phase: a, layout: layout, attached: attached)
            case (_, .none):
                Color.clear
            }
            }
        }
        .frame(width: layout.bodyWidth, height: layout.size.height, alignment: .top)
    }
}

// MARK: - Compact

/// Left/right "wings" around the physical notch (attached) or a small inline row (floating).
private struct Wings<Leading: View, Trailing: View>: View {
    let layout: IslandLayout
    let attached: Bool
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: layout.wingWidth, alignment: .center)
            Spacer(minLength: 0)
            trailing.frame(width: layout.wingWidth, alignment: .center)
        }
        .padding(.horizontal, attached ? 2 : 6)
        .frame(height: attached ? layout.notchInset : min(layout.size.height, 34))
    }
}

private struct CompactMediaView: View {
    let item: NowPlaying
    let layout: IslandLayout
    let attached: Bool

    var body: some View {
        Wings(layout: layout, attached: attached) {
            ArtworkView(url: item.artworkURL, source: item.source, size: attached ? 20 : 22, cornerRadius: 6)
                .opacity(item.isPlaying ? 1 : 0.7)
        } trailing: {
            if item.isPlaying {
                EqualizerBars(playing: true, tint: item.source.tint, height: 13)
            } else {
                Image(systemName: "pause.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .overlay {
            if !attached {
                Text(item.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, layout.wingWidth + 4)
            }
        }
    }
}

private struct MediaBumpView: View {
    let item: NowPlaying
    let layout: IslandLayout
    let attached: Bool

    var body: some View {
        if attached {
            VStack(spacing: 0) {
                Wings(layout: layout, attached: true) {
                    ArtworkView(url: item.artworkURL, source: item.source, size: 20, cornerRadius: 6)
                } trailing: {
                    EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 13)
                }
                titleLine.padding(.horizontal, 18).frame(height: layout.size.height - layout.notchInset - 4)
            }
        } else {
            HStack(spacing: 10) {
                ArtworkView(url: item.artworkURL, source: item.source, size: 32, cornerRadius: 8)
                titleLine
                Spacer(minLength: 4)
                EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 13)
            }
            .padding(.horizontal, 12)
            .frame(height: layout.size.height)
        }
    }

    private var titleLine: some View {
        HStack(spacing: 5) {
            Text(item.title).foregroundStyle(Color.white)
            if !item.artist.isEmpty {
                Text("·").foregroundStyle(Color.white.opacity(0.4))
                Text(item.artist).foregroundStyle(Color.white.opacity(0.6)).layoutPriority(-1)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: attached ? .center : .leading)
    }
}

private struct CompactAssistantView: View {
    let phase: AssistantPhase
    let layout: IslandLayout
    let attached: Bool
    private let accent = Color(red: 0.62, green: 0.55, blue: 1.0)

    var body: some View {
        Wings(layout: layout, attached: attached) {
            Image(systemName: leadingSymbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(leadingColor)
                .symbolRenderingMode(.hierarchical)
        } trailing: {
            switch phase {
            case .listening(let level): VoiceWaveform(level: level, tint: accent, bars: 4, height: 14)
            case .thinking: ThinkingIndicator(tint: accent, size: 13)
            case .speaking: VoiceWaveform(level: 0.7, tint: .white, bars: 4, height: 12)
            case .working(let t): ProgressRing(progress: t.status == .running ? t.progress : 1, tint: t.status == .failed ? .red : accent, size: 15)
            case .error: Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.orange)
            case .idle, .session: EmptyView()
            }
        }
    }

    private var leadingSymbol: String {
        switch phase {
        case .listening: return "mic.fill"
        case .working(let t): return t.status == .succeeded ? "checkmark.circle.fill" : "sparkles"
        case .error: return "exclamationmark.triangle.fill"
        default: return "sparkles"
        }
    }

    private var leadingColor: Color {
        switch phase {
        case .working(let t) where t.status == .succeeded: return .green
        case .error: return .orange
        default: return accent
        }
    }
}

private struct NoticeView: View {
    let notice: IslandNotice
    let layout: IslandLayout
    let attached: Bool
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 1) {
                    Text(notice.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white)
                        .truncationMode(.middle)
                    if !notice.subtitle.isEmpty {
                        Text(notice.subtitle).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if let start = notice.countdownTo {
                    // Live countdown (meetings). Ticks once a second only while this notice is on screen.
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(MeetingLinks.countdown(to: start, now: ctx.date))
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(start.timeIntervalSince(ctx.date) <= 60 ? Color.orange : Color.white.opacity(0.85))
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .fixedSize()
                } else if !notice.accessory.isEmpty {
                    Text(notice.accessory)
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tint == .white ? Color.white.opacity(0.85) : tint)
                        .fixedSize()
                }
                if let title = notice.buttonTitle, notice.action != nil {
                    Button(title) { actions.noticeAction(notice) }
                        .buttonStyle(NoticeButtonStyle())
                        .fixedSize()
                }
            }
            if let progress = notice.progress {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(Color.white.opacity(0.9))
                            .frame(width: max(4, g.size.width * min(1, max(0, progress))))
                    }
                }
                .frame(height: 4)
                .padding(.leading, 34)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, attached ? layout.notchInset + 2 : 0)
        .padding(.bottom, notice.progress != nil ? 8 : 0)
        .frame(height: layout.size.height)
    }

    @ViewBuilder private var icon: some View {
        if let path = notice.iconPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
        } else {
            Image(systemName: notice.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(tint.opacity(0.16)))
        }
    }

    private var tint: Color {
        switch notice.tone {
        case .positive: return .green
        case .warning: return .orange
        case .neutral: return .white
        }
    }
}

private struct NoticeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(Capsule().fill(Color.green.opacity(configuration.isPressed ? 0.55 : 0.8)))
            .contentShape(Capsule())
    }
}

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

private struct CompactTimerView: View {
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

private struct ExpandedTimerView: View {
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

// MARK: - Expanded

private struct ExpandedMediaView: View {
    let item: NowPlaying
    let topInset: CGFloat
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkView(url: item.artworkURL, source: item.source, size: 58, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.58))
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
                Spacer(minLength: 6)
                Button(action: actions.ai.startVoice) {
                    Image(systemName: "mic.fill").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 28))
                .help("Ask Kiki (hold ⌃Space to talk, let go to send)")
                .accessibilityLabel("Ask Kiki")
                VStack(alignment: .trailing, spacing: 8) {
                    Image(systemName: item.source.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(item.source.tint)
                        .accessibilityLabel(item.source.displayName)
                    EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 12)
                }
            }
            if item.duration != nil {
                PlaybackProgress(item: item, tint: item.source.tint) { actions.perform(.seek($0)) }
            } else {
                Color.clear.frame(height: 16)
            }
            HStack(spacing: 26) {
                Button { actions.perform(.previous) } label: {
                    Image(systemName: "backward.fill").font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .disabled(!item.canSkip)
                .accessibilityLabel("Previous track")

                Button { actions.perform(.togglePlayPause) } label: {
                    Image(systemName: item.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IslandButtonStyle(diameter: 38))
                .accessibilityLabel(item.isPlaying ? "Pause" : "Play")

                Button { actions.perform(.next) } label: {
                    Image(systemName: "forward.fill").font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .disabled(!item.canSkip)
                .accessibilityLabel("Next track")
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset > 0 ? topInset + 6 : 16)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if item.isAdvertisement { return "Advertisement" }
        let parts = [item.artist, item.album].filter { !$0.isEmpty && $0 != item.title }
        return parts.isEmpty ? item.source.displayName : parts.joined(separator: " — ")
    }
}

private struct ExpandedIdleView: View {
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

private struct ExpandedAssistantView: View {
    let phase: AssistantPhase
    let topInset: CGFloat
    let cancel: () -> Void
    private let accent = Color(red: 0.62, green: 0.55, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(accent.opacity(0.18))
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                    Text("Kiki").font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.45))
                }
                Spacer()
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 26))
                .accessibilityLabel("Stop assistant")
            }
            detail
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset > 0 ? topInset + 6 : 16)
        .padding(.bottom, 12)
    }

    private var symbol: String {
        switch phase {
        case .listening: return "mic.fill"
        case .speaking: return "waveform"
        case .error: return "exclamationmark.triangle.fill"
        default: return "sparkles"
        }
    }

    private var title: String {
        switch phase {
        case .listening: return "Listening…"
        case .thinking: return "Thinking…"
        case .speaking: return "Speaking"
        case .working(let t): return t.title
        case .error: return "Something went wrong"
        case .idle, .session: return ""
        }
    }

    @ViewBuilder private var detail: some View {
        switch phase {
        case .listening(let level):
            VoiceWaveform(level: level, tint: accent, bars: 28, height: 26).frame(maxWidth: .infinity)
        case .thinking:
            HStack(spacing: 8) {
                ThinkingIndicator(tint: accent, size: 14)
                Text("Working out an answer").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.6))
            }
            .frame(height: 26)
        case .speaking(let text):
            Text(text).font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.85)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .working(let task):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(task.detail).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.7)).lineLimit(1)
                    Spacer()
                    if let total = task.totalSteps {
                        Text("Step \(task.step) of \(total)").font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(task.status == .succeeded ? Color.green : accent)
                            .frame(width: max(6, geo.size.width * (task.progress ?? 0.1)))
                    }
                }
                .frame(height: 5)
            }
        case .error(let message):
            Text(message).font(.system(size: 12)).foregroundStyle(Color.orange.opacity(0.9)).lineLimit(2)
        case .idle, .session:
            EmptyView()
        }
    }
}

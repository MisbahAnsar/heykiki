import SwiftUI
import NudgeCore

/// Actions the Island can trigger; implemented by the app delegate.
struct IslandActions {
    var perform: (MediaCommand) -> Void = { _ in }
    var openPreferences: () -> Void = {}
    var cancelAssistant: () -> Void = {}
    var quit: () -> Void = {}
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

    var body: some View {
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if model.style == .floating {
                // Restrained top highlight for the free-floating pill.
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
                shape.stroke(Color.white.opacity(0.08), lineWidth: 0.75)
            }
            IslandContent(model: model, layout: layout, actions: actions)
                .padding(.horizontal, layout.earRadius)
                .id(contentID)
                .transition(.islandContent(reduceMotion: model.reduceMotion))
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.5 : (model.style == .floating ? 0.25 : 0)),
                radius: expanded ? 22 : 8, x: 0, y: expanded ? 10 : 3)
        .scaleEffect(model.isPressed ? 0.975 : 1, anchor: .top)
        .animation(.easeOut(duration: 0.12), value: model.isPressed)
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !model.isPressed { model.isPressed = true } }
            .onEnded { v in
                model.isPressed = false
                if abs(v.translation.width) < 8 && abs(v.translation.height) < 8 { model.click() }
            })
        .contextMenu {
            Button("Preferences…", action: actions.openPreferences)
            Divider()
            Button("Quit Nudge", action: actions.quit)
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
        return "\(p).\(model.contentKind).\(model.activity?.transitionKey ?? "idle")"
    }

    private var accessibilityLabel: String {
        switch model.activity {
        case .media(let m)?: return "Nudge. \(m.isPlaying ? "Playing" : "Paused"): \(m.title)\(m.artist.isEmpty ? "" : " by \(m.artist)")"
        case .assistant(let a)?: return "Nudge assistant. \(a.label)"
        case .notice(let n)?: return "Nudge. \(n.title)"
        case .none: return "Nudge"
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
            switch (model.presentation, model.activity) {
            case (.expanded, .media(let m)?):
                ExpandedMediaView(item: m, topInset: attached ? layout.notchInset : 0, actions: actions)
            case (.expanded, .assistant(let a)?):
                ExpandedAssistantView(phase: a, topInset: attached ? layout.notchInset : 0, cancel: actions.cancelAssistant)
            case (_, .notice(let n)?):
                NoticeView(notice: n, layout: layout, attached: attached)
            case (.expanded, .none):
                ExpandedIdleView(topInset: attached ? layout.notchInset : 0)
            case (_, .media(let m)?):
                if model.contentKind == .mediaBump {
                    MediaBumpView(item: m, layout: layout, attached: attached)
                } else {
                    CompactMediaView(item: m, layout: layout, attached: attached)
                }
            case (_, .assistant(let a)?):
                CompactAssistantView(phase: a, layout: layout, attached: attached)
            case (_, .none):
                Color.clear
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
            case .idle: EmptyView()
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

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: notice.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(tint.opacity(0.16)))
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white)
                if !notice.subtitle.isEmpty {
                    Text(notice.subtitle).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.55))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, attached ? layout.notchInset : 0)
        .frame(height: layout.size.height)
    }

    private var tint: Color {
        switch notice.tone {
        case .positive: return .green
        case .warning: return .orange
        case .neutral: return .white
        }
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

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ctx.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.5))
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Image(systemName: "music.note")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.4))
                    Text("Nothing playing")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, topInset > 0 ? topInset + 4 : 14)
        .padding(.bottom, 12)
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
                    Text("Nudge Assistant").font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.45))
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
        case .idle: return ""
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
        case .idle:
            EmptyView()
        }
    }
}

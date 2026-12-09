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
    var commandPanel = CommandPanelActions()
}

/// Root of the transparent panel. Only the Island itself is drawn; everything else is clear.
struct IslandRootView: View {
    @ObservedObject var model: IslandViewModel
    let actions: IslandActions

    var body: some View {
        let layout = model.layout
        let size = model.windowSize
        let surface = IslandSurface(model: model, layout: layout, actions: actions)
            .frame(width: layout.size.width, height: layout.size.height)
            // Size must animate even if becoming key drops the withAnimation transaction.
            .animation(model.opensPanel
                       ? IslandMotion.panel(reduceMotion: model.reduceMotion)
                       : IslandMotion.morph(reduceMotion: model.reduceMotion),
                       value: layout.size)
        Group {
            switch model.style {
            case .attached, .floating:
                VStack(spacing: 0) { surface.padding(.top, layout.topOffset); Spacer(minLength: 0) }
            case .dock:
                VStack(spacing: 0) { Spacer(minLength: 0); surface.padding(.bottom, layout.topOffset) }
            case .sideLeft:
                HStack(spacing: 0) { surface.padding(.leading, layout.topOffset); Spacer(minLength: 0) }
            case .sideRight:
                HStack(spacing: 0) { Spacer(minLength: 0); surface.padding(.trailing, layout.topOffset) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: model.style.isSide ? .center : .top)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.answerHeldNow) { _, held in actions.ai.holdDismiss(held) }
    }
}

private struct IslandSurface: View {
    @ObservedObject var model: IslandViewModel
    let layout: IslandLayout
    let actions: IslandActions

    private var shape: IslandShape { IslandShape(bottomRadius: layout.bottomRadius, earRadius: layout.earRadius) }
    private var expanded: Bool { model.presentation == .expanded }
    private var floating: Bool { model.style.isFree }
    private var anchor: UnitPoint { model.style.anchorEdge.unitPoint }
    /// Shadow falls away from the screen edge the capsule hangs off.
    private var shadowOffset: CGSize {
        let k: CGFloat = expanded ? 10 : 3
        switch model.style {
        case .sideLeft: return CGSize(width: k, height: 2)
        case .sideRight: return CGSize(width: -k, height: 2)
        case .dock: return CGSize(width: 0, height: -k / 2)
        default: return CGSize(width: 0, height: k)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Pitch black - must match the hardware notch / bezel exactly when attached.
            if floating && model.glass {
                KikiVisualEffect(material: .hudWindow)
                shape.fill(Color.black.opacity(0.30))
            } else {
                shape.fill(Color.black)
            }
            if floating {
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
                shape.stroke(Color.white.opacity(model.glass ? 0.22 : (model.style.isSide || model.style == .dock ? 0.13 : 0.08)), lineWidth: 0.75)
            }
            IslandContent(model: model, layout: layout, actions: actions)
                .padding(.horizontal, layout.earRadius)
                .id(contentID)
                .transition(.islandContent(reduceMotion: model.reduceMotion, anchor: anchor))
        }
        .clipShape(shape)
        .animation(model.opensPanel
                   ? IslandMotion.panel(reduceMotion: model.reduceMotion)
                   : IslandMotion.morph(reduceMotion: model.reduceMotion),
                   value: layout.bottomRadius)
        .animation(model.opensPanel
                   ? IslandMotion.panel(reduceMotion: model.reduceMotion)
                   : IslandMotion.morph(reduceMotion: model.reduceMotion),
                   value: layout.earRadius)
        .shadow(color: .black.opacity(expanded ? 0.5 : (floating ? 0.25 : 0)),
                radius: expanded ? 22 : 8, x: shadowOffset.width, y: shadowOffset.height)
        .scaleEffect(model.isPressed ? 0.975 : 1, anchor: anchor)
        .animation(.easeOut(duration: 0.12), value: model.isPressed)
        .contentShape(shape)
        .modifier(IslandPressModifier(model: model, actions: actions))
        .contextMenu {
            Button("Preferences…", action: actions.openPreferences)
            Divider()
            Button("Quit HeyKiki", action: actions.quit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: expanded ? "Close" : "Expand") {
            if expanded { model.collapse() } else { model.click() }
        }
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
        case .none: return "HeyKiki"
        }
    }
}

/// Compact / hovered: a click opens the Island. Expanded: the press gesture is off so clicks
/// on the panel (Ask field, tabs, empty chrome) never collapse it.
private struct IslandPressModifier: ViewModifier {
    @ObservedObject var model: IslandViewModel
    let actions: IslandActions

    func body(content: Content) -> some View {
        if model.presentation == .expanded {
            content
        } else {
            content.gesture(DragGesture(minimumDistance: 0)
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
        }
    }
}

private struct IslandContent: View {
    @ObservedObject var model: IslandViewModel
    let layout: IslandLayout
    let actions: IslandActions

    var body: some View {
        let attached = model.style == .attached
        let side = model.style.isSide
        Group {
            if model.usesLiveView {
                ClosedIslandView(activity: model.activity, closed: model.closed, layout: layout, attached: attached,
                                 reduceMotion: model.reduceMotion, vertical: side, showGhost: !side || model.showsKiki)
            } else if model.contentKind == .commandPanel {
                CommandPanelView(model: model, actions: actions.commandPanel, topInset: attached ? layout.notchInset : (side ? 12 : 0))
            } else if side, model.presentation == .expanded || model.contentKind == .notice {
                SideExpandedContent(model: model, actions: actions)
            } else {
                switch (model.presentation, model.activity) {
                case (.expanded, .media(let m)?):
                    ExpandedMediaView(item: m, topInset: attached ? layout.notchInset : 0, actions: actions,
                                      voiceEnabled: model.isPro)
                case (.expanded, .assistant(.session(let s))?):
                    AISessionView(s: s, topInset: attached ? layout.notchInset : 0, ai: actions.ai,
                                  voiceEnabled: model.isPro,
                                  showAll: model.expandedAnswerID == s.id, reduceMotion: model.reduceMotion,
                                  toggleShowMore: { model.toggleShowMore(s.id) },
                                  answerScrolled: { model.answerScrolled() })
                case (.expanded, .assistant(let a)?):
                    ExpandedAssistantView(phase: a, topInset: attached ? layout.notchInset : 0, cancel: actions.cancelAssistant)
                case (_, .notice(let n)?):
                    NoticeView(notice: n, layout: layout, attached: attached, actions: actions)
                case (.expanded, .timer(let t)?):
                    ExpandedTimerView(timer: t, topInset: attached ? layout.notchInset : 0, actions: actions)
                case (_, .timer(let t)?):
                    CompactTimerView(timer: t, layout: layout, attached: attached)
                case (.expanded, .none):
                    ExpandedIdleView(topInset: attached ? layout.notchInset : 0, actions: actions,
                                     voiceEnabled: model.isPro, choosingTimer: $model.timerPicker)
                case (_, .media(let m)?):
                    if model.contentKind == .mediaBump {
                        MediaBumpView(item: m, layout: layout, attached: attached)
                    } else {
                        CompactMediaView(item: m, layout: layout, attached: attached)
                    }
                case (_, .assistant(.session(let s))?):
                    Wings(layout: layout, attached: attached) { AICompactLeading(s: s) } trailing: { AICompactTrailing(s: s) }
                case (_, .assistant(let a)?):
                    CompactAssistantView(phase: a, layout: layout, attached: attached)
                case (_, .none):
                    Color.clear
                }
            }
        }
        .frame(width: layout.bodyWidth, height: layout.size.height, alignment: side || model.style == .dock ? .center : .top)
    }
}

// MARK: - Compact

/// Left/right "wings" around the physical notch (attached) or a small inline row (floating).
struct Wings<Leading: View, Trailing: View>: View {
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

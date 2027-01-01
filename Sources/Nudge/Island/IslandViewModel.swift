import SwiftUI
import Combine
import NudgeCore

/// State machine for the Island: compact <-> hovered <-> expanded, plus transient banners.
/// All state changes are wrapped in the appropriate animation here, so views stay declarative.
@MainActor
final class IslandViewModel: ObservableObject {
    @Published private(set) var presentation: IslandPresentation = .compact
    @Published private(set) var activity: IslandActivity?
    @Published private(set) var showBump = false
    @Published private(set) var notch = NotchInfo(hasNotch: false, width: 0, height: 24)
    @Published private(set) var style: IslandStyle = .floating
    @Published private(set) var floatingTopOffset: CGFloat = 30
    /// Largest Island for the current screen (`IslandGeometry.maxExpandedSize`), set by the controller. Until it is,
    /// the Island is still kept inside its panel (`maxSize`).
    @Published private(set) var bounds: CGSize?
    @Published private(set) var isHovering = false
    @Published var isPressed = false
    /// Expanded idle view is showing the focus-timer presets instead of the clock.
    @Published var timerPicker = false
    @Published private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// "Show Kiki in the closed notch". Hidden until a plan is active.
    @Published private(set) var showsKiki: Bool
    /// Paid plan (Basic or Pro). Without one, Kiki stays out of the notch.
    @Published private(set) var planActive = false
    /// Pro voice in/out. Basic never shows Ask Kiki / the mic.
    @Published private(set) var isPro = false
    /// The Glass theme: free-standing Island styles are frosted glass instead of black (attached stays black to match the notch).
    @Published private(set) var glass: Bool
    let closed: ClosedNotchModel
    /// The open answer is held (hovered or just scrolled); mirrored to the controller through `AIControls.holdDismiss`.
    @Published private(set) var answerHeldNow = false
    /// The answer (snapshot id) the user opened with "Show more"; it resets with every new answer.
    @Published private(set) var expandedAnswerID: String?
    /// Click opened the command panel (hover only peeks).
    @Published var opensPanel = false
    @Published var panelTab: CommandPanelTab = .commands
    /// Live now-playing and timer for the command panel, even when the closed notch is showing something else.
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var focusTimer: FocusTimerState?
    @Published var panelThinking = false
    @Published var panelAnswer = ""
    /// "Thinking…", or that she is looking at your screen or something up on the web.
    @Published var panelStatus = "Thinking…"
    @Published var panelSymbol: String?
    /// The answer offers Copy / Insert / Save note; it may also offer Screen Recording.
    @Published var panelIsAnswer = false
    @Published var panelNeedsScreen = false
    @Published var panelScreenNote: String?
    /// Options to pick from, or a reminder question, under the panel's answer.
    @Published var panelChoices: [KikiChoice] = []
    @Published var panelOffer = false
    /// The pages an answer from the web came from.
    @Published var panelSources: [WebSource] = []
    /// "See screen" is on for the next question.
    @Published var panelSeeScreen = false
    /// A monitor that just connected. The Island stays open until the user picks a screen.
    @Published private(set) var displayAsk: DisplayAsk?
    /// Paths currently kept on the notch file shelf.
    @Published var shelfFiles: [String] = []
    /// Brief feedback after dropping files ("Kept 2 files", "Already here").
    @Published var shelfNote: String?
    /// True while a file drag is hovering over or approaching the notch.
    @Published var isFileDragOver = false
    private var shelfNoteTask: Task<Void, Never>?
    /// Paid plan (Basic or Pro). Without one, click does not open the panel.
    var hasPlan: () -> Bool = { false }
    var onNeedsPlan: () -> Void = {}

    private(set) var isPinned = false
    private var suppressHoverExpandUntilExit = false
    private var hoverTask: Task<Void, Never>?
    private var bumpTask: Task<Void, Never>?
    private let prefs: NudgePreferences
    private var cancellables = Set<AnyCancellable>()
    // Answer auto-dismiss (contract 5.5): one sleeping task, paused while hovered or scrolled, never polling.
    private var answerTask: Task<Void, Never>?
    private var scrollTask: Task<Void, Never>?
    private var answerShownID: String?
    private var answerDeadline: Date?
    private var answerRemaining: TimeInterval = 0
    private var scrollHoldUntil = Date.distantPast

    /// Controller hooks (window focus, haptics).
    var onExpandedChange: ((_ expanded: Bool, _ wantsKeyFocus: Bool) -> Void)?

    init(prefs: NudgePreferences, activities: ActivityCenter, closed: ClosedNotchModel) {
        self.prefs = prefs
        self.closed = closed
        showsKiki = false
        glass = prefs.theme == .glass
        prefs.$theme.removeDuplicates().dropFirst()
            .sink { [weak self] t in
                guard let self else { return }
                withAnimation(self.subtleAnimation) { self.glass = t == .glass }
            }
            .store(in: &cancellables)
        prefs.$showKikiInClosedNotch.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.refreshShowsKiki() }
            .store(in: &cancellables)
        activities.$current
            .sink { [weak self] a in self?.setActivity(a) }
            .store(in: &cancellables)
        activities.$media
            .sink { [weak self] np in self?.nowPlaying = np }
            .store(in: &cancellables)
        activities.$timer
            .sink { [weak self] t in self?.focusTimer = t }
            .store(in: &cancellables)
        // Developer previews (heykiki://dev/ai/preview/answer-*-all) press "Show more" on the open answer.
        NotificationCenter.default.publisher(for: Self.devShowMore)
            .sink { [weak self] _ in
                guard let self, case .assistant(.session(let s))? = self.activity, s.stage == .completed else { return }
                if self.expandedAnswerID != s.id { self.toggleShowMore(s.id) }
            }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
            .store(in: &cancellables)
    }

    // MARK: Derived layout

    var contentKind: IslandContentKind {
        if displayAsk != nil { return .displayAsk }
        if opensPanel, presentation == .expanded {
            if case .notice = activity { return .notice }
            if case .assistant(let a) = activity, let session = a.session, session.stage == .needsApproval {
                return .aiApproval
            }
            return .commandPanel
        }
        switch activity {
        case .none: return ClosedNotch.idleContent(showKiki: showsKiki, presentation: presentation)
        case .media: return showBump && presentation != .expanded ? .mediaBump : .media
        case .assistant(let a):
            guard let session = a.session else { return .assistant }
            if presentation != .expanded, session.doing != nil { return .looking }
            return presentation == .expanded && session.stage == .needsApproval ? .aiApproval : .aiSession
        case .timer: return .timer
        case .notice: return .notice
        }
    }

    /// The ghost-and-signal layout is on screen.
    /// The side pill always shows the ghost-and-signal column when closed (without the ghost when Kiki is off).
    var usesLiveView: Bool {
        if displayAsk != nil { return false }
        if style.isSide { return presentation != .expanded && contentKind != .notice && contentKind != .mediaBump && contentKind != .looking }
        return ClosedNotch.usesLiveView(showKiki: showsKiki, presentation: presentation, content: contentKind)
    }

    var windowSize: CGSize { IslandGeometry.windowSize(for: style) }

    var layout: IslandLayout {
        var hint: AISizeHint?
        if case .assistant(let a) = activity, let session = a.session {
            hint = AISizing.hint(for: session, showAll: expandedAnswerID == session.id)
        }
        var wing = usesLiveView ? IslandGeometry.liveWing : IslandGeometry.wing
        // Beside the notch, the closed Island never covers the front app's menus or the menu bar icons.
        if style == .attached, presentation == .compact, let limit = menuBarWing { wing = min(wing, limit) }
        return IslandGeometry.layout(presentation: presentation, content: contentKind, notch: notch, style: style,
                                     floatingTopOffset: floatingTopOffset, ai: hint, compactWing: wing, bounds: maxSize)
    }

    /// The widest wing that clears the menus and icons beside the notch (`MenuBarRoom`), nil when unknown.
    @Published private(set) var menuBarWing: CGFloat?

    func setMenuBarWing(_ wing: CGFloat?) {
        guard wing != menuBarWing else { return }
        withAnimation(subtleAnimation) { menuBarWing = wing }
    }

    /// The size the Island may never exceed: the screen's bounds when known, otherwise what the panel can hold.
    var maxSize: CGSize {
        let fit = IslandGeometry.panelFit(style: style, topOffset: style == .attached ? 0 : floatingTopOffset)
        guard let bounds else { return fit }
        return CGSize(width: min(bounds.width, fit.width), height: min(bounds.height, fit.height))
    }

    var expandAnimation: Animation { IslandMotion.morph(reduceMotion: reduceMotion) }

    var collapseAnimation: Animation { IslandMotion.settle(reduceMotion: reduceMotion) }

    var subtleAnimation: Animation { IslandMotion.content(reduceMotion: reduceMotion) }

    /// Call whenever the licence / plan changes. Kiki only appears in the notch on an active plan.
    func setPlan(active: Bool, isPro pro: Bool) {
        guard planActive != active || isPro != pro else { return }
        planActive = active
        isPro = pro
        refreshShowsKiki()
        if !active, opensPanel { collapse() }
    }

    private func refreshShowsKiki() {
        let next = prefs.showKikiInClosedNotch && planActive
        guard showsKiki != next else { return }
        withAnimation(expandAnimation) { showsKiki = next }
    }

    // MARK: Geometry

    /// `bounds`: `IslandGeometry.maxExpandedSize(…)` for the panel's screen (nil = limited by the panel only).
    func updateGeometry(notch: NotchInfo, style: IslandStyle, floatingTopOffset: CGFloat, bounds: CGSize? = nil) {
        guard notch != self.notch || style != self.style || floatingTopOffset != self.floatingTopOffset
                || bounds != self.bounds else { return }
        // Switching placement jumps (the panel moves too); only a nudge within a placement animates.
        withAnimation(style == self.style ? collapseAnimation : nil) {
            self.notch = notch
            self.style = style
            self.floatingTopOffset = floatingTopOffset
            self.bounds = bounds
        }
    }

    // MARK: Activity

    private func setActivity(_ next: IslandActivity?) {
        let previous = activity
        var startsBump = false
        if case .media(let n) = next, n.isPlaying, prefs.showTrackBanner, presentation != .expanded {
            switch previous {
            case .media(let o): startsBump = o.trackKey != n.trackKey
            case .none: startsBump = true
            default: startsBump = false
            }
        }
        let kindChanged = previous?.transitionKey != next?.transitionKey
        if kindChanged || startsBump {
            withAnimation(expandAnimation) {
                activity = next
                if startsBump { showBump = true }
            }
        } else if next != previous {
            // Same kind (progress tick, play/pause, metadata refresh): never re-run the big transition. A new answer
            // replacing the last one resizes the card with a soft spring instead of a linear ease.
            withAnimation(Self.newAnswer(previous, next) ? IslandMotion.resize(reduceMotion: reduceMotion) : subtleAnimation) {
                activity = next
            }
        }
        if startsBump { scheduleBumpEnd() }
        if next == nil, showBump { withAnimation(collapseAnimation) { showBump = false } }
        followSessionStage(from: previous, to: next)
        refreshAnswerDismiss()
    }

    /// Kiki working (thinking, planning, running) is shown only by the closed notch's spinner: the expanded Island
    /// closes, and opens again with the answer, an approval or an error.
    private func followSessionStage(from previous: IslandActivity?, to next: IslandActivity?) {
        let was = Self.sessionStage(previous), now = Self.sessionStage(next)
        if AIIslandFollow.staysClosed(now) {
            if presentation == .expanded { collapse() }
        } else if AIIslandFollow.reopens(from: was, to: now), presentation != .expanded {
            expand(pinned: true, wantsKeyFocus: false)
        }
    }

    private static func sessionStage(_ a: IslandActivity?) -> AIStage? {
        if case .assistant(.session(let s))? = a { return s.stage }
        return nil
    }

    /// While Kiki works the Island stays closed (no "Thinking…" or step card), whatever asks it to open.
    private var sessionBusy: Bool { AIIslandFollow.staysClosed(Self.sessionStage(activity)) }

    private static func newAnswer(_ a: IslandActivity?, _ b: IslandActivity?) -> Bool {
        guard case .assistant(.session(let x))? = a, case .assistant(.session(let y))? = b else { return false }
        return x.id != y.id || x.stage != y.stage || x.result != y.result
    }

    private func scheduleBumpEnd() {
        bumpTask?.cancel()
        bumpTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(self.collapseAnimation) { self.showBump = false }
        }
    }

    // MARK: Interaction

    func setHovering(_ inside: Bool) {
        guard inside != isHovering else { return }
        isHovering = inside
        hoverTask?.cancel()
        if inside {
            refreshAnswerDismiss()
            if presentation == .compact { withAnimation(expandAnimation) { presentation = .hovered } }
            // Hover peeks. Click opens the command panel.
            // Timer, music, notices and Kiki stay in the closed notch.
            guard !suppressHoverExpandUntilExit else { return }
        } else {
            suppressHoverExpandUntilExit = false
            isPressed = false
            refreshAnswerDismiss()
            // An open Island stays until an outside click (or Esc). Cursor leaving does not close it.
            guard IslandDismiss.hoverLeaveCollapses(expanded: presentation == .expanded) else { return }
            guard !isPinned else { return }
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled, let self, !self.isHovering, !self.isPinned else { return }
                guard IslandDismiss.hoverLeaveCollapses(expanded: self.presentation == .expanded) else { return }
                self.collapse()
            }
        }
    }

    func openFilesTab() {
        guard hasPlan() else { onNeedsPlan(); return }
        opensPanel = true
        panelTab = .files
        expand(pinned: true, wantsKeyFocus: false)
    }

    func showShelfNote(_ text: String) {
        shelfNote = text
        shelfNoteTask?.cancel()
        shelfNoteTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.shelfNote = nil
        }
    }

    func setFileDragActive(_ active: Bool) {
        guard isFileDragOver != active else { return }
        isFileDragOver = active
        if active, hasPlan() {
            opensPanel = true
            panelTab = .files
            if presentation != .expanded {
                expand(pinned: true, wantsKeyFocus: false)
            }
        }
    }

    func click() {
        if displayAsk != nil { return }
        if presentation == .expanded {
            // Clicking the open Island never closes it. Click outside (or Esc) does.
            if !isPinned {
                isPinned = true
                onExpandedChange?(true, true)
            }
            return
        }
        if hasPlan() {
            panelTab = .commands
            expand(pinned: true, wantsKeyFocus: true, panel: true)
        } else {
            onNeedsPlan()
        }
    }

    func toggleFromHotKey() {
        if presentation == .expanded { collapse(); return }
        if hasPlan() {
            panelTab = .commands
            expand(pinned: true, wantsKeyFocus: true, panel: true)
        } else {
            onNeedsPlan()
        }
    }

    /// Opens the notch on the monitor question. Stays until a choice, a timeout, or the monitor is unplugged.
    func showDisplayAsk(_ ask: DisplayAsk) {
        hoverTask?.cancel()
        guard planActive else { return }
        isPinned = true
        withAnimation(expandAnimation) {
            displayAsk = ask
            presentation = .expanded
            opensPanel = false
            showBump = false
        }
        onExpandedChange?(true, false)
    }

    func clearDisplayAsk() {
        guard displayAsk != nil else { return }
        displayAsk = nil
        collapse()
    }

    func expand(pinned: Bool, wantsKeyFocus: Bool, panel: Bool = false) {
        hoverTask?.cancel()
        guard planActive, !sessionBusy, displayAsk == nil else { return }
        isPinned = isPinned || pinned
        let already = presentation == .expanded
        withAnimation(expandAnimation) {
            if panel {
                opensPanel = true
                panelThinking = false
            }
            if !already {
                presentation = .expanded
                showBump = false
            }
        }
        if !already { onExpandedChange?(true, wantsKeyFocus) }
        else if wantsKeyFocus { onExpandedChange?(true, true) }
        refreshAnswerDismiss()
    }

    func collapse() {
        hoverTask?.cancel()
        // The monitor question stays until it is answered.
        guard displayAsk == nil else { return }
        isPinned = false
        panelSeeScreen = false
        guard presentation != .compact && !(presentation == .hovered && isHovering) else { return }
        let target: IslandPresentation = isHovering ? .hovered : .compact
        let wasExpanded = presentation == .expanded
        withAnimation(collapseAnimation) {
            presentation = target; timerPicker = false; opensPanel = false
        }
        if wasExpanded { onExpandedChange?(false, false) }
        refreshAnswerDismiss()
    }

    /// Called when the user clicks anywhere outside the Island.
    func outsideClick() {
        if IslandDismiss.outsideClickCollapses(expanded: presentation == .expanded) { collapse() }
    }

    // MARK: Answers: Show more and auto-dismiss (contract 5.5)

    static let devShowMore = Notification.Name("lol.heykiki.dev.answerShowMore")

    /// "Show more" / "Show less" on a very long answer; the Island grows within its max size with the morph spring.
    func toggleShowMore(_ id: String) {
        withAnimation(expandAnimation) { expandedAnswerID = expandedAnswerID == id ? nil : id }
        // Opening the full text restarts the clock for the full length.
        if expandedAnswerID == id, let s = shownAnswer, s.id == id {
            answerRemaining = AnswerFormatting.dismissDelay(forAnswer: s.result?.body ?? "")
            answerDeadline = nil
            answerTask?.cancel(); answerTask = nil
            refreshAnswerDismiss()
        }
    }

    /// The answer body was scrolled: hold the auto-dismiss until a moment after scrolling stops.
    func answerScrolled() {
        guard shownAnswer != nil else { return }
        scrollHoldUntil = Date().addingTimeInterval(AnswerFormatting.minimumResumeDelay)
        pauseAnswerTimer()
        guard scrollTask == nil else { return }
        scrollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.scrollHoldUntil.timeIntervalSinceNow, wait > 0 else { break }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000) + 5_000_000)
            }
            self?.scrollTask = nil
            self?.refreshAnswerDismiss()
        }
    }

    /// A finished answer (or a cancelled session) on the expanded Island.
    private var shownAnswer: AISnapshot? {
        guard presentation == .expanded, case .assistant(.session(let s))? = activity,
              s.stage == .completed || s.stage == .cancelled else { return nil }
        return s
    }

    private var answerHeld: Bool { isHovering || scrollHoldUntil > Date() }

    /// Starts, pauses or resumes the dismiss clock to match what's on screen. Cheap; called after every change.
    private func refreshAnswerDismiss() {
        guard let s = shownAnswer else {
            pauseAnswerTimer()
            answerShownID = nil
            if answerHeldNow { answerHeldNow = false }
            // "Show more" belongs to the answer it was pressed on and goes when that answer does.
            if let open = expandedAnswerID {
                if case .assistant(.session(let cur))? = activity, cur.id == open {} else { expandedAnswerID = nil }
            }
            return
        }
        if s.id != answerShownID {
            answerShownID = s.id
            answerRemaining = s.stage == .completed ? AnswerFormatting.dismissDelay(forAnswer: s.result?.body ?? "") : 4
            answerDeadline = nil
            answerTask?.cancel(); answerTask = nil
            if expandedAnswerID != s.id { expandedAnswerID = nil }
        }
        if answerHeld { pauseAnswerTimer() } else if answerDeadline == nil { startAnswerTimer() }
        if answerHeldNow != answerHeld { answerHeldNow = answerHeld }
    }

    private func pauseAnswerTimer() {
        if let d = answerDeadline { answerRemaining = max(0, d.timeIntervalSinceNow) }
        answerDeadline = nil
        answerTask?.cancel(); answerTask = nil
    }

    private func startAnswerTimer() {
        let delay = max(answerRemaining, AnswerFormatting.minimumResumeDelay)
        answerDeadline = Date().addingTimeInterval(delay)
        let id = answerShownID
        answerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.answerShownID == id else { return }
            self.answerDeadline = nil
            self.answerRemaining = 0
            guard self.shownAnswer?.id == id, !self.answerHeld else { self.refreshAnswerDismiss(); return }
            self.collapse()
        }
    }
}

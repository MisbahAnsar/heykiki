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
    @Published private(set) var isHovering = false
    @Published var isPressed = false
    /// Expanded idle view is showing the focus-timer presets instead of the clock.
    @Published var timerPicker = false
    @Published private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// "Show Kiki in the closed notch".
    @Published private(set) var showsKiki: Bool
    /// The Glass theme: free-standing Island styles are frosted glass instead of black (attached stays black to match the notch).
    @Published private(set) var glass: Bool
    let closed: ClosedNotchModel

    private(set) var isPinned = false
    private var suppressHoverExpandUntilExit = false
    private var hoverTask: Task<Void, Never>?
    private var bumpTask: Task<Void, Never>?
    private let prefs: NudgePreferences
    private var cancellables = Set<AnyCancellable>()

    /// Controller hooks (window focus, haptics).
    var onExpandedChange: ((_ expanded: Bool, _ wantsKeyFocus: Bool) -> Void)?

    init(prefs: NudgePreferences, activities: ActivityCenter, closed: ClosedNotchModel) {
        self.prefs = prefs
        self.closed = closed
        showsKiki = prefs.showKikiInClosedNotch
        glass = prefs.theme == .glass
        prefs.$theme.removeDuplicates().dropFirst()
            .sink { [weak self] t in
                guard let self else { return }
                withAnimation(self.subtleAnimation) { self.glass = t == .glass }
            }
            .store(in: &cancellables)
        prefs.$showKikiInClosedNotch.removeDuplicates().dropFirst()
            .sink { [weak self] on in
                guard let self else { return }
                withAnimation(self.expandAnimation) { self.showsKiki = on }
            }
            .store(in: &cancellables)
        activities.$current
            .sink { [weak self] a in self?.setActivity(a) }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
            .store(in: &cancellables)
    }

    // MARK: Derived layout

    var contentKind: IslandContentKind {
        switch activity {
        case .none: return ClosedNotch.idleContent(showKiki: showsKiki, presentation: presentation)
        case .media: return showBump && presentation != .expanded ? .mediaBump : .media
        case .assistant(let a):
            guard let session = a.session else { return .assistant }
            return presentation == .expanded && session.stage == .needsApproval ? .aiApproval : .aiSession
        case .timer: return .timer
        case .notice: return .notice
        case .claudePermission: return presentation == .expanded ? .aiApproval : .aiSession
        }
    }

    /// The ghost-and-signal layout is on screen.
    /// The side pill always shows the ghost-and-signal column when closed (without the ghost when Kiki is off).
    var usesLiveView: Bool {
        if style.isSide { return presentation != .expanded && contentKind != .notice && contentKind != .mediaBump }
        return ClosedNotch.usesLiveView(showKiki: showsKiki, presentation: presentation, content: contentKind)
    }

    var windowSize: CGSize { IslandGeometry.windowSize(for: style) }

    var layout: IslandLayout {
        var hint: AISizeHint?
        if case .assistant(let a) = activity, let session = a.session { hint = AISizing.hint(for: session) }
        if case .claudePermission(let card) = activity { hint = card.sizeHint }
        return IslandGeometry.layout(presentation: presentation, content: contentKind, notch: notch, style: style,
                                     floatingTopOffset: floatingTopOffset, ai: hint,
                                     compactWing: usesLiveView ? IslandGeometry.liveWing : IslandGeometry.wing)
    }

    var expandAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.38, dampingFraction: 0.78, blendDuration: 0.08)
    }

    var collapseAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.32, dampingFraction: 0.88, blendDuration: 0.08)
    }

    var subtleAnimation: Animation { .easeInOut(duration: reduceMotion ? 0.12 : 0.22) }

    // MARK: Geometry

    func updateGeometry(notch: NotchInfo, style: IslandStyle, floatingTopOffset: CGFloat) {
        guard notch != self.notch || style != self.style || floatingTopOffset != self.floatingTopOffset else { return }
        // Switching placement jumps (the panel moves too); only a nudge within a placement animates.
        withAnimation(style == self.style ? collapseAnimation : nil) {
            self.notch = notch
            self.style = style
            self.floatingTopOffset = floatingTopOffset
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
            // Same kind (progress tick, play/pause, metadata refresh): never re-run the big transition.
            withAnimation(subtleAnimation) { activity = next }
        }
        if startsBump { scheduleBumpEnd() }
        if next == nil, showBump { withAnimation(collapseAnimation) { showBump = false } }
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
            if presentation == .compact { withAnimation(expandAnimation) { presentation = .hovered } }
            guard prefs.expandOnHover, !suppressHoverExpandUntilExit, presentation != .expanded else { return }
            let delay = max(0.05, prefs.hoverDelay)
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled, let self, self.isHovering else { return }
                self.expand(pinned: false, wantsKeyFocus: false)
            }
        } else {
            suppressHoverExpandUntilExit = false
            isPressed = false
            guard !isPinned else { return }
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled, let self, !self.isHovering, !self.isPinned else { return }
                self.collapse()
            }
        }
    }

    func click() {
        if presentation == .expanded {
            if isPinned {
                suppressHoverExpandUntilExit = true
                collapse()
            } else {
                // Expanded by hover; a click "pins" it open.
                isPinned = true
                onExpandedChange?(true, true)
            }
        } else {
            expand(pinned: true, wantsKeyFocus: true)
        }
    }

    func toggleFromHotKey() {
        if presentation == .expanded { collapse() } else { expand(pinned: true, wantsKeyFocus: true) }
    }

    func expand(pinned: Bool, wantsKeyFocus: Bool) {
        hoverTask?.cancel()
        isPinned = isPinned || pinned
        guard presentation != .expanded else { return }
        withAnimation(expandAnimation) {
            presentation = .expanded
            showBump = false
        }
        onExpandedChange?(true, wantsKeyFocus)
    }

    func collapse() {
        hoverTask?.cancel()
        isPinned = false
        guard presentation != .compact && !(presentation == .hovered && isHovering) else { return }
        let target: IslandPresentation = isHovering ? .hovered : .compact
        let wasExpanded = presentation == .expanded
        withAnimation(collapseAnimation) { presentation = target; timerPicker = false }
        if wasExpanded { onExpandedChange?(false, false) }
    }

    /// Called when the user clicks anywhere outside the Island.
    func outsideClick() {
        if presentation == .expanded { collapse() }
    }
}

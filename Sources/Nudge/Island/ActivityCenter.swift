import Foundation
import Combine
import NudgeCore

/// Merges media, assistant and transient notices into the single activity the Island renders.
@MainActor
final class ActivityCenter: ObservableObject {
    @Published private(set) var current: IslandActivity?
    @Published private(set) var assistantPhase: AssistantPhase = .idle
    private(set) var media: NowPlaying?
    private(set) var timer: FocusTimerState?
    /// Notices queue up; only the first is eligible to show, and never while an AI session is active.
    private var queue: [(notice: IslandNotice, postedAt: Date)] = []
    private var notice: IslandNotice? { queue.first?.notice }
    private var noticePostedAt: Date { queue.first?.postedAt ?? .distantPast }
    private var mockPhase: AssistantPhase = .idle
    private var session: AISnapshot?
    private var claude: ClaudePermissionCard?
    private var shownNoticeID: String?
    /// True while the Island is expanded: transient notices wait instead of replacing music/timer.
    private var holdTransient = false
    private var noticeTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    let assistant: AssistantService
    /// Called for every notice posted (Pro speaks the ones that matter).
    var onNoticePosted: ((IslandNotice) -> Void)?

    init(media center: MediaCenter, assistant: AssistantService, timer focus: FocusTimerController) {
        self.assistant = assistant
        focus.$state
            .removeDuplicates()
            .sink { [weak self] t in
                self?.timer = t
                self?.recompute()
            }
            .store(in: &cancellables)
        center.$nowPlaying
            .removeDuplicates()
            .sink { [weak self] np in
                self?.media = np
                self?.recompute()
            }
            .store(in: &cancellables)
        assistant.onPhaseChange = { [weak self] phase in
            self?.mockPhase = phase
            self?.recompute()
        }
    }

    /// Kiki Actions session snapshot (from AISessionController). Outranks music, timer and notices.
    func setSession(_ s: AISnapshot) {
        session = s.stage.isActive ? s : nil
        recompute()
    }

    /// The Claude Code permission request on screen, if any.
    func setClaudeRequest(_ card: ClaudePermissionCard?) {
        claude = card
        recompute()
    }

    var queuedNoticeCount: Int { queue.count }

    func post(_ n: IslandNotice) {
        onNoticePosted?(n)
        // Same id (e.g. "battery") replaces the queued one in place; otherwise wait in line.
        if let i = queue.firstIndex(where: { $0.notice.id == n.id }), i == 0 || n.id != "volume" {
            if i == 0 { shownNoticeID = nil; noticeTask?.cancel() }
            queue[i] = (n, Date())
        } else if n.id == "volume" {
            queue.removeAll { $0.notice.id == "volume" }
            // The volume HUD answers a key press: show it now, ahead of anything waiting.
            shownNoticeID = nil; noticeTask?.cancel()
            queue.insert((n, Date()), at: 0)
        } else {
            queue.append((n, Date()))
        }
        if queue.count > 8 { queue.removeFirst(queue.count - 8) }
        recompute()
    }

    func dismissNotice() {
        noticeTask?.cancel()
        if !queue.isEmpty { queue.removeFirst() }
        shownNoticeID = nil
        recompute()
    }

    var currentNotice: IslandNotice? {
        if case .notice(let n) = current { return n }
        return nil
    }

    func setHoldTransient(_ hold: Bool) {
        guard hold != holdTransient else { return }
        holdTransient = hold
        recompute()
    }

    private func recompute() {
        // A transient notice that waited behind an expanded Island for over a minute is stale.
        queue.removeAll { $0.notice.isTransient && $0.notice.id != shownNoticeID && Date().timeIntervalSince($0.postedAt) > 60 }
        let phase: AssistantPhase = session.map { .session($0) } ?? mockPhase
        if phase != assistantPhase { assistantPhase = phase }
        let assistantPhase = phase
        let next = IslandActivity.resolve(media: media, timer: timer, assistant: assistantPhase,
                                          notice: notice, holdTransient: holdTransient, claude: claude)
        if next != current { current = next }
        // The auto-dismiss clock starts only once the notice is actually on screen.
        if case .notice(let n) = next, shownNoticeID != n.id {
            shownNoticeID = n.id
            noticeTask?.cancel()
            noticeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(n.duration * 1_000_000_000))
                guard !Task.isCancelled, let self, self.notice?.id == n.id else { return }
                self.queue.removeFirst()
                self.shownNoticeID = nil
                self.recompute()
            }
        }
    }
}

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
    private var notice: IslandNotice?
    private var noticePostedAt = Date.distantPast
    private var shownNoticeID: String?
    /// True while the Island is expanded: transient notices wait instead of replacing music/timer.
    private var holdTransient = false
    private var noticeTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    let assistant: AssistantService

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
            self?.assistantPhase = phase
            self?.recompute()
        }
    }

    func post(_ n: IslandNotice) {
        notice = n
        noticePostedAt = Date()
        shownNoticeID = nil
        noticeTask?.cancel()
        recompute()
    }

    func dismissNotice() {
        noticeTask?.cancel()
        notice = nil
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
        if let n = notice, n.isTransient, shownNoticeID != n.id, Date().timeIntervalSince(noticePostedAt) > 60 {
            notice = nil
        }
        let next = IslandActivity.resolve(media: media, timer: timer, assistant: assistantPhase,
                                          notice: notice, holdTransient: holdTransient)
        if next != current { current = next }
        // The auto-dismiss clock starts only once the notice is actually on screen.
        if case .notice(let n) = next, shownNoticeID != n.id {
            shownNoticeID = n.id
            noticeTask?.cancel()
            noticeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(n.duration * 1_000_000_000))
                guard !Task.isCancelled, let self, self.notice?.id == n.id else { return }
                self.notice = nil
                self.recompute()
            }
        }
    }
}

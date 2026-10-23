import Foundation
import Combine
import NudgeCore

/// Merges media, assistant and transient notices into the single activity the Island renders.
@MainActor
final class ActivityCenter: ObservableObject {
    @Published private(set) var current: IslandActivity?
    @Published private(set) var assistantPhase: AssistantPhase = .idle
    private(set) var media: NowPlaying?
    private var notice: IslandNotice?
    private var noticeTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    let assistant: AssistantService

    init(media center: MediaCenter, assistant: AssistantService) {
        self.assistant = assistant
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
        recompute()
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(n.duration * 1_000_000_000))
            guard !Task.isCancelled, let self, self.notice?.id == n.id else { return }
            self.notice = nil
            self.recompute()
        }
    }

    private func recompute() {
        let next = IslandActivity.resolve(media: media, assistant: assistantPhase, notice: notice)
        if next != current { current = next }
    }
}

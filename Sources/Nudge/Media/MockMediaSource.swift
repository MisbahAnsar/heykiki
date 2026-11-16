import Foundation
import NudgeCore

/// Preview playback used for design/testing (Developer menu or `heykiki://dev/mock-media/on`).
@MainActor
final class MockMediaSource: MediaSource {
    let name = "Preview"
    var onEvent: ((MediaSourceEvent) -> Void)?
    private let tracks: [(String, String, String, Double)] = [
        ("Midnight City", "M83", "Hurry Up, We're Dreaming", 243),
        ("A Really Long Track Title That Should Truncate Gracefully In The Island", "The Verbose Ensemble", "Extended Mix", 412),
        ("Nightcall", "Kavinsky", "OutRun", 258),
    ]
    private var index = 0
    private var item: NowPlaying?
    private var endTimer: Timer?

    func start() { publish(index: 0, elapsed: 37, playing: true) }

    func stop() {
        endTimer?.invalidate()
        endTimer = nil
        item = nil
        onEvent?(.remove(instanceID: "mock"))
    }

    func owns(_ instanceID: String) -> Bool { instanceID == "mock" }

    func perform(_ command: MediaCommand, on _: NowPlaying) {
        guard let item else { return }
        switch command {
        case .togglePlayPause: publish(index: index, elapsed: item.currentElapsed() ?? 0, playing: !item.isPlaying)
        case .play: publish(index: index, elapsed: item.currentElapsed() ?? 0, playing: true)
        case .pause: publish(index: index, elapsed: item.currentElapsed() ?? 0, playing: false)
        case .next: publish(index: (index + 1) % tracks.count, elapsed: 0, playing: true)
        case .previous: publish(index: (index + tracks.count - 1) % tracks.count, elapsed: 0, playing: true)
        case .seek(let s): publish(index: index, elapsed: s, playing: item.isPlaying)
        }
    }

    private func publish(index: Int, elapsed: Double, playing: Bool) {
        self.index = index
        let t = tracks[index]
        let np = NowPlaying(instanceID: "mock", source: .mock, title: t.0, artist: t.1, album: t.2, duration: t.3,
                            elapsed: elapsed, status: playing ? .playing : .paused, trackID: "mock-\(index)")
        item = np
        onEvent?(.update(np))
        endTimer?.invalidate()
        endTimer = nil
        if playing {
            let remaining = max(0.5, t.3 - elapsed)
            let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.perform(.next, on: np) }
            }
            RunLoop.main.add(timer, forMode: .common)
            endTimer = timer
        }
    }
}

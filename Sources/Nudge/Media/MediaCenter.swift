import Foundation
import Combine
import NudgeCore

/// Aggregates all media sources, picks what to show, and routes playback commands.
@MainActor
final class MediaCenter: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    var onNotice: ((IslandNotice) -> Void)?

    private var arbiter = NowPlayingArbiter()
    private var sources: [String: MediaSource] = [:]
    private var housekeeping: Timer?

    func add(_ source: MediaSource) {
        guard sources[source.name] == nil else { return }
        sources[source.name] = source
        source.onEvent = { [weak self] e in self?.handle(e) }
        source.start()
    }

    func remove(named name: String) {
        guard let s = sources.removeValue(forKey: name) else { return }
        s.stop()
        s.onEvent = nil
        arbiter.removeAll { s.owns($0) }
        recompute()
    }

    func has(named name: String) -> Bool { sources[name] != nil }
    func source(named name: String) -> MediaSource? { sources[name] }

    func stopAll() {
        for name in Array(sources.keys) { remove(named: name) }
    }

    func perform(_ command: MediaCommand) {
        guard let item = nowPlaying, let source = sources.values.first(where: { $0.owns(item.instanceID) }) else { return }
        // Optimistic UI: reflect play/pause instantly; the source confirms moments later.
        var optimistic: NowPlaying?
        switch command {
        case .togglePlayPause, .play, .pause:
            var copy = item
            let elapsed = item.currentElapsed()
            let playing: Bool
            switch command {
            case .play: playing = true
            case .pause: playing = false
            default: playing = !item.isPlaying
            }
            copy.status = playing ? .playing : .paused
            copy.elapsed = elapsed
            copy.elapsedTimestamp = Date()
            optimistic = copy
        case .seek(let s):
            var copy = item
            copy.elapsed = s
            copy.elapsedTimestamp = Date()
            optimistic = copy
        default: break
        }
        if let optimistic {
            arbiter.update(optimistic)
            recompute()
        }
        source.perform(command, on: item)
    }

    private func handle(_ event: MediaSourceEvent) {
        switch event {
        case .update(let item): arbiter.update(item)
        case .remove(let id): arbiter.remove(instanceID: id)
        case .removeAll(let prefix): arbiter.removeAll { $0.hasPrefix(prefix) }
        case .problem(let notice): onNotice?(notice); return
        }
        recompute()
    }

    private func recompute() {
        let next = arbiter.current()
        if next != nowPlaying { nowPlaying = next }
        // Only tick while there is something that can go stale; no timers when idle.
        if arbiter.entries.isEmpty {
            housekeeping?.invalidate()
            housekeeping = nil
        } else if housekeeping == nil {
            let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.recompute() }
            }
            t.tolerance = 5
            RunLoop.main.add(t, forMode: .common)
            housekeeping = t
        }
    }
}

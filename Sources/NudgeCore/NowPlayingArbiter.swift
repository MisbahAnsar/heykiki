import Foundation

/// Decides which of several simultaneously reporting media sources the Island should show.
///
/// Rules (simple and predictable):
/// 1. Anything currently playing wins; among several, the one that most recently *started* playing.
/// 2. Otherwise the most recently active paused item, for `pausedRetention` seconds.
/// 3. Playing items that stop reporting for `staleAfter` seconds are treated as paused (lost heartbeat).
public struct NowPlayingArbiter: Sendable {
    public struct Entry: Sendable {
        public var item: NowPlaying
        public var lastActive: Date
        public var startedPlayingAt: Date
        public var lastUpdate: Date
    }

    public var pausedRetention: TimeInterval
    public var staleAfter: TimeInterval
    public private(set) var entries: [String: Entry] = [:]

    public init(pausedRetention: TimeInterval = 15 * 60, staleAfter: TimeInterval = 45) {
        self.pausedRetention = pausedRetention
        self.staleAfter = staleAfter
    }

    public mutating func update(_ item: NowPlaying, now: Date = Date()) {
        let id = item.instanceID
        if var existing = entries[id] {
            let wasPlaying = existing.item.isPlaying
            let previousTrack = existing.item.trackKey
            existing.item = item
            existing.lastUpdate = now
            if item.isPlaying {
                existing.lastActive = now
                if !wasPlaying || previousTrack != item.trackKey { existing.startedPlayingAt = now }
            }
            entries[id] = existing
        } else {
            entries[id] = Entry(item: item, lastActive: now, startedPlayingAt: now, lastUpdate: now)
        }
    }

    public mutating func remove(instanceID: String) {
        entries.removeValue(forKey: instanceID)
    }

    public mutating func removeAll(where predicate: (String) -> Bool) {
        for key in entries.keys where predicate(key) { entries.removeValue(forKey: key) }
    }

    public func current(now: Date = Date()) -> NowPlaying? {
        let live = entries.values.map { entry -> Entry in
            var e = entry
            if e.item.isPlaying && now.timeIntervalSince(e.lastUpdate) > staleAfter {
                e.item.elapsed = e.item.currentElapsed(at: e.lastUpdate)
                e.item.elapsedTimestamp = e.lastUpdate
                e.item.status = .paused
            }
            return e
        }
        if let playing = live.filter({ $0.item.isPlaying }).max(by: { a, b in
            // Sources with a known playing state beat "maybe playing" browser tabs.
            if a.item.statusKnown != b.item.statusKnown { return !a.item.statusKnown }
            return a.startedPlayingAt < b.startedPlayingAt
        }) {
            return playing.item
        }
        return live
            .filter { $0.item.status != .stopped && now.timeIntervalSince($0.lastActive) <= pausedRetention }
            .max(by: { $0.lastActive < $1.lastActive })?.item
    }
}

import Foundation

/// Where a piece of now-playing information came from.
public enum MediaSourceKind: String, Codable, Sendable, CaseIterable {
    case spotify
    case spotifyWeb
    case mock

    public var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .spotifyWeb: return "Spotify Web"
        case .mock: return "Preview"
        }
    }

    /// SF Symbol used as a small source badge.
    public var symbolName: String {
        switch self {
        case .spotify: return "dot.radiowaves.left.and.right"
        case .spotifyWeb: return "globe"
        case .mock: return "sparkles"
        }
    }
}

public enum PlaybackStatus: String, Codable, Sendable {
    case playing, paused, stopped
}

/// A normalized snapshot of something that is (or was recently) playing.
public struct NowPlaying: Equatable, Sendable {
    /// Stable identifier of the producing source instance, e.g. "spotify".
    public var instanceID: String
    public var source: MediaSourceKind
    public var title: String
    public var artist: String
    public var album: String
    public var artworkURL: URL?
    public var duration: TimeInterval?
    /// Elapsed playback position at `elapsedTimestamp`.
    public var elapsed: TimeInterval?
    public var elapsedTimestamp: Date
    public var playbackRate: Double
    public var status: PlaybackStatus
    public var canSkip: Bool
    public var canSeek: Bool
    public var isAdvertisement: Bool
    /// False when a source cannot tell playing from paused (reserved for future sources).
    public var statusKnown: Bool
    /// Optional identifier from the source (e.g. the Spotify track URI).
    public var trackID: String?

    public init(instanceID: String, source: MediaSourceKind, title: String, artist: String = "", album: String = "",
                artworkURL: URL? = nil, duration: TimeInterval? = nil, elapsed: TimeInterval? = nil,
                elapsedTimestamp: Date = Date(), playbackRate: Double = 1, status: PlaybackStatus,
                canSkip: Bool = true, canSeek: Bool = true, isAdvertisement: Bool = false, statusKnown: Bool = true, trackID: String? = nil) {
        self.instanceID = instanceID
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.duration = duration
        self.elapsed = elapsed
        self.elapsedTimestamp = elapsedTimestamp
        self.playbackRate = playbackRate
        self.status = status
        self.canSkip = canSkip
        self.canSeek = canSeek
        self.isAdvertisement = isAdvertisement
        self.statusKnown = statusKnown
        self.trackID = trackID
    }

    public var isPlaying: Bool { status == .playing }

    /// Identity of the *track* (not of its progress). Changes only when the song/video changes.
    public var trackKey: String {
        "\(instanceID)|\(trackID ?? "")|\(title)|\(artist)"
    }

    /// Interpolated playback position, so the UI can show smooth progress without polling the source.
    public func currentElapsed(at date: Date = Date()) -> TimeInterval? {
        guard let elapsed else { return nil }
        var value = elapsed
        if status == .playing && statusKnown {
            value += date.timeIntervalSince(elapsedTimestamp) * playbackRate
        }
        if let duration, duration > 0 { value = min(value, duration) }
        return max(0, value)
    }

    public func progress(at date: Date = Date()) -> Double? {
        guard let duration, duration > 0, let e = currentElapsed(at: date) else { return nil }
        return min(1, max(0, e / duration))
    }

    /// Equality that ignores the elapsed-time bookkeeping; used to avoid needless UI updates.
    public func isSameDisplay(as other: NowPlaying) -> Bool {
        trackKey == other.trackKey && status == other.status && artworkURL == other.artworkURL
            && duration == other.duration && album == other.album && isAdvertisement == other.isAdvertisement
    }
}

public enum MediaCommand: Equatable, Sendable {
    case togglePlayPause
    case play
    case pause
    case next
    case previous
    case seek(TimeInterval)

    public var name: String {
        switch self {
        case .togglePlayPause: return "toggle"
        case .play: return "play"
        case .pause: return "pause"
        case .next: return "next"
        case .previous: return "previous"
        case .seek: return "seek"
        }
    }

    public init?(urlName: String) {
        switch urlName.lowercased() {
        case "toggle", "playpause", "play-pause": self = .togglePlayPause
        case "play": self = .play
        case "pause": self = .pause
        case "next": self = .next
        case "previous", "prev": self = .previous
        default: return nil
        }
    }
}

public enum TimeFormatting {
    /// 0:07, 3:25, 1:02:03
    public static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

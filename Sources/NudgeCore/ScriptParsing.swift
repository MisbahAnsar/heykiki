import Foundation

/// Parses the line-separated output of the AppleScript snippets used for Spotify.
public enum ScriptParsing {
    /// Expected lines: state, name, artist, album, duration, position, artworkURL, id
    public static func parsePlayer(_ output: String, source: MediaSourceKind, instanceID: String,
                                   durationIsMilliseconds: Bool, now: Date = Date()) -> NowPlaying? {
        let lines = output.components(separatedBy: "\n")
        guard lines.count >= 6 else { return nil }
        let state = lines[0].trimmingCharacters(in: .whitespaces).lowercased()
        let status: PlaybackStatus
        switch state {
        case "playing": status = .playing
        case "paused": status = .paused
        default: status = .stopped
        }
        let title = lines[1]
        guard status != .stopped, !title.isEmpty else { return nil }
        var duration = number(lines[4])
        if durationIsMilliseconds, let d = duration { duration = d / 1000 }
        let artwork = lines.count > 6 ? URL(string: lines[6].trimmingCharacters(in: .whitespaces)) : nil
        let trackID = lines.count > 7 ? lines[7] : nil
        return NowPlaying(instanceID: instanceID, source: source, title: title, artist: lines[2], album: lines[3],
                          artworkURL: artwork?.scheme == "https" || artwork?.scheme == "http" ? artwork : nil,
                          duration: (duration ?? 0) > 0 ? duration : nil, elapsed: number(lines[5]),
                          elapsedTimestamp: now, status: status, trackID: trackID)
    }

    /// AppleScript formats reals with the user's locale ("12,5" in many locales).
    public static func number(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let d = Double(t), d.isFinite else { return nil }
        return d
    }
}

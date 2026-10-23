import Foundation

/// Pure parsing for the Spotify web player (open.spotify.com) running in a Chromium browser.
///
/// Observed live in Brave (Oct 2026): while a track plays, the tab title is `"<Track> • <Artist(s)>"`.
/// When playback is paused the page falls back to a page title without the bullet
/// (e.g. `"Spotify – Web Player"`); that paused format is expected, not yet observed live.
/// Without JavaScript the tab title is the only available signal.
public enum SpotifyWebParsing {
    public struct Tab: Equatable, Sendable {
        public var windowID: String
        public var tabIndex: Int
        public var title: String
        public var url: String
        public init(windowID: String, tabIndex: Int, title: String, url: String) {
            self.windowID = windowID; self.tabIndex = tabIndex; self.title = title; self.url = url
        }
    }

    public static let separator = " \u{2022} "   // " • "

    /// Parses the tab-listing AppleScript output: one `windowID<TAB>tabIndex<TAB>title<TAB>url` per line.
    public static func parseTabs(_ output: String) -> [Tab] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 4, let idx = Int(f[1]) else { return nil }
            let url = f[3...].joined(separator: "\t")
            guard isSpotifyURL(url) else { return nil }
            return Tab(windowID: f[0], tabIndex: idx, title: f[2], url: url)
        }
    }

    public static func isSpotifyURL(_ s: String) -> Bool {
        guard let u = URL(string: s), let host = u.host?.lowercased() else { return false }
        return host == "open.spotify.com"
    }

    /// `"Track • Artist"` -> (track, artist). Returns nil for page titles (paused / idle).
    public static func parseTitle(_ raw: String) -> (title: String, artist: String)? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = t.range(of: separator, options: .backwards) else { return nil }
        let title = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        let artist = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        return (title, artist)
    }

    /// Picks the tab that is playing (has a track title); otherwise the first Spotify tab.
    public static func pickTab(_ tabs: [Tab]) -> Tab? {
        tabs.first { parseTitle($0.title) != nil } ?? tabs.first
    }

    /// Result of the optional "Enhanced" JavaScript probe (navigator.mediaSession + player DOM).
    public struct Enhanced: Equatable, Sendable {
        public var isPlaying: Bool?
        public var title: String
        public var artist: String
        public var album: String
        public var artworkURL: URL?
        public var position: TimeInterval?
        public var duration: TimeInterval?
    }

    public static func parseEnhanced(_ json: String) -> Enhanced? {
        guard let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let state = (o["state"] as? String ?? "").lowercased()
        var playing: Bool? = state == "playing" ? true : (state == "paused" ? false : nil)
        if playing == nil, let label = (o["label"] as? String)?.lowercased(), !label.isEmpty {
            // The play/pause button is labelled "Pause" while playing.
            playing = label.contains("pause")
        }
        let art = (o["art"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return Enhanced(isPlaying: playing, title: o["title"] as? String ?? "", artist: o["artist"] as? String ?? "",
                        album: o["album"] as? String ?? "", artworkURL: art,
                        position: clock(o["pos"] as? String), duration: clock(o["dur"] as? String))
    }

    /// "3:07" / "1:02:03" -> seconds. Handles a leading "-" (remaining time) by returning nil.
    public static func clock(_ s: String?) -> TimeInterval? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty, !s.hasPrefix("-") else { return nil }
        let parts = s.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }
}

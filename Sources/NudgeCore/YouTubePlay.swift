import Foundation

/// Parses direct YouTube playback requests and extracts the top video ID from YouTube search HTML.
public enum YouTubePlay {
    /// Parses "play <query> on youtube" -> "<query>". Does not match "search youtube for ...".
    public static func parseDirectPlay(_ raw: String) -> String? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        let lower = q.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey kiki|kiki|please|can you|could you)\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let patterns = [
            #"^(?:play|watch|put on)\s+(.+?)\s+on\s+youtube$"#,
            #"^youtube\s+play\s+(.+)$"#,
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
               let r = Range(m.range(at: 1), in: lower) {
                let term = String(lower[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !term.isEmpty { return term }
            }
        }
        return nil
    }

    /// Extracts the first 11-character YouTube videoId from search results HTML.
    public static func firstVideoID(in html: String) -> String? {
        let pattern = #"\"videoId\":\"([A-Za-z0-9_-]{11})\""#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        return String(html[r])
    }

    public static func watchURL(videoID: String) -> URL? {
        guard videoID.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(videoID)")
    }
}

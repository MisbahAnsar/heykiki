import Foundation
import NudgeCore

/// Resolves a direct top-result YouTube video URL for "play <query> on youtube",
/// falling back cleanly to the search results page if YouTube can't be fetched quickly.
enum YouTubeResolver {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.5
        cfg.timeoutIntervalForResource = 3.0
        return URLSession(configuration: cfg)
    }()

    static func resolveURL(query: String) async -> (url: URL, directVideo: Bool)? {
        guard let searchURL = WebSearch.url(query, site: "youtube") else { return nil }
        var req = URLRequest(url: searchURL, timeoutInterval: 2.5)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        if let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let html = String(data: data, encoding: .utf8),
           let id = YouTubePlay.firstVideoID(in: html),
           let watch = YouTubePlay.watchURL(videoID: id) {
            return (watch, true)
        }
        return (searchURL, false)
    }
}

import Foundation
import NudgeCore

/// Optional cover-art lookup for sources that only know "title + artist" (Spotify Web without JavaScript).
///
/// Uses Apple's public iTunes Search API (no account, no key). Only the song title and artist are sent.
/// - one request per track ever: hits *and* misses are cached in memory and on disk (keyed by title|artist),
/// - misses are remembered for a day, network failures for 10 minutes: never a retry loop,
/// - concurrent asks for the same track share one request.
@MainActor
final class ArtworkLookup {
    static let shared = ArtworkLookup()

    private struct Entry: Codable { var url: String?; var at: Date; var offline: Bool }
    private var entries: [String: Entry] = [:]
    private var waiting: [String: [(URL?) -> Void]] = [:]
    private let session: URLSession
    private let fileURL: URL
    private(set) var lastStatus = "idle"
    private(set) var requestCount = 0

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        cfg.httpAdditionalHeaders = ["User-Agent": "HeyKiki/0.1"]
        session = URLSession(configuration: cfg)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("lol.heykiki.app", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("artwork-lookup.json")
        if let data = try? Data(contentsOf: fileURL), let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    /// Cached answer without any network: `.some(url)` hit, `.some(nil)` known miss, `nil` unknown.
    func cached(title: String, artist: String) -> URL?? {
        let key = ArtworkMatching.cacheKey(title: title, artist: artist)
        guard let e = entries[key] else { return nil }
        if let u = e.url { return .some(URL(string: u)) }
        let ttl: TimeInterval = e.offline ? 600 : 86_400
        return Date().timeIntervalSince(e.at) < ttl ? .some(nil) : nil
    }

    func lookup(title: String, artist: String, completion: @escaping (URL?) -> Void) {
        if let known = cached(title: title, artist: artist) { completion(known); return }
        let key = ArtworkMatching.cacheKey(title: title, artist: artist)
        if waiting[key] != nil { waiting[key]?.append(completion); return }
        waiting[key] = [completion]

        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        let country = Locale.current.region?.identifier ?? "US"
        comps.queryItems = [
            URLQueryItem(name: "term", value: ArtworkMatching.searchTerm(title: title, artist: artist)),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "country", value: country),
        ]
        guard let url = comps.url else { finish(key, Entry(url: nil, at: Date(), offline: false)); return }
        requestCount += 1
        lastStatus = "searching"
        let session = self.session
        Task {
            var entry = Entry(url: nil, at: Date(), offline: true)
            if let (data, response) = try? await session.data(from: url) {
                let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
                if ok {
                    let best = ArtworkMatching.bestMatch(ArtworkMatching.parseSearch(data), title: title, artist: artist)
                    entry = Entry(url: best.flatMap { ArtworkMatching.upscaled($0.artwork100)?.absoluteString }, at: Date(), offline: false)
                }
            }
            self.lastStatus = entry.url != nil ? "hit" : (entry.offline ? "offline" : "miss")
            Log.media.info("Artwork lookup: \(self.lastStatus, privacy: .public)")
            self.finish(key, entry)
        }
    }

    private func finish(_ key: String, _ entry: Entry) {
        entries[key] = entry
        if entries.count > 600 {
            for (k, _) in entries.sorted(by: { $0.value.at < $1.value.at }).prefix(entries.count - 500) { entries[k] = nil }
        }
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: fileURL, options: .atomic) }
        let url = entry.url.flatMap(URL.init(string:))
        for c in waiting.removeValue(forKey: key) ?? [] { c(url) }
    }
}

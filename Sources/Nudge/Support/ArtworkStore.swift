import AppKit
import CryptoKit
import SwiftUI
import NudgeCore

/// Artwork cache (memory + small on-disk cache in ~/Library/Caches) with request de-duplication.
/// Prevents repeated downloads and flicker; a track's cover is fetched once, even across relaunches.
@MainActor
final class ArtworkStore {
    static let shared = ArtworkStore()
    private let cache = NSCache<NSURL, NSImage>()
    private var inflight: [URL: Task<NSImage?, Never>] = [:]
    private let session: URLSession
    private let diskDir: URL

    private init() {
        cache.countLimit = 64
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.httpAdditionalHeaders = ["User-Agent": "HeyKiki/0.1"]
        session = URLSession(configuration: cfg)
        diskDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("lol.heykiki.app/art", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    private func diskURL(_ url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return diskDir.appendingPathComponent(String(digest.prefix(32)))
    }

    private func pruneDisk() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > 300 else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (f, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - 250) { try? fm.removeItem(at: f) }
    }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func image(for url: URL) async -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        if let running = inflight[url] { return await running.value }
        let session = self.session
        let file = diskURL(url)
        let task = Task<NSImage?, Never> {
            if let data = try? Data(contentsOf: file), let img = NSImage(data: data) { return img }
            guard let (data, response) = try? await session.data(from: url) else { return nil }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
            guard data.count < 8_000_000, let img = NSImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return img
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        if inflight.isEmpty { pruneDisk() }
        return image
    }
}

/// Album art with a graceful placeholder. Keeps showing the previous image until the next one is
/// decoded, then cross-fades: no flashes of empty artwork on track changes.
struct ArtworkView: View {
    let url: URL?
    let source: MediaSourceKind
    let size: CGFloat
    let cornerRadius: CGFloat

    @LocalState private var image: NSImage? = nil

    var body: some View {
        ZStack {
            placeholder
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .task(id: url) { await load() }
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Image(systemName: "music.note")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.45)))
    }

    private func load() async {
        guard let url else {
            withAnimation(.easeOut(duration: 0.2)) { image = nil }
            return
        }
        if let hit = ArtworkStore.shared.cached(url) {
            image = hit
            return
        }
        if let loaded = await ArtworkStore.shared.image(for: url), !Task.isCancelled {
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

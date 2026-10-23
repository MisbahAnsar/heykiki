import AppKit
import SwiftUI
import NudgeCore

/// In-memory artwork cache with request de-duplication. Prevents repeated downloads and flicker.
@MainActor
final class ArtworkStore {
    static let shared = ArtworkStore()
    private let cache = NSCache<NSURL, NSImage>()
    private var inflight: [URL: Task<NSImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        cache.countLimit = 64
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.httpAdditionalHeaders = ["User-Agent": "Nudge/0.1"]
        session = URLSession(configuration: cfg)
    }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func image(for url: URL) async -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        if let running = inflight[url] { return await running.value }
        let session = self.session
        let task = Task<NSImage?, Never> {
            guard let (data, response) = try? await session.data(from: url) else { return nil }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
            guard data.count < 8_000_000 else { return nil }
            return NSImage(data: data)
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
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

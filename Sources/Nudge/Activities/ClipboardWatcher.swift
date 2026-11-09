import AppKit
import NudgeCore

/// Lightweight clipboard “Clips” watcher — when the pasteboard changes, posts a short Island notice.
/// Polls `changeCount` every 0.6s only while enabled (cheap integer compare; no content read until it changes).
@MainActor
final class ClipboardWatcher {
    var onClip: ((IslandNotice) -> Void)?
    private var timer: Timer?
    private var lastCount: Int = -1
    private var lastFingerprint = ""
    /// Ignore our own writes / the first snapshot after start.
    private var armed = false

    func start() {
        guard timer == nil else { return }
        lastCount = NSPasteboard.general.changeCount
        armed = false
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Arm after one quiet tick so launch doesn't flash the current clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.armed = true }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        armed = false
        lastCount = -1
        lastFingerprint = ""
    }

    private func tick() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastCount else { return }
        lastCount = count
        guard armed else { return }
        guard let notice = Self.notice(from: pb) else { return }
        let fp = "\(notice.title)|\(notice.subtitle)|\(notice.accessory)"
        guard fp != lastFingerprint else { return }
        lastFingerprint = fp
        onClip?(notice)
    }

    static func notice(from pb: NSPasteboard) -> IslandNotice? {
        if let types = pb.types, types.contains(.png) || types.contains(.tiff) || types.contains(NSPasteboard.PasteboardType("public.jpeg")) {
            return IslandNotice(id: "clipboard", symbol: "photo.on.rectangle.angled",
                                title: "Image copied", subtitle: "Ready to paste",
                                tone: .neutral, duration: 3.2, isTransient: true)
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let url = urls.first {
            let name = url.isFileURL ? url.lastPathComponent : (url.host.map { "\($0)\(url.path)" } ?? url.absoluteString)
            let preview = SystemHUD.clipPreview(name, limit: 48)
            guard !preview.isEmpty else { return nil }
            return IslandNotice(id: "clipboard", symbol: url.isFileURL ? "doc.on.clipboard.fill" : "link",
                                title: url.isFileURL ? "File copied" : "Link copied",
                                subtitle: preview, tone: .neutral, duration: 3.2, isTransient: true)
        }
        guard let text = pb.string(forType: .string) else { return nil }
        let preview = SystemHUD.clipPreview(text)
        guard !preview.isEmpty else { return nil }
        // Skip obvious one-shot secrets (password managers often copy briefly).
        if looksSecret(text) { return nil }
        let lines = text.split(whereSeparator: \.isNewline).count
        let subtitle = lines > 1 ? "\(lines) lines" : ""
        return IslandNotice(id: "clipboard", symbol: "doc.on.clipboard.fill",
                            title: preview, subtitle: subtitle,
                            tone: .neutral, duration: 3.2, isTransient: true)
    }

    private static func looksSecret(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 20 && t.allSatisfy({ $0.isHexDigit }) { return true }
        if t.hasPrefix("sk-") || t.hasPrefix("ghp_") || t.hasPrefix("xox") { return true }
        if t.contains("BEGIN PRIVATE KEY") || t.contains("BEGIN RSA PRIVATE") { return true }
        return false
    }
}

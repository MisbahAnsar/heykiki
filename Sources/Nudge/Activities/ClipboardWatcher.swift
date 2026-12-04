import AppKit
import NudgeCore

/// Lightweight clipboard “Clips” watcher — when the pasteboard changes, posts a short Island notice.
/// macOS has no pasteboard-change notification, so it checks `changeCount` (a cheap integer compare;
/// content is read only after it changes) every 2 seconds with generous timer tolerance so the system
/// can coalesce wake-ups. Checking pauses entirely while the displays sleep or the user session is
/// switched away.
@MainActor
final class ClipboardWatcher {
    static let interval: TimeInterval = 2.0
    var onClip: ((IslandNotice) -> Void)?
    /// Plain text that was copied (never concealed/secret-looking text). Feeds Pro clipboard memory.
    var onText: ((String) -> Void)?
    private var timer: Timer?
    private var lastCount: Int = -1
    private var lastFingerprint = ""
    /// Ignore our own writes / the first snapshot after start.
    private var armed = false
    private var enabled = false
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard !enabled else { return }
        enabled = true
        let nc = NSWorkspace.shared.notificationCenter
        for (name, run) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.sessionDidResignActiveNotification, false),
                            (NSWorkspace.screensDidWakeNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, true)] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { run ? self?.resume() : self?.pause() }
            })
        }
        // Low Power Mode: check half as often (restart the timer with the new interval).
        observers.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.timer != nil else { return }
                self.pause(); self.resume()
            }
        })
        resume()
    }

    func stop() {
        enabled = false
        pause()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        lastCount = -1
        lastFingerprint = ""
    }

    private func resume() {
        guard enabled, timer == nil else { return }
        // Re-baseline silently: anything copied while paused is not announced.
        lastCount = NSPasteboard.general.changeCount
        armed = false
        let interval = StabilityPolicy.pollInterval(Self.interval, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval * 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.armed = true }
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
        armed = false
    }

    private func tick() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastCount else { return }
        lastCount = count
        guard armed, !TextInjector.isSuppressingClipboard else { return }
        if let text = Self.copiedText(from: pb) { onText?(text) }
        guard let notice = Self.notice(from: pb) else { return }
        let fp = "\(notice.title)|\(notice.subtitle)|\(notice.accessory)"
        guard fp != lastFingerprint else { return }
        lastFingerprint = fp
        onClip?(notice)
    }

    /// The copied plain text or link, or nil for images/files, concealed items and secrets.
    static func copiedText(from pb: NSPasteboard) -> String? {
        let types = pb.types ?? []
        if ClipboardPolicy.shouldSkip(types: types.map(\.rawValue)) { return nil }
        if types.contains(.png) || types.contains(.tiff) || types.contains(.fileURL) { return nil }
        guard let text = pb.string(forType: .string), !ClipboardPolicy.looksSecret(text) else { return nil }
        return text
    }

    static func notice(from pb: NSPasteboard) -> IslandNotice? {
        let types = pb.types ?? []
        // Password managers mark what they copy as concealed/transient (nspasteboard.org): never show it.
        if ClipboardPolicy.shouldSkip(types: types.map(\.rawValue)) { return nil }
        if types.contains(.png) || types.contains(.tiff) || types.contains(NSPasteboard.PasteboardType("public.jpeg")) {
            return IslandNotice(id: "clipboard", symbol: "photo.on.rectangle.angled",
                                title: "Image copied", subtitle: "Ready to paste",
                                tone: .neutral, duration: 3.2, isTransient: true)
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let url = urls.first {
            let name = url.isFileURL ? url.lastPathComponent : (url.host.map { "\($0)\(url.path)" } ?? url.absoluteString)
            let preview = SystemHUD.clipPreview(name, limit: 48)
            guard !preview.isEmpty else { return nil }
            let more = urls.count > 1 ? " +\(urls.count - 1)" : ""
            return IslandNotice(id: "clipboard", symbol: url.isFileURL ? "doc.on.clipboard.fill" : "link",
                                title: url.isFileURL ? (urls.count > 1 ? "\(urls.count) files copied" : "File copied") : "Link copied",
                                subtitle: preview + more, tone: .neutral, duration: 3.2, isTransient: true)
        }
        guard let text = pb.string(forType: .string) else { return nil }
        // Skip obvious one-shot secrets (API keys, tokens, private keys).
        if ClipboardPolicy.looksSecret(text) { return nil }
        let preview = SystemHUD.clipPreview(text)
        guard !preview.isEmpty else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).count
        let subtitle = lines > 1 ? "\(lines) lines" : ""
        return IslandNotice(id: "clipboard", symbol: "doc.on.clipboard.fill",
                            title: preview, subtitle: subtitle,
                            tone: .neutral, duration: 3.2, isTransient: true)
    }
}

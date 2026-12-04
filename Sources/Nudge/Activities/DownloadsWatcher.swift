import Foundation
import NudgeCore

/// Watches ~/Downloads with a kqueue DispatchSource (vnode .write fires when entries are added,
/// removed or renamed). Directory listing only happens after such an event, debounced, so idle cost
/// is zero. Partial downloads (.crdownload, .download, .part …) are ignored; a file is announced once
/// its size has been stable for ~1 s.
@MainActor
final class DownloadsWatcher {
    enum Status: Equatable { case off, watching, denied(String) }
    private(set) static var status: Status = .off

    var onFile: ((URL) -> Void)?
    private let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    private var fd: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var pending: [String: (size: Int64, checks: Int)] = [:]
    private var debounce: DispatchWorkItem?
    private var stableTimer: Timer?

    private var starting = false

    func start() {
        guard source == nil, !starting else { return }
        starting = true
        // The first listing is what triggers macOS's one-time "access files in your Downloads folder"
        // prompt. That call blocks until the user answers, so it runs off the main thread.
        let path = folder.path
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: path)).map(Set.init)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.begin(with: names) } }
        }
    }

    private func begin(with names: Set<String>?) {
        guard starting else { return }   // stopped while waiting for the prompt
        starting = false
        guard let names else {
            Self.status = .denied("Allow in System Settings › Privacy & Security › Files and Folders › HeyKiki")
            ErrorLog.warning("Downloads folder not readable (Files and Folders access)", category: "downloads")
            return
        }
        known = names
        fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            Self.status = .denied("Could not open ~/Downloads (\(errno))")
            ErrorLog.warning("Could not open ~/Downloads (errno \(errno))", category: "downloads")
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.scheduleScan() } }
        let fdCopy = fd
        src.setCancelHandler { close(fdCopy) }
        src.resume()
        source = src
        Self.status = .watching
    }

    func stop() {
        starting = false
        source?.cancel(); source = nil; fd = -1
        stableTimer?.invalidate(); stableTimer = nil
        debounce?.cancel()
        pending.removeAll()
        Self.status = .off
    }

    private func list() -> Set<String>? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        return Set(names)
    }

    private func scheduleScan() {
        debounce?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.scan() } }
        debounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    private func scan() {
        guard let names = list() else { return }
        for n in DownloadFilter.newFiles(known: known, current: names) where pending[n] == nil {
            pending[n] = (size(n), 0)
        }
        // Forget names that vanished (e.g. .crdownload renamed) so a re-download is announced again.
        known = names.filter { pending[$0] == nil }
        pending = pending.filter { names.contains($0.key) }
        if !pending.isEmpty && stableTimer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkStable() } }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common)
            stableTimer = t
        }
    }

    private func checkStable() {
        for (name, entry) in pending {
            let s = size(name)
            if s < 0 { pending[name] = nil; continue }               // gone
            if s == entry.size && s > 0 || entry.checks >= 30 {        // stable, or give up waiting
                pending[name] = nil
                known.insert(name)
                if s > 0 { onFile?(folder.appendingPathComponent(name)) }
            } else {
                pending[name] = (s, entry.checks + 1)
            }
        }
        if pending.isEmpty { stableTimer?.invalidate(); stableTimer = nil }
    }

    private func size(_ name: String) -> Int64 {
        let url = folder.appendingPathComponent(name)
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .totalFileAllocatedSizeKey]) else { return -1 }
        if v.isDirectory == true { return Int64(v.totalFileAllocatedSize ?? 1) | 1 }   // folders/bundles: treat as present
        return Int64(v.fileSize ?? 0)
    }
}

import AppKit
import os
import NudgeCore

/// HeyKiki's local error log: `~/Library/Application Support/HeyKiki/Logs/heykiki.log`, rotated at 512 KB with
/// three files kept (`LogRotation`). Lines are written on a background queue and never block the UI. Nothing
/// leaves the Mac. Log events and error descriptions only: never transcripts, answers, clipboard text or file
/// contents.
///
/// `startSession()` (once, at launch) notes whether the previous run quit normally, and if not, the name of the
/// newest macOS crash report for HeyKiki; it also records uncaught Objective-C exceptions. Settings › About shows
/// "Reveal logs" (`DiagnosticsSettingsSection`).
enum ErrorLog {
    private static let queue = DispatchQueue(label: "lol.heykiki.app.errorlog", qos: .utility)
    private static let logger = Logger(subsystem: "lol.heykiki.app", category: "errorlog")
    /// Touched only on `queue`.
    nonisolated(unsafe) private static var throttle = LogThrottle()
    nonisolated(unsafe) private static var terminateObserver: NSObjectProtocol?

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(AppIdentity.supportFolderName, isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
    }

    static var currentFile: URL { directory.appendingPathComponent(LogRotation.fileName(index: 0)) }
    private static var markerFile: URL { directory.appendingPathComponent(RunMarker.fileName) }
    static var crashReportsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
    }

    static func error(_ message: @autoclosure () -> String, category: String = "app", file: String = #fileID, line: Int = #line) {
        write("error", message(), category: category, file: file, line: line)
    }

    static func warning(_ message: @autoclosure () -> String, category: String = "app", file: String = #fileID, line: Int = #line) {
        write("warning", message(), category: category, file: file, line: line)
    }

    /// Lifecycle events (launch, quit, display changes) that help read the errors around them.
    static func info(_ message: @autoclosure () -> String, category: String = "app", file: String = #fileID, line: Int = #line) {
        write("info", message(), category: category, file: file, line: line)
    }

    /// Opens the Logs folder in Finder (creating it first, so the button always shows something).
    @MainActor
    static func reveal() {
        let dir = directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: currentFile.path) {
            NSWorkspace.shared.activateFileViewerSelecting([currentFile])
        } else {
            NSWorkspace.shared.open(dir)
        }
    }

    /// Bytes used by all log files.
    static func totalSize() -> Int {
        LogRotation.fileNames().reduce(0) { sum, name in
            let attrs = try? FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent(name).path)
            return sum + ((attrs?[.size] as? NSNumber)?.intValue ?? 0)
        }
    }

    /// Names of macOS crash reports for HeyKiki, newest first (names only; never read or sent).
    static func crashReports(since: Date? = nil) -> [String] {
        let dir = crashReportsDirectory
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return [] }
        let files = urls.map { u in
            (name: u.lastPathComponent, modified: (try? u.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast)
        }
        return CrashReports.matching(files, app: AppIdentity.name, since: since)
    }

    // MARK: Session

    /// Call once at launch, before anything else can fail. Notes an unclean previous exit, writes this run's
    /// marker, records uncaught exceptions, and removes the marker when HeyKiki quits normally.
    @MainActor
    static func startSession() {
        guard terminateObserver == nil else { return }
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let pid = ProcessInfo.processInfo.processIdentifier
        queue.async {
            prepareDirectory()
            let marker = markerFile
            let fm = FileManager.default
            let markerDate = (try? fm.attributesOfItem(atPath: marker.path))?[.modificationDate] as? Date
            let reports = markerDate.map { crashReports(since: $0.addingTimeInterval(-5)) } ?? []
            if let note = RunMarker.launchMessage(previousMarkerExisted: markerDate != nil, crashReports: reports) {
                append(level: "warning", note, category: "lifecycle", file: #fileID, line: #line)
            }
            append(level: "info", "HeyKiki \(version) (\(build)) started, pid \(pid), \(os)", category: "lifecycle", file: #fileID, line: #line)
            try? Data("pid \(pid)\n".utf8).write(to: marker, options: .atomic)
        }
        NSSetUncaughtExceptionHandler { exception in
            // Crashing anyway: write right here (not via the queue, which could be the thread that threw) so the
            // line lands before the process ends.
            let text = "Uncaught exception \(exception.name.rawValue): \(exception.reason ?? "")"
            ErrorLog.append(level: "fatal", text, category: "crash", file: #fileID, line: #line)
        }
        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                   object: nil, queue: nil) { _ in ErrorLog.endSession() }
    }

    /// Normal quit (also logout and restart, which send the same notification): note it and drop the marker.
    static func endSession() {
        queue.sync {
            append(level: "info", "HeyKiki quit normally", category: "lifecycle", file: #fileID, line: #line)
            try? FileManager.default.removeItem(at: markerFile)
        }
    }

    /// Waits until every queued line is on disk (before `exit`, and in tests).
    static func flush() { queue.sync {} }

    // MARK: Writing

    private static func write(_ level: String, _ message: String, category: String, file: String, line: Int) {
        let text = LogRotation.sanitize(message)
        switch level {
        case "error": logger.error("[\(category, privacy: .public)] \(text, privacy: .public)")
        case "warning": logger.warning("[\(category, privacy: .public)] \(text, privacy: .public)")
        default: logger.info("[\(category, privacy: .public)] \(text, privacy: .public)")
        }
        let now = Date()
        queue.async {
            guard let dropped = throttle.admit("\(level)|\(category)|\(file):\(line)|\(text)", now: now) else { return }
            let suffix = dropped > 0 ? " (repeated \(dropped) more times)" : ""
            append(level: level, text + suffix, category: category, file: file, line: line, date: now)
        }
    }

    private static func prepareDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Runs on `queue` only.
    private static func append(level: String, _ message: String, category: String, file: String, line: Int, date: Date = Date()) {
        let data = Data(LogRotation.line(date: date, level: level, category: category, file: file, line: line, message: message).utf8)
        prepareDirectory()
        let fm = FileManager.default
        let url = currentFile
        let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        if LogRotation.needsRotation(currentSize: size, incoming: data.count) { rotate() }
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: data)
    }

    private static func rotate() {
        let fm = FileManager.default
        for step in LogRotation.plan() {
            switch step {
            case .delete(let name):
                try? fm.removeItem(at: directory.appendingPathComponent(name))
            case .move(let from, let to):
                let src = directory.appendingPathComponent(from)
                guard fm.fileExists(atPath: src.path) else { continue }
                try? fm.moveItem(at: src, to: directory.appendingPathComponent(to))
            }
        }
    }
}

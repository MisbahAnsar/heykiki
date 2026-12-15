import AppKit
import CoreGraphics
import NudgeCore
import ScreenCaptureKit

/// Takes one picture when you ask Kiki about your screen: the window you were using, else the display you're on.
/// The picture is downscaled and compressed in memory, sent with your question and dropped. It is never written
/// to disk, and nothing watches the screen in between.
@MainActor
enum ScreenGrabber {
    /// Developer testing: behave as if Screen Recording was never allowed.
    static var devDenied = false

    static var isAllowed: Bool { ScreenVision.isEnabled && !devDenied && CGPreflightScreenCaptureAccess() }

    /// Adds HeyKiki to the Screen Recording list (macOS shows its own prompt the first time) and opens that pane.
    static func requestAccess() { if ScreenVision.isEnabled { _ = CGRequestScreenCaptureAccess() } }

    /// The "Turn on" button: macOS's prompt the first time, and the switch itself.
    static func openSettings() {
        requestAccess()
        NSWorkspace.shared.open(PermissionKind.screenRecording.settingsURL)
    }

    /// The JPEG of the front app's window, or nil when macOS won't allow it or there is nothing to capture.
    static func capture(pid: pid_t?) async -> Data? {
        guard isAllowed else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let filter: SCContentFilter
            let points: CGSize
            var pixelsPerPoint: CGFloat = 2
            if let window = frontWindow(of: pid, in: content.windows) {
                filter = SCContentFilter(desktopIndependentWindow: window)
                points = window.frame.size
                pixelsPerPoint = NSScreen.main?.backingScaleFactor ?? 2
            } else if let display = displayUnderMouse(content.displays) {
                // Kiki herself is left out of the picture.
                let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
                points = CGSize(width: display.width, height: display.height)
            } else {
                return nil
            }
            let size = ScreenImage.fitted(width: Int(points.width * pixelsPerPoint), height: Int(points.height * pixelsPerPoint))
            guard size.width > 0 else { return nil }
            let config = SCStreamConfiguration()
            config.width = size.width
            config.height = size.height
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return await Task.detached(priority: .userInitiated) { ScreenImage.jpeg(image) }.value
        } catch {
            Log.app.error("screen capture failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
            return nil
        }
    }

    /// The front-most ordinary window of `pid`. CoreGraphics lists windows front to back; ScreenCaptureKit doesn't.
    private static func frontWindow(of pid: pid_t?, in windows: [SCWindow]) -> SCWindow? {
        guard let pid, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid, (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? Int, let w = windows.first(where: { $0.windowID == CGWindowID(id) }),
                  w.frame.width >= 200, w.frame.height >= 120 else { continue }
            return w
        }
        return nil
    }

    private static func displayUnderMouse(_ displays: [SCDisplay]) -> SCDisplay? {
        let mouse = NSEvent.mouseLocation
        let id = NSScreen.screens.first { $0.frame.contains(mouse) }?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return displays.first { $0.displayID == id } ?? displays.first
    }
}

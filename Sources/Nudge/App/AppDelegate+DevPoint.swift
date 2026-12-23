import AppKit
import NudgeCore
import ScreenCaptureKit

// MARK: - Developer mode: pointing (heykiki://dev/point/...)

extension AppDelegate {
    /// `point?say=where is the export button` (parsed like a request), `point?text=export&role=button&explain=1`,
    /// `point/snapshot?name=x` (the ring as a PNG in snapshots/), `point/hide`. Reads the front app; writes nothing.
    func devPoint(_ parts: [String], _ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func arg(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let snapshots = NudgeConfig.defaultFileURL?.deletingLastPathComponent().appendingPathComponent("snapshots", isDirectory: true)
        let name = arg("name") ?? "point"
        switch parts.first {
        case "hide": PointerOverlay.shared.hide()
        case "snapshot":
            guard let dir = snapshots else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = PointerOverlay.shared.snapshot(to: dir.appendingPathComponent("\(name).png"))
        default:
            let ask: PointRequest?
            if let said = arg("say") { ask = PointRequest.parse(said, apps: PointFinder.appsOnThisMac()) }
            else { ask = PointRequest(target: arg("text"), role: arg("role").flatMap(PointRole.init(rawValue:)), explain: arg("explain") == "1") }
            guard let ask else { PointFinder.lastDebug = ["say": arg("say") ?? "", "parsed": false]; writeDebugState(); return }
            Task { @MainActor in
                let outcome = await PointFinder.find(ask, app: ContextReader.frontApp())
                if arg("dump") == "1" {
                    let scan: PointFinder.Scan?
                    switch outcome { case .found(_, let s, _, _), .miss(_, let s): scan = s }
                    PointFinder.lastDebug["labels"] = (scan?.candidates ?? []).prefix(400).map { "\($0.role) \($0.subrole ?? "") | \($0.label ?? "") | \($0.menuPath.joined(separator: ">"))" }
                }
                if case .found(let m, _, let owner, _) = outcome {
                    PointerOverlay.shared.show(axFrame: m.candidate.frame)
                    PointFinder.lastDebug["answer"] = PointAnswer.found(m.candidate, explain: ask.explain, app: owner)
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    if let dir = snapshots {
                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        _ = PointerOverlay.shared.snapshot(to: dir.appendingPathComponent("\(name).png"))
                        if arg("screen") == "1" { await Self.devCaptureAroundRing(to: dir.appendingPathComponent("\(name)-screen.png")) }
                    }
                }
                self.writeDebugState()
            }
        }
    }

    /// Developer mode, with Screen Recording already allowed: the screen around the ring, the ring included, so the
    /// check shows what it was drawn over.
    private static func devCaptureAroundRing(to url: URL) async {
        guard CGPreflightScreenCaptureAccess(), let ring = PointerOverlay.shared.lastWindowFrame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(ring) }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == id }) else { return }
            let area = ring.insetBy(dx: -160, dy: -100).intersection(screen.frame)
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(x: area.minX - screen.frame.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
            config.width = Int(area.width * screen.backingScaleFactor)
            config.height = Int(area.height * screen.backingScaleFactor)
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        } catch {
            Log.app.error("point screen capture failed: \(String(describing: error), privacy: .public)")
        }
    }

    func devPointDebug() -> [String: Any] {
        var d = PointFinder.lastDebug
        d["find"] = ScreenTextFinder.lastDebug
        let o = PointerOverlay.shared
        d["overlayVisible"] = o.isVisible
        if let f = o.lastWindowFrame { d["overlayWindow"] = [f.minX, f.minY, f.width, f.height] }
        if let r = o.lastRing { d["ring"] = [r.minX, r.minY, r.width, r.height] }
        return d
    }
}

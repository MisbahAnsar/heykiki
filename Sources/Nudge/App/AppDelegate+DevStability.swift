import AppKit
import NudgeCore

// Developer mode only: `heykiki://dev/stability/...` drives the edge-case paths without unplugging displays or
// sleeping the Mac. The events are posted inside HeyKiki only (other apps see nothing).
//
//   stability/state            write placement + watcher status to Application Support/HeyKiki/stability-state.json
//   stability/screens          run the display-change path (as after connect/disconnect, clamshell, resolution change)
//   stability/sleep | wake     post will-sleep / did-wake (and displays sleep / wake) to HeyKiki's own observers
//   stability/power            re-run the Low Power Mode handlers (they read the real setting)
//   stability/log              write one sample warning and error to the error log (Settings › About › Reveal logs)
//
// Writes: `stability-state.json` (state) and lines in Logs/heykiki.log (log, and every hook below logs what it did).
extension AppDelegate {
    func devStability(_ parts: [String], _ url: URL) {
        guard developerMode, parts.first == "stability" else { return }
        let ws = NSWorkspace.shared.notificationCenter
        switch parts.dropFirst().first {
        case "screens":
            ErrorLog.info("Developer: display-change path", category: "dev")
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        case "sleep":
            ErrorLog.info("Developer: simulated sleep", category: "dev")
            ws.post(name: NSWorkspace.screensDidSleepNotification, object: NSWorkspace.shared)
            ws.post(name: NSWorkspace.willSleepNotification, object: NSWorkspace.shared)
        case "wake":
            ErrorLog.info("Developer: simulated wake", category: "dev")
            ws.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
            ws.post(name: NSWorkspace.screensDidWakeNotification, object: NSWorkspace.shared)
        case "power":
            ErrorLog.info("Developer: power state re-read (low power: \(ProcessInfo.processInfo.isLowPowerModeEnabled))", category: "dev")
            NotificationCenter.default.post(name: .NSProcessInfoPowerStateDidChange, object: ProcessInfo.processInfo)
        case "log":
            ErrorLog.warning("Developer sample warning", category: "dev")
            ErrorLog.error("Developer sample error", category: "dev")
        default:
            break
        }
        writeStabilityState()
    }

    func writeStabilityState() {
        var d: [String: Any] = island.devPlacement
        d["lowPower"] = ProcessInfo.processInfo.isLowPowerModeEnabled
        d["calendar"] = String(describing: CalendarWatcher.status)
        d["bluetooth"] = String(describing: BluetoothWatcher.status)
        d["downloads"] = String(describing: DownloadsWatcher.status)
        d["spotifyInstalled"] = SpotifySource.isInstalled
        d["spotifyRunning"] = SpotifySource.isRunningNow
        d["nowPlaying"] = media.nowPlaying?.title.isEmpty == false
        d["logBytes"] = ErrorLog.totalSize()
        d["at"] = ISO8601DateFormatter().string(from: Date())
        guard let dir = NudgeConfig.defaultFileURL?.deletingLastPathComponent(),
              let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: dir.appendingPathComponent("stability-state.json"), options: .atomic)
    }
}

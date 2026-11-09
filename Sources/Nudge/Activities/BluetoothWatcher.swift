import Foundation
import NudgeCore

/// Bluetooth connect/disconnect live activity.
/// IOBluetooth's host-controller init currently aborts (SIGABRT) in this process on some Macs,
/// so live watching is disabled for stability. Developer demos / `nudge://dev/bluetooth` still work.
@MainActor
final class BluetoothWatcher: NSObject {
    var onEvent: ((IslandNotice) -> Void)?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Log.app.info("Bluetooth live watcher idle (IOBluetooth host controller unsafe in-process); demos still available")
    }

    func stop() {
        started = false
    }
}

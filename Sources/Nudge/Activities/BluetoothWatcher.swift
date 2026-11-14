import Foundation
import CoreBluetooth
import IOBluetooth
import NudgeCore

/// Bluetooth connect / disconnect live activity (AirPods, keyboards, mice, controllers…).
///
/// Why the old live watcher aborted: since macOS 11, touching IOBluetooth from an app that has no
/// `NSBluetoothAlwaysUsageDescription`, or before the user has answered the Bluetooth privacy prompt,
/// makes TCC kill the process (SIGABRT). This watcher therefore:
///  1. never runs unless the usage description is in Info.plist (so `swift run` builds stay safe),
///  2. checks `CBManager.authorization` first (a read that never prompts or crashes),
///  3. asks through CoreBluetooth (the supported way to show the prompt) when not determined, and
///  4. registers IOBluetooth connect/disconnect notifications on the main thread only once allowed.
/// Event-driven: no polling.
@MainActor
final class BluetoothWatcher: NSObject {
    enum Status: Equatable { case off, needsPermission, denied, watching, unavailable }
    private(set) static var status: Status = .off

    var onEvent: ((IslandNotice) -> Void)?
    private var enabled = false
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    private var central: CBCentralManager?
    /// Connect notifications fire at once for devices that are already connected: stay quiet for those.
    private var quietUntil = Date.distantPast

    static var hasUsageDescription: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
    }

    static var authorization: PermissionState {
        guard hasUsageDescription else { return .unavailable }
        switch CBManager.authorization {
        case .allowedAlways: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    /// `requestIfNeeded` is true only when the user just switched Bluetooth on; at launch HeyKiki never prompts.
    func start(requestIfNeeded: Bool = true) {
        guard !enabled else { return }
        enabled = true
        evaluate(requestIfNeeded: requestIfNeeded)
    }

    /// Re-reads the permission (e.g. after the user answered the prompt or changed it in Settings).
    func recheck() {
        guard enabled, Self.status != .watching else { return }
        evaluate(requestIfNeeded: false)
    }

    func stop() {
        enabled = false
        connectNote?.unregister(); connectNote = nil
        disconnectNotes.values.forEach { $0.unregister() }
        disconnectNotes.removeAll()
        central?.delegate = nil
        central = nil
        Self.status = .off
    }

    /// Shows the macOS Bluetooth prompt (onboarding "Grant" button). Safe to call repeatedly.
    static func requestPermission() {
        guard hasUsageDescription, CBManager.authorization == .notDetermined else { return }
        promptHolder.ask()
    }

    private func evaluate(requestIfNeeded: Bool) {
        guard enabled else { return }
        switch Self.authorization {
        case .granted: beginWatching()
        case .notDetermined:
            Self.status = .needsPermission
            if requestIfNeeded, central == nil {
                // Creating a central shows the prompt; its state callback tells us the answer.
                central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            }
        case .unavailable: Self.status = .unavailable
        default: Self.status = .denied
        }
    }

    private func beginWatching() {
        guard enabled, connectNote == nil else { return }
        quietUntil = Date().addingTimeInterval(2)
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        let ok = connectNote != nil
        Self.status = ok ? .watching : .unavailable
        Log.app.info("Bluetooth watcher: \(ok ? "watching" : "unavailable", privacy: .public)")
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard enabled else { return }
        let key = device.addressString ?? device.name ?? UUID().uuidString
        if disconnectNotes[key] == nil {
            disconnectNotes[key] = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        }
        guard Date() >= quietUntil else { return }
        post(device, connected: true)
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard enabled else { return }
        let key = device.addressString ?? device.name ?? ""
        disconnectNotes.removeValue(forKey: key)?.unregister()
        post(device, connected: false)
    }

    private func post(_ device: IOBluetoothDevice, connected: Bool) {
        let name = device.name ?? ""
        onEvent?(IslandNotice(id: "bluetooth",
                              symbol: BluetoothLogic.symbol(name: name, major: device.deviceClassMajor, minor: device.deviceClassMinor),
                              title: BluetoothLogic.title(name: name, connected: connected),
                              tone: connected ? .positive : .neutral, duration: 3.5, isTransient: true))
    }

    /// Keeps a throwaway central alive just long enough for the prompt (onboarding).
    private static let promptHolder = BluetoothPrompt()
}

extension BluetoothWatcher: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard self.central === central else { return }
            if CBManager.authorization != .notDetermined {
                self.central?.delegate = nil
                self.central = nil
                self.evaluate(requestIfNeeded: false)
            }
        }
    }
}

@MainActor
private final class BluetoothPrompt: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager?
    func ask() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if CBManager.authorization != .notDetermined { self.central?.delegate = nil; self.central = nil }
        }
    }
}

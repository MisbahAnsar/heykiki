import AppKit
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
///  4. registers IOBluetooth connect/disconnect notifications on the main thread only once allowed,
///  5. takes the callback arguments as optionals (IOBluetooth may hand over nil; a non-optional Swift
///     parameter would trap), and
///  6. reads battery levels (AirPods, Magic devices) from `system_profiler SPBluetoothDataType -json`
///     off the main thread, once per connect and only while access is allowed. No private API.
/// Event-driven: no polling.
@MainActor
final class BluetoothWatcher: NSObject {
    enum Status: Equatable { case off, needsPermission, denied, watching, unavailable }
    private(set) static var status: Status = .off

    var onEvent: ((IslandNotice) -> Void)?
    /// Device name and whether it connected (Kiki Rules).
    var onDevice: ((String, Bool) -> Void)?
    /// A connected device's lowest battery level, or nil once it disconnects (for the closed notch).
    var onBattery: ((String, Int?) -> Void)?
    private var enabled = false
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    private var central: CBCentralManager?
    /// Connect notifications fire at once for devices that are already connected: stay quiet for those.
    private var quietUntil = Date.distantPast
    private var batteryLookupInFlight = false
    /// macOS drops Bluetooth devices when the Mac sleeps and re-adds them on wake: hold notices from sleep until
    /// a few seconds after wake so the Island doesn't show a burst of "disconnected / connected".
    private var asleep = false
    private var sleepObservers: [NSObjectProtocol] = []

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
        sleepObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        sleepObservers.removeAll()
        asleep = false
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
        if sleepObservers.isEmpty {
            let ws = NSWorkspace.shared.notificationCenter
            sleepObservers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = true }
            })
            sleepObservers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.asleep = false
                    self.quietUntil = StabilityPolicy.quietUntilAfterWake(Date())
                }
            })
        }
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        let ok = connectNote != nil
        Self.status = ok ? .watching : .unavailable
        if !ok { ErrorLog.warning("Bluetooth connect notifications unavailable", category: "bluetooth") }
        Log.app.info("Bluetooth watcher: \(ok ? "watching" : "unavailable", privacy: .public)")
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard enabled, let device else { return }
        let key = device.addressString ?? device.name ?? UUID().uuidString
        if disconnectNotes[key] == nil {
            disconnectNotes[key] = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        }
        guard !asleep, Date() >= quietUntil else { return }
        post(device, connected: true)
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard enabled, let device else { return }
        let key = device.addressString ?? device.name ?? ""
        disconnectNotes.removeValue(forKey: key)?.unregister()
        onBattery?(device.name ?? "", nil)
        guard !asleep, Date() >= quietUntil else { return }
        post(device, connected: false)
    }

    private func post(_ device: IOBluetoothDevice, connected: Bool) {
        let name = device.name ?? ""
        onDevice?(name, connected)
        let symbol = BluetoothLogic.symbol(name: name, major: device.deviceClassMajor, minor: device.deviceClassMinor)
        let title = BluetoothLogic.title(name: name, connected: connected)
        onEvent?(IslandNotice(id: "bluetooth", symbol: symbol, title: title,
                              tone: connected ? .positive : .neutral, duration: 3.5, isTransient: true))
        if connected { lookUpBattery(address: device.addressString, name: name, symbol: symbol, title: title) }
    }

    /// Adds "L 80% R 75%" (or "64%") to the connect notice when macOS reports a battery level.
    private func lookUpBattery(address: String?, name: String, symbol: String, title: String) {
        guard Self.status == .watching, !batteryLookupInFlight else { return }
        batteryLookupInFlight = true
        let postedAt = Date()
        DispatchQueue.global(qos: .utility).async {
            // AirPods report their levels a moment after connecting.
            Thread.sleep(forTimeInterval: 1.2)
            let data = Self.runSystemProfiler(timeout: 5)
            let levels = data.flatMap { BluetoothBattery.levels(fromSystemProfilerJSON: $0, address: address, name: name) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.batteryLookupInFlight = false
                    if self.enabled, let lowest = levels?.lowest, address.map({ self.disconnectNotes[$0] != nil }) ?? true { self.onBattery?(name, lowest) }
                    guard self.enabled, let levels, let label = levels.label, Date().timeIntervalSince(postedAt) < 8 else { return }
                    let low = (levels.lowest ?? 100) <= 20
                    self.onEvent?(IslandNotice(id: "bluetooth", symbol: symbol, title: title,
                                               subtitle: low ? "Battery low" : "", tone: low ? .warning : .positive,
                                               duration: 3.5, isTransient: true, accessory: label))
                }
            }
        }
    }

    /// `system_profiler SPBluetoothDataType -json`, killed after `timeout` seconds. Nil on any failure.
    nonisolated private static func runSystemProfiler(timeout: TimeInterval) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return p.terminationStatus == 0 ? data : nil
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

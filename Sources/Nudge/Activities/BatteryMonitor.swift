import Foundation
import IOKit.ps
import NudgeCore

/// Event-driven power-source monitor (IOPSNotificationCreateRunLoopSource): no polling.
/// Does nothing on Macs without a battery.
@MainActor
final class BatteryMonitor {
    var onEvent: ((BatteryEvent) -> Void)?
    /// Every power-source change with the previous and current readings (Kiki Rules use it for custom thresholds).
    var onSnapshot: ((_ previous: BatterySnapshot?, _ current: BatterySnapshot) -> Void)?
    private var source: CFRunLoopSource?
    private var last: BatterySnapshot?

    func start() {
        guard source == nil else { return }
        last = Self.read()
        guard last != nil else { return }   // no internal battery
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.changed() }
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        source = src
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        last = nil
    }

    private func changed() {
        guard let now = Self.read() else { return }
        let events = BatteryLogic.events(previous: last, current: now)
        let before = last
        last = now
        onSnapshot?(before, now)
        events.forEach { onEvent?($0) }
    }

    static func read() -> BatterySnapshot? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let pct = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            return BatterySnapshot(percent: pct, onAC: onAC, isCharging: charging)
        }
        return nil
    }
}

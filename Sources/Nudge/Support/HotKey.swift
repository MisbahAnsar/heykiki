import Carbon
import AppKit

/// System-wide hotkey via Carbon `RegisterEventHotKey` (no Accessibility permission required).
/// One Carbon event handler is shared by every hotkey: installing the same handler twice fails with
/// `eventHandlerAlreadyInstalledErr`, which used to make every hotkey after ⌃⌥N silently fail.
@MainActor
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private static var actions: [UInt32: () -> Void] = [:]
    private static var releases: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    private let id: UInt32

    private static func installHandlerIfNeeded() -> Bool {
        if handlerInstalled { return true }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hkID = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard err == noErr else { return err }
            guard hkID.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            let pressed = hkID.id
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { if released { HotKey.releases[pressed]?() } else { HotKey.actions[pressed]?() } }
            }
            return noErr
        }, 2, &specs, nil, nil)
        if status != noErr {
            Log.app.error("HotKey handler install failed: \(status)")
            ErrorLog.error("Keyboard shortcut handler could not be installed (\(status))", category: "hotkey")
            return false
        }
        handlerInstalled = true
        return true
    }

    nonisolated static let signature = OSType(0x4E44_4745) // 'NDGE'

    /// Default: Control + Option + N
    init?(keyCode: UInt32 = UInt32(kVK_ANSI_N), modifiers: UInt32 = UInt32(controlKey | optionKey), onRelease: (() -> Void)? = nil, action: @escaping () -> Void) {
        guard HotKey.installHandlerIfNeeded() else { return nil }
        id = HotKey.nextID
        HotKey.nextID += 1
        let hotKeyID = EventHotKeyID(signature: HotKey.signature, id: id)
        let reg = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard reg == noErr else {
            Log.app.error("HotKey \(keyCode) mods \(modifiers) register failed: \(reg)")
            ErrorLog.warning("Shortcut key \(keyCode) mods \(modifiers) is taken by another app (\(reg))", category: "hotkey")
            return nil
        }
        HotKey.actions[id] = action
        HotKey.releases[id] = onRelease
    }

    func invalidate() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        HotKey.actions[id] = nil
        HotKey.releases[id] = nil
    }
}

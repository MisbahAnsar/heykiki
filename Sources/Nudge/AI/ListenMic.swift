import CoreAudio
import Foundation

/// Headphones used as the microphone drop into phone mode: music goes quiet and thin,
/// and the headphone button opens Siri instead of pausing. While HeyKiki is open, the
/// Mac's own microphone is the system input so the headphones can stay in music mode.
/// Playback is left on the headphones. The previous input is put back when HeyKiki quits.
enum ListenMic {
    private static let savedKey = "ListenMic.savedHeadsetInputUID"
    private static var logged = false

    /// If the current input is a headset, remember it and select the built-in microphone.
    static func holdMacMicrophone() {
        guard let builtIn = builtInInput() else { return }
        guard let current = defaultInput(), isBluetooth(current) else { return }
        if UserDefaults.standard.string(forKey: savedKey) == nil, let uid = uid(of: current) {
            UserDefaults.standard.set(uid, forKey: savedKey)
        }
        setDefaultInput(builtIn)
        if !logged {
            logged = true
            Log.app.info("Using the Mac microphone so headphones stay in music mode")
        }
    }

    /// Put the headset microphone back, if we changed it and the user has not picked another input since.
    static func restoreHeadsetInput() {
        guard let uid = UserDefaults.standard.string(forKey: savedKey) else { return }
        UserDefaults.standard.removeObject(forKey: savedKey)
        guard let current = defaultInput(), isBuiltIn(current), let previous = device(withUID: uid) else { return }
        setDefaultInput(previous)
    }

    private static func defaultInput() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    private static func setDefaultInput(_ id: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value = id
        let err = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &value)
        if err != noErr {
            Log.app.error("Could not switch microphone (\(err))")
        }
    }

    private static func isBluetooth(_ id: AudioDeviceID) -> Bool {
        guard let kind = transport(id) else { return false }
        return kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func isBuiltIn(_ id: AudioDeviceID) -> Bool {
        transport(id) == kAudioDeviceTransportTypeBuiltIn
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func devices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var list = [AudioDeviceID](repeating: 0, count: count)
        let status = list.withUnsafeMutableBufferPointer { buf in
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, buf.baseAddress!)
        }
        return status == noErr ? list : []
    }

    private static func builtInInput() -> AudioDeviceID? {
        devices().first { isBuiltIn($0) && hasInput($0) }
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size >= UInt32(MemoryLayout<AudioStreamID>.size)
    }

    private static func uid(of id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var string: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let err = withUnsafeMutablePointer(to: &string) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, UnsafeMutableRawPointer(ptr))
        }
        guard err == noErr, let string else { return nil }
        return string as String
    }

    private static func device(withUID wanted: String) -> AudioDeviceID? {
        devices().first { uid(of: $0) == wanted }
    }
}

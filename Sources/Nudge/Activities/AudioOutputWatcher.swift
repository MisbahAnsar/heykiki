import Foundation
import CoreAudio
import NudgeCore

/// Watches macOS default audio output device switches (AirPods, headphones, USB, HDMI, speakers)
/// via a CoreAudio property listener (no polling, no extra permissions).
@MainActor
final class AudioOutputWatcher {
    var onSwitch: ((IslandNotice) -> Void)?
    private var started = false
    private var lastDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var quietUntil = Date.distantPast
    private var listener: AudioObjectPropertyListenerBlock?

    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    func start() {
        guard !started else { return }
        started = true
        quietUntil = Date().addingTimeInterval(3)
        lastDeviceID = currentOutputDevice()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.deviceChanged() }
        }
        listener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
    }

    func stop() {
        guard started else { return }
        if let block = listener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        }
        listener = nil
        started = false
    }

    private func deviceChanged() {
        let next = currentOutputDevice()
        guard next != kAudioObjectUnknown, next != lastDeviceID else { return }
        lastDeviceID = next
        guard Date() >= quietUntil else { return }
        guard let name = deviceName(for: next), !name.isEmpty else { return }
        onSwitch?(IslandNotice(symbol: "speaker.wave.2.fill", title: name, subtitle: "Audio output"))
    }

    private func currentOutputDevice() -> AudioDeviceID {
        var id = AudioDeviceID()
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr
        else { return kAudioObjectUnknown }
        return id
    }

    private func deviceName(for id: AudioDeviceID) -> String? {
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &prop, 0, nil, &size, &cfName) == noErr,
              let name = cfName?.takeRetainedValue() as String? else { return nil }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

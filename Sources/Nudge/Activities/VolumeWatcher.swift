import Foundation
import CoreAudio
import NudgeCore

/// Listens for default-output volume / mute changes and posts notch HUD updates.
/// Event-driven via CoreAudio property listeners — no polling.
@MainActor
final class VolumeWatcher {
    /// 'vmvc' — virtual master volume (AudioHardwareService). Declared locally so we don't need that header.
    private static let virtualMainVolume = AudioObjectPropertySelector(0x766D7663)

    var onChange: ((_ level: Double, _ muted: Bool) -> Void)?
    private var deviceID: AudioDeviceID = kAudioObjectUnknown
    private var started = false
    private var lastLevel: Double?
    private var lastMuted: Bool?
    private var suppressUntil = Date.distantPast
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var listenedAddresses: [AudioObjectPropertyAddress] = []

    func start() {
        guard !started else { return }
        started = true
        observeDefaultDeviceChanges()
        attach(to: defaultOutputDevice())
    }

    func stop() {
        detach()
        removeDefaultDeviceObserver()
        started = false
        lastLevel = nil
        lastMuted = nil
    }

    func suppressBriefly(_ seconds: TimeInterval = 0.4) {
        suppressUntil = Date().addingTimeInterval(seconds)
    }

    // MARK: - Device

    private func defaultOutputDevice() -> AudioDeviceID {
        var id = AudioDeviceID()
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr
        else { return kAudioObjectUnknown }
        return id
    }

    private func attach(to id: AudioDeviceID) {
        detach()
        guard id != kAudioObjectUnknown else { return }
        deviceID = id
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.publishIfChanged() }
        }
        deviceListener = block
        tryAdd(selector: Self.virtualMainVolume, block: block)
        tryAdd(selector: kAudioDevicePropertyMute, block: block)
        tryAdd(selector: kAudioDevicePropertyVolumeScalar, block: block)
        // Seed without flashing a HUD on launch.
        lastLevel = readMute() ? 0 : readVolume()
        lastMuted = readMute()
    }

    private func detach() {
        guard deviceID != kAudioObjectUnknown, let block = deviceListener else {
            deviceID = kAudioObjectUnknown
            deviceListener = nil
            listenedAddresses = []
            return
        }
        for var address in listenedAddresses {
            AudioObjectRemovePropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
        }
        listenedAddresses = []
        deviceListener = nil
        deviceID = kAudioObjectUnknown
    }

    private func tryAdd(selector: AudioObjectPropertySelector, block: @escaping AudioObjectPropertyListenerBlock) {
        let scopes: [AudioObjectPropertyScope] = [kAudioObjectPropertyScopeGlobal, kAudioDevicePropertyScopeOutput]
        for scope in scopes {
            var address = AudioObjectPropertyAddress(
                mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            if AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block) == noErr {
                listenedAddresses.append(address)
                return
            }
        }
    }

    private var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private func observeDefaultDeviceChanges() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.started else { return }
                self.attach(to: self.defaultOutputDevice())
            }
        }
        defaultDeviceListener = block
        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectAddPropertyListenerBlock(system, &defaultDeviceAddress, DispatchQueue.main, block)
    }

    private func removeDefaultDeviceObserver() {
        guard let block = defaultDeviceListener else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectRemovePropertyListenerBlock(system, &defaultDeviceAddress, DispatchQueue.main, block)
        defaultDeviceListener = nil
    }

    // MARK: - Read / publish

    private func publishIfChanged() {
        let muted = readMute()
        let level = muted ? 0 : readVolume()
        if abs((lastLevel ?? -1) - level) < 0.008, lastMuted == muted { return }
        lastLevel = level
        lastMuted = muted
        guard Date() >= suppressUntil else { return }
        onChange?(level, muted)
    }

    private func readVolume() -> Double {
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: Self.virtualMainVolume,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        for scope in [kAudioObjectPropertyScopeGlobal, kAudioDevicePropertyScopeOutput] as [AudioObjectPropertyScope] {
            address.mScope = scope
            if AudioObjectHasProperty(deviceID, &address),
               AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr {
                return Double(min(1, max(0, value)))
            }
        }
        address.mSelector = kAudioDevicePropertyVolumeScalar
        address.mScope = kAudioDevicePropertyScopeOutput
        var channels: [Float32] = []
        for element in 1...2 {
            address.mElement = AudioObjectPropertyElement(element)
            size = UInt32(MemoryLayout<Float32>.size)
            var ch: Float32 = 0
            if AudioObjectHasProperty(deviceID, &address),
               AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &ch) == noErr {
                channels.append(ch)
            }
        }
        guard !channels.isEmpty else { return 0 }
        return Double(channels.reduce(0, +) / Float32(channels.count))
    }

    private func readMute() -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        address.mScope = kAudioObjectPropertyScopeGlobal
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }
}

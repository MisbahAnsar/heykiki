import AppKit
import CoreAudio
import NudgeCore

/// Which apps are sending sound out, and where, read from Core Audio without talking to them.
enum SpeakerAudio {
    /// Bundle ids of the other apps making sound right now.
    static var playing: [String] {
        processes.compactMap { id in
            guard number(id, kAudioProcessPropertyIsRunningOutput) ?? 0 != 0 else { return nil }
            let pid = number(id, kAudioProcessPropertyPID).map { pid_t(bitPattern: $0) }
            if pid == ProcessInfo.processInfo.processIdentifier { return nil }
            if let bundle = bundleID(id), !bundle.isEmpty { return bundle }
            return pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        }
    }

    /// Sound goes to the Mac's own speakers (not headphones, a headset or a display).
    static var builtInSpeakers: Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let device = number(system, kAudioHardwarePropertyDefaultOutputDevice),
              number(device, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn else { return false }
        // The headphone socket is "built in" too. 'ispk' is the internal speaker.
        guard let source = number(device, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput) else { return true }
        return source == 0x6973706B
    }

    static var processes: [AudioObjectID] {
        var a = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = ids.withUnsafeMutableBufferPointer { AudioObjectGetPropertyData(system, &a, 0, nil, &size, $0.baseAddress!) }
        return status == noErr ? ids : []
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func bundleID(_ id: AudioObjectID) -> String? {
        var a = address(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var string: CFString?
        let err = withUnsafeMutablePointer(to: &string) { AudioObjectGetPropertyData(id, &a, 0, nil, &size, UnsafeMutableRawPointer($0)) }
        guard err == noErr, let string else { return nil }
        return string as String
    }
}

/// Tells when the microphone starts (or stops) needing the Mac's own sound cancelled out of it.
/// Event-driven: Core Audio says when an app starts or stops making sound and when the output changes.
@MainActor
final class EchoMonitor {
    var onChange: () -> Void = {}
    private(set) var needed = false
    private var watched = Set<AudioObjectID>()
    private var release: Timer?
    private var listener: AudioObjectPropertyListenerBlock?

    func start() {
        guard listener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
        }
        listener = block
        let system = AudioObjectID(kAudioObjectSystemObject)
        listen(system, kAudioHardwarePropertyProcessObjectList)
        listen(system, kAudioHardwarePropertyDefaultOutputDevice)
        refresh()
    }

    /// Kiki is about to start music. Cancel it from its first note: reopening the microphone as it starts would leave
    /// her deaf to "Hey Kiki" just then. Switches off again as usual if nothing plays.
    func expectSound() {
        guard SpeakerAudio.builtInSpeakers, !needed || release != nil else { return }
        release?.invalidate()
        releaseLater()
        set(true)
    }

    private func releaseLater() {
        release = Timer.scheduledTimer(withTimeInterval: OtherAudio.echoReleaseDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.release = nil; self?.set(false) }
        }
    }

    private func listen(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        guard let listener else { return }
        var a = SpeakerAudio.address(selector)
        AudioObjectAddPropertyListenerBlock(id, &a, .main, listener)
    }

    private func refresh() {
        let processes = Set(SpeakerAudio.processes)
        // macOS announces "is running" when an app starts or stops playing, not "is running output" (which is what
        // `playing` then reads).
        for id in processes.subtracting(watched) { listen(id, kAudioProcessPropertyIsRunning) }
        watched = processes

        let speakers = SpeakerAudio.builtInSpeakers
        if OtherAudio.needsEchoCancellation(builtInSpeakers: speakers, playing: SpeakerAudio.playing) {
            release?.invalidate(); release = nil
            set(true)
        } else if !speakers {
            release?.invalidate(); release = nil
            set(false)   // headphones: stop straight away
        } else if needed, release == nil {
            releaseLater()
        }
    }

    private func set(_ on: Bool) {
        guard on != needed else { return }
        needed = on
        Log.app.info("Echo cancellation \(on ? "needed: sound is playing on the speakers" : "no longer needed", privacy: .public)")
        onChange()
    }
}

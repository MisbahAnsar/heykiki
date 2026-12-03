import AppKit
import CoreAudio
import NudgeCore

/// Pauses music while you talk to Kiki and starts it again when you're done.
/// Only what Kiki paused is resumed: if you pause it yourself, ask Kiki to pause/play/skip, or start a song, it stays as you left it.
@MainActor
final class MusicDucker {
    var isSpeaking: () -> Bool = { false }
    var notchIsPlaying: () -> Bool = { false }
    var notchCommand: (MediaCommand) -> Void = { _ in }

    private static let players: [(bundle: String, name: String)] = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]
    private(set) var pausedPlayers: [(bundle: String, name: String)] = []
    private var pausedViaNotch = false
    /// YouTube (or another Brave tab) paused with the system play/pause key, not by scripting Brave.
    private var pausedBrowser = false
    private var pausing: Task<Void, Never>?
    private var resumeTask: Task<Void, Never>?

    /// Something is paused by us (or is being paused right now).
    var isActive: Bool { !pausedPlayers.isEmpty || pausedViaNotch || pausedBrowser || pausing != nil }

    var pausedNames: String { pausedPlayers.isEmpty ? "the music" : pausedPlayers.map(\.name).joined(separator: " and ") }

    private static func script(_ src: String, bundle: String) async -> String? {
        await withCheckedContinuation { c in
            AppleScriptRunner.shared.run(src, target: bundle, allowPrompt: true) { r in
                if case .success(let v) = r { c.resume(returning: v) } else { c.resume(returning: nil) }
            }
        }
    }
    private static func state(_ bundle: String) async -> String? {
        await script("tell application id \"\(bundle)\" to return player state as string", bundle: bundle)?.lowercased()
    }

    /// Call when Kiki starts listening.
    func pause() {
        resumeTask?.cancel(); resumeTask = nil   // talking again before the music came back: keep it paused
        if isActive { return }
        pausing = Task { [weak self] in
            guard let self else { return }
            var did: [(bundle: String, name: String)] = []
            for p in Self.players where !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundle).isEmpty {
                if await Self.state(p.bundle) == "playing" {
                    _ = await Self.script("tell application id \"\(p.bundle)\" to pause", bundle: p.bundle)
                    did.append(p)
                }
            }
            if Task.isCancelled { return }
            self.pausedPlayers = did
            if did.isEmpty, self.notchIsPlaying() { self.notchCommand(.pause); self.pausedViaNotch = true }   // a browser tab, another player
            self.pausing = nil
        }
    }

    /// YouTube in Brave, paused only while Kiki's reply is playing. The system media key goes to
    /// whichever app owns Now Playing, so this never scripts Brave. It is skipped when Spotify or
    /// Apple Music is the one actually playing, because those are paused by name and the key would
    /// start them again.
    func pauseBrowser() {
        guard !pausedBrowser, !pausedViaNotch, !notchIsPlaying() else { return }
        guard BrowserOutput.braveIsPlaying(), !BrowserOutput.desktopPlayerIsPlaying() else { return }
        if !MediaKeys.hasPermission { MediaKeys.requestPermissionOnce() }
        guard MediaKeys.send(MediaKeys.play) else { return }
        pausedBrowser = true
        Log.app.info("Paused Brave audio for Kiki's reply")
    }

    /// Call when Kiki has finished a reply (or the user stopped her).
    func resumeAfterReply() {
        let browser = pausedBrowser
        pausedBrowser = false
        if browser { _ = MediaKeys.send(MediaKeys.play) }
        // Spotify / Apple Music / the notch are resumed by scheduleResume once she stops talking.
        // If that already ran (music came back before the reply), pause() during the reply left
        // them paused with nobody waiting to start them.
        guard resumeTask == nil, !pausedPlayers.isEmpty || pausedViaNotch || pausing != nil else { return }
        scheduleResume()
    }

    /// Call when the request is finished (or waiting on you): music comes back once Kiki has stopped talking too.
    func scheduleResume() {
        guard isActive, resumeTask == nil else { return }
        resumeTask = Task { [weak self] in
            guard let self else { return }
            await self.pausing?.value
            try? await Task.sleep(nanoseconds: 500_000_000)
            for _ in 0..<100 where self.isSpeaking() && !Task.isCancelled { try? await Task.sleep(nanoseconds: 250_000_000) }
            if Task.isCancelled { return }
            for p in self.pausedPlayers where await Self.state(p.bundle) == "paused" {   // not if you already restarted it yourself
                _ = await Self.script("tell application id \"\(p.bundle)\" to play", bundle: p.bundle)
            }
            if self.pausedViaNotch { self.notchCommand(.play) }
            self.pausedPlayers = []; self.pausedViaNotch = false; self.resumeTask = nil
        }
    }

    /// The request itself controls the music (pause, play, skip, play a song): leave it exactly as that command made it.
    func cancelResume() {
        resumeTask?.cancel(); resumeTask = nil
        pausedPlayers = []; pausedViaNotch = false; pausedBrowser = false
        pausing?.cancel(); pausing = nil
    }
}

/// Which apps are currently sending audio out, without talking to them.
private enum BrowserOutput {
    static func braveIsPlaying() -> Bool { outputting.contains { $0 == "com.brave.Browser" || $0.hasPrefix("com.brave.Browser.") } }
    static func desktopPlayerIsPlaying() -> Bool { outputting.contains { $0 == "com.spotify.client" || $0 == "com.apple.Music" } }

    private static var outputting: [String] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        let status = ids.withUnsafeMutableBufferPointer { buf in
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, buf.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids.compactMap { id in
            guard isRunningOutput(id) else { return nil }
            if let bundle = bundleID(id) { return bundle }
            guard let pid = pid(id) else { return nil }
            return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        }
    }

    private static func pid(_ id: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, value > 0 else { return nil }
        return value
    }

    private static func isRunningOutput(_ id: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    private static func bundleID(_ id: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var string: CFString?
        let err = withUnsafeMutablePointer(to: &string) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, UnsafeMutableRawPointer(ptr))
        }
        guard err == noErr, let string else { return nil }
        return string as String
    }
}

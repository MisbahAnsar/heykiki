import AppKit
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
    /// A video in a browser (or VLC, and so on) paused with the system play/pause key, not by scripting the app.
    private(set) var pausedWithKey = false
    /// After you tell Kiki what to do with the music, the key is left alone for a moment: the app may still look busy,
    /// and pressing it would start again what was just paused.
    private var keyHandsOffUntil = Date.distantPast
    private var pausing: Task<Void, Never>?
    private var resumeTask: Task<Void, Never>?
    private var leavesNextLine = false
    /// Set while she waits for the answer to a question: nothing starts the music again until then.
    private var answerHold: Task<Void, Never>?

    /// Her next spoken line leaves the music as it is (she is confirming the song she just started).
    func leaveMusicForNextLine() { leavesNextLine = true }
    /// Asked once as a line starts: whether to talk over the music instead of pausing it.
    func takeLeaveMusic() -> Bool {
        defer { leavesNextLine = false }
        return leavesNextLine
    }

    /// Something is paused by us (or is being paused right now).
    var isActive: Bool { !pausedPlayers.isEmpty || pausedViaNotch || pausedWithKey || pausing != nil }

    /// She is asking you something: the music stays paused until you answer or she stops waiting. Lets go by itself
    /// after a while, so a follow-up that never happens can't leave the music stopped.
    func holdForAnswer() {
        resumeTask?.cancel(); resumeTask = nil
        answerHold?.cancel()
        answerHold = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if !Task.isCancelled { self?.releaseAnswerHold() }
        }
    }

    /// No answer is coming after all: bring the music back.
    func releaseAnswerHold() {
        guard answerHold != nil else { return }
        dropAnswerHold()
        scheduleResume()
    }

    /// The answer is being heard: from here the listening session decides when the music returns.
    func dropAnswerHold() {
        answerHold?.cancel(); answerHold = nil
    }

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
        leavesNextLine = false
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
            if did.isEmpty {
                if self.notchIsPlaying() { self.notchCommand(.pause); self.pausedViaNotch = true }   // Spotify in a browser tab
                else { self.pauseOtherApps() }                                                       // YouTube, VLC, ...
            }
            self.pausing = nil
        }
    }

    /// A browser video or another media app. The system media key goes to whichever app owns Now Playing, so
    /// nothing is scripted. It is skipped when Spotify or Apple Music is the one actually playing, because those are
    /// paused by name and the key would start them again.
    func pauseOtherApps() {
        guard !pausedWithKey, !pausedViaNotch, !notchIsPlaying(), Date() >= keyHandsOffUntil else { return }
        guard OtherAudio.canPauseWithKey(playing: SpeakerAudio.playing) else { return }
        if !MediaKeys.hasPermission { MediaKeys.requestPermissionOnce() }
        guard MediaKeys.send(MediaKeys.play) else { return }
        pausedWithKey = true
        Log.app.info("Paused other audio with the play/pause key")
        // If macOS gave the key to an idle Spotify or Music instead, it just started playing: stop it again.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            for p in Self.players where !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundle).isEmpty {
                guard self?.pausedWithKey == true else { return }
                if await Self.state(p.bundle) == "playing" {
                    _ = await Self.script("tell application id \"\(p.bundle)\" to pause", bundle: p.bundle)
                    self?.pausedWithKey = false
                }
            }
        }
    }

    /// Call when Kiki has finished a reply (or the user stopped her).
    func resumeAfterReply() {
        // If the music already came back before the reply, pause() during the reply left it paused with nobody
        // waiting to start it again.
        scheduleResume()
    }

    /// Call when the request is finished (or waiting on you): music comes back once Kiki has stopped talking too.
    func scheduleResume() {
        guard isActive, resumeTask == nil, answerHold == nil else { return }
        resumeTask = Task { [weak self] in
            guard let self else { return }
            await self.pausing?.value
            try? await Task.sleep(nanoseconds: 500_000_000)
            for _ in 0..<100 where self.isSpeaking() && !Task.isCancelled { try? await Task.sleep(nanoseconds: 250_000_000) }
            if Task.isCancelled { return }
            for p in self.pausedPlayers where await Self.state(p.bundle) == "paused" {   // not if you already restarted it yourself
                if Task.isCancelled { return }   // you started talking again: stay paused, and remember that we paused it
                _ = await Self.script("tell application id \"\(p.bundle)\" to play", bundle: p.bundle)
            }
            if Task.isCancelled { return }
            if self.pausedViaNotch { self.notchCommand(.play) }
            if self.pausedWithKey { _ = MediaKeys.send(MediaKeys.play) }
            self.pausedPlayers = []; self.pausedViaNotch = false; self.pausedWithKey = false; self.resumeTask = nil
        }
    }

    /// The request itself controls the music (pause, play, skip, play a song): leave it exactly as that command made it.
    func cancelResume() {
        dropAnswerHold()
        resumeTask?.cancel(); resumeTask = nil
        pausedPlayers = []; pausedViaNotch = false; pausedWithKey = false
        keyHandsOffUntil = Date().addingTimeInterval(8)
        pausing?.cancel(); pausing = nil
    }
}

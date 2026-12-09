import AVFoundation
import AppKit
import NudgeCore

/// Plays the bundled first-launch hello (and voice-card previews). Never hits the network.
@MainActor
final class IntroAudio: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    var isPlaying: Bool { player?.isPlaying == true }
    var onFinished: (() -> Void)?

    func playResource(_ name: String, muted: Bool = false) {
        stop()
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav")
                ?? Bundle.main.url(forResource: name, withExtension: "m4a") else {
            Log.app.notice("Bundled audio missing: \(name, privacy: .public)")
            onFinished?()
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.volume = muted ? 0 : 1
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            Log.app.error("Intro audio failed: \(error.localizedDescription, privacy: .public)")
            onFinished?()
        }
    }

    func setMuted(_ muted: Bool) { player?.volume = muted ? 0 : 1 }
    func stop() { player?.stop(); player = nil }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onFinished?() } }
    }
}

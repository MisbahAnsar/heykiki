import AVFoundation
import AppKit
import NudgeCore

/// Kiki's spoken voice. Pro: natural voice from HeyKiki's voice server (which holds the Cartesia key).
/// If the server can't be reached, or Pro isn't unlocked, it falls back to the Mac's own voice so
/// Kiki is never silent when speech is on. Never speaks while a previous line is still playing:
/// a new line replaces it.
@MainActor
final class KikiVoice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Engine: String { case cloud, system, none }

    @Published private(set) var isSpeaking = false
    private(set) var lastEngine: Engine = .none
    private(set) var lastStatus = "idle"
    private(set) var lastBytes = 0
    private(set) var lastDuration: Double = 0
    private(set) var spokenCount = 0

    private let endpoint: URL
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var job: Task<Void, Never>?
    private var cache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    var onFinished: (() -> Void)?

    init(endpoint: URL) { self.endpoint = endpoint }

    /// `cloud: false` forces the Mac voice (free users).
    func speak(_ raw: String, cloud: Bool) {
        let text = VoiceRequest.speakable(raw)
        guard !text.isEmpty else { return }
        stop()
        isSpeaking = true
        spokenCount += 1
        if !cloud { lastStatus = "system voice (not Pro)"; speakSystem(text); return }
        job = Task { [weak self] in
            guard let self else { return }
            do {
                let wav = try await self.fetch(text)
                guard !Task.isCancelled else { return }
                try self.play(wav)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                Log.app.error("Kiki voice fell back to the Mac voice: \(String(describing: error), privacy: .public)")
                self.lastStatus = "fallback: \(error)"
                self.speakSystem(text)
            }
        }
    }

    func stop() {
        job?.cancel(); job = nil
        player?.stop(); player = nil
        synth.stopSpeaking(at: .immediate)
        if isSpeaking { isSpeaking = false }
    }

    private func fetch(_ text: String) async throws -> Data {
        if let hit = cache[text] { lastStatus = "cloud (cached)"; return hit }
        guard VoiceRequest.isAllowedEndpoint(endpoint) else { throw VoiceError.badEndpoint }
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = VoiceRequest.body(text: text)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, data.count > 1_000 else { throw VoiceError.server(code) }
        cache[text] = data; cacheOrder.append(text)
        if cacheOrder.count > 12 { cache[cacheOrder.removeFirst()] = nil }
        lastStatus = "cloud"
        return data
    }

    private func play(_ wav: Data) throws {
        let p = try AVAudioPlayer(data: wav)
        p.delegate = self
        p.volume = 1
        guard p.play() else { throw VoiceError.playback }
        player = p
        lastEngine = .cloud; lastBytes = wav.count; lastDuration = p.duration
        Log.app.info("Kiki speaking (cloud voice, \(String(format: "%.1f", p.duration), privacy: .public)s)")
    }

    private func speakSystem(_ text: String) {
        lastEngine = .system
        let u = AVSpeechUtterance(string: text)
        synth.speak(u)
        // AVSpeechSynthesizer has no cheap "done" callback here; clear the flag after a reasonable time.
        let secs = max(1.5, Double(text.count) / 14)
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            guard let self, self.lastEngine == .system, !self.synth.isSpeaking else { return }
            self.isSpeaking = false; self.onFinished?()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isSpeaking = false
            self.player = nil
            self.onFinished?()
        }
    }

    enum VoiceError: Error, CustomStringConvertible {
        case badEndpoint, server(Int), playback
        var description: String {
            switch self {
            case .badEndpoint: return "voice endpoint must be https"
            case .server(let c): return "voice server returned \(c)"
            case .playback: return "audio could not play"
            }
        }
    }
}

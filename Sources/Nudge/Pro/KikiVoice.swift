import AVFoundation
import AppKit
import NudgeCore

/// Kiki's voice. Always Kiki: natural speech from HeyKiki's voice server (which holds the Cartesia key).
/// There is deliberately no Mac-voice fallback, so you never hear a different voice: if the server can't be
/// reached after a couple of tries Kiki stays quiet and says so (`onFailure`). A new line replaces one still playing.
@MainActor
final class KikiVoice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Engine: String { case cloud, none }

    @Published private(set) var isSpeaking = false
    private(set) var lastEngine: Engine = .none
    private(set) var lastStatus = "idle"
    private(set) var lastBytes = 0
    private(set) var lastDuration: Double = 0
    private(set) var spokenCount = 0

    private let endpoint: URL
    private var player: AVAudioPlayer?
    private var job: Task<Void, Never>?
    /// speak() stops the previous line before the new one. That stop is not the user cutting her off.
    private var replacing = false
    private var cache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    var onFinished: (() -> Void)?
    /// Extra request headers (licence key + activation id when Pro is licensed).
    var extraHeaders: () -> [String: String] = { [:] }
    /// Called with the number of characters sent to the server (not for cache hits), so allowances can count them.
    var onCloudCharacters: ((Int) -> Void)?
    /// Called when Kiki could not speak (server unreachable, bad reply).
    var onFailure: ((String) -> Void)?
    /// Called on the main actor before a line is fetched, so the microphone can close first.
    var onSpeakStarted: () -> Void = {}

    init(endpoint: URL) { self.endpoint = endpoint }

    func speak(_ raw: String) {
        let text = VoiceRequest.speakable(raw)
        guard !text.isEmpty else { return }
        onSpeakStarted()
        replacing = true
        stop()
        replacing = false
        isSpeaking = true
        spokenCount += 1
        job = Task { [weak self] in
            guard let self else { return }
            var lastError: Error?
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000) }
                if Task.isCancelled { return }
                do {
                    let wav = try await self.fetch(text)
                    guard !Task.isCancelled else { return }
                    try self.play(wav)
                    return
                } catch is CancellationError {
                    return
                } catch {
                    lastError = error
                    // A definite "no" (bad request, licence refused) won't change by retrying.
                    if case VoiceError.server(let c) = error, [400, 402, 413].contains(c) { break }
                }
            }
            guard !Task.isCancelled else { return }
            let why = lastError.map { String(describing: $0) } ?? "unknown"
            Log.app.error("Kiki's voice is unavailable: \(why, privacy: .public)")
            self.lastStatus = "unavailable: \(why)"
            self.lastEngine = .none
            self.isSpeaking = false
            self.onFailure?(why)
        }
    }

    /// How loud her voice is right now, 0…1; nil before the audio starts playing (it is still being fetched).
    func outputLevel() -> Double? {
        guard let p = player, p.isPlaying else { return nil }
        p.updateMeters()
        let channels = max(1, p.numberOfChannels)
        let db = (0..<channels).map { p.averagePower(forChannel: $0) }.max() ?? -160
        return VoiceLevels.fromDecibels(db)
    }

    func stop() {
        let cutOff = isSpeaking && !replacing
        job?.cancel(); job = nil
        player?.stop(); player = nil
        if isSpeaking { isSpeaking = false }
        // The user stopped her (or a new listen cancelled the line). Bring the music back.
        // Replacing one line with the next must not resume in between.
        if cutOff { onFinished?() }
    }

    private func fetch(_ text: String) async throws -> Data {
        if let hit = cache[text] { lastStatus = "cloud (cached)"; return hit }
        guard VoiceRequest.isAllowedEndpoint(endpoint) else { throw VoiceError.badEndpoint }
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = VoiceRequest.body(text: text)
        for (k, v) in extraHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, data.count > 1_000 else { throw VoiceError.server(code) }
        cache[text] = data; cacheOrder.append(text)
        onCloudCharacters?(text.count)
        if cacheOrder.count > 12 { cache[cacheOrder.removeFirst()] = nil }
        lastStatus = "cloud"
        return data
    }

    private func play(_ wav: Data) throws {
        let p = try AVAudioPlayer(data: wav)
        p.delegate = self
        p.volume = 1
        p.isMeteringEnabled = true   // read only by the closed notch's speaking bars while they're visible
        guard p.play() else { throw VoiceError.playback }
        player = p
        lastEngine = .cloud; lastBytes = wav.count; lastDuration = p.duration
        Log.app.info("Kiki speaking (\(String(format: "%.1f", p.duration), privacy: .public)s)")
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

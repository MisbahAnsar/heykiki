import AVFoundation
import AppKit
import NudgeCore

/// Kiki's voice. Always Kiki: natural speech from HeyKiki's voice server (which holds the Cartesia key).
/// There is deliberately no Mac-voice fallback, so you never hear a different voice: if the server can't be
/// reached after a couple of tries Kiki stays quiet and says so (`onFailure`). A new line replaces one still playing.
///
/// Audio is raw 24 kHz 16-bit mono PCM, played with AVAudioEngine as chunks arrive so she starts
/// speaking at time-to-first-byte instead of waiting for the whole file.
@MainActor
final class KikiVoice: NSObject, ObservableObject {
    enum Engine: String { case cloud, none }

    @Published private(set) var isSpeaking = false
    private(set) var lastEngine: Engine = .none
    private(set) var lastStatus = "idle"
    private(set) var lastBytes = 0
    private(set) var lastDuration: Double = 0
    private(set) var spokenCount = 0
    /// Timing of the last fetch, milliseconds from request start. No text.
    private(set) var lastSentMs = 0
    private(set) var lastFirstByteMs = 0
    private(set) var lastPlayMs = 0
    private(set) var lastByteMs = 0
    private(set) var lastFinishedMs = 0
    private var timingOrigin = Date()

    private let endpoint: URL
    private var player: PCMStreamPlayer?
    private var job: Task<Void, Never>?
    private var gate = VoiceSpeakGate()
    private var cache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    /// Remaining sentences of the current reply. A new `speak` clears this; `enqueue` appends.
    private var lineQueue: [String] = []
    var onFinished: (() -> Void)?
    /// Extra request headers (licence key + activation id when Pro is licensed).
    var extraHeaders: () -> [String: String] = { [:] }
    /// Called with the number of characters sent to the server (not for cache hits), so allowances can count them.
    var onCloudCharacters: ((Int) -> Void)?
    /// Called when Kiki could not speak (server unreachable, bad reply).
    var onFailure: ((String) -> Void)?
    /// Called with a plain sentence when the plan's voice limit is used up: the text stays on screen.
    var onLimit: ((String) -> Void)?
    /// Called on the main actor before a line is fetched, so the microphone can close first.
    var onSpeakStarted: () -> Void = {}

    private var lastWarmedAt: TimeInterval = 0

    init(endpoint: URL) { self.endpoint = endpoint }

    /// Prewarms /api/speak (at most every 20 s) so TTS doesn't hit a cold TLS or serverless start.
    func warm() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastWarmedAt >= 20, VoiceRequest.isAllowedEndpoint(endpoint) else { return }
        lastWarmedAt = now
        let url = endpoint
        Task.detached(priority: .utility) {
            var req = URLRequest(url: url, timeoutInterval: 5)
            req.httpMethod = "GET"
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    func speak(_ raw: String) {
        lineQueue.removeAll()
        beginLine(raw, replacing: true)
    }

    /// Play this sentence after the one that is already going. Prefetches audio so the join has no gap.
    func enqueue(_ raw: String) {
        let text = VoiceRequest.speakable(raw)
        guard !text.isEmpty else { return }
        if isSpeaking || job != nil {
            lineQueue.append(text)
            Task { await self.prefetch(text) }
        } else {
            beginLine(text, replacing: false)
        }
    }

    private func beginLine(_ raw: String, replacing: Bool) {
        let text = VoiceRequest.speakable(raw)
        guard !text.isEmpty else { return }
        onSpeakStarted()
        if replacing {
            gate.beginReplace()
            halt(resumeMusic: false)
        }
        gate.beginSpeaking()
        isSpeaking = true
        spokenCount += 1
        job = Task { [weak self] in
            guard let self else { return }
            var lastError: Error?
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000) }
                if Task.isCancelled { return }
                do {
                    try await self.stream(text)
                    return
                } catch is CancellationError {
                    return
                } catch {
                    lastError = error
                    // A definite "no" (bad request, licence refused) won't change by retrying.
                    if case VoiceError.server(let c) = error, [400, 402, 413].contains(c) { break }
                    if case VoiceError.refused(let message) = error, ServerRefusal.isLimit(message) {
                        self.gate.finished()
                        self.isSpeaking = false
                        self.lineQueue.removeAll()
                        self.lastStatus = "limit reached"
                        self.onLimit?(message)
                        return
                    }
                    // Already started playing this attempt: let remaining buffers finish, don't overlap a retry.
                    if self.player != nil {
                        self.player?.markEnded()
                        return
                    }
                }
            }
            guard !Task.isCancelled else { return }
            let why = lastError.map { String(describing: $0) } ?? "unknown"
            Log.app.error("Kiki's voice is unavailable: \(why, privacy: .public)")
            self.lastStatus = "unavailable: \(why)"
            self.lastEngine = .none
            self.gate.finished()
            self.isSpeaking = false
            self.onFailure?(why)
        }
    }

    private func halt(resumeMusic: Bool) {
        let cutOff = gate.stop()
        job?.cancel(); job = nil
        player?.stop(); player = nil
        if isSpeaking { isSpeaking = false }
        if resumeMusic && cutOff { onFinished?() }
    }

    /// How loud her voice is right now, 0…1; nil before the audio starts playing (it is still being fetched).
    func outputLevel() -> Double? {
        player?.outputLevel()
    }

    func stop() {
        lineQueue.removeAll()
        // The user stopped her (or a new listen cancelled the line). Bring the music back.
        // Replacing one line with the next must not resume in between.
        halt(resumeMusic: true)
    }

    private func stream(_ text: String) async throws {
        if let hit = cache[text] {
            lastStatus = "cloud (cached)"
            try playCached(hit)
            return
        }
        guard VoiceRequest.isAllowedEndpoint(endpoint) else { throw VoiceError.badEndpoint }
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Ask for raw streaming PCM; without this header the server sends WAV (for builds 4 and 5).
        req.setValue("pcm", forHTTPHeaderField: "x-heykiki-audio")
        req.httpBody = VoiceRequest.body(text: text)
        for (k, v) in extraHeaders() { req.setValue(v, forHTTPHeaderField: k) }

        let t0 = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        timingOrigin = t0
        lastSentMs = ms()
        lastFirstByteMs = 0
        lastPlayMs = 0
        lastByteMs = 0
        lastFinishedMs = 0
        let sentMs = lastSentMs
        Log.app.notice("voice ms=\(sentMs, privacy: .public) event=sent")

        let loader = ByteChunks()
        let chunks = loader.start(req)
        var pcm = Data()
        var leftover = Data()
        var header = Data()
        var pending = Data()
        var sawFirst = false
        var strippedWav = false
        var counted = false
        var local: PCMStreamPlayer?

        do {
            for try await chunk in chunks {
                if Task.isCancelled { throw CancellationError() }
                if !sawFirst {
                    sawFirst = true
                    lastFirstByteMs = ms()
                    let firstMs = lastFirstByteMs
                    let n = chunk.count
                    Log.app.notice("voice ms=\(firstMs, privacy: .public) event=first-byte n=\(n, privacy: .public)")
                }
                var incoming = chunk
                if !strippedWav {
                    header.append(incoming)
                    guard VoicePCM.consumeWavHeader(buffer: &header, decided: &strippedWav) else { continue }
                    incoming = header
                    header = Data()
                }
                let frames = VoicePCM.frames(from: incoming, leftover: &leftover)
                guard !frames.isEmpty else { continue }
                pcm.append(frames)
                pending.append(frames)
                if local == nil, pcm.count >= VoicePCM.minBytesToStart {
                    let p = PCMStreamPlayer()
                    p.onFinished = { [weak self] in self?.playbackFinished() }
                    try p.start()
                    p.schedule(pending)
                    pending.removeAll(keepingCapacity: true)
                    local = p
                    player = p
                    lastEngine = .cloud
                    lastStatus = "cloud"
                    lastPlayMs = ms()
                    let playMs = lastPlayMs
                    Log.app.notice("voice ms=\(playMs, privacy: .public) event=play")
                    if !counted { counted = true; onCloudCharacters?(text.count) }
                } else if local != nil, pending.count >= VoicePCM.minBytesToStart {
                    local?.schedule(pending)
                    pending.removeAll(keepingCapacity: true)
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        }

        if !pending.isEmpty { local?.schedule(pending) }
        lastByteMs = ms()
        let lastMs = lastByteMs
        let lastN = pcm.count
        Log.app.notice("voice ms=\(lastMs, privacy: .public) event=last-byte n=\(lastN, privacy: .public)")
        guard pcm.count >= VoicePCM.minCompleteBytes else { throw VoiceError.server(loader.status == 0 ? 0 : loader.status) }
        remember(text, pcm)
        if !counted { counted = true; onCloudCharacters?(text.count) }
        lastBytes = pcm.count
        lastDuration = VoicePCM.duration(pcm)
        lastStatus = "cloud first=\(lastFirstByteMs) play=\(lastPlayMs) last=\(lastByteMs)"
        lastEngine = .cloud
        if let local {
            local.markEnded()
        } else {
            try playCached(pcm)
        }
        let secs = lastDuration
        Log.app.notice("Kiki speaking (\(String(format: "%.1f", secs), privacy: .public)s)")
    }

    private func playCached(_ pcm: Data) throws {
        timingOrigin = Date()
        lastSentMs = 0
        lastFirstByteMs = 0
        lastPlayMs = 0
        lastByteMs = 0
        lastFinishedMs = 0
        let p = PCMStreamPlayer()
        p.onFinished = { [weak self] in self?.playbackFinished() }
        try p.start()
        p.schedule(pcm)
        p.markEnded()
        player = p
        lastEngine = .cloud
        lastBytes = pcm.count
        lastDuration = VoicePCM.duration(pcm)
        let n = pcm.count
        let secs = lastDuration
        Log.app.notice("voice ms=0 event=play cached n=\(n, privacy: .public)")
        Log.app.notice("Kiki speaking (\(String(format: "%.1f", secs), privacy: .public)s)")
    }

    private func playbackFinished() {
        lastFinishedMs = Int(Date().timeIntervalSince(timingOrigin) * 1000)
        let doneMs = lastFinishedMs
        Log.app.notice("voice ms=\(doneMs, privacy: .public) event=finished")
        player = nil
        job = nil
        if !lineQueue.isEmpty {
            let next = lineQueue.removeFirst()
            beginLine(next, replacing: false)
            return
        }
        gate.finished()
        isSpeaking = false
        onFinished?()
    }

    private func remember(_ text: String, _ pcm: Data) {
        if cache[text] == nil { cacheOrder.append(text) }
        cache[text] = pcm
        if cacheOrder.count > 12 { cache[cacheOrder.removeFirst()] = nil }
    }

    private func prefetch(_ text: String) async {
        guard cache[text] == nil else { return }
        guard VoiceRequest.isAllowedEndpoint(endpoint) else { return }
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("pcm", forHTTPHeaderField: "x-heykiki-audio")
        req.httpBody = VoiceRequest.body(text: text)
        for (k, v) in extraHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        var pcm = VoicePCM.stripLeadingWavHeader(data)
        if pcm.count % 2 == 1 { pcm.removeLast() }
        guard pcm.count >= VoicePCM.minCompleteBytes else { return }
        remember(text, pcm)
        // The server spent these characters; the later cache hit doesn't count them again.
        onCloudCharacters?(text.count)
    }

}

private enum VoiceError: Error, CustomStringConvertible {
    case badEndpoint, server(Int), playback, refused(String)
    var description: String {
        switch self {
        case .refused(let message): return message
        case .badEndpoint: return "voice endpoint must be https"
        case .server(let c): return "voice server returned \(c)"
        case .playback: return "audio could not play"
        }
    }
}

// MARK: - Streamed PCM playback

@MainActor
private final class PCMStreamPlayer {
    var onFinished: (() -> Void)?

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var scheduled = 0
    private var ended = false
    private var lastLevel: Double?
    private var stopped = false
    /// Retained until each buffer has actually played; `scheduleBuffer` does not keep them alive on its own.
    private var queued: [AVAudioPCMBuffer] = []

    init() {
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(VoicePCM.sampleRate), channels: 1, interleaved: false)!
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func start() throws {
        if !engine.isRunning { try engine.start() }
        if !node.isPlaying { node.play() }
    }

    func schedule(_ s16: Data, meters: Bool = true) {
        guard !stopped, !s16.isEmpty, let buf = Self.floatBuffer(s16, format: format) else { return }
        if meters { lastLevel = VoicePCM.level(s16) }
        queued.append(buf)
        scheduled += 1
        // `.dataConsumed` (the default) fires when the player takes the buffer, not when you hear it.
        // Stopping the engine then cuts the last word. Wait until it has actually played back.
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.bufferDone() }
        }
        if !node.isPlaying { node.play() }
    }

    func markEnded() {
        ended = true
        schedule(VoicePCM.tailSilence, meters: false)
        if scheduled == 0 { finish() }
    }

    func outputLevel() -> Double? {
        guard !stopped, node.isPlaying, lastLevel != nil else { return nil }
        return lastLevel
    }

    func stop() {
        stopped = true
        ended = true
        onFinished = nil
        scheduled = 0
        queued.removeAll()
        lastLevel = nil
        node.stop()
        if engine.isRunning { engine.stop() }
    }

    private func bufferDone() {
        guard !stopped else { return }
        if !queued.isEmpty { queued.removeFirst() }
        scheduled = max(0, scheduled - 1)
        if ended && scheduled == 0 { finish() }
    }

    private func finish() {
        guard !stopped else { return }
        stopped = true
        node.stop()
        if engine.isRunning { engine.stop() }
        let done = onFinished
        onFinished = nil
        done?()
    }

    private static func floatBuffer(_ s16le: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let n = s16le.count / VoicePCM.bytesPerSample
        guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        guard let dst = buf.floatChannelData?[0] else { return nil }
        s16le.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            var f = 0
            while i + 1 < bytes.count && f < n {
                let sample = Int16(bitPattern: UInt16(bytes[i]) | (UInt16(bytes[i + 1]) << 8))
                dst[f] = Float(sample) / 32768.0
                i += 2
                f += 1
            }
        }
        return buf
    }
}

// MARK: - Chunked HTTP body (URLSession.bytes is one UInt8 at a time; this yields Data packets)

private final class ByteChunks: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private(set) var status = 0
    /// The body of a 429, which says which limit was hit.
    private var refusal = Data()
    private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
    private var session: URLSession?
    private var task: URLSessionDataTask?

    func start(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { cont in
            self.continuation = cont
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 60
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            let task = session.dataTask(with: request)
            self.task = task
            cont.onTermination = { [weak self] _ in
                self?.task?.cancel()
                self?.session?.invalidateAndCancel()
            }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200 || status == 429 {
            completionHandler(.allow)
        } else {
            continuation?.finish(throwing: VoiceError.server(status))
            continuation = nil
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if status == 429 {
            if refusal.count < 2_048 { refusal.append(data) }
            return
        }
        continuation?.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if status == 429 {
            continuation?.finish(throwing: VoiceError.refused(ServerRefusal.message(status: 429, body: refusal)))
        } else if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                continuation?.finish(throwing: CancellationError())
            } else {
                continuation?.finish(throwing: error)
            }
        } else {
            continuation?.finish()
        }
        continuation = nil
        session.finishTasksAndInvalidate()
    }
}

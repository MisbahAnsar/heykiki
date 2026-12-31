import AVFoundation
import AppKit
import CryptoKit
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
    private let http = VoiceHTTP()
    private var player: PCMStreamPlayer?
    private var job: Task<Void, Never>?
    private var fetch: LineFetch?
    private var gate = VoiceSpeakGate()
    private var cache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 120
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
    private var readyTask: Task<Void, Never>?

    init(endpoint: URL) {
        self.endpoint = endpoint
        super.init()
        loadDiskCache()
    }

    /// Prewarms /api/speak on the same connection TTS uses, so the next line skips a new TLS handshake.
    func warm() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastWarmedAt >= 20, VoiceRequest.isAllowedEndpoint(endpoint) else { return }
        lastWarmedAt = now
        http.warm(endpoint)
    }

    /// Fetch the canned replies in the background so the next built-in answer can play at once.
    func keepReady(_ lines: [String]) {
        guard readyTask == nil else { return }
        readyTask = Task { [weak self] in
            guard let self else { return }
            for line in lines {
                if Task.isCancelled { break }
                let text = VoiceRequest.speakable(line)
                if self.cache[text] != nil { continue }
                while self.isSpeaking || self.fetch?.playWhenReady == true {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if Task.isCancelled { break }
                }
                if self.cache[text] != nil { continue }
                self.prepare(text)
                if let fetch = self.fetch, fetch.text == text { try? await fetch.wait() }
                // Stay under the voice server's per-minute cap while the cache fills.
                try? await Task.sleep(nanoseconds: 3_200_000_000)
            }
            self.readyTask = nil
        }
    }

    /// Start fetching `raw` without playing it. A later `speak` of the same line plays from this buffer.
    func prepare(_ raw: String) {
        let text = VoiceRequest.speakable(raw)
        guard !text.isEmpty, cache[text] == nil else { return }
        if isSpeaking {
            Task { await self.prefetch(text) }
            return
        }
        if fetch?.text == text { return }
        startFetch(text, play: false)
        Log.app.notice("voice event=prepare")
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
            // Keep a line that was already being fetched for this reply.
            halt(resumeMusic: false, keepFetch: fetch?.text == text, keepSpeaking: true)
        }
        gate.beginSpeaking()
        isSpeaking = true
        spokenCount += 1
        if cache[text] != nil {
            // The line is already here. A leftover fetch of the same words must not start a second playback.
            dropFetch()
        } else if fetch?.text != text {
            startFetch(text, play: true)
        } else {
            fetch?.playWhenReady = true
        }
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
                    self.fetch?.cancel()
                    self.fetch = nil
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

    private func halt(resumeMusic: Bool, keepFetch: Bool = false, keepSpeaking: Bool = false) {
        let cutOff = gate.stop()
        job?.cancel(); job = nil
        if !keepFetch {
            fetch?.cancel()
            fetch = nil
        }
        player?.stop(); player = nil
        // Replacing a line must not look like she finished, or the microphone opens in the gap.
        if isSpeaking && !keepSpeaking { isSpeaking = false }
        if resumeMusic && cutOff { onFinished?() }
    }

    /// Seconds since the current line started playing. Zero before the first audio buffer.
    var secondsSincePlay: TimeInterval {
        guard lastPlayMs > 0 else { return 0 }
        return Date().timeIntervalSince(timingOrigin) - Double(lastPlayMs) / 1000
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

    /// Stop an in-flight fetch so it cannot start playing after this line was already spoken from the cache.
    private func dropFetch() {
        fetch?.playWhenReady = false
        fetch?.cancel()
        fetch = nil
    }

    private func startFetch(_ text: String, play: Bool) {
        if fetch?.text != text {
            fetch?.cancel()
            fetch = LineFetch(text: text)
        }
        fetch?.playWhenReady = play || fetch?.playWhenReady == true
        guard fetch?.task == nil else { return }
        fetch?.task = Task { [weak self] in
            guard let self, let fetch = self.fetch, fetch.text == text else { return }
            do {
                try await self.pull(fetch)
                fetch.finish(nil)
            } catch is CancellationError {
                fetch.finish(CancellationError())
            } catch {
                fetch.finish(error)
            }
        }
    }

    private func stream(_ text: String) async throws {
        if let hit = cache[text] {
            lastStatus = "cloud (cached)"
            dropFetch()
            try playCached(hit)
            return
        }
        if fetch?.text != text { startFetch(text, play: true) }
        fetch?.playWhenReady = true
        try attachPlaybackIfReady()
        guard let fetch else { throw VoiceError.playback }
        try await fetch.wait()
        if let player = fetch.player {
            if !fetch.pending.isEmpty { player.schedule(fetch.pending); fetch.pending.removeAll() }
            player.markEnded()
        } else if fetch.pcm.count >= VoicePCM.minCompleteBytes {
            try playCached(fetch.pcm)
        } else {
            throw fetch.failure ?? VoiceError.server(0)
        }
        lastBytes = fetch.pcm.count
        lastDuration = VoicePCM.duration(fetch.pcm)
        lastStatus = "cloud first=\(lastFirstByteMs) play=\(lastPlayMs) last=\(lastByteMs)"
        lastEngine = .cloud
        let secs = lastDuration
        Log.app.notice("Kiki speaking (\(String(format: "%.1f", secs), privacy: .public)s)")
        self.fetch = nil
    }

    private func pull(_ fetch: LineFetch) async throws {
        let text = fetch.text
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

        let chunks = http.start(req)
        do {
            for try await chunk in chunks {
                if Task.isCancelled { throw CancellationError() }
                if !fetch.sawFirst {
                    fetch.sawFirst = true
                    lastFirstByteMs = ms()
                    let firstMs = lastFirstByteMs
                    let n = chunk.count
                    Log.app.notice("voice ms=\(firstMs, privacy: .public) event=first-byte n=\(n, privacy: .public)")
                }
                var incoming = chunk
                if !fetch.strippedWav {
                    fetch.header.append(incoming)
                    guard VoicePCM.consumeWavHeader(buffer: &fetch.header, decided: &fetch.strippedWav) else { continue }
                    incoming = fetch.header
                    fetch.header = Data()
                }
                let frames = VoicePCM.frames(from: incoming, leftover: &fetch.leftover)
                guard !frames.isEmpty else { continue }
                fetch.pcm.append(frames)
                fetch.pending.append(frames)
                try playFetched(fetch, ms: ms)
            }
        } catch is CancellationError {
            throw CancellationError()
        }

        lastByteMs = ms()
        let lastMs = lastByteMs
        let lastN = fetch.pcm.count
        Log.app.notice("voice ms=\(lastMs, privacy: .public) event=last-byte n=\(lastN, privacy: .public)")
        guard fetch.pcm.count >= VoicePCM.minCompleteBytes else { throw VoiceError.server(0) }
        remember(text, fetch.pcm)
        if !fetch.counted { fetch.counted = true; onCloudCharacters?(text.count) }
        try playFetched(fetch, ms: ms)
    }

    private func attachPlaybackIfReady() throws {
        guard let fetch, fetch.playWhenReady else { return }
        try playFetched(fetch, ms: { Int(Date().timeIntervalSince(self.timingOrigin) * 1000) })
    }

    private func playFetched(_ fetch: LineFetch, ms: () -> Int) throws {
        guard fetch.playWhenReady else { return }
        if fetch.player == nil, player == nil, fetch.pcm.count >= VoicePCM.minBytesToStart {
            let p = PCMStreamPlayer()
            p.onFinished = { [weak self] in self?.playbackFinished() }
            try p.start()
            p.schedule(fetch.pcm)
            fetch.pending.removeAll(keepingCapacity: true)
            fetch.player = p
            player = p
            lastEngine = .cloud
            lastStatus = "cloud"
            lastPlayMs = ms()
            let playMs = lastPlayMs
            Log.app.notice("voice ms=\(playMs, privacy: .public) event=play")
            if !fetch.counted { fetch.counted = true; onCloudCharacters?(fetch.text.count) }
        } else if let player = fetch.player, fetch.pending.count >= VoicePCM.minBytesToStart {
            player.schedule(fetch.pending)
            fetch.pending.removeAll(keepingCapacity: true)
        }
    }

    private func playCached(_ pcm: Data) throws {
        timingOrigin = Date()
        lastSentMs = 0
        lastFirstByteMs = 0
        lastPlayMs = 1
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
        rememberMemory(text, pcm)
        saveDiskCache(text, pcm)
    }

    private func prefetch(_ text: String) async {
        guard cache[text] == nil else { return }
        if !isSpeaking {
            prepare(text)
            if let fetch, fetch.text == text { try? await fetch.wait() }
            return
        }
        guard VoiceRequest.isAllowedEndpoint(endpoint) else { return }
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("pcm", forHTTPHeaderField: "x-heykiki-audio")
        req.httpBody = VoiceRequest.body(text: text)
        for (k, v) in extraHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        var pcm = Data()
        do {
            for try await chunk in http.start(req) { pcm.append(chunk) }
        } catch { return }
        pcm = VoicePCM.stripLeadingWavHeader(pcm)
        if pcm.count % 2 == 1 { pcm.removeLast() }
        guard pcm.count >= VoicePCM.minCompleteBytes else { return }
        remember(text, pcm)
        // The server spent these characters; the later cache hit doesn't count them again.
        onCloudCharacters?(text.count)
    }

    private var diskFolder: URL? {
        guard let base = NudgeConfig.defaultFileURL?.deletingLastPathComponent() else { return nil }
        let d = base.appendingPathComponent("voice-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func cacheKey(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func loadDiskCache() {
        guard let folder = diskFolder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        let pcmFiles = files.filter { $0.pathExtension == "pcm" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
        for url in pcmFiles.suffix(cacheLimit) {
            let key = url.deletingPathExtension().lastPathComponent
            let textURL = folder.appendingPathComponent(key + ".txt")
            guard let text = try? String(contentsOf: textURL, encoding: .utf8),
                  let pcm = try? Data(contentsOf: url),
                  pcm.count >= VoicePCM.minCompleteBytes else { continue }
            rememberMemory(text, pcm)
        }
    }

    private func rememberMemory(_ text: String, _ pcm: Data) {
        if cache[text] == nil { cacheOrder.append(text) }
        cache[text] = pcm
        if cacheOrder.count > cacheLimit, let old = cacheOrder.first {
            cacheOrder.removeFirst()
            cache[old] = nil
        }
    }

    private func saveDiskCache(_ text: String, _ pcm: Data) {
        guard text.count <= 160, let folder = diskFolder else { return }
        let key = cacheKey(text)
        try? pcm.write(to: folder.appendingPathComponent(key + ".pcm"), options: [.atomic])
        try? text.write(to: folder.appendingPathComponent(key + ".txt"), atomically: true, encoding: .utf8)
        trimDiskCache(folder)
    }

    private func trimDiskCache(_ folder: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let pcmFiles = files.filter { $0.pathExtension == "pcm" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
        guard pcmFiles.count > cacheLimit else { return }
        for url in pcmFiles.prefix(pcmFiles.count - cacheLimit) {
            let key = url.deletingPathExtension().lastPathComponent
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(key + ".txt"))
        }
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

/// One in-flight spoken line. `prepare` fills `pcm` without playing; `speak` sets `playWhenReady`.
@MainActor
private final class LineFetch {
    let text: String
    var pcm = Data()
    var leftover = Data()
    var header = Data()
    var pending = Data()
    var strippedWav = false
    var sawFirst = false
    var counted = false
    var playWhenReady = false
    var player: PCMStreamPlayer?
    var task: Task<Void, Never>?
    var failure: Error?
    private var finished = false
    private var waiters: [CheckedContinuation<Void, Error>] = []

    init(text: String) { self.text = text }

    func wait() async throws {
        if finished {
            if let failure { throw failure }
            return
        }
        try await withCheckedThrowingContinuation { waiters.append($0) }
    }

    func finish(_ error: Error?) {
        guard !finished else { return }
        finished = true
        failure = error
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            if let error { waiter.resume(throwing: error) }
            else { waiter.resume() }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        player = nil
        finish(CancellationError())
    }
}

// MARK: - Shared voice connection (keeps TLS warm; URLSession.bytes is one UInt8 at a time)

private final class VoiceHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [Int: Job] = [:]
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 4
        config.urlCache = nil
        config.waitsForConnectivity = false
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    func warm(_ url: URL) {
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "GET"
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        session.dataTask(with: req).resume()
    }

    func start(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { cont in
            let job = Job(continuation: cont)
            let task = session.dataTask(with: request)
            job.task = task
            lock.lock()
            jobs[task.taskIdentifier] = job
            lock.unlock()
            cont.onTermination = { [weak self] _ in
                task.cancel()
                self?.drop(task.taskIdentifier)
            }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let job = job(for: dataTask.taskIdentifier) else {
            completionHandler(.cancel)
            return
        }
        job.status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if job.status == 200 || job.status == 429 {
            completionHandler(.allow)
        } else {
            job.continuation?.finish(throwing: VoiceError.server(job.status))
            job.continuation = nil
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let job = job(for: dataTask.taskIdentifier) else { return }
        if job.status == 429 {
            if job.refusal.count < 2_048 { job.refusal.append(data) }
            return
        }
        job.continuation?.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = job(for: task.taskIdentifier) else { return }
        if job.status == 429 {
            job.continuation?.finish(throwing: VoiceError.refused(ServerRefusal.message(status: 429, body: job.refusal)))
        } else if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                job.continuation?.finish(throwing: CancellationError())
            } else {
                job.continuation?.finish(throwing: error)
            }
        } else {
            job.continuation?.finish()
        }
        job.continuation = nil
        drop(task.taskIdentifier)
    }

    private func job(for id: Int) -> Job? {
        lock.lock(); defer { lock.unlock() }
        return jobs[id]
    }

    private func drop(_ id: Int) {
        lock.lock(); jobs[id] = nil; lock.unlock()
    }

    private final class Job {
        var status = 0
        var refusal = Data()
        var continuation: AsyncThrowingStream<Data, Error>.Continuation?
        var task: URLSessionDataTask?
        init(continuation: AsyncThrowingStream<Data, Error>.Continuation) {
            self.continuation = continuation
        }
    }
}

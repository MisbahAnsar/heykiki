import Foundation
import Security
import NudgeCore
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Apple on-device model (default)

/// Apple's on-device foundation model via FoundationModels. Nothing leaves the Mac.
/// `@Generable` needs a compiler plugin that only ships with Xcode, so HeyKiki asks for JSON as text
/// and validates it itself (ActionProposal / ActionValidator) - the model never acts directly.
struct AppleOnDeviceProvider: LLMProvider {
    var kind: ProviderKind { .appleOnDevice }
    var displayName: String { "On-device model" }
    var destination: String { "this Mac" }

    static var statusText: String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return "Available"
            case .unavailable(let reason): return "Unavailable (\(reason))"
            }
        }
        #endif
        return "Unavailable (needs macOS 26 or later)"
    }

    func availability() async -> ProviderAvailability {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .available
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled:
                    return .unavailable("Apple Intelligence is off. Turn it on in System Settings › Apple Intelligence & Siri, then press Retry - or pick another provider in HeyKiki Settings › Assistant.")
                case .deviceNotEligible:
                    return .unavailable("This Mac can't run Apple's on-device model. Choose Ollama or an OpenAI-compatible provider in HeyKiki Settings › Assistant.")
                case .modelNotReady:
                    return .unavailable("Apple's on-device model is still downloading. Try again in a few minutes.")
                @unknown default:
                    return .unavailable("Apple's on-device model is unavailable (\(reason)).")
                }
            }
        }
        #endif
        return .unavailable("The on-device model needs macOS 26 or later.")
    }

    func complete(instructions: String, prompt: String) async throws -> String {
        try await complete(instructions: instructions, prompt: prompt, maxTokens: nil)
    }

    /// `maxTokens`: a cap on the reply, so a short answer can't run on.
    func complete(instructions: String, prompt: String, maxTokens: Int?) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else {
                throw ProviderError.unavailable((await availability()).reason ?? "unavailable")
            }
            let session = LanguageModelSession(instructions: instructions)
            do {
                let r = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2, maximumResponseTokens: maxTokens))
                return r.content
            } catch let e as LanguageModelSession.GenerationError {
                if case .exceededContextWindowSize = e { throw ProviderError.contextTooLong }
                throw ProviderError.badResponse(Redactor.redact(String(describing: e)))
            }
        }
        #endif
        throw ProviderError.unavailable("The on-device model needs macOS 26 or later.")
    }
}

// MARK: - OpenAI-compatible (off by default)

struct OpenAICompatibleProvider: LLMProvider {
    let baseURL: URL
    let model: String
    var kind: ProviderKind { .openAICompatible }
    var displayName: String { model.isEmpty ? "OpenAI-compatible" : model }
    var destination: String { baseURL.host ?? baseURL.absoluteString }

    func availability() async -> ProviderAvailability {
        guard OpenAIWire.isAllowedEndpoint(baseURL) else { return .unavailable("The base URL must use https://.") }
        guard !model.isEmpty else { return .unavailable("Set a model name in HeyKiki Settings › Assistant.") }
        guard Keychain.read() != nil else { return .unavailable("Add an API key in HeyKiki Settings › Assistant (stored in your Keychain).") }
        return .available
    }

    func complete(instructions: String, prompt: String) async throws -> String {
        guard OpenAIWire.isAllowedEndpoint(baseURL) else { throw ProviderError.notConfigured("The base URL must use https://.") }
        guard let key = Keychain.read() else { throw ProviderError.notConfigured("No API key in the Keychain.") }
        var req = URLRequest(url: OpenAIWire.chatURL(base: baseURL), timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = OpenAIWire.body(model: model, instructions: instructions, prompt: prompt)
        let (data, resp) = try await URLSession.shared.data(for: req)   // cancels with the task
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ProviderError.http(code, String(decoding: data.prefix(400), as: UTF8.self)) }
        return try OpenAIWire.content(from: data)
    }
}

// MARK: - HeyKiki cloud chat (OpenAI behind /api/chat; no key in the app)

/// Conversational replies go here. The Mac never sees the OpenAI key; the website holds it.
struct HeyKikiChatProvider: LLMProvider {
    let endpoint: URL
    var extraHeaders: @Sendable () -> [String: String] = { [:] }
    /// Called with the server's answer when it refuses (limit reached, no plan, too big).
    var onRefusal: (@Sendable (Int, Data) -> Void)?
    var kind: ProviderKind { .openAICompatible }
    var displayName: String { "Kiki" }
    var destination: String { endpoint.host ?? "HeyKiki" }

    private static let warmGate = WarmGate()

    /// Prewarms the TLS/HTTP2 connection and serverless function before the user finishes speaking or typing.
    static func warm(endpoint: URL) {
        guard OpenAIWire.isAllowedEndpoint(endpoint), warmGate.shouldWarm() else { return }
        Task.detached(priority: .utility) {
            var req = URLRequest(url: endpoint, timeoutInterval: 5)
            req.httpMethod = "GET"
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    func availability() async -> ProviderAvailability {
        OpenAIWire.isAllowedEndpoint(endpoint) ? .available : .unavailable("chat endpoint must be https or localhost")
    }

    func complete(instructions: String, prompt: String) async throws -> String {
        var out = ""
        for try await part in stream(prompt: prompt) { out += part }
        return out
    }

    func stream(prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { cont in
            let inner = streamTurn(prompt: prompt, tools: false)
            let task = Task {
                do {
                    for try await p in inner {
                        if case .text(let s) = p { cont.yield(s) }
                    }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    /// `search`: she may look the answer up on the web. Only for a caller that shows the pages it came from.
    func streamTurn(prompt: String, tools: Bool = true, search: Bool = false, context: [String: String] = [:], image: String? = nil) -> AsyncThrowingStream<ChatStreamPiece, Error> {
        let url = endpoint
        let headers = extraHeaders
        let refused = onRefusal
        return AsyncThrowingStream { cont in
            let task = Task.detached {
                do {
                    guard OpenAIWire.isAllowedEndpoint(url) else { throw ProviderError.notConfigured("chat endpoint must be https or localhost") }
                    var req = URLRequest(url: url, timeoutInterval: 30)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                    req.httpBody = ChatRequest.body(prompt: prompt, tools: tools, search: search, context: context, image: image)
                    for (k, v) in headers() { req.setValue(v, forHTTPHeaderField: k) }
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    let answer = resp as? HTTPURLResponse
                    let code = answer?.statusCode ?? 0
                    guard (200..<300).contains(code) else {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count >= 2_048 { break }
                        }
                        refused?(code, body)
                        throw ProviderError.http(code, "chat")
                    }
                    cont.yield(.thinking)
                    if let state = answer?.value(forHTTPHeaderField: LookUps.header).flatMap(LookUps.init(rawValue:)) { cont.yield(.lookUps(state)) }
                    let assembler = ToolCallAssembler()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let event = OpenAIWire.sseEvent(line)
                        switch event {
                        case .text(let s): cont.yield(.text(s))
                        case .lookingUp: cont.yield(.lookingUp)
                        case .sources(let pages): cont.yield(.sources(pages))
                        default: break
                        }
                        for call in assembler.ingest(event) { cont.yield(.tool(call)) }
                    }
                    for call in assembler.ingest(.done) { cont.yield(.tool(call)) }
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Ollama (local, optional)

struct OllamaProvider: LLMProvider {
    static let base = URL(string: "http://127.0.0.1:11434")!
    let model: String
    var kind: ProviderKind { .ollama }
    var displayName: String { "Ollama · \(model)" }
    var destination: String { "this Mac (Ollama)" }

    static func installedModels() async -> [String]? {
        var req = URLRequest(url: base.appendingPathComponent("api/tags"), timeoutInterval: 1.5)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = o["models"] as? [[String: Any]] else { return nil }
        return models.compactMap { $0["name"] as? String }
    }

    func availability() async -> ProviderAvailability {
        guard let models = await Self.installedModels() else { return .unavailable("Ollama isn't running on this Mac (http://127.0.0.1:11434).") }
        guard models.contains(where: { $0 == model || $0.hasPrefix(model + ":") }) else {
            return .unavailable("Ollama has no model named “\(model)”. Installed: \(models.prefix(4).joined(separator: ", ")).")
        }
        return .available
    }

    func complete(instructions: String, prompt: String) async throws -> String {
        var req = URLRequest(url: Self.base.appendingPathComponent("api/chat"), timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["model": model, "stream": false, "options": ["temperature": 0.2],
                                   "messages": [["role": "system", "content": instructions], ["role": "user", "content": prompt]]]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ProviderError.http(code, String(decoding: data.prefix(400), as: UTF8.self)) }
        return try OpenAIWire.content(from: data)
    }
}

// MARK: - Keychain (API key for the optional remote provider)

enum Keychain {
    private static let service = AppIdentity.bundleID + ".ai"
    /// Pre-rename service name; only read once by `migrateLegacy()`, never written or deleted.
    private static let legacyService = AppIdentity.legacyBundleID + ".ai"
    private static let account = "openai-compatible"

    /// One-time copy of an API key saved by the pre-rename app. Checks attributes first (no prompt),
    /// so macOS only asks for Keychain access if an old key really exists. The old item is left as is.
    static func migrateLegacy() {
        guard !hasKey else { return }
        let exists: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: legacyService,
                                     kSecAttrAccount as String: account, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(exists as CFDictionary, nil) == errSecSuccess else { return }
        var q = exists; q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return }
        if save(s) { Log.app.notice("Migrated the assistant API key from the old Keychain entry") }
    }

    static func read() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static var hasKey: Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        delete()
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(trimmed.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

/// Thread-safe 20-second cooldown gate for endpoint warm-up pings.
final class WarmGate: @unchecked Sendable {
    private let lock = NSLock()
    private var lastWarmed: TimeInterval = 0
    private let cooldown: TimeInterval

    init(cooldown: TimeInterval = 20) { self.cooldown = cooldown }

    func shouldWarm() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        defer { lock.unlock() }
        if now - lastWarmed < cooldown { return false }
        lastWarmed = now
        return true
    }
}

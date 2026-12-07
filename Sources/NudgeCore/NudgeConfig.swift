import Foundation

/// Runtime configuration. Values come from (highest priority first):
/// 1. Environment variables (see .env.example; `scripts/run.sh` forwards them). `HEYKIKI_*` names win;
///    the pre-rename `NUDGE_*` names still work as a fallback,
/// 2. ~/Library/Application Support/HeyKiki/config.json (see Config/config.example.json),
/// 3. Built-in defaults.
/// `HEYKIKI_ENV=production` (the default) sends Kiki's voice and licence checks to https://www.heykiki.lol.
/// `HEYKIKI_ENV=development` sends them to http://localhost:3000. `HEYKIKI_VOICE_URL` still overrides the exact URL.
/// The app that macOS opens at login does not see the shell environment, so it uses config.json or the production default.
/// No secrets are required for the current feature set.
public struct NudgeConfig: Sendable, Equatable {
    /// Placeholder for a future Spotify Web API integration (not used yet; AppleScript needs no credentials).
    public var spotifyClientID: String?
    public var assistant: AssistantConfiguration
    public var developerMode: Bool
    /// HeyKiki's voice server (holds the Cartesia key). Override for local development: HEYKIKI_VOICE_URL.
    public var voiceEndpoint: URL = VoiceRequest.defaultEndpoint
    /// Conversational replies (`/api/chat`). Production always uses heykiki.lol; developer mode may follow the voice host or `HEYKIKI_CHAT_URL`.
    public var chatEndpoint: URL = ChatRequest.defaultEndpoint

    public init(spotifyClientID: String? = nil,
                assistant: AssistantConfiguration = AssistantConfiguration(), developerMode: Bool = false) {
        self.spotifyClientID = spotifyClientID
        self.assistant = assistant; self.developerMode = developerMode
    }

    public static func load(environment: [String: String] = ProcessInfo.processInfo.environment,
                            fileURL: URL? = NudgeConfig.defaultFileURL,
                            userDeveloperMode: Bool = false) -> NudgeConfig {
        var c = NudgeConfig()
        var fileChatURL: String?
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            c.spotifyClientID = nonPlaceholder(o["spotifyClientID"] as? String)
            if let a = o["assistant"] as? [String: Any] {
                c.assistant.provider = nonPlaceholder(a["provider"] as? String) ?? c.assistant.provider
                c.assistant.model = nonPlaceholder(a["model"] as? String) ?? c.assistant.model
                if let e = nonPlaceholder(a["endpoint"] as? String) { c.assistant.endpoint = URL(string: e) }
            }
            if let v = nonPlaceholder(o["voiceURL"] as? String), let u = URL(string: v), VoiceRequest.isAllowedEndpoint(u) { c.voiceEndpoint = u }
            if let mode = nonPlaceholder(o["env"] as? String), let u = VoiceRequest.endpoint(forEnv: mode) { c.voiceEndpoint = u }
            if let d = o["developerMode"] as? Bool { c.developerMode = d }
            fileChatURL = o["chatURL"] as? String
        }
        func env(_ name: String) -> String? { environment["HEYKIKI_" + name] ?? environment["NUDGE_" + name] }
        if let s = nonPlaceholder(env("SPOTIFY_CLIENT_ID")) { c.spotifyClientID = s }
        if let p = nonPlaceholder(env("AI_PROVIDER")) { c.assistant.provider = p }
        if let m = nonPlaceholder(env("AI_MODEL")) { c.assistant.model = m }
        if let mode = nonPlaceholder(env("ENV")), let u = VoiceRequest.endpoint(forEnv: mode) { c.voiceEndpoint = u }
        if let v = nonPlaceholder(env("VOICE_URL")), let u = URL(string: v), VoiceRequest.isAllowedEndpoint(u) { c.voiceEndpoint = u }
        if let d = env("DEVELOPER_MODE") { c.developerMode = (d == "1" || d.lowercased() == "true") }
        if userDeveloperMode { c.developerMode = true }
        c.chatEndpoint = ChatRequest.defaultEndpoint
        if c.developerMode {
            c.chatEndpoint = ChatRequest.endpoint(besideVoice: c.voiceEndpoint)
            if let v = nonPlaceholder(fileChatURL), let u = URL(string: v), VoiceRequest.isAllowedEndpoint(u) { c.chatEndpoint = u }
            if let v = nonPlaceholder(env("CHAT_URL")), let u = URL(string: v), VoiceRequest.isAllowedEndpoint(u) { c.chatEndpoint = u }
        }
        return c
    }

    public static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(AppIdentity.supportFolderName, isDirectory: true)
            .appendingPathComponent("config.json")
    }

    /// Treats empty strings and "YOUR_..."/"<...>" style values as unset.
    static func nonPlaceholder(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        if t.hasPrefix("YOUR_") || t.hasPrefix("<") || t.lowercased() == "changeme" { return nil }
        return t
    }
}

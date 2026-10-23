import SwiftUI
import ServiceManagement
import NudgeCore

struct PreferencesView: View {
    @ObservedObject var prefs: NudgePreferences
    let assistantConfig: AssistantConfiguration

    var body: some View {
        TabView {
            GeneralTab(prefs: prefs).tabItem { Label("General", systemImage: "capsule") }
            MediaTab(prefs: prefs).tabItem { Label("Media", systemImage: "music.note") }
            AssistantTab(config: assistantConfig).tabItem { Label("Assistant", systemImage: "sparkles") }
        }
        .padding(20)
        .frame(width: 520, height: 400)
    }
}

private struct GeneralTab: View {
    @ObservedObject var prefs: NudgePreferences
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LocalState private var loginError: String? = nil

    var body: some View {
        Form {
            Picker("Style", selection: $prefs.style) {
                ForEach(NudgePreferences.StyleChoice.allCases) { Text($0.title).tag($0) }
            }
            Picker("Display", selection: $prefs.display) {
                ForEach(NudgePreferences.DisplayChoice.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Expand when hovering", isOn: $prefs.expandOnHover)
            if prefs.expandOnHover {
                Slider(value: $prefs.hoverDelay, in: 0.1...1.0) { Text("Hover delay") }
            }
            Toggle("Show track changes briefly", isOn: $prefs.showTrackBanner)
            Toggle("Haptic feedback on click", isOn: $prefs.hapticsEnabled)
            Slider(value: $prefs.floatingGap, in: 0...40) { Text("Floating gap below menu bar") }
            Slider(value: $prefs.horizontalOffset, in: -400...400) { Text("Floating horizontal offset") }
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Text("Toggle the Island anywhere with ⌃⌥N. When open: Space play/pause, ← → skip, Esc close.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct MediaTab: View {
    @ObservedObject var prefs: NudgePreferences

    var body: some View {
        Form {
            Section("Sources") {
                Toggle("Spotify", isOn: $prefs.spotifyEnabled)
                LabeledContent("Status") {
                    Text(SpotifySource.isInstalled ? (SpotifySource.isRunningNow ? "Running" : "Installed, not running") : "Spotify is not installed")
                        .foregroundStyle(.secondary)
                }
                Text("Nudge reads Spotify's now-playing info and sends play/pause/skip through Spotify's AppleScript support. macOS asks once for permission (Automation). No account or login is used.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AssistantTab: View {
    let config: AssistantConfiguration
    var body: some View {
        Form {
            Section("Assistant (coming soon)") {
                LabeledContent("Provider") { Text(config.isConfigured ? config.provider : "Not configured").foregroundStyle(.secondary) }
                LabeledContent("API key") { Text("Set \(config.apiKeyEnvVar) (not used yet)").foregroundStyle(.secondary) }
                Text("The Island already renders listening, thinking, speaking and agent-task states. A live AI provider will plug into the AssistantService protocol later.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

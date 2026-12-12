import SwiftUI
import AVFoundation
import Speech
import NudgeCore

/// Settings › Hands-free: the "Hey Kiki" toggle, what it means, and what it's doing right now.
/// Returns `Section` content for a grouped `Form`. Turning the toggle on is the moment macOS asks for the
/// microphone and speech recognition (never at launch); `HandsFreeCoordinator` does the asking.
struct HandsFreeSettingsSection: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var status: HandsFreeStatus = .shared

    var body: some View {
        KikiColumnSection(title: "Listening") {
            Toggle("Hands-free: say \u{201C}Hey Kiki\u{201D}", isOn: $prefs.handsFree)
                .accessibilityHint("When on, the microphone stays open and Kiki listens on this Mac for Hey Kiki")
            Text("Kiki listens on this Mac only. Sound is checked only while someone is speaking and is never recorded or sent anywhere. You can also say it in one breath: \u{201C}Hey Kiki, what time is it?\u{201D}")
                .kfont(10).foregroundStyle(Kiki.ink2)
            Text("macOS shows its orange microphone dot while hands-free is on. That's expected.")
                .kfont(10).foregroundStyle(Kiki.ink2)
            if prefs.handsFree { statusRow }
        }
    }

    private var statusRow: some View {
        let _ = status.permissionsVersion   // re-read access after the user comes back from System Settings
        let needsAccess = status.micStatus != .authorized || status.speechStatus != .authorized
        return LabeledContent {
            HStack(spacing: 8) {
                if needsAccess { accessButton }
            }
        } label: {
            HStack(spacing: 7) {
                Circle().fill(dotColor(needsAccess: needsAccess)).frame(width: 7, height: 7).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(needsAccess: needsAccess))
                    if let p = status.problem, !status.listening {
                        Text(p).kfont(10).foregroundStyle(Kiki.ink2)
                    } else if !status.onDeviceAvailable {
                        Text("On-device speech recognition isn't available for this Mac's language.").kfont(10).foregroundStyle(Kiki.ink2)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Hands-free status: \(headline(needsAccess: needsAccess))")
    }

    private func headline(needsAccess: Bool) -> String {
        if needsAccess { return HandsFreePolicy.Pause.needsPermission.explanation }
        if status.listening { return "Listening for \u{201C}Hey Kiki\u{201D}" }
        return status.pause?.explanation ?? "Starting…"
    }

    private func dotColor(needsAccess: Bool) -> Color {
        if needsAccess || status.problem != nil && !status.listening { return .orange }
        return status.listening ? .green : Color.secondary
    }

    @ViewBuilder private var accessButton: some View {
        let undecided = status.micStatus == .notDetermined || status.speechStatus == .notDetermined
        if undecided {
            Button("Allow") { status.requestPermissions() }
                .accessibilityHint("Asks macOS for microphone and speech recognition access")
        } else {
            Button("Open System Settings") {
                status.openPrivacySettings(status.micStatus != .authorized ? "Privacy_Microphone" : "Privacy_SpeechRecognition")
            }
            .accessibilityHint("Opens Privacy and Security, where you can allow HeyKiki")
        }
    }
}

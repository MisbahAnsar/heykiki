import SwiftUI
import AppKit
import ServiceManagement
import NudgeCore

// Settings pages that were split out of the old General tab, plus Hands-free and About.
// Every control is bound straight to NudgePreferences, which saves on change.

struct GeneralTab: View {
    @ObservedObject var prefs: NudgePreferences
    var showTour: () -> Void = {}
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LocalState private var loginError: String? = nil

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $prefs.theme) {
                    ForEach(NudgePreferences.ThemeChoice.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .help("Light, Dark and Glass apply to Settings and the welcome tour. The notch itself always stays black.")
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
                if let loginError { Text(loginError).font(.caption).foregroundStyle(Kiki.red) }
                Toggle("Haptic feedback on click", isOn: $prefs.hapticsEnabled)
            }
            Section("Keyboard") {
                ShortcutRow(keys: "\u{2303}\u{2325}N", text: "Show or hide the Island from anywhere")
                ShortcutRow(keys: prefs.voiceShortcutLabel, text: "Talk to Kiki (press again when you're done)")
                ShortcutRow(keys: "Space", text: "Play or pause, while the Island is open")
                ShortcutRow(keys: "\u{2190} \u{2192}", text: "Previous or next track, while the Island is open")
                ShortcutRow(keys: "Esc", text: "Close the Island or cancel Kiki")
            }
            Section {
                LabeledContent("Welcome tour") {
                    Button("Show welcome tour\u{2026}", action: showTour)
                        .accessibilityHint("Opens the first-launch tour, with permissions and the voice shortcut")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// A keyboard shortcut and what it does (read as one line by VoiceOver).
struct ShortcutRow: View {
    let keys: String, text: String
    var body: some View {
        HStack(spacing: 12) {
            Text(keys).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Kiki.ink)
                .padding(.horizontal, 8).frame(minWidth: 64, minHeight: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Kiki.selection))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Kiki.line))
            Text(text).foregroundStyle(Kiki.ink)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text): \(KeySpeech.spoken(keys))")
    }
}

/// "⌃⌥N" read aloud as "Control Option N".
enum KeySpeech {
    static func spoken(_ keys: String) -> String {
        var words: [String] = []
        var rest = ""
        for ch in keys {
            switch ch {
            case "\u{2303}": words.append("Control")
            case "\u{2325}": words.append("Option")
            case "\u{2318}": words.append("Command")
            case "\u{21E7}": words.append("Shift")
            case "\u{2190}": words.append("Left arrow")
            case "\u{2192}": words.append("Right arrow")
            case " ":
                if !rest.isEmpty { words.append(rest); rest = "" }
            default: rest.append(ch)
            }
        }
        if !rest.isEmpty { words.append(rest) }
        return words.joined(separator: " ")
    }
}

struct NotchTab: View {
    @ObservedObject var prefs: NudgePreferences

    /// Width of the display the Island uses (same choice as IslandController: built-in = the notched one, else primary).
    static func screenWidth(for display: NudgePreferences.DisplayChoice) -> CGFloat {
        let screen = display == .builtIn ? (NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first)
                                         : NSScreen.screens.first
        return screen?.frame.width ?? 1512
    }

    var body: some View {
        Form {
            Section("Placement") {
                Picker("Style", selection: $prefs.style) {
                    ForEach(NudgePreferences.StyleChoice.allCases) { Text($0.title).tag($0) }
                }
                if prefs.style == .side {
                    Picker("Side", selection: $prefs.sideEdge) {
                        ForEach(NudgePreferences.SideChoice.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Display", selection: $prefs.display) {
                    ForEach(NudgePreferences.DisplayChoice.allCases) { Text($0.title).tag($0) }
                }
                if prefs.style == .dock || prefs.style == .side {
                    PlacementSlider(title: prefs.style == .dock ? "Gap above the Dock" : "Gap from the screen edge",
                                    value: $prefs.edgeGap, range: PlacementRange.gapRange, step: 1,
                                    valueText: PlacementRange.gapLabel, marks: ["0 pt", "", "40 pt"])
                } else {
                    PlacementSlider(title: "Floating gap below menu bar", value: $prefs.floatingGap, range: PlacementRange.gapRange,
                                    step: 1, valueText: PlacementRange.gapLabel, marks: ["0 pt", "", "40 pt"])
                }
                if prefs.style == .side {
                    PlacementSlider(title: "Side vertical offset", value: $prefs.sideVerticalOffset, range: -150...150, step: 1,
                                    valueText: { v in v == 0 ? "Centred" : "\(Int(abs(v))) pt \(v > 0 ? "up" : "down")" },
                                    marks: ["Down", "Centre", "Up"], snapToZero: 6)
                } else {
                    let limit = PlacementRange.horizontalLimit(screenWidth: Double(Self.screenWidth(for: prefs.display)))
                    PlacementSlider(title: "Floating horizontal offset",
                                    value: Binding(get: { min(limit, max(-limit, prefs.horizontalOffset)) },
                                                   set: { prefs.horizontalOffset = PlacementRange.snapped($0, limit: limit) }),
                                    range: -limit...limit, step: 1, valueText: PlacementRange.offsetLabel,
                                    marks: ["Left edge", "Centre", "Right edge"])
                        .help("Drag to the middle to snap back to centre. The ends reach the screen edge on the chosen display.")
                }
                HStack {
                    Spacer()
                    Button("Reset placement") { prefs.resetPlacement() }
                        .accessibilityHint("Centres the Island and puts the gaps back to their defaults. Style and display stay as they are.")
                }
            }
            Section("Closed notch") {
                Toggle("Show Kiki in the closed notch", isOn: $prefs.showKikiInClosedNotch)
                Toggle("Show track changes briefly", isOn: $prefs.showTrackBanner)
            }
            Section("Opening") {
                Toggle("Expand when hovering", isOn: $prefs.expandOnHover)
                if prefs.expandOnHover {
                    Slider(value: $prefs.hoverDelay, in: 0.1...1.0) { Text("Hover delay") }
                        .accessibilityValue(String(format: "%.1f seconds", prefs.hoverDelay))
                }
                Text("Hover the notch to open the Island, or press \u{2303}\u{2325}N. When open: Space play/pause, \u{2190} \u{2192} skip, Esc close.")
                    .font(.caption).foregroundStyle(Kiki.ink2)
            }
        }
        .formStyle(.grouped)
    }
}

/// Hands-free "Hey Kiki": Session 2's `HandsFreeSettingsSection` (toggle, privacy sentence, orange-dot sentence, live
/// status), then the two permissions it needs. This is the only hands-free switch in Settings.
struct HandsFreeTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter

    var body: some View {
        Form {
            HandsFreeSettingsSection(prefs: prefs)
            Section("Needs") {
                PermissionStatusRow(kind: .microphone, state: permissions.states[.microphone] ?? .notDetermined)
                PermissionStatusRow(kind: .speech, state: permissions.states[.speech] ?? .notDetermined)
                Text("Turning hands-free on asks for these if they aren't allowed yet. You can also allow them in Permissions.")
                    .font(.caption).foregroundStyle(Kiki.ink2)
            }
        }
        .formStyle(.grouped)
    }
}

/// A read-only line: permission name and its live status (the Allow buttons live in Permissions).
struct PermissionStatusRow: View {
    let kind: PermissionKind
    let state: PermissionState
    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                KikiStatusPill(state: state)
                if state != .granted && state != .unavailable {
                    Button("Open Permissions") { SettingsRouter.shared.tab = .permissions }
                        .buttonStyle(KikiLinkButton())
                }
            }
        } label: {
            Label { Text(kind.title) } icon: { KikiIconTile(symbol: kind.symbol, tint: kind.tint, size: 20) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct AboutTab: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject private var updates = UpdateController.shared
    var claude: ClaudeCodeController
    var showTour: () -> Void = {}
    @LocalState private var confirmReset = false
    @LocalState private var resetDone = false
    @LocalState private var copied = false
    @LocalState private var bugCopied = false

    static let versionText = AppVersionText.display(
        short: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    KikiGhost(size: 52, style: .tile).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("HeyKiki").font(Kiki.title(20)).foregroundStyle(Kiki.ink)
                        Text(Self.versionText).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Kiki.ink2)
                            .textSelection(.enabled)
                        Text("Made by \(KikiIdentity.creator). Runs on this Mac.").font(.system(size: 12)).foregroundStyle(Kiki.ink3)
                    }
                    Spacer()
                    Button(copied ? "Copied" : "Copy version") { copyVersion() }
                        .buttonStyle(KikiSecondaryButton(compact: true))
                        .accessibilityHint("Copies the app version and macOS version, for a bug report")
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                HStack(spacing: 8) {
                    Button("Report a bug") { reportBug() }
                        .buttonStyle(KikiSecondaryButton(compact: true))
                        .accessibilityLabel("Report a bug")
                        .accessibilityHint("Copies a short diagnostic and opens an X direct message")
                    Button("Suggest a feature") { suggestFeature() }
                        .buttonStyle(KikiSecondaryButton(compact: true))
                        .accessibilityLabel("Suggest a feature")
                        .accessibilityHint("Opens an X direct message")
                    Spacer(minLength: 0)
                }
                if bugCopied {
                    Text(SupportLinks.copiedNotice)
                        .font(.caption)
                        .foregroundStyle(Kiki.ink2)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $updates.automaticallyChecksForUpdates)
                Button("Check for Updates\u{2026}") { updates.checkForUpdates() }
                    .buttonStyle(KikiSecondaryButton(compact: true))
            }
            DiagnosticsSettingsSection()
            Section("Reset") {
                LabeledContent {
                    Button("Reset to defaults\u{2026}", role: .destructive) { confirmReset = true }
                        .accessibilityHint("Asks before changing anything")
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reset settings")
                        Text("Puts theme, notch, activities, music, Kiki voice, hands-free and Pro switches back to how they were on first launch.")
                            .font(.caption).foregroundStyle(Kiki.ink2)
                        Text("Keeps your licence, rules, Kiki's memory, Claude Code connection, API key, launch at login and the welcome tour.")
                            .font(.caption).foregroundStyle(Kiki.ink3)
                    }
                }
                if resetDone {
                    Label("Settings are back to their defaults.", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(Kiki.green)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            Section {
                LabeledContent("Welcome tour") { Button("Show welcome tour\u{2026}", action: showTour) }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset) {
            Button("Reset to defaults", role: .destructive) {
                prefs.resetToDefaults()
                resetDone = true
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                     userInfo: [.announcement: "Settings reset to defaults", .priority: NSAccessibilityPriorityLevel.high.rawValue])
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your licence, rules, Kiki's memory, Claude Code connection and API key are kept.")
        }
    }

    private func copyVersion() {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("HeyKiki \(Self.versionText), macOS \(os)", forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
    }

    private func reportBug() {
        claude.refreshStatus()
        SupportContact.reportBug(handsFree: prefs.handsFree, claudeCode: claude.status == .connected)
        bugCopied = true
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: SupportLinks.copiedNotice, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { bugCopied = false }
    }

    private func suggestFeature() { SupportContact.suggestFeature() }
}

/// A labelled slider with its current value on the right and min / centre / max marks underneath.
/// `snapToZero` (points) makes values that close to 0 land exactly on 0.
struct PlacementSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let valueText: (Double) -> String
    var marks: [String] = []
    var snapToZero: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText(value)).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Kiki.ink2)
            }
            Slider(value: Binding(get: { value },
                                  set: { v in value = (snapToZero > 0 && abs(v) <= snapToZero) ? 0 : (v / step).rounded() * step }),
                   in: range)
                .labelsHidden()
                .accessibilityLabel(title)
                .accessibilityValue(valueText(value))
            if marks.count == 3 {
                HStack {
                    Text(marks[0]); Spacer(); Text(marks[1]); Spacer(); Text(marks[2])
                }
                .font(.system(size: 10.5)).foregroundStyle(Kiki.ink3)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

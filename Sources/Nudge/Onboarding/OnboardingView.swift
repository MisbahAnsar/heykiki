import SwiftUI
import AppKit
import NudgeCore

/// First-launch welcome: what the Island is, which activities to show, and a permission coach.
/// Every toggle is bound straight to the real preferences, so choices apply immediately.
/// Nothing is ever requested automatically: each permission waits for the user's "Allow" tap.
struct OnboardingView: View {
    /// The steps, labels and button titles live in NudgeCore (`OnboardingStep`), so they can be tested.
    typealias Page = OnboardingStep

    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState var page: Page
    var replayIntro: () -> Void = {}
    var finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 760, height: 640)

    var body: some View {
        ZStack {
            KikiCanvas().ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    switch page {
                    case .welcome: WelcomePage(replayIntro: replayIntro)
                    case .activities: ActivitiesPage(prefs: prefs)
                    case .permissions: PermissionsPage(prefs: prefs, permissions: permissions)
                    case .handsFree: HandsFreePage(prefs: prefs, permissions: permissions)
                    case .shortcut: ShortcutPage(prefs: prefs)
                    case .done: DonePage(prefs: prefs)
                    }
                }
                .id(page)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: 18)), removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 44)
                .padding(.top, 44)
                .padding(.bottom, 16)
                footer
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.kikiIsGlass, prefs.theme == .glass)
        .onChange(of: page) { _, p in
            if p.usesPermissions { permissions.startPolling(owner: "tour") } else { permissions.stopPolling(owner: "tour") }
        }
        .onAppear { if page.usesPermissions { permissions.startPolling(owner: "tour") } }
        .onDisappear { permissions.stopPolling(owner: "tour") }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 10) {
                if page.showsBack {
                    Button("Back") { go(-1) }.buttonStyle(KikiSecondaryButton())
                        .keyboardShortcut(.leftArrow, modifiers: .command)
                }
                Spacer()
                if page.isSkippable {
                    Button("Not now") { go(1) }.buttonStyle(KikiSecondaryButton())
                        .accessibilityHint("Skips this step. You can turn it on later in Settings")
                }
                Button(page.primaryTitle) { page == .done ? finish() : go(1) }
                    .buttonStyle(KikiPrimaryButton())
                    .keyboardShortcut(.defaultAction)
            }
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(Page.allCases, id: \.self) { p in
                        Capsule().fill(p.rawValue <= page.rawValue ? Kiki.ink : Kiki.line)
                            .frame(width: 26, height: 4)
                    }
                }
                Text(page.progressText)
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Kiki.ink3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count), \(page.label)")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(KikiSurface())
        .overlay(alignment: .top) { Rectangle().fill(Kiki.line).frame(height: 1) }
    }

    private func go(_ d: Int) {
        guard let p = page.moved(d) else { return }
        if reduceMotion { page = p } else { withAnimation(.easeOut(duration: 0.22)) { page = p } }
    }
}

private extension OnboardingStep {
    /// Pages with live permission status (polled only while one of them is showing).
    var usesPermissions: Bool { self == .permissions || self == .handsFree }
}

// MARK: - Pages

private struct WelcomePage: View {
    var replayIntro: () -> Void = {}
    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            KikiGhost(size: 56, style: .tile)
            VStack(spacing: 8) {
                Text("Meet HeyKiki").font(.system(size: 40, weight: .semibold)).tracking(-1.2).foregroundStyle(Kiki.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("A tiny ghost in your notch that runs your Mac's day.")
                    .font(.system(size: 16)).foregroundStyle(Kiki.ink2)
            }
            IslandIllustration().padding(.top, 8)
            HStack(spacing: 10) {
                Feature(symbol: "music.note", tint: .green, title: "Music", text: "Spotify app or web")
                Feature(symbol: "timer", tint: .orange, title: "Focus", text: "Timers in the notch")
                Feature(symbol: "bell.badge.fill", tint: .blue, title: "Notices", text: "Downloads, battery, clips")
                Feature(symbol: "waveform", tint: .purple, title: "Kiki", text: "Hold ⌃Space to talk")
            }
            .padding(.top, 6)
            Text("Hover the notch to open the Island. Everything runs on this Mac.")
                .font(.system(size: 12.5)).foregroundStyle(Kiki.ink3).padding(.top, 4)
            Button("Say hi again", action: replayIntro)
                .buttonStyle(KikiLinkButton())
                .accessibilityHint("Kiki says hello from the notch again")
            Spacer(minLength: 0)
        }
    }

    private struct Feature: View {
        let symbol: String, tint: KikiTint, title: String, text: String
        var body: some View {
            VStack(spacing: 7) {
                KikiIconTile(symbol: symbol, tint: tint, size: 36)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Kiki.ink)
                Text(text).font(.system(size: 11)).foregroundStyle(Kiki.ink3).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 132, height: 108)
            .kikiGlass(radius: 16, opacity: 1)
        }
    }
}

private struct ActivitiesPage: View {
    @ObservedObject var prefs: NudgePreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Pick what shows up",
                       subtitle: "Turn on what you want in the notch. You can change it anytime in Settings.")
            let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            ScrollView {
                LazyVGrid(columns: cols, spacing: 12) {
                    ActivityCard(symbol: "music.note", tint: .green, title: "Spotify app", text: "Now playing + controls", on: $prefs.spotifyEnabled)
                    ActivityCard(symbol: "globe", tint: .orange, title: "Spotify in Brave", text: "open.spotify.com, no add-on", on: $prefs.spotifyWebEnabled)
                    ActivityCard(symbol: "timer", tint: .yellow, title: "Focus timer", text: "25/5 or custom, in the notch", on: $prefs.focusTimerEnabled)
                    ActivityCard(symbol: "battery.75percent", tint: .green, title: "Battery", text: "Charger in/out, low battery", on: $prefs.batteryEnabled)
                    ActivityCard(symbol: "arrow.down.circle.fill", tint: .blue, title: "Downloads", text: "When a file finishes", on: $prefs.downloadsEnabled)
                    ActivityCard(symbol: "doc.on.clipboard.fill", tint: .purple, title: "Clipboard clips", text: "Copies, secrets skipped", on: $prefs.clipboardEnabled)
                    ActivityCard(symbol: "calendar", tint: .red, title: "Calendar", text: "Next meeting + Join button", on: $prefs.calendarEnabled)
                    ActivityCard(symbol: "speaker.wave.2.fill", tint: .teal, title: "Volume", text: "Volume level in the notch", on: $prefs.volumeHUDEnabled)
                    ActivityCard(symbol: "headphones", tint: .sky, title: "Bluetooth", text: "AirPods & devices connect", on: $prefs.bluetoothEnabled)
                }
                .padding(.bottom, 6).padding(.horizontal, 2)
            }
            .scrollIndicators(.never)
        }
    }

    private struct ActivityCard: View {
        let symbol: String, tint: KikiTint, title: String, text: String
        @Binding var on: Bool
        var body: some View {
            HStack(spacing: 12) {
                KikiIconTile(symbol: symbol, tint: tint, size: 36, dimmed: !on)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Kiki.ink)
                    Text(text).font(.system(size: 11.5)).foregroundStyle(Kiki.ink3).lineLimit(1)
                }
                Spacer(minLength: 4)
                Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden().controlSize(.small).tint(Kiki.sun)
            }
            .padding(12)
            .kikiGlass(radius: 16, opacity: on ? 0.74 : 0.55, shadow: on)
            .contentShape(Rectangle())
            .onTapGesture { on.toggle() }
        }
    }
}

private struct PermissionsPage: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter

    private var kinds: [PermissionKind] {
        OnboardingPlan.permissions(for: OnboardingChoices(
            spotifyApp: prefs.spotifyEnabled, spotifyWeb: prefs.spotifyWebEnabled, calendar: prefs.calendarEnabled,
            bluetooth: prefs.bluetoothEnabled, voice: true,
            spotifyInstalled: SpotifySource.isInstalled, braveInstalled: SpotifyWebSource.isBraveInstalled))
    }

    var body: some View {
        let ks = kinds
        let granted = ks.filter { permissions.states[$0] == .granted || permissions.states[$0] == .unavailable }.count
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Kiki asks first",
                       subtitle: "Nothing turns on by itself. Tap Allow and macOS shows its own prompt. Grant only what you need.")
            KikiPermissionProgress(granted: granted, total: ks.count)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .kikiGlass(radius: 14, opacity: 1, shadow: false)
            ScrollView {
                VStack(spacing: 9) {
                    ForEach(ks) { k in
                        KikiPermissionCard(kind: k, state: permissions.states[k] ?? .notDetermined) { permissions.grant(k) }
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        if prefs.downloadsEnabled {
                            Label("Downloads: macOS asks the first time HeyKiki looks at your Downloads folder.", systemImage: "arrow.down.circle")
                        }
                        Label("Microphone, Speech and Accessibility are optional — only for talking to Kiki and media keys.", systemImage: "info.circle")
                        Label("Change any of these later in Settings › Permissions.", systemImage: "gearshape")
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Kiki.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4).padding(.horizontal, 4)
                }
                .padding(.bottom, 6).padding(.horizontal, 2)
            }
            .scrollIndicators(.never)
        }
    }
}

private struct HandsFreePage: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Say \u{201C}Hey Kiki\u{201D}",
                       subtitle: "Optional. Instead of pressing a key, just say \u{201C}Hey Kiki\u{201D} and ask. You can skip this and turn it on later.")
            HStack(alignment: .top, spacing: 16) {
                KikiIconTile(symbol: "ear.fill", tint: .pink, size: 44, dimmed: !prefs.handsFree)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $prefs.handsFree) {
                        Text("Hands-free: say \u{201C}Hey Kiki\u{201D}").font(Kiki.heading(15)).foregroundStyle(Kiki.ink)
                    }
                    .toggleStyle(.switch).tint(Kiki.sun)
                    .accessibilityHint("Turning this on asks for the microphone and speech recognition if they aren't allowed yet")
                    Text("The microphone stays open while this is on, and macOS shows its orange microphone dot. Kiki listens on this Mac only; nothing is recorded or sent anywhere. Turning it on asks for the microphone and speech recognition.")
                        .font(.system(size: 12.5)).foregroundStyle(Kiki.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .kikiGlass(radius: 18, opacity: prefs.handsFree ? 0.74 : 0.6, shadow: prefs.handsFree)
            if prefs.handsFree {
                VStack(spacing: 9) {
                    ForEach([PermissionKind.microphone, .speech]) { k in
                        KikiPermissionCard(kind: k, state: permissions.states[k] ?? .notDetermined) { permissions.grant(k) }
                    }
                }
                .transition(.opacity)
            }
            Text("Try it later with: \u{201C}Hey Kiki, what time is it?\u{201D}")
                .font(.system(size: 12.5)).foregroundStyle(Kiki.ink3)
            Spacer(minLength: 0)
        }
    }
}

/// Teaches the voice shortcut with big keycaps.
private struct ShortcutPage: View {
    @ObservedObject var prefs: NudgePreferences

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Text("Talk to Kiki anytime").font(.system(size: 32, weight: .semibold)).tracking(-0.9).foregroundStyle(Kiki.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Press the shortcut, say what you need, press it again when you're done.")
                .font(.system(size: 15)).foregroundStyle(Kiki.ink2)
            HStack(spacing: 12) {
                ForEach(Array(keycaps.enumerated()), id: \.offset) { i, cap in
                    if i > 0 { Text("+").font(.system(size: 22, weight: .medium)).foregroundStyle(Kiki.ink3) }
                    Keycap(symbol: cap.symbol, name: cap.name, wide: cap.wide)
                }
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Shortcut: \(KeySpeech.spoken(prefs.voiceShortcutLabel))")
            VStack(alignment: .leading, spacing: 10) {
                Step(n: 1, text: "Press \(prefs.voiceShortcutLabel). Kiki opens from the notch and listens.")
                Step(n: 2, text: "Say it: \u{201C}Pause the music\u{201D}, \u{201C}Set a timer for 10 minutes\u{201D}, \u{201C}What's on my calendar?\u{201D}")
                Step(n: 3, text: "Press \(prefs.voiceShortcutLabel) again to send. Esc cancels.")
            }
            .padding(18)
            .frame(maxWidth: 520, alignment: .leading)
            .kikiGlass(radius: 18, opacity: 0.66)
            if !prefs.voiceShortcutNote.isEmpty {
                Text(prefs.voiceShortcutNote).font(.system(size: 12)).foregroundStyle(Kiki.amber)
            }
            Text("Prefer typing? Open the Island and click Type. Change the shortcut in Settings \u{203A} Kiki voice.")
                .font(.system(size: 12.5)).foregroundStyle(Kiki.ink3)
            Spacer(minLength: 0)
        }
    }

    /// "⌃Space" -> [⌃ control] [Space]; "⌃⌥M" -> [⌃] [⌥] [M].
    private var keycaps: [(symbol: String, name: String, wide: Bool)] {
        var caps: [(String, String, Bool)] = []
        var rest = ""
        for ch in prefs.voiceShortcutLabel {
            switch ch {
            case "\u{2303}": caps.append(("\u{2303}", "control", false))
            case "\u{2325}": caps.append(("\u{2325}", "option", false))
            case "\u{2318}": caps.append(("\u{2318}", "command", false))
            case "\u{21E7}": caps.append(("\u{21E7}", "shift", false))
            default: rest.append(ch)
            }
        }
        if !rest.isEmpty { caps.append((rest == "Space" ? "" : rest, rest == "Space" ? "space" : "", rest == "Space")) }
        return caps.map { (symbol: $0.0, name: $0.1, wide: $0.2) }
    }

    private struct Keycap: View {
        let symbol: String, name: String, wide: Bool
        var body: some View {
            VStack(alignment: wide ? .center : .leading, spacing: 2) {
                if !symbol.isEmpty { Text(symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(Kiki.ink) }
                if !name.isEmpty { Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Kiki.ink3) }
            }
            .padding(10)
            .frame(width: wide ? 210 : 72, height: 72, alignment: wide ? .bottom : .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Kiki.card)
                    .shadow(color: .black.opacity(0.10), radius: 0, y: 3)
                    .shadow(color: .black.opacity(0.05), radius: 6, y: 4))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Kiki.line, lineWidth: 1))
        }
    }

    private struct Step: View {
        let n: Int, text: String
        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(n)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Kiki.onPrimary)
                    .frame(width: 22, height: 22).background(Circle().fill(Kiki.ink))
                    .accessibilityHidden(true)
                Text(text).font(.system(size: 13.5)).foregroundStyle(Kiki.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct DonePage: View {
    @ObservedObject var prefs: NudgePreferences
    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            KikiGhost(size: 56, style: .tile)
            VStack(spacing: 8) {
                Text("You're all set").font(.system(size: 36, weight: .semibold)).tracking(-1.0).foregroundStyle(Kiki.ink)
                Text("Kiki now lives in your notch.").font(.system(size: 16)).foregroundStyle(Kiki.ink2)
            }
            VStack(spacing: 12) {
                Tip(keys: "Hover", symbol: "cursorarrow.motionlines", text: "Move the pointer to the notch to open the Island")
                Tip(keys: "⌃⌥N", symbol: "keyboard", text: "Show or hide the Island from anywhere")
                Tip(keys: prefs.voiceShortcutLabel, symbol: "waveform", text: "Talk to Kiki — press again when you're done")
                Tip(keys: "Ghost", symbol: "menubar.rectangle", text: "The ghost in the menu bar has Settings and this tour")
            }
            .padding(18)
            .frame(maxWidth: 500)
            .kikiGlass(radius: 20, opacity: 0.62)
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    private struct Tip: View {
        let keys: String, symbol: String, text: String
        var body: some View {
            HStack(spacing: 14) {
                Text(keys).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Kiki.ink)
                    .padding(.horizontal, 9).frame(width: 96, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kiki.selection))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Kiki.line))
                Text(text).font(.system(size: 13)).foregroundStyle(Kiki.ink)
                Spacer()
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Kiki.ink3)
            }
        }
    }
}

// MARK: - Shared pieces

private struct PageHeader: View {
    let title: String, subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 28, weight: .semibold)).tracking(-0.8).foregroundStyle(Kiki.ink)
            Text(subtitle).font(.system(size: 13.5)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }
}

/// A still drawing of the Island under a notch — illustrative only, not live content.
private struct IslandIllustration: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Kiki.card)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kiki.line, lineWidth: 1))
                .overlay(alignment: .top) {
                    // A faint menu bar.
                    HStack(spacing: 10) {
                        Image(systemName: "apple.logo").font(.system(size: 9))
                        Capsule().fill(Kiki.ink.opacity(0.25)).frame(width: 26, height: 4)
                        Capsule().fill(Kiki.ink.opacity(0.18)).frame(width: 20, height: 4)
                        Spacer()
                        Capsule().fill(Kiki.ink.opacity(0.18)).frame(width: 18, height: 4)
                        Capsule().fill(Kiki.ink.opacity(0.25)).frame(width: 30, height: 4)
                    }
                    .foregroundStyle(Kiki.ink.opacity(0.5))
                    .padding(.horizontal, 14).frame(height: 22)
                }
                .frame(width: 460, height: 128)
            UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous)
                .fill(Color.black)
                .frame(width: 340, height: 96)
                .shadow(color: Color(red: 1, green: 0.6, blue: 0.3).opacity(0.3), radius: 18, y: 6)
                .overlay(alignment: .top) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [Color(red: 1, green: 0.55, blue: 0.35), Color(red: 1, green: 0.80, blue: 0.40)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: "music.note").font(.system(size: 18, weight: .bold)).foregroundStyle(.white.opacity(0.9)))
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 5) {
                            Capsule().fill(Color.white.opacity(0.92)).frame(width: 124, height: 8)
                            Capsule().fill(Color.white.opacity(0.45)).frame(width: 82, height: 7)
                            HStack(spacing: 15) {
                                Image(systemName: "backward.fill"); Image(systemName: "pause.fill"); Image(systemName: "forward.fill")
                            }
                            .font(.system(size: 11)).foregroundStyle(Color.white).padding(.top, 3)
                        }
                        Spacer()
                        HStack(spacing: 2.5) {
                            ForEach([10.0, 16, 8, 13], id: \.self) { h in
                                Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.8, blue: 0.4), Color(red: 1, green: 0.5, blue: 0.3)],
                                                              startPoint: .top, endPoint: .bottom)).frame(width: 3, height: h)
                            }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 28)
                }
        }
        .accessibilityHidden(true)
    }
}

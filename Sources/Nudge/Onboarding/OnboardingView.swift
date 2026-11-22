import SwiftUI
import AppKit
import NudgeCore

/// First-launch welcome: what the Island is, which activities to show, and a permission coach.
/// Every toggle is bound straight to the real preferences, so choices apply immediately.
/// Nothing is ever requested automatically: each permission waits for the user's "Allow" tap.
struct OnboardingView: View {
    enum Page: Int, CaseIterable {
        case welcome, activities, permissions, done
        var label: String {
            switch self {
            case .welcome: return "Welcome"
            case .activities: return "Activities"
            case .permissions: return "Permissions"
            case .done: return "Done"
            }
        }
    }

    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState var page: Page
    var finish: () -> Void

    static let size = CGSize(width: 760, height: 640)

    var body: some View {
        ZStack {
            Kiki.canvas
            VStack(spacing: 0) {
                ZStack {
                    switch page {
                    case .welcome: WelcomePage().transition(slide)
                    case .activities: ActivitiesPage(prefs: prefs).transition(slide)
                    case .permissions: PermissionsPage(prefs: prefs, permissions: permissions).transition(slide)
                    case .done: DonePage(prefs: prefs).transition(slide)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 44)
                .padding(.top, 44)
                .padding(.bottom, 16)
                footer
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .light)
        .onChange(of: page) { _, p in
            if p == .permissions { permissions.startPolling(owner: "tour") } else { permissions.stopPolling(owner: "tour") }
        }
        .onAppear { if page == .permissions { permissions.startPolling(owner: "tour") } }
        .onDisappear { permissions.stopPolling(owner: "tour") }
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 28)), removal: .opacity.combined(with: .offset(x: -28)))
    }

    private var footer: some View {
        ZStack {
            HStack {
                if page != .welcome && page != .done {
                    Button("Back") { go(-1) }.buttonStyle(KikiSecondaryButton())
                }
                Spacer()
                Button(primaryTitle) { page == .done ? finish() : go(1) }
                    .buttonStyle(KikiPrimaryButton())
                    .keyboardShortcut(.defaultAction)
            }
            // Simple step indicator: four segments + "2 of 4 · Activities", always centred in the footer.
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(Page.allCases, id: \.self) { p in
                        Capsule().fill(p.rawValue <= page.rawValue ? Kiki.ink : Kiki.line)
                            .frame(width: 30, height: 4)
                    }
                }
                Text("\(page.rawValue + 1) of \(Page.allCases.count) · \(page.label)")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Kiki.ink3)
                    .contentTransition(.numericText())
            }
            .animation(.easeOut(duration: 0.2), value: page)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count), \(page.label)")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(Color.white)
        .overlay(alignment: .top) { Rectangle().fill(Kiki.line).frame(height: 1) }
    }

    private var primaryTitle: String {
        switch page {
        case .welcome: return "Get started"
        case .activities: return "Continue"
        case .permissions: return "Continue"
        case .done: return "Start using HeyKiki"
        }
    }

    private func go(_ d: Int) {
        guard let p = Page(rawValue: page.rawValue + d) else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { page = p }
    }
}

// MARK: - Pages

private struct WelcomePage: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            KikiGhost(size: 56, style: .tile)
            VStack(spacing: 8) {
                Text("Meet HeyKiki").font(.system(size: 40, weight: .semibold)).tracking(-1.2).foregroundStyle(Kiki.ink)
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
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { on.toggle() } }
            .animation(.easeOut(duration: 0.15), value: on)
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
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kiki.canvas))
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

/// A small drawing of the Island under a notch — illustrative only, not live content.
private struct IslandIllustration: View {
    @LocalState private var expanded = false

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white)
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
                .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
            UnevenRoundedRectangle(bottomLeadingRadius: expanded ? 26 : 10, bottomTrailingRadius: expanded ? 26 : 10, style: .continuous)
                .fill(Color.black)
                .frame(width: expanded ? 340 : 140, height: expanded ? 96 : 22)
                .shadow(color: Color(red: 1, green: 0.6, blue: 0.3).opacity(expanded ? 0.35 : 0), radius: 18, y: 6)
                .overlay(alignment: .top) {
                    if expanded {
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
                            KikiMiniBars()
                        }
                        .padding(.horizontal, 18).padding(.top, 28)
                        .transition(.opacity)
                    }
                }
        }
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.5)) { expanded = true }
        }
    }
}

private struct KikiMiniBars: View {
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach([10.0, 16, 8, 13], id: \.self) { h in
                Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.8, blue: 0.4), Color(red: 1, green: 0.5, blue: 0.3)],
                                              startPoint: .top, endPoint: .bottom)).frame(width: 3, height: h)
            }
        }
    }
}

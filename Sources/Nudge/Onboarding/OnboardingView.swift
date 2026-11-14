import SwiftUI
import AppKit
import NudgeCore

/// First-launch welcome: what the Island is, which activities to show, and a permission coach.
/// Every toggle is bound straight to the real preferences, so choices apply immediately.
struct OnboardingView: View {
    enum Page: Int, CaseIterable { case welcome, activities, permissions, done }

    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState var page: Page
    var finish: () -> Void

    var body: some View {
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
            .padding(.horizontal, 36)
            .padding(.top, 34)
            .padding(.bottom, 14)
            footer
        }
        .frame(width: 680, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: page) { _, p in
            if p == .permissions { permissions.startPolling() } else { permissions.stopPolling() }
        }
        .onAppear { if page == .permissions { permissions.startPolling() } }
        .onDisappear { permissions.stopPolling() }
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24)))
    }

    private var footer: some View {
        HStack {
            if page != .welcome && page != .done {
                Button("Back") { go(-1) }.buttonStyle(KikiSecondaryButton())
            }
            Spacer()
            HStack(spacing: 7) {
                ForEach(Page.allCases, id: \.self) { p in
                    Capsule().fill(p == page ? Color.primary : Color.primary.opacity(0.18))
                        .frame(width: p == page ? 18 : 7, height: 7)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: page)
            Spacer()
            Button(primaryTitle) { page == .done ? finish() : go(1) }
                .buttonStyle(KikiPrimaryButton())
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .top) { Divider() }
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
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            KikiGhost(size: 74)
            VStack(spacing: 8) {
                Text("Meet HeyKiki").font(.system(size: 34, weight: .bold)).tracking(-0.5)
                Text("A Dynamic Island that lives in your notch.")
                    .font(.system(size: 17)).foregroundStyle(.secondary)
            }
            IslandIllustration().padding(.top, 10)
            HStack(spacing: 26) {
                Feature(symbol: "music.note", title: "Music", text: "Spotify app or web")
                Feature(symbol: "timer", title: "Focus", text: "Timers in the notch")
                Feature(symbol: "bell.badge", title: "Notices", text: "Downloads, battery, clips")
                Feature(symbol: "waveform", title: "Kiki", text: "Talk with ⌃⌥Space")
            }
            .padding(.top, 8)
            Text("Hover the notch to open the Island. Everything runs on this Mac.")
                .font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.top, 4)
            Spacer(minLength: 0)
        }
    }

    private struct Feature: View {
        let symbol: String, title: String, text: String
        var body: some View {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.06)))
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(text).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(width: 112)
        }
    }
}

private struct ActivitiesPage: View {
    @ObservedObject var prefs: NudgePreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Pick what shows up", subtitle: "Turn on only what you want in the notch. You can change this anytime in Settings.")
            let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            ScrollView {
                LazyVGrid(columns: cols, spacing: 12) {
                    ActivityCard(symbol: "music.note", title: "Spotify app", text: "Now playing + controls", on: $prefs.spotifyEnabled)
                    ActivityCard(symbol: "globe", title: "Spotify in Brave", text: "open.spotify.com, no add-on", on: $prefs.spotifyWebEnabled)
                    ActivityCard(symbol: "timer", title: "Focus timer", text: "25/5 or custom, in the notch", on: $prefs.focusTimerEnabled)
                    ActivityCard(symbol: "battery.75percent", title: "Battery", text: "Charger in/out, low battery", on: $prefs.batteryEnabled)
                    ActivityCard(symbol: "arrow.down.circle", title: "Downloads", text: "When a file finishes", on: $prefs.downloadsEnabled)
                    ActivityCard(symbol: "doc.on.clipboard", title: "Clipboard clips", text: "Copies, secrets skipped", on: $prefs.clipboardEnabled)
                    ActivityCard(symbol: "calendar", title: "Calendar", text: "Next meeting + Join button", on: $prefs.calendarEnabled)
                    ActivityCard(symbol: "speaker.wave.2", title: "Volume", text: "Volume level in the notch", on: $prefs.volumeHUDEnabled)
                    ActivityCard(symbol: "headphones", title: "Bluetooth", text: "AirPods & devices connect", on: $prefs.bluetoothEnabled)
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
        }
    }

    private struct ActivityCard: View {
        let symbol: String, title: String, text: String
        @Binding var on: Bool
        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.black : Color.primary.opacity(0.07)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: $on).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.primary.opacity(on ? 0.06 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(on ? 0.16 : 0.07)))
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
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Permissions, explained",
                       subtitle: "macOS asks before HeyKiki can do anything. Grant only what your activities need — the ticks update live.")
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(kinds) { k in
                        PermissionRow(kind: k, state: permissions.states[k] ?? .notDetermined) { permissions.grant(k) }
                    }
                }
            }
            .scrollIndicators(.never)
            VStack(alignment: .leading, spacing: 4) {
                if prefs.downloadsEnabled {
                    Label("Downloads: macOS asks the first time HeyKiki looks at your Downloads folder.", systemImage: "arrow.down.circle")
                }
                Label("Microphone, Speech and Accessibility are optional — only for talking to Kiki and media keys.", systemImage: "info.circle")
            }
            .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    private struct PermissionRow: View {
        let kind: PermissionKind
        let state: PermissionState
        let grant: () -> Void

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(kind.title).font(.system(size: 13, weight: .semibold))
                        if kind.isOptional {
                            Text("Optional").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                        }
                    }
                    Text(kind.reason).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                StatusPill(state: state)
                switch state.action {
                case .prompt: Button("Grant", action: grant).buttonStyle(KikiPrimaryButton(compact: true))
                case .openSettings: Button(state == .needsAppRunning ? "Settings" : "Open Settings", action: grant).buttonStyle(KikiSecondaryButton(compact: true))
                case .none: EmptyView()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
            .animation(.easeOut(duration: 0.2), value: state)
        }
    }

    private struct StatusPill: View {
        let state: PermissionState
        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(state.label).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(color)
            .fixedSize()
        }
        private var icon: String {
            switch state {
            case .granted: return "checkmark.circle.fill"
            case .denied: return "exclamationmark.circle.fill"
            case .needsAppRunning: return "play.circle"
            case .unavailable: return "minus.circle"
            case .notDetermined: return "circle.dashed"
            }
        }
        private var color: Color {
            switch state {
            case .granted: return .green
            case .denied: return .orange
            default: return .secondary
            }
        }
    }
}

private struct DonePage: View {
    @ObservedObject var prefs: NudgePreferences
    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)
            KikiGhost(size: 64)
            VStack(spacing: 8) {
                Text("You're all set").font(.system(size: 30, weight: .bold)).tracking(-0.4)
                Text("Kiki is now living in your notch.").font(.system(size: 16)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                Tip(keys: "Hover", text: "Move the pointer to the notch to open the Island")
                Tip(keys: "⌃⌥N", text: "Show or hide the Island from anywhere")
                Tip(keys: prefs.voiceShortcutLabel, text: "Talk to Kiki — press again when you're done")
                Tip(keys: "Ghost", text: "The ghost in the menu bar has Settings and this tour")
            }
            .frame(maxWidth: 440)
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    private struct Tip: View {
        let keys: String, text: String
        var body: some View {
            HStack(spacing: 14) {
                Text(keys).font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 9).frame(width: 92, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
                Text(text).font(.system(size: 13))
                Spacer()
            }
        }
    }
}

// MARK: - Shared pieces

private struct PageHeader: View {
    let title: String, subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .bold)).tracking(-0.4)
            Text(subtitle).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The HeyKiki ghost (same artwork as the menu bar icon), drawn white on a soft black tile.
struct KikiGhost: View {
    var size: CGFloat = 64
    var body: some View {
        Group {
            if let img = Self.image {
                Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "face.dashed").resizable().scaledToFit()
            }
        }
        .foregroundStyle(Color.white)
        .frame(width: size * 0.62, height: size * 0.62)
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Color.black))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }

    static let image: NSImage? = {
        for name in ["KikiGhost", "MenuBarIcon@3x", "MenuBarIcon@2x"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"), let img = NSImage(contentsOf: url) {
                img.isTemplate = true
                return img
            }
        }
        return nil
    }()
}

/// A small drawing of the Island under a notch — illustrative only, not live content.
private struct IslandIllustration: View {
    @LocalState private var expanded = false
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
                .frame(width: 440, height: 120)
            UnevenRoundedRectangle(bottomLeadingRadius: expanded ? 26 : 12, bottomTrailingRadius: expanded ? 26 : 12, style: .continuous)
                .fill(Color.black)
                .frame(width: expanded ? 330 : 150, height: expanded ? 92 : 26)
                .overlay(alignment: .top) {
                    if expanded {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 50, height: 50)
                            VStack(alignment: .leading, spacing: 5) {
                                Capsule().fill(Color.white.opacity(0.9)).frame(width: 120, height: 8)
                                Capsule().fill(Color.white.opacity(0.45)).frame(width: 80, height: 7)
                                HStack(spacing: 14) {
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
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.5)) { expanded = true }
        }
    }
}

private struct KikiMiniBars: View {
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach([10.0, 16, 8, 13], id: \.self) { h in
                Capsule().fill(Color.green).frame(width: 3, height: h)
            }
        }
    }
}

struct KikiPrimaryButton: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, compact ? 12 : 18)
            .frame(height: compact ? 26 : 34)
            .background(Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.7 : 1)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
            .contentShape(Capsule())
    }
}

struct KikiSecondaryButton: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13.5, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, compact ? 12 : 16)
            .frame(height: compact ? 26 : 34)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07)))
            .contentShape(Capsule())
    }
}

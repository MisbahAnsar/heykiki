import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement
import NudgeCore

/// First-launch welcome: illustrated hero, one headline, one grey sentence, pager dots, Back / Continue.
struct OnboardingView: View {
    typealias Page = OnboardingStep

    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState var page: Page
    var replayIntro: () -> Void = {}
    var finish: () -> Void
    var license: LicenseManager?
    var pro: ProController?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var yearly = false

    static let size = CGSize(width: 880, height: 620)

    var body: some View {
        ZStack {
            KikiCanvas().ignoresSafeArea()
            VStack(spacing: 0) {
                hero
                    .frame(height: page == .plan ? 132 : 188)
                    .clipped()
                VStack(spacing: 8) {
                    Text(page.headline)
                        .font(.system(size: 32, weight: .bold))
                        .tracking(-1.0)
                        .foregroundStyle(Kiki.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(page.blurb)
                        .font(.system(size: 14.5))
                        .foregroundStyle(Kiki.ink2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 520)
                }
                .padding(.top, 16)
                .padding(.horizontal, 36)
                Group {
                    switch page {
                    case .meet: MeetPage(muted: $prefs.introMuted)
                    case .ask: AskExamplesPage()
                    case .voice: VoicePickPage(prefs: prefs, pro: pro)
                    case .setup: SetupPage(prefs: prefs, permissions: permissions)
                    case .plan: PlanPage(yearly: $yearly, current: pro?.planTier ?? .none)
                    }
                }
                .id(page)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(x: 16)),
                    removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 8)
                footer
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.kikiIsGlass, prefs.theme == .glass)
        .preferredColorScheme(prefs.theme.colorScheme)
        .onChange(of: page) { _, p in
            if p.usesPermissions { permissions.startPolling(owner: "tour") } else { permissions.stopPolling(owner: "tour") }
        }
        .onAppear { if page.usesPermissions { permissions.startPolling(owner: "tour") } }
        .onDisappear { permissions.stopPolling(owner: "tour") }
        .focusable()
        .onKeyPress(.leftArrow) { go(-1); return .handled }
        .onKeyPress(.rightArrow) { go(1); return .handled }
        .onKeyPress(.escape) { return .ignored }
        .onKeyPress(.return) { page == .plan ? finish() : go(1); return .handled }
    }

    private var hero: some View {
        ZStack(alignment: .top) {
            KikiHeroSky()
            NotchMock(mode: {
                switch page {
                case .meet: return .hello
                case .ask: return .ask
                case .voice: return .voice
                case .setup: return .setup
                case .plan: return .idle
                }
            }())
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                ForEach(Page.allCases, id: \.self) { p in
                    Circle()
                        .fill(p == page ? Kiki.ink : Kiki.line)
                        .frame(width: p == page ? 8 : 6, height: p == page ? 8 : 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count), \(page.label)")
            Spacer()
            if page.showsBack {
                Button("Back") { go(-1) }.buttonStyle(KikiSecondaryButton())
                    .keyboardShortcut(.cancelAction)
            }
            if page.isSkippable {
                Button(page.skipTitle) { go(1) }.buttonStyle(KikiSecondaryButton())
            }
            Button(page == .plan ? "Continue" : page.primaryTitle) { page == .plan ? finish() : go(1) }
                .buttonStyle(KikiPrimaryButton())
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(KikiSurface())
        .overlay(alignment: .top) { Rectangle().fill(Kiki.line).frame(height: 1) }
    }

    private func go(_ d: Int) {
        guard let p = page.moved(d) else { return }
        if reduceMotion { page = p } else { withAnimation(.easeOut(duration: 0.22)) { page = p } }
    }
}

// MARK: - Hero sky (HeyKiki brand: sunrise wash, soft clouds — not pixel art)

private struct KikiHeroSky: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.42, green: 0.62, blue: 0.92),
                    Color(red: 0.72, green: 0.82, blue: 0.98),
                    Color(red: 1.00, green: 0.78, blue: 0.48),
                    Color(red: 1.00, green: 0.62, blue: 0.32),
                ],
                startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
                center: .top, startRadius: 10, endRadius: 220)
                .offset(x: 180, y: -40)
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 86, height: 86)
                .blur(radius: 2)
                .offset(x: 196, y: -28)
            Circle()
                .fill(Color(red: 1, green: 0.86, blue: 0.45).opacity(0.55))
                .frame(width: 130, height: 130)
                .blur(radius: 22)
                .offset(x: 196, y: -28)
            cloudBlob(80, 36, x: -240, y: 70, o: 0.78)
            cloudBlob(140, 44, x: -160, y: 88, o: 0.88)
            cloudBlob(90, 34, x: -90, y: 74, o: 0.7)
            cloudBlob(120, 40, x: 150, y: 96, o: 0.82)
            cloudBlob(70, 28, x: 240, y: 80, o: 0.65)
            cloudBlob(200, 50, x: 20, y: 118, o: 0.9)
        }
        .accessibilityHidden(true)
    }

    private func cloudBlob(_ w: CGFloat, _ h: CGFloat, x: CGFloat, y: CGFloat, o: Double) -> some View {
        Capsule()
            .fill(Color.white.opacity(o))
            .frame(width: w, height: h)
            .blur(radius: 0.6)
            .offset(x: x, y: y)
    }
}

private struct NotchMock: View {
    enum Mode { case hello, ask, voice, setup, idle }
    var mode: Mode
    @LocalState private var example = 0
    private static let examples = [
        "Find full stack courses on YouTube in Brave",
        "I'm sad, play something",
        "Save this: buy milk tomorrow",
    ]

    var body: some View {
        VStack(spacing: 0) {
            UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous)
                .fill(Color.black)
                .frame(width: 380, height: mode == .idle ? 36 : 72)
                .overlay(alignment: .top) {
                    content.padding(.top, 12).padding(.horizontal, 16)
                }
        }
        .onAppear {
            guard mode == .ask else { return }
            Timer.scheduledTimer(withTimeInterval: 2.4, repeats: true) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { example = (example + 1) % Self.examples.count } }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .hello:
            HStack(spacing: 10) {
                KikiGhost(size: 28, style: .tile)
                Text("Hi, I’m Kiki.").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Spacer()
            }
        case .ask:
            HStack(spacing: 8) {
                Image(systemName: "sparkle").foregroundStyle(Kiki.sun)
                Text(Self.examples[example])
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
            }
        case .voice:
            HStack(spacing: 8) {
                Image(systemName: "waveform").foregroundStyle(Kiki.sun)
                Text("Every update, out loud.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                Spacer()
            }
        case .setup:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.5))
                Text("Allow only what you need.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                Spacer()
            }
        case .idle:
            Capsule().fill(Color.white.opacity(0.18)).frame(width: 36, height: 4).padding(.top, 8)
        }
    }
}

// MARK: - Pages

private struct MeetPage: View {
    @Binding var muted: Bool
    @LocalState private var caption = 0
    @LocalState private var player = IntroAudio()
    private let captions = KikiVoices.introCaptions

    var body: some View {
        VStack(spacing: 12) {
            Text(captions.indices.contains(caption) ? captions[caption] : captions[0])
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Kiki.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Kiki.card))
                .overlay(Capsule().strokeBorder(Kiki.line))
            Button {
                muted.toggle()
                player.setMuted(muted)
            } label: {
                Label(muted ? "Unmute" : "Mute", systemImage: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(KikiSecondaryButton(compact: true))
            .accessibilityLabel(muted ? "Unmute intro" : "Mute intro")
        }
        .onAppear {
            player.onFinished = {
                if caption < captions.count - 1 { caption += 1 }
            }
            player.playResource(KikiVoices.introResource, muted: muted)
            captionCycle()
        }
        .onDisappear { player.stop() }
    }

    private func captionCycle() {
        // Advance captions on a calm beat so they stay readable even if the WAV is missing.
        Timer.scheduledTimer(withTimeInterval: 2.2, repeats: true) { t in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if caption < captions.count - 1 { caption += 1 } else { t.invalidate() }
                }
            }
        }
    }
}

private struct AskExamplesPage: View {
    private let rows: [(String, String)] = [
        ("magnifyingglass", "Find full stack courses on YouTube in Brave"),
        ("music.note", "I'm sad, play something"),
        ("note.text", "Save this: buy milk tomorrow"),
    ]
    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.1) { row in
                HStack(spacing: 12) {
                    Image(systemName: row.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(Kiki.sun).frame(width: 22)
                    Text(row.1).font(.system(size: 14, weight: .medium)).foregroundStyle(Kiki.ink)
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .kikiGlass(radius: 14, opacity: 0.8)
            }
        }
        .frame(maxWidth: 520)
    }
}

private struct VoicePickPage: View {
    @ObservedObject var prefs: NudgePreferences
    var pro: ProController?
    @LocalState private var preview = IntroAudio()

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ForEach(KikiVoices.all) { v in
                    let on = prefs.kikiVoice == v.id
                    VStack(spacing: 8) {
                        ZStack(alignment: .topTrailing) {
                            Circle()
                                .fill(LinearGradient(colors: [Color(red: 0.4, green: 0.9, blue: 0.7), Color(red: 0.2, green: 0.7, blue: 0.85)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 48, height: 48)
                                .overlay(Image(systemName: "waveform").font(.system(size: 16, weight: .bold)).foregroundStyle(.white))
                            if on {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Kiki.green).offset(x: 6, y: -6)
                            }
                        }
                        Text(v.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Kiki.ink)
                        Text(v.blurb).font(.system(size: 11.5)).foregroundStyle(Kiki.ink3)
                        Button {
                            prefs.kikiVoice = v.id
                            preview.playResource(v.previewResource)
                        } label: {
                            Label("Preview", systemImage: "play.fill")
                        }
                        .buttonStyle(KikiPrimaryButton(compact: true))
                        .opacity(on ? 1 : 0.85)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .kikiGlass(radius: 18, opacity: on ? 0.9 : 0.65, shadow: on)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(on ? Kiki.ink : Kiki.line, lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { prefs.kikiVoice = v.id }
                }
            }
            Text("Pro").font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Kiki.onPrimary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Kiki.ink))
            Text("Voice replies are Pro. You can change this later in Settings.")
                .font(.system(size: 12)).foregroundStyle(Kiki.ink3)
        }
        .onDisappear { preview.stop() }
    }
}

private struct SetupPage: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(PermissionKind.setupOrder) { k in
                    KikiPermissionCard(kind: k, state: permissions.states[k] ?? .notDetermined) { permissions.grant(k) }
                }
                loginRow
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never)
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private var loginRow: some View {
        HStack(spacing: 14) {
            KikiIconTile(symbol: "power", tint: .gray, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("Open at login").font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                Text("Starts with your Mac and waits in the notch.").font(.system(size: 12)).foregroundStyle(Kiki.ink2)
            }
            Spacer()
            Toggle("Open at login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        launchAtLogin = on
                    } catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                }))
            .toggleStyle(.switch).labelsHidden().tint(Kiki.sun)
        }
        .padding(.horizontal, 15).padding(.vertical, 13)
        .kikiGlass(radius: 16, opacity: 0.74)
    }
}

private struct PlanPage: View {
    @Binding var yearly: Bool
    var current: PlanTier
    var body: some View {
        PlanCards(yearly: yearly, onYearly: { yearly = $0 }, current: current, compact: true)
    }
}

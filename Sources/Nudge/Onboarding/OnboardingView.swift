import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement
import NudgeCore

/// First-launch welcome, styled like heykiki.lol: a white page, one large lowercase headline, flat cards and pill
/// buttons. No gradients, and always light so it matches the website whatever theme the rest of the app uses.
struct OnboardingView: View {
    typealias Page = OnboardingStep

    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState var page: Page
    var replayIntro: () -> Void = {}
    @ObservedObject var license: LicenseManager
    @ObservedObject var pro: ProController
    var finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var yearly = false
    /// Plan step without a plan: the key field is showing instead of the plan cards.
    @LocalState private var enteringKey = false
    @LocalState private var checkoutOpened = false
    /// The app unlocked while the tour was open.
    @LocalState private var unlocked: PlanTier?
    /// Kiki has said hello in this tour (or it opened past her page), so going back is quiet.
    @LocalState private var greeted = false
    /// The window's current size: the whole page grows with it.
    @LocalState private var window = LayoutScale.base
    @LocalState private var isFullScreen = false

    private var s: CGFloat { LayoutScale.tour(window) }

    private var needsPlan: Bool { Activation.isRequired(pro.planTier) }
    private var showsKeyEntry: Bool { page == .plan && needsPlan && enteringKey }

    /// The content below the window's toolbar strip; the window is this plus `WindowChrome.height` tall.
    static let size = CGSize(width: 880, height: 600)

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 0) {
                if page != .setup { Spacer(minLength: 0) }
                title
                Group {
                    switch page {
                    case .meet: MeetPage(muted: $prefs.introMuted, greeted: $greeted)
                    case .ask: AskExamplesPage()
                    case .voice: VoicePickPage(prefs: prefs, pro: pro)
                    case .setup: SetupPage(prefs: prefs, permissions: permissions)
                    case .plan: planPage
                    }
                }
                .padding(.top, page == .setup || page == .plan ? 18 : 30)
                if page != .setup { Spacer(minLength: 0) }
            }
            .id(page)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(x: 16)),
                removal: .opacity))
            .kpadding(.horizontal, 40)
            // Header and footer stay at the window's edges; the page itself stays together in the middle.
            .frame(maxWidth: .infinity, maxHeight: 540 * s)
            .frame(maxHeight: .infinity)
            footer
        }
        .textCase(.lowercase)
        .frame(minWidth: Self.size.width, maxWidth: .infinity, minHeight: Self.size.height, maxHeight: .infinity)
        .environment(\.uiScale, s)
        .background {
            // Measured inside `ignoresSafeArea`, so the toolbar strip counts as part of the window.
            Color.clear
                .onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }
                .ignoresSafeArea()
        }
        .background { FullScreenReader(isFullScreen: $isFullScreen) }
        .background(Tour.page)
        // Runs up under the window's toolbar strip, so the wordmark sits level with the window controls.
        .ignoresSafeArea()
        .preferredColorScheme(.light)
        .onChange(of: page) { _, p in
            if p.usesPermissions { permissions.startPolling(owner: "tour") } else { permissions.stopPolling(owner: "tour") }
        }
        .onAppear {
            if page != .meet { greeted = true }
            if page.usesPermissions { permissions.startPolling(owner: "tour") }
        }
        .onDisappear { permissions.stopPolling(owner: "tour") }
        .onChange(of: pro.planTier) { old, new in
            if Activation.justUnlocked(from: old, to: new) { unlocked = new; enteringKey = false }
            else if Activation.isRequired(new) { unlocked = nil }
        }
        .focusable()
        .focusEffectDisabled()
        // While the key field is up, arrows and Return belong to the text field.
        .onKeyPress(.leftArrow) { if showsKeyEntry { return .ignored }; go(-1); return .handled }
        .onKeyPress(.rightArrow) { if showsKeyEntry { return .ignored }; go(1); return .handled }
        .onKeyPress(.escape) { return .ignored }
        .onKeyPress(.return) {
            if showsKeyEntry { return .ignored }
            if page != .plan { go(1) } else if Activation.canFinishTour(pro.planTier) { finish() }
            return .handled
        }
    }

    /// The website's wordmark, with the step count where its links would be.
    private var header: some View {
        HStack(spacing: 8 * s) {
            GhostTile(size: 24, fill: Tour.ink)
            Text("heykiki").kfont(15, .semibold).foregroundStyle(Tour.ink)
            Spacer()
            Text("\(page.rawValue + 1) of \(Page.allCases.count)")
                .kfont(12, .medium).foregroundStyle(Tour.ink3)
                .accessibilityHidden(true)
        }
        // Starts right of the window controls, on their centre line. Full screen hides them.
        .padding(.leading, isFullScreen ? 28 * s : 96).kpadding(.trailing, 28)
        .frame(height: isFullScreen ? WindowChrome.height * s : WindowChrome.height)
    }

    private var title: some View {
        VStack(spacing: 10 * s) {
            if page == .meet {
                // "meet [ghost] kiki.", as on the website's hero.
                HStack(spacing: 14 * s) {
                    headline("Meet")
                    GhostTile(size: 62, fill: Tour.sky, eyes: Tour.ink).rotationEffect(.degrees(-10))
                    headline("Kiki.")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(page.headline)
                .accessibilityAddTraits(.isHeader)
            } else {
                headline(page == .plan && unlocked != nil ? "You\u{2019}re all set." : page.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(page == .plan && unlocked != nil ? "Your plan is active on this Mac." : page.blurb)
                .kfont(16)
                .foregroundStyle(Tour.ink2)
                .lineSpacing(3 * s)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520 * s)
        }
        .padding(.top, page == .setup ? 14 : 0)
    }

    private func headline(_ text: String) -> some View {
        let size: CGFloat = page == .meet ? 72 : (page == .setup || page == .plan ? 40 : 52)
        return Text(text)
            .font(.system(size: size * s, weight: .medium))
            .tracking(-size * s * 0.045)
            .foregroundStyle(Tour.ink)
    }

    @ViewBuilder private var planPage: some View {
        if let unlocked {
            UnlockedCard(tier: unlocked).frame(maxWidth: 460 * s)
        } else if showsKeyEntry {
            PlanKeyPage(license: license, checkoutOpened: checkoutOpened) { enteringKey = false }
        } else {
            TourPlans(yearly: $yearly, current: pro.planTier, needsPlan: needsPlan, buy: buy)
        }
    }

    private var footer: some View {
        HStack(spacing: 8 * s) {
            HStack(spacing: 6 * s) {
                ForEach(Page.allCases, id: \.self) { p in
                    Capsule()
                        .fill(p == page ? Tour.ink : Tour.line)
                        .frame(width: (p == page ? 20 : 6) * s, height: 6 * s)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count), \(page.label)")
            Spacer()
            if page.showsBack {
                Button("Back") { if showsKeyEntry { enteringKey = false } else { go(-1) } }
                    .buttonStyle(TourButton(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
            }
            if page.isSkippable {
                Button(page.skipTitle) { go(1) }.buttonStyle(TourButton(kind: .soft))
            }
            if page == .plan {
                planActions
            } else {
                Button(page.primaryTitle) { go(1) }
                    .buttonStyle(TourButton(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .kpadding(.horizontal, 28)
        .kpadding(.top, 12)
        .kpadding(.bottom, 24)
    }

    /// Without a plan there is no "Continue": the trial and Basic buttons sit on their plan cards (the same
    /// actions, `Activation.planStepActions`), and a key can be entered from here.
    @ViewBuilder private var planActions: some View {
        let actions = Activation.planStepActions(pro.planTier)
        if actions.contains(.enterKey), !enteringKey {
            Button(Activation.title(.enterKey)) { enteringKey = true }.buttonStyle(TourButton(kind: .soft))
        }
        if actions.contains(.done) {
            Button(Activation.title(.done)) { finish() }
                .buttonStyle(TourButton(kind: .primary))
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Opens checkout and, without a plan, leaves the key field ready for the key that arrives by email.
    private func buy(_ action: Activation.Action) {
        guard let url = Activation.checkoutURL(action, yearly: yearly) else { return }
        NSWorkspace.shared.open(url)
        guard needsPlan else { return }
        checkoutOpened = true
        enteringKey = true
    }

    private func go(_ d: Int) {
        guard let p = page.moved(d) else { return }
        if reduceMotion { page = p } else { withAnimation(.easeOut(duration: 0.22)) { page = p } }
    }
}

// MARK: - The website's look

/// heykiki.lol's tokens (website/app/globals.css). Flat colours only.
private enum Tour {
    private static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double(v >> 16 & 0xff) / 255, green: Double(v >> 8 & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    static let page = hex(0xffffff), wash = hex(0xf6f6f3), line = hex(0xe9e9e5)
    static let ink = hex(0x131316), ink2 = hex(0x44444d), ink3 = hex(0x6b6b74)
    static let sun = hex(0xff7d1f), sky = hex(0x2f7bf2), leaf = hex(0x1fb866), coral = hex(0xff5c5c), grape = hex(0x8d5cf0)
}

/// The ghost on a flat rounded tile: the website's logo mark.
private struct GhostTile: View {
    var size: CGFloat
    var fill: Color
    var eyes: Color?
    @Environment(\.uiScale) private var scale

    var body: some View {
        let size = size * scale
        let ghost = size * 0.68
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(fill)
            // The artwork's eyes are holes; this shows through them.
            if let eyes { Capsule().fill(eyes).frame(width: ghost * 0.44, height: ghost * 0.16).offset(y: -ghost * 0.075) }
            if let image = KikiGhost.image {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                    .foregroundStyle(Tour.page)
                    .frame(width: ghost, height: ghost)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Flat pill buttons: black, soft grey, white (on a grey card) or plain text.
private struct TourButton: ButtonStyle {
    enum Kind { case primary, soft, white, quiet }
    var kind: Kind
    var wide = false
    var small = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.uiScale) private var scale

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: (small ? 12.5 : 14) * scale, weight: .medium))
            .foregroundStyle(kind == .primary ? Tour.page : (kind == .quiet ? Tour.ink3 : Tour.ink))
            .lineLimit(1)
            .padding(.horizontal, (kind == .quiet ? 10 : (small ? 14 : 20)) * scale)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: (small ? 30 : 40) * scale)
            .background(Capsule().fill(fill))
            .opacity(!enabled ? 0.45 : (configuration.isPressed ? 0.75 : 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
    }

    private var fill: Color {
        switch kind {
        case .primary: return Tour.ink
        case .soft: return Tour.wash
        case .white: return Tour.page
        case .quiet: return .clear
        }
    }
}

// MARK: - Pages

private struct MeetPage: View {
    @Binding var muted: Bool
    @Binding var greeted: Bool
    @LocalState private var caption = 0
    @LocalState private var player = IntroAudio()
    private let captions = KikiVoices.introCaptions
    @Environment(\.uiScale) private var scale

    var body: some View {
        HStack(spacing: 8 * scale) {
            HStack(spacing: 8 * scale) {
                Circle().fill(Tour.leaf).kframe(width: 8, height: 8)
                Text(captions.indices.contains(caption) ? captions[caption] : captions[0])
                    .kfont(14, .medium).foregroundStyle(Tour.ink)
            }
            .kpadding(.horizontal, 16).kframe(height: 36)
            .background(Capsule().fill(Tour.wash))
            Button {
                muted.toggle()
                player.setMuted(muted)
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .kfont(13).foregroundStyle(Tour.ink)
                    .kframe(width: 36, height: 36)
                    .background(Circle().fill(Tour.wash))
                    .contentShape(Circle())
            }
            .buttonStyle(KikiRowButton())
            .help(muted ? "Unmute intro" : "Mute intro")
            .accessibilityLabel(muted ? "Unmute intro" : "Mute intro")
        }
        .onAppear {
            // Once per tour. Coming back to this page shows her last line without saying it again.
            guard !greeted else {
                if !player.isPlaying { caption = captions.count - 1 }
                return
            }
            greeted = true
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
    private let rows: [(Color, String)] = [
        (Tour.sky, "Find full stack courses on YouTube in Brave"),
        (Tour.leaf, "I'm sad, play something"),
        (Tour.sun, "Save this: buy milk tomorrow"),
    ]
    @Environment(\.uiScale) private var scale
    var body: some View {
        VStack(spacing: 8 * scale) {
            ForEach(rows, id: \.1) { row in
                HStack(spacing: 12 * scale) {
                    Circle().fill(row.0).kframe(width: 9, height: 9)
                    Text(row.1).kfont(15, .medium).foregroundStyle(Tour.ink)
                    Spacer()
                }
                .kpadding(.horizontal, 20).kframe(height: 52)
                .background(RoundedRectangle(cornerRadius: 18 * scale, style: .continuous).fill(Tour.wash))
            }
        }
        .frame(maxWidth: 460 * scale)
    }
}

private struct VoicePickPage: View {
    @ObservedObject var prefs: NudgePreferences
    var pro: ProController?
    @LocalState private var preview = IntroAudio()
    @Environment(\.uiScale) private var scale

    var body: some View {
        VStack(spacing: 14 * scale) {
            HStack(spacing: 12 * scale) {
                ForEach(Array(KikiVoices.all.enumerated()), id: \.element.id) { i, v in
                    let on = prefs.kikiVoice == v.id
                    let shape = RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
                    VStack(spacing: 6 * scale) {
                        KikiIcon(symbol: "waveform", size: 22, weight: 2)
                            .foregroundStyle(Tour.page)
                            .kframe(width: 44, height: 44)
                            .background(Circle().fill([Tour.sun, Tour.grape, Tour.sky, Tour.coral][i % 4]))
                            .kpadding(.bottom, 4)
                        Text(v.name).kfont(16, .semibold).foregroundStyle(Tour.ink)
                        Text(v.blurb).kfont(12.5).foregroundStyle(Tour.ink3)
                        Button {
                            prefs.kikiVoice = v.id
                            preview.playResource(v.previewResource)
                        } label: {
                            HStack(spacing: 6 * scale) { KikiIcon(symbol: "play.fill", size: 13); Text("Preview") }
                        }
                        .buttonStyle(TourButton(kind: .white))
                        .kpadding(.top, 8)
                    }
                    .kpadding(18)
                    .frame(maxWidth: 200 * scale)
                    .background(shape.fill(Tour.wash))
                    .overlay(shape.strokeBorder(on ? Tour.ink : .clear, lineWidth: 1.5))
                    .contentShape(shape)
                    .onTapGesture { prefs.kikiVoice = v.id }
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text("Voice replies are Pro.")
                .kfont(12.5).foregroundStyle(Tour.ink3)
        }
        .onDisappear { preview.stop() }
    }
}

private struct SetupPage: View {
    @ObservedObject var prefs: NudgePreferences
    @ObservedObject var permissions: PermissionCenter
    @LocalState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.uiScale) private var scale

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(PermissionKind.setupOrder) { k in
                    permissionRow(k)
                    Rectangle().fill(Tour.line).frame(height: 1)
                }
                loginRow
            }
            .kpadding(.horizontal, 18)
            .background(RoundedRectangle(cornerRadius: 24 * scale, style: .continuous).fill(Tour.wash))
            .frame(maxWidth: 700 * scale)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .kpadding(.bottom, 6)
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func permissionRow(_ kind: PermissionKind) -> some View {
        let state = permissions.states[kind] ?? .notDetermined
        return row(symbol: kind.symbol, color: kind.tint.color, title: kind.title,
                   detail: kind.hint(for: state) ?? kind.reason) {
            switch state {
            case .notDetermined:
                Button("Allow") { permissions.grant(kind) }
                    .buttonStyle(TourButton(kind: .white, small: true))
                    .help("Shows the macOS permission prompt")
                    .accessibilityLabel("Allow \(kind.title)")
            case .denied:
                Button("Open System Settings") { permissions.grant(kind) }
                    .buttonStyle(TourButton(kind: .white, small: true))
                    .accessibilityLabel("Open System Settings for \(kind.title)")
            case .needsAppRunning:
                Button("Open \(kind.targetAppName ?? "the app")") { permissions.grant(kind) }
                    .buttonStyle(TourButton(kind: .white, small: true))
            case .granted:
                Label("Allowed", systemImage: "checkmark")
                    .kfont(12.5, .semibold).foregroundStyle(Tour.leaf)
            case .unavailable:
                Text("Not installed").kfont(12.5).foregroundStyle(Tour.ink3)
            }
        }
    }

    private var loginRow: some View {
        row(symbol: "power", color: Tour.ink, title: "Open at login",
            detail: "Starts with your Mac and waits in the notch.") {
            Toggle("Open at login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        launchAtLogin = on
                    } catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                }))
            .toggleStyle(.switch).labelsHidden().tint(Tour.ink)
        }
    }

    private func row<Trailing: View>(symbol: String, color: Color, title: String, detail: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12 * scale) {
            KikiIcon(symbol: symbol, size: 18)
                .foregroundStyle(color)
                .kframe(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9 * scale, style: .continuous).fill(Tour.page))
            VStack(alignment: .leading, spacing: 1 * scale) {
                Text(title).kfont(13.5, .semibold).foregroundStyle(Tour.ink)
                Text(detail).kfont(11.5).foregroundStyle(Tour.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .kpadding(.vertical, 7)
        .kframe(minHeight: 54)
        .accessibilityElement(children: .contain)
    }
}

/// The website's two pricing cards: Basic on soft grey, Pro on black, each with its own buy button.
private struct TourPlans: View {
    @Binding var yearly: Bool
    var current: PlanTier
    var needsPlan: Bool
    var buy: (Activation.Action) -> Void
    @Environment(\.uiScale) private var scale

    var body: some View {
        VStack(spacing: 14 * scale) {
            HStack(spacing: 2 * scale) {
                segment("Monthly", on: !yearly) { yearly = false }
                segment("Yearly · save 13%", on: yearly) { yearly = true }
            }
            .kpadding(3)
            .background(Capsule().fill(Tour.wash))
            HStack(spacing: 12 * scale) {
                card(.basic, price: yearly ? PlanCatalog.basicYearlyPrice : PlanCatalog.basicMonthlyPrice,
                     rows: [("Command panel and typed chat", true), ("Smart actions", true),
                            ("Spotify, Apple Music and timers", true), ("Voice in and out", false)],
                     action: .getBasic)
                card(.pro, price: yearly ? PlanCatalog.proYearlyPrice : PlanCatalog.proMonthlyPrice,
                     rows: [("Everything in Basic", true), ("Kiki talks back", true),
                            ("Voice commands and spoken alerts", true), ("Opens apps, types and sends (asks first)", true)],
                     action: .startTrial)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 640 * scale)
    }

    private func segment(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .kfont(12.5, .medium)
                .foregroundStyle(on ? Tour.ink : Tour.ink3)
                .kpadding(.horizontal, 14).kframe(height: 28)
                .background(Capsule().fill(on ? Tour.page : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func card(_ tier: PlanTier, price: String, rows: [(String, Bool)], action: Activation.Action) -> some View {
        let dark = tier == .pro
        let text = dark ? Tour.page : Tour.ink
        let title: String
        if needsPlan { title = Activation.title(action, yearly: yearly) }
        else if current == tier { title = "Current plan" }
        else { title = dark ? "Start 7-day trial" : "Choose \(tier.label)" }
        return VStack(alignment: .leading, spacing: 0) {
            Text(tier.label).kfont(17, .semibold).foregroundStyle(text)
            HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
                Text("$\(price)").kfont(36, .medium).tracking(-1.4 * scale).foregroundStyle(text)
                Text(yearly ? "a year" : "a month").kfont(13).foregroundStyle(text.opacity(0.7))
            }
            .kpadding(.top, 6)
            VStack(alignment: .leading, spacing: 6 * scale) {
                ForEach(rows, id: \.0) { label, on in
                    HStack(spacing: 8 * scale) {
                        Image(systemName: on ? "checkmark" : "minus")
                            .kfont(10, .bold)
                            .foregroundStyle(on ? (dark ? Tour.sun : Tour.leaf) : text.opacity(0.4))
                            .kframe(width: 12)
                        Text(label).kfont(12.5).foregroundStyle(text.opacity(on ? 0.9 : 0.5))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(on ? label : "Not included: \(label)")
                }
            }
            .kpadding(.top, 14)
            Spacer(minLength: 16 * scale)
            Button(title) { buy(action) }
                .buttonStyle(TourButton(kind: .white, wide: true))
                .disabled(!needsPlan && current == tier)
        }
        .kpadding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26 * scale, style: .continuous).fill(dark ? Tour.ink : Tour.wash))
    }
}

private struct PlanKeyPage: View {
    @ObservedObject var license: LicenseManager
    var checkoutOpened: Bool
    var showPlans: () -> Void
    @Environment(\.uiScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 14 * scale) {
            Text(checkoutOpened
                 ? "Checkout is open in your browser. Your license key arrives by email: paste it here."
                 : "Paste the key from your purchase email. HeyKiki unlocks as soon as it checks out.")
                .kfont(13.5).foregroundStyle(Tour.ink2)
                .fixedSize(horizontal: false, vertical: true)
            LicenseKeyField(license: license, autofocus: true)
            HStack(spacing: 8 * scale) {
                Button("See the plans", action: showPlans).buttonStyle(TourButton(kind: .white))
                Button("Manage account") { NSWorkspace.shared.open(Activation.accountURL) }
                    .buttonStyle(TourButton(kind: .quiet))
            }
        }
        .kpadding(22)
        .frame(maxWidth: 500 * scale, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24 * scale, style: .continuous).fill(Tour.wash))
    }
}

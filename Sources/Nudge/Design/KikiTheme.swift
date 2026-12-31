import SwiftUI
import AppKit
import NudgeCore

// MARK: - HeyKiki design system
// Clean and calm, matching heykiki.lol: a plain off-white surface, white cards with hairline borders and soft
// shadows, clear type and black pill buttons. Used by the welcome tour and Settings.
// (The Island itself stays black so it blends with the hardware notch.)

enum Kiki {
    /// A colour that follows the window's appearance (Light / Dark), so every window re-colours at once.
    /// With Increase Contrast on (System Settings › Accessibility › Display) the `contrast` pair is used instead, when given.
    static func dynamic(light: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1), dark: (CGFloat, CGFloat, CGFloat, CGFloat),
                        contrastLight: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil,
                        contrastDark: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let highContrast = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let c = (highContrast ? (isDark ? contrastDark : contrastLight) : nil) ?? (isDark ? dark : light)
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> (CGFloat, CGFloat, CGFloat, CGFloat) { (r, g, b, a) }

    static let ink = dynamic(light: rgb(0.07, 0.08, 0.11), dark: rgb(0.95, 0.95, 0.97))
    static let ink2 = dynamic(light: rgb(0.25, 0.28, 0.34), dark: rgb(0.78, 0.79, 0.83),
                              contrastLight: rgb(0.12, 0.13, 0.16), contrastDark: rgb(0.90, 0.91, 0.94))
    static let ink3 = dynamic(light: rgb(0.42, 0.45, 0.51), dark: rgb(0.62, 0.64, 0.69),
                              contrastLight: rgb(0.24, 0.26, 0.31), contrastDark: rgb(0.80, 0.81, 0.85))
    /// The near-black of the mascot tile and the Island: the same in every theme.
    static let night = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let sun = Color(red: 0.98, green: 0.50, blue: 0.12)
    static let green = dynamic(light: rgb(0.10, 0.60, 0.34), dark: rgb(0.28, 0.80, 0.52))
    static let amber = dynamic(light: rgb(0.85, 0.50, 0.02), dark: rgb(0.98, 0.68, 0.22))
    static let red = dynamic(light: rgb(0.86, 0.24, 0.22), dark: rgb(1.0, 0.43, 0.40))
    static let blue = dynamic(light: rgb(0.16, 0.45, 0.93), dark: rgb(0.40, 0.65, 1.0))
    static let gray = Color(red: 0.45, green: 0.47, blue: 0.52)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
}

extension Kiki {
    /// Website tokens: page wash #f6f6f3, hairline #e9e9e5, muted card #fbfbf9 (and their dark twins).
    static let canvas = dynamic(light: rgb(0.965, 0.965, 0.953), dark: rgb(0.075, 0.078, 0.088))
    static let line = dynamic(light: rgb(0.914, 0.914, 0.898), dark: rgb(1, 1, 1, 0.10),
                              contrastLight: rgb(0.45, 0.45, 0.44), contrastDark: rgb(1, 1, 1, 0.45))
    static let cardMuted = dynamic(light: rgb(0.984, 0.984, 0.976), dark: rgb(0.105, 0.108, 0.12))
    /// Cards, the sidebar and text fields.
    static let card = dynamic(light: rgb(1, 1, 1), dark: rgb(0.135, 0.14, 0.155))
    static let sidebar = dynamic(light: rgb(1, 1, 1), dark: rgb(0.105, 0.108, 0.12))
    /// Selected row / pressed button: a soft tint over whatever is behind.
    static let selection = dynamic(light: rgb(0, 0, 0, 0.055), dark: rgb(1, 1, 1, 0.10),
                                   contrastLight: rgb(0, 0, 0, 0.14), contrastDark: rgb(1, 1, 1, 0.22))
    /// Pointer over a row or plain button: half of `selection`.
    static let hover = dynamic(light: rgb(0, 0, 0, 0.03), dark: rgb(1, 1, 1, 0.05),
                               contrastLight: rgb(0, 0, 0, 0.08), contrastDark: rgb(1, 1, 1, 0.12))
    /// Main buttons: black in Light, white in Dark.
    static let primary = dynamic(light: rgb(0.07, 0.08, 0.11), dark: rgb(0.95, 0.95, 0.97))
    static let onPrimary = dynamic(light: rgb(1, 1, 1), dark: rgb(0.07, 0.08, 0.11))
}

// MARK: - Theme

extension NudgePreferences.ThemeChoice {
    /// What to force on every window: nil follows macOS (Match macOS). Glass is a dark, frosted look.
    var appearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: Self.increaseContrast ? .accessibilityHighContrastAqua : .aqua)
        case .dark, .glass: return NSAppearance(named: Self.increaseContrast ? .accessibilityHighContrastDarkAqua : .darkAqua)
        case .system: return nil
        }
    }

    /// SwiftUI color scheme so `Color` built from dynamic `NSColor`s actually refreshes.
    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark, .glass: return .dark
        case .system: return nil
        }
    }

    /// Forcing plain Aqua would hide the user's Increase Contrast choice, so the high-contrast twin is used instead.
    private static var increaseContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
}

private struct KikiIsGlassKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The Glass theme is on: windows are see-through and cards are frosted.
    var kikiIsGlass: Bool {
        get { self[KikiIsGlassKey.self] }
        set { self[KikiIsGlassKey.self] = newValue }
    }
}

/// The macOS frosted-glass backdrop behind a window (needs a non-opaque window).
struct KikiVisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material; v.blendingMode = .behindWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Window background: flat in Light and Dark, frosted glass in Glass.
struct KikiCanvas: View {
    @Environment(\.kikiIsGlass) private var glass
    var body: some View {
        if glass { KikiVisualEffect() } else { Kiki.canvas }
    }
}

/// A flat surface for a bar or panel (sidebar, bottom bar): opaque normally, a light frosted wash in Glass.
struct KikiSurface: View {
    var fill: Color = Kiki.sidebar
    @Environment(\.kikiIsGlass) private var glass
    var body: some View {
        if glass { Rectangle().fill(.ultraThinMaterial) } else { Rectangle().fill(fill) }
    }
}

/// Card like the website: white (a muted off-white when `opacity` is low, e.g. granted or switched-off rows),
/// a hairline border and a soft shadow. In Dark it is a raised dark card; in Glass a frosted one.
struct KikiGlass: ViewModifier {
    var radius: CGFloat = 18
    var opacity: Double = 0.62
    var shadow = true
    @Environment(\.kikiIsGlass) private var glass
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if glass {
                    shape.fill(.thinMaterial).opacity(opacity < 0.6 ? 0.6 : 1)
                } else {
                    shape.fill(opacity < 0.6 ? Kiki.cardMuted : Kiki.card)
                }
            }
            .overlay(shape.strokeBorder(glass ? Color.primary.opacity(0.12) : Kiki.line, lineWidth: 1))
            .shadow(color: Color.black.opacity(shadow ? (glass ? 0.08 : 0.04) : 0), radius: 3, y: 1)
    }
}

extension View {
    func kikiGlass(radius: CGFloat = 18, opacity: Double = 0.62, shadow: Bool = true) -> some View {
        modifier(KikiGlass(radius: radius, opacity: opacity, shadow: shadow))
    }
    /// Text field / inline panel fill.
    func kikiField(radius: CGFloat = 8) -> some View {
        modifier(KikiGlass(radius: radius, opacity: 1, shadow: false))
    }
}

enum KikiTint {
    case green, orange, blue, pink, purple, red, teal, yellow, sky, gray, ink

    /// One flat colour per tint, deeper on light and brighter on dark so the line icons stay readable.
    var color: Color {
        func c(_ light: UInt32, _ dark: UInt32) -> Color {
            func parts(_ v: UInt32) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
                (CGFloat(v >> 16 & 0xff) / 255, CGFloat(v >> 8 & 0xff) / 255, CGFloat(v & 0xff) / 255, 1)
            }
            return Kiki.dynamic(light: parts(light), dark: parts(dark))
        }
        switch self {
        case .green: return c(0x12894c, 0x4cd08a)
        case .orange: return c(0xd9620d, 0xff9a4d)
        case .blue: return c(0x2a6bdf, 0x74abff)
        case .pink: return c(0xd4387a, 0xff7fb0)
        case .purple: return c(0x7445dd, 0xb192ff)
        case .red: return c(0xd03a37, 0xff7d74)
        case .teal: return c(0x0d857d, 0x45d3c7)
        case .yellow: return c(0xa97400, 0xffcb45)
        case .sky: return c(0x1c7fc4, 0x67c1ff)
        case .gray: return c(0x55575f, 0xb9bcc6)
        case .ink: return c(0x131316, 0xe8e9ee)
        }
    }
}

/// A line icon on a soft rounded square of its own colour.
struct KikiIconTile: View {
    let symbol: String
    var tint: KikiTint = .blue
    var size: CGFloat = 36
    var dimmed = false
    @Environment(\.uiScale) private var scale

    var body: some View {
        KikiIcon(symbol: symbol, size: (size * 0.58).rounded())
            .foregroundStyle(tint.color)
            .kframe(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * scale * 0.28, style: .continuous).fill(tint.color.opacity(0.12)))
            .saturation(dimmed ? 0.1 : 1)
            .opacity(dimmed ? 0.55 : 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

struct KikiPrimaryButton: ButtonStyle {
    var compact = false
    @Environment(\.uiScale) private var scale
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: (compact ? 12 : 14) * scale, weight: .semibold, design: .rounded))
            .foregroundStyle(Kiki.onPrimary)
            .padding(.horizontal, (compact ? 14 : 20) * scale)
            .frame(height: (compact ? 28 : 38) * scale)
            .background(
                Capsule().fill(Kiki.primary).opacity(configuration.isPressed ? 0.78 : 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct KikiSecondaryButton: ButtonStyle {
    var compact = false
    @Environment(\.uiScale) private var scale
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: (compact ? 12 : 14) * scale, weight: .semibold, design: .rounded))
            .foregroundStyle(Kiki.ink)
            .padding(.horizontal, (compact ? 13 : 18) * scale)
            .frame(height: (compact ? 28 : 38) * scale)
            .background(Capsule().fill(configuration.isPressed ? Kiki.selection : Kiki.card))
            .overlay(Capsule().strokeBorder(Kiki.line))
            .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// A plain row button (sidebar, list rows): the row draws its own hover and selection; this adds the press dim.
struct KikiRowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A quiet text button for links like "Open Hands-free" (accent colour, underline on hover).
struct KikiLinkButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        @LocalState private var hovered = false
        var body: some View {
            configuration.label
                .kfont(12, .semibold, design: .rounded)
                .foregroundStyle(Kiki.sun)
                .underline(hovered)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { hovered = $0 }
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Ghost mascot

/// The HeyKiki ghost (same artwork as the menu bar icon).
/// `.floating`: a white ghost bobbing gently in a warm glow (welcome screens). `.tile`: white on a black tile.
struct KikiGhost: View {
    enum Style { case tile, floating }
    var size: CGFloat = 64
    var style: Style = .tile
    @LocalState private var bob = false
    @Environment(\.uiScale) private var scale

    var body: some View {
        switch style {
        case .tile:
            ghostShape(Color.white)
                .kframe(width: size * 0.62, height: size * 0.62)
                .kframe(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * scale * 0.28, style: .continuous).fill(Kiki.night))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
        case .floating:
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.white.opacity(0.95), Color(red: 1, green: 0.9, blue: 0.7).opacity(0.45), .clear],
                                             center: .center, startRadius: 0, endRadius: size * 0.9))
                    .frame(width: size * 1.9, height: size * 1.9)
                Ellipse().fill(Color(red: 0.10, green: 0.22, blue: 0.20).opacity(0.16))
                    .frame(width: size * 0.62, height: size * 0.12)
                    .blur(radius: 5)
                    .offset(y: size * 0.62)
                    .scaleEffect(bob ? 0.86 : 1)
                    .animation(Self.bobAnimation, value: bob)
                ZStack {
                    // Dark eyes show through the ghost artwork's eye holes.
                    Capsule().fill(Kiki.night).frame(width: size * 0.44, height: size * 0.16).offset(y: -size * 0.075)
                    ghostShape(Color.white)
                }
                .frame(width: size, height: size)
                .shadow(color: Color(red: 0.20, green: 0.35, blue: 0.55).opacity(0.25), radius: 14, y: 8)
                .offset(y: bob ? -size * 0.07 : size * 0.02)
                .animation(Self.bobAnimation, value: bob)
            }
            .frame(width: size * 1.4, height: size * 1.5)
            // Scoped to the ghost only (a window-wide repeatForever transaction would make the layout drift).
            .task { try? await Task.sleep(nanoseconds: 400_000_000); bob = true }
            .accessibilityLabel("Kiki the ghost")
        }
    }

    @ViewBuilder private func ghostShape(_ color: Color) -> some View {
        if let img = Self.image {
            Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).scaledToFit().foregroundStyle(color)
        } else {
            Image(systemName: "face.dashed").resizable().scaledToFit().foregroundStyle(color)
        }
    }

    private static let bobAnimation = Animation.easeInOut(duration: 2.2).repeatForever(autoreverses: true)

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

// MARK: - Permissions UI (shared by the welcome tour and Settings › Permissions)

extension PermissionKind {
    var tint: KikiTint {
        switch self {
        case .automationSpotify: return .green
        case .automationMusic: return .red
        case .automationBrave: return .orange
        case .accessibility: return .blue
        case .microphone: return .pink
        case .speech: return .purple
        case .notifications: return .yellow
        case .calendar: return .red
        case .bluetooth: return .sky
        case .screenRecording: return .ink
        }
    }

    /// The System Settings › Privacy & Security pane macOS lists this under.
    var paneName: String {
        switch self {
        case .automationSpotify, .automationMusic, .automationBrave: return "Automation"
        case .accessibility:
            if #available(macOS 27.3, *) { return "System & App Protection Override" }
            return "Accessibility"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .calendar: return "Calendars"
        case .bluetooth: return "Bluetooth"
        case .notifications: return "Notifications"
        case .screenRecording: return "Screen Recording"
        }
    }

    /// App that must be running before macOS can ask (Automation only).
    var targetAppName: String? {
        switch self {
        case .automationSpotify: return "Spotify"
        case .automationMusic: return "Music"
        case .automationBrave: return "Brave"
        default: return nil
        }
    }

    /// What to do when the permission can't simply be asked for.
    func hint(for state: PermissionState) -> String? {
        switch state {
        case .denied: return "It's switched off for HeyKiki in System Settings › Privacy & Security › \(paneName). Flip it on there."
        case .needsAppRunning: return "Open \(targetAppName ?? "the app") once, then tap Allow here."
        case .unavailable: return "\(targetAppName ?? "This app") isn't installed on this Mac, so nothing is needed."
        case .notDetermined where self == .accessibility:
            if #available(macOS 27.3, *) {
                return "System Settings opens. Add HeyKiki, tap Choose Apps, and pick the apps Kiki may use. You do not need Override System Protections."
            }
            return "macOS opens Privacy & Security › Accessibility. Switch HeyKiki on there."
        case .notDetermined where self == .screenRecording: return "Switch HeyKiki on under Screen Recording. macOS may ask you to reopen it."
        default: return nil
        }
    }
}

struct KikiStatusPill: View {
    let state: PermissionState
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).kframe(width: 6, height: 6)
            Text(text).kfont(11, .semibold, design: .rounded)
        }
        .foregroundStyle(color)
        .kpadding(.horizontal, 9)
        .kframe(height: 22)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(0.22)))
        .fixedSize()
        .accessibilityLabel("Status: \(text)")
    }
    private var text: String {
        switch state {
        case .granted: return "Granted"
        case .notDetermined: return "Not yet"
        case .denied: return "Denied"
        case .needsAppRunning: return "App not open"
        case .unavailable: return "Not installed"
        }
    }
    private var color: Color {
        switch state {
        case .granted: return Kiki.green
        case .notDetermined: return Kiki.amber
        case .denied: return Kiki.red
        case .needsAppRunning: return Kiki.blue
        case .unavailable: return Kiki.gray
        }
    }
}

/// One permission: icon, plain-English why, live status and the one button that moves it forward.
struct KikiPermissionCard: View {
    let kind: PermissionKind
    let state: PermissionState
    /// Settings shows which pages use it and what stops working without it; the tour keeps it short.
    var showsDetail = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.kikiColumns) private var columns

    var body: some View {
        // Side by side, the cards of a row line up along the top.
        HStack(alignment: columns > 1 ? .top : .center, spacing: 14) {
            KikiIcon(symbol: kind.symbol, size: 22)
                .foregroundStyle(state == .unavailable ? Kiki.ink3 : Kiki.ink)
                .kframe(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 4) {
                // The tag goes under the name when a narrow card can't hold them side by side.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) { title.fixedSize(); tag }
                    VStack(alignment: .leading, spacing: 4) { title; tag }
                }
                Text(kind.reason)
                    .kfont(12).foregroundStyle(Kiki.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if showsDetail {
                    Text(state == .granted ? "Used by \(kind.usedBy)." : "Used by \(kind.usedBy). \(kind.withoutIt)")
                        .kfont(11).foregroundStyle(Kiki.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let hint = kind.hint(for: state) {
                    Text(hint).kfont(11).foregroundStyle(Kiki.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                KikiStatusPill(state: state)
                button
            }
        }
        .kpadding(.horizontal, 15).kpadding(.vertical, 13)
        // In two columns a row's cards share a height.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .kikiGlass(radius: 16, opacity: state == .granted || state == .unavailable ? 0.56 : 0.74)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(kind.title), \(state.label)")
    }

    private var title: some View {
        Text(kind.title).kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var tag: some View {
        Text(kind.isOptional ? "Optional" : kind.paneName)
            .kfont(10, .semibold, design: .rounded)
            .foregroundStyle(Kiki.ink3)
            .kpadding(.horizontal, 6).kpadding(.vertical, 2)
            .background(Capsule().fill(Kiki.ink.opacity(0.06)))
            .fixedSize()
    }

    @ViewBuilder private var button: some View {
        switch state {
        case .notDetermined:
            Button("Allow", action: action).buttonStyle(KikiPrimaryButton(compact: true))
                .help("Shows the macOS permission prompt")
                .accessibilityLabel("Allow \(kind.title)")
                .accessibilityHint("Shows the macOS permission prompt")
        case .denied:
            Button("Open System Settings", action: action).buttonStyle(KikiSecondaryButton(compact: true)).fixedSize()
                .help("Opens Privacy & Security › \(kind.paneName)")
                .accessibilityLabel("Open System Settings for \(kind.title)")
        case .needsAppRunning:
            Button("Open \(kind.targetAppName ?? "the app")", action: action).buttonStyle(KikiSecondaryButton(compact: true))
                .help("macOS can only ask while \(kind.targetAppName ?? "the app") is open")
        case .granted:
            Image(systemName: "checkmark.circle.fill").kfont(18).foregroundStyle(Kiki.green)
                .accessibilityHidden(true)
        case .unavailable:
            EmptyView()
        }
    }
}

/// "3 of 5 allowed" with a progress bar.
struct KikiPermissionProgress: View {
    let granted: Int
    let total: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(granted == total ? "All set - everything you picked is allowed" : "\(granted) of \(total) allowed")
                    .kfont(13, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                    .contentTransition(.numericText())
                Spacer()
                Text("Updates live").kfont(11, .medium).foregroundStyle(Kiki.ink3)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kiki.ink.opacity(0.08))
                    Capsule().fill(granted == total ? AnyShapeStyle(Kiki.green) : AnyShapeStyle(Kiki.sun))
                        .frame(width: total == 0 ? 0 : max(8, g.size.width * CGFloat(granted) / CGFloat(total)))
                }
            }
            .kframe(height: 7)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: granted)
        .accessibilityElement(children: .combine)
    }
}

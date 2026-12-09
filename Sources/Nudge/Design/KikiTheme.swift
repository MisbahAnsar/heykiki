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

    /// Sunrise gradient used for accents (wordmark highlight, progress).
    static let sunrise = LinearGradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.20), Color(red: 1.0, green: 0.42, blue: 0.38)],
                                        startPoint: .leading, endPoint: .trailing)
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
    static let primaryTop = dynamic(light: rgb(0.20, 0.21, 0.25), dark: rgb(1, 1, 1))
    static let primaryBottom = dynamic(light: rgb(0.07, 0.08, 0.11), dark: rgb(0.86, 0.87, 0.90))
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

    var colors: [Color] {
        switch self {
        case .green: return [Color(red: 0.35, green: 0.85, blue: 0.48), Color(red: 0.10, green: 0.62, blue: 0.36)]
        case .orange: return [Color(red: 1.0, green: 0.70, blue: 0.30), Color(red: 0.98, green: 0.45, blue: 0.12)]
        case .blue: return [Color(red: 0.40, green: 0.68, blue: 1.0), Color(red: 0.16, green: 0.42, blue: 0.93)]
        case .pink: return [Color(red: 1.0, green: 0.52, blue: 0.70), Color(red: 0.93, green: 0.25, blue: 0.50)]
        case .purple: return [Color(red: 0.70, green: 0.55, blue: 1.0), Color(red: 0.48, green: 0.30, blue: 0.92)]
        case .red: return [Color(red: 1.0, green: 0.50, blue: 0.42), Color(red: 0.90, green: 0.24, blue: 0.22)]
        case .teal: return [Color(red: 0.30, green: 0.85, blue: 0.80), Color(red: 0.06, green: 0.60, blue: 0.62)]
        case .yellow: return [Color(red: 1.0, green: 0.85, blue: 0.30), Color(red: 0.96, green: 0.64, blue: 0.08)]
        case .sky: return [Color(red: 0.45, green: 0.80, blue: 1.0), Color(red: 0.20, green: 0.58, blue: 0.95)]
        case .gray: return [Color(red: 0.70, green: 0.72, blue: 0.76), Color(red: 0.48, green: 0.50, blue: 0.55)]
        case .ink: return [Color(red: 0.25, green: 0.27, blue: 0.32), Color(red: 0.06, green: 0.07, blue: 0.09)]
        }
    }
}

/// A colorful rounded icon tile (white SF Symbol on a gradient), like app icons in System Settings.
struct KikiIconTile: View {
    let symbol: String
    var tint: KikiTint = .blue
    var size: CGFloat = 36
    var dimmed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(LinearGradient(colors: tint.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
            .shadow(color: (tint.colors.last ?? .black).opacity(dimmed ? 0 : 0.30), radius: 5, y: 2.5)
            .saturation(dimmed ? 0.15 : 1)
            .opacity(dimmed ? 0.6 : 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

struct KikiPrimaryButton: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Kiki.onPrimary)
            .padding(.horizontal, compact ? 14 : 20)
            .frame(height: compact ? 28 : 38)
            .background(
                Capsule().fill(LinearGradient(colors: [Kiki.primaryTop, Kiki.primaryBottom], startPoint: .top, endPoint: .bottom))
                    .opacity(configuration.isPressed ? 0.78 : 1)
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
            .shadow(color: Color.black.opacity(0.22), radius: compact ? 4 : 8, y: compact ? 2 : 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct KikiSecondaryButton: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Kiki.ink)
            .padding(.horizontal, compact ? 13 : 18)
            .frame(height: compact ? 28 : 38)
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
                .font(.system(size: 12, weight: .semibold, design: .rounded))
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

    var body: some View {
        switch style {
        case .tile:
            ghostShape(Color.white)
                .frame(width: size * 0.62, height: size * 0.62)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Kiki.night))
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
        }
    }

    /// The System Settings › Privacy & Security pane macOS lists this under.
    var paneName: String {
        switch self {
        case .automationSpotify, .automationMusic, .automationBrave: return "Automation"
        case .accessibility: return "Accessibility"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .calendar: return "Calendars"
        case .bluetooth: return "Bluetooth"
        case .notifications: return "Notifications"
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
}

struct KikiStatusPill: View {
    let state: PermissionState
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(height: 22)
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

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            KikiIconTile(symbol: kind.symbol, tint: kind.tint, size: 40, dimmed: state == .unavailable)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(kind.title).font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                    Text(kind.isOptional ? "Optional" : kind.paneName)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Kiki.ink3)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Kiki.ink.opacity(0.06)))
                }
                Text(kind.reason)
                    .font(.system(size: 12)).foregroundStyle(Kiki.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if showsDetail {
                    Text(state == .granted ? "Used by \(kind.usedBy)." : "Used by \(kind.usedBy). \(kind.withoutIt)")
                        .font(.system(size: 11)).foregroundStyle(Kiki.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let hint {
                    Text(hint).font(.system(size: 11)).foregroundStyle(Kiki.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                KikiStatusPill(state: state)
                button
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 13)
        .kikiGlass(radius: 16, opacity: state == .granted || state == .unavailable ? 0.56 : 0.74)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(kind.title), \(state.label)")
    }

    @ViewBuilder private var button: some View {
        switch state {
        case .notDetermined:
            Button("Allow", action: action).buttonStyle(KikiPrimaryButton(compact: true))
                .help("Shows the macOS permission prompt")
                .accessibilityLabel("Allow \(kind.title)")
                .accessibilityHint("Shows the macOS permission prompt")
        case .denied:
            Button("Open System Settings", action: action).buttonStyle(KikiSecondaryButton(compact: true))
                .help("Opens Privacy & Security › \(kind.paneName)")
                .accessibilityLabel("Open System Settings for \(kind.title)")
        case .needsAppRunning:
            Button("Open \(kind.targetAppName ?? "the app")", action: action).buttonStyle(KikiSecondaryButton(compact: true))
                .help("macOS can only ask while \(kind.targetAppName ?? "the app") is open")
        case .granted:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Kiki.green)
                .accessibilityHidden(true)
        case .unavailable:
            EmptyView()
        }
    }

    private var hint: String? {
        switch state {
        case .denied: return "It's switched off for HeyKiki in System Settings › Privacy & Security › \(kind.paneName). Flip it on there."
        case .needsAppRunning: return "Open \(kind.targetAppName ?? "the app") once, then tap Allow here."
        case .unavailable: return "\(kind.targetAppName ?? "This app") isn't installed on this Mac, so nothing is needed."
        case .notDetermined where kind == .accessibility: return "macOS opens Privacy & Security › Accessibility. Switch HeyKiki on there."
        default: return nil
        }
    }
}

/// "3 of 5 allowed" with a sunrise progress bar.
struct KikiPermissionProgress: View {
    let granted: Int
    let total: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(granted == total ? "All set - everything you picked is allowed" : "\(granted) of \(total) allowed")
                    .font(Kiki.heading(13)).foregroundStyle(Kiki.ink)
                    .contentTransition(.numericText())
                Spacer()
                Text("Updates live").font(.system(size: 11, weight: .medium)).foregroundStyle(Kiki.ink3)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kiki.ink.opacity(0.08))
                    Capsule().fill(granted == total ? AnyShapeStyle(Kiki.green) : AnyShapeStyle(Kiki.sunrise))
                        .frame(width: total == 0 ? 0 : max(8, g.size.width * CGFloat(granted) / CGFloat(total)))
                }
            }
            .frame(height: 7)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: granted)
        .accessibilityElement(children: .combine)
    }
}

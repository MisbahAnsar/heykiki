import SwiftUI
import AppKit
import NudgeCore

// MARK: - HeyKiki "sky" design system
// Bright, warm and airy: a soft-focus sky & meadow photo with a sunlit bloom, frosted-glass cards,
// SF Rounded headings and clear black pill buttons. Used by the welcome tour and Settings.
// (The Island itself stays black so it blends with the hardware notch.)

enum Kiki {
    static let ink = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let ink2 = Color(red: 0.25, green: 0.28, blue: 0.34)
    static let ink3 = Color(red: 0.42, green: 0.45, blue: 0.51)
    static let sun = Color(red: 0.98, green: 0.50, blue: 0.12)
    static let green = Color(red: 0.10, green: 0.60, blue: 0.34)
    static let amber = Color(red: 0.85, green: 0.50, blue: 0.02)
    static let red = Color(red: 0.86, green: 0.24, blue: 0.22)
    static let blue = Color(red: 0.16, green: 0.45, blue: 0.93)
    static let gray = Color(red: 0.45, green: 0.47, blue: 0.52)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded) }

    /// Sunrise gradient used for accents (wordmark highlight, progress).
    static let sunrise = LinearGradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.20), Color(red: 1.0, green: 0.42, blue: 0.38)],
                                        startPoint: .leading, endPoint: .trailing)
}

/// Soft-focus sky + meadow with warm bloom light. Falls back to a painted gradient if the photo is missing.
struct KikiSkyBackground: View {
    /// Extra white wash for denser screens (Settings).
    var haze: Double = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.40, green: 0.64, blue: 0.98), Color(red: 0.80, green: 0.89, blue: 0.99),
                                        Color(red: 0.60, green: 0.79, blue: 0.44)], startPoint: .top, endPoint: .bottom)
                if let img = Self.image {
                    Image(nsImage: img).resizable().interpolation(.medium).aspectRatio(contentMode: .fill)
                        .frame(width: w, height: h).clipped()
                }
                // Sunlight pouring in from the upper left (a glow, never a sun disc).
                RadialGradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.62).opacity(0.85),
                                        Color(red: 1.0, green: 0.80, blue: 0.55).opacity(0.28), .clear],
                               center: UnitPoint(x: 0.10, y: -0.08), startRadius: 0, endRadius: max(w, h) * 0.78)
                    .blendMode(.screen)
                // A peachy warmth rising from the lower right.
                RadialGradient(colors: [Color(red: 1.0, green: 0.72, blue: 0.50).opacity(0.45), .clear],
                               center: UnitPoint(x: 1.0, y: 1.05), startRadius: 0, endRadius: w * 0.62)
                    .blendMode(.softLight)
                LinearGradient(colors: [.white.opacity(0.08 + haze), .white.opacity(0.02 + haze * 0.6), .white.opacity(0.30 + haze)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    static let image: NSImage? = Bundle.main.url(forResource: "KikiSky", withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
}

/// Frosted-glass card: translucent white over the blurred sky, a bright hairline edge and a soft sky-tinted shadow.
struct KikiGlass: ViewModifier {
    var radius: CGFloat = 18
    var opacity: Double = 0.62
    var shadow = true
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(opacity)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.40)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Color(red: 0.12, green: 0.24, blue: 0.40).opacity(shadow ? 0.10 : 0), radius: 16, y: 7)
    }
}

extension View {
    func kikiGlass(radius: CGFloat = 18, opacity: Double = 0.62, shadow: Bool = true) -> some View {
        modifier(KikiGlass(radius: radius, opacity: opacity, shadow: shadow))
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
            .foregroundStyle(Color.white)
            .padding(.horizontal, compact ? 14 : 20)
            .frame(height: compact ? 28 : 38)
            .background(
                Capsule().fill(LinearGradient(colors: [Color(red: 0.20, green: 0.21, blue: 0.25), Kiki.ink], startPoint: .top, endPoint: .bottom))
                    .opacity(configuration.isPressed ? 0.78 : 1)
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
            .shadow(color: Kiki.ink.opacity(0.22), radius: compact ? 4 : 8, y: compact ? 2 : 4)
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
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.55 : 0.82)))
            .overlay(Capsule().strokeBorder(Kiki.ink.opacity(0.10)))
            .shadow(color: Color(red: 0.12, green: 0.24, blue: 0.40).opacity(0.10), radius: 4, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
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
                .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Kiki.ink))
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
                    Capsule().fill(Kiki.ink).frame(width: size * 0.44, height: size * 0.16).offset(y: -size * 0.075)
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
        case .automationBrave: return .orange
        case .accessibility: return .blue
        case .microphone: return .pink
        case .speech: return .purple
        case .calendar: return .red
        case .bluetooth: return .sky
        }
    }

    /// The System Settings › Privacy & Security pane macOS lists this under.
    var paneName: String {
        switch self {
        case .automationSpotify, .automationBrave: return "Automation"
        case .accessibility: return "Accessibility"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .calendar: return "Calendars"
        case .bluetooth: return "Bluetooth"
        }
    }

    /// App that must be running before macOS can ask (Automation only).
    var targetAppName: String? {
        switch self {
        case .automationSpotify: return "Spotify"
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
        case .granted: return "Allowed"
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
    let action: () -> Void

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
        .kikiGlass(radius: 16, opacity: state == .granted || state == .unavailable ? 0.48 : 0.72)
        .animation(.easeOut(duration: 0.2), value: state)
    }

    @ViewBuilder private var button: some View {
        switch state {
        case .notDetermined:
            Button("Allow", action: action).buttonStyle(KikiPrimaryButton(compact: true))
                .help("Shows the macOS permission prompt")
        case .denied:
            Button("Open System Settings", action: action).buttonStyle(KikiSecondaryButton(compact: true))
                .help("Opens Privacy & Security › \(kind.paneName)")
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
                Text(granted == total ? "All set — everything you picked is allowed" : "\(granted) of \(total) allowed")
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

import Foundation

/// How a saved theme string maps to the appearance every HeyKiki window should use.
/// SwiftUI `Color` built from dynamic `NSColor`s does not always refresh when only `NSApp.appearance`
/// changes, so the app also applies `preferredColorScheme` from `colorSchemeName`.
public enum ThemeAppearance: String, Sendable {
    case system, light, dark, glass

    public init(stored: String?) {
        self = ThemeAppearance(rawValue: stored ?? "") ?? .dark
    }

    /// `nil` follows macOS. Light/Dark/Glass force a scheme so Settings, the tour and the command panel update immediately.
    public var colorSchemeName: String? {
        switch self {
        case .light: return "light"
        case .dark, .glass: return "dark"
        case .system: return nil
        }
    }

    public var followsSystem: Bool { self == .system }
    public var isGlass: Bool { self == .glass }
    /// The notch fill is always black, including Glass.
    public var notchStaysBlack: Bool { true }

    /// NSAppearance name to force on `NSApp` and each window (`nil` = inherit macOS).
    public func nsAppearanceName(increaseContrast: Bool) -> String? {
        switch self {
        case .light: return increaseContrast ? "NSAppearanceNameAccessibilityHighContrastAqua" : "NSAppearanceNameAqua"
        case .dark, .glass: return increaseContrast ? "NSAppearanceNameAccessibilityHighContrastDarkAqua" : "NSAppearanceNameDarkAqua"
        case .system: return nil
        }
    }
}

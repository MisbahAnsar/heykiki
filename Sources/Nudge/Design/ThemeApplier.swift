import AppKit
import SwiftUI
import NudgeCore

/// Applies a theme to `NSApp` and every window. SwiftUI `Color` built from a dynamic `NSColor` does not
/// always refresh when only `NSApp.appearance` changes, so each window also gets `appearance` set
/// (the Island panel stays dark Aqua so the notch stays black).
enum ThemeApplier {
    static func apply(_ theme: NudgePreferences.ThemeChoice) {
        NSApp.appearance = theme.appearance
        for w in NSApp.windows {
            if w is IslandPanel {
                w.appearance = NSAppearance(named: .darkAqua)
            } else {
                w.appearance = theme.appearance
            }
        }
    }
}

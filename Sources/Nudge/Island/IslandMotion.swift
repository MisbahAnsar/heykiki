import SwiftUI

/// The Island's shared animation curves (contract 5.3). Size and content changes use the same curve, so the shape and
/// what's inside it move together. Every curve falls back to a short ease under Reduce Motion (`reduceMotion: true`).
enum IslandMotion {
    /// The Island grows or changes kind (closed → listening → thinking → answer, expand, Show more).
    static func morph(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.38, dampingFraction: 0.78, blendDuration: 0.08)
    }

    /// The Island shrinks back (collapse, dismiss).
    static func settle(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.32, dampingFraction: 0.88, blendDuration: 0.08)
    }

    /// Content inside a card that keeps its size (text replaced, a button appears, a stage label changes).
    static func content(reduceMotion: Bool) -> Animation {
        .easeInOut(duration: reduceMotion ? 0.12 : 0.22)
    }

    /// A same-kind update that resizes the card (a new answer replacing the last one, a transcript growing).
    static func resize(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86, blendDuration: 0.06)
    }

    /// Command panel open/close: a visible morph out of the notch, not a snap.
    static func panel(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.22) : .spring(response: 0.48, dampingFraction: 0.84, blendDuration: 0.12)
    }
}

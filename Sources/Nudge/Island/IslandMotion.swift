import SwiftUI
import NudgeCore

/// The Island's shared animation curves (contract 5.3). Every change of the Island's size or corners runs on `morph`
/// (growing) or `settle` (shrinking); `IslandRootView` applies them to the whole silhouette in one place. Every curve
/// falls back to a short ease under Reduce Motion (`reduceMotion: true`).
enum IslandMotion {
    /// The Island grows or changes kind (closed → listening → thinking → answer, expand, Show more).
    static func morph(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: IslandMorphTiming.reducedFade)
            : .spring(response: IslandMorphTiming.openResponse, dampingFraction: IslandMorphTiming.damping)
    }

    /// The Island shrinks back (collapse, dismiss). Starts a beat late so the content can fade out first.
    static func settle(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: IslandMorphTiming.reducedFade)
            : .spring(response: IslandMorphTiming.closeResponse, dampingFraction: IslandMorphTiming.damping)
                .delay(IslandMorphTiming.closeDelay)
    }

    /// Content inside a card that keeps its size (text replaced, a button appears, a stage label changes).
    static func content(reduceMotion: Bool) -> Animation {
        .easeInOut(duration: reduceMotion ? 0.12 : 0.22)
    }

    /// A same-kind update that resizes the card (a new answer replacing the last one, a transcript growing).
    static func resize(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: IslandMorphTiming.damping)
    }
}

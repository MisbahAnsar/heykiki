import SwiftUI
import NudgeCore

// The silhouette itself is `IslandShape` in NudgeCore (NotchShape.swift), where the self-test can check it.

extension AnyTransition {
    /// What's inside the Island: the old content fades out at once, the new one fades in once the shape is mostly there.
    /// Opacity only, so nothing inside moves or scales against the morph.
    static func islandContent(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: IslandMorphTiming.reducedFade)) }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: IslandMorphTiming.contentFadeIn)
                .delay(IslandMorphTiming.contentFadeInDelay)),
            removal: .opacity.animation(.easeOut(duration: IslandMorphTiming.contentFadeOut)))
    }
}

extension IslandEdge {
    /// Where an Island anchored to this edge scales and fades from.
    var unitPoint: UnitPoint {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    /// Keeps content pinned to that edge while the Island around it changes size.
    var alignment: Alignment {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }
}

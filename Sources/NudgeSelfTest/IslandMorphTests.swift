import SwiftUI
import NudgeCore

/// The open / close morph: one path structure in every state, every corner value animatable, springs without bounce.
func islandMorphTests() {
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)

    func elements(_ path: Path) -> [String] {
        var out: [String] = []
        path.forEach { e in
            switch e {
            case .move: out.append("move")
            case .line: out.append("line")
            case .quadCurve: out.append("quad")
            case .curve: out.append("curve")
            case .closeSubpath: out.append("close")
            }
        }
        return out
    }
    let structure = ["move", "curve", "line", "curve", "line", "curve", "line", "curve", "close"]
    func outline(_ l: IslandLayout) -> Path { IslandShape(l).path(in: CGRect(origin: .zero, size: l.size)) }
    func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    let contents: [IslandContentKind] = [.idle, .idleLive, .media, .mediaBump, .looking, .assistant, .aiSession, .aiApproval, .timer, .notice, .commandPanel]
    for style in IslandStyle.allCases {
        func layout(_ p: IslandPresentation, _ c: IslandContentKind) -> IslandLayout {
            IslandGeometry.layout(presentation: p, content: c, notch: notch, style: style, floatingTopOffset: 40)
        }
        let closed = layout(.compact, .idle), open = layout(.expanded, .commandPanel)
        check(elements(outline(closed)) == structure && elements(outline(open)) == structure,
              "morph: closed and open paths have the same structure (\(style))")
        for p in [IslandPresentation.compact, .hovered, .expanded] {
            for c in contents {
                let l = layout(p, c)
                check(elements(outline(l)) == structure, "morph: path structure (\(style), \(p), \(c))")
                check(matches(outline(l).boundingRect, CGRect(origin: .zero, size: l.size)),
                      "morph: the outline fills exactly the animated frame (\(style), \(p), \(c))")
            }
        }
        // Part-way through the morph it is still the same path, between the two sizes.
        var mid = IslandShape(closed)
        var data = IslandShape(open).animatableData
        data -= mid.animatableData
        data.scale(by: 0.5)
        data += mid.animatableData
        mid.animatableData = data
        let size = CGSize(width: (closed.size.width + open.size.width) / 2, height: (closed.size.height + open.size.height) / 2)
        check(elements(mid.path(in: CGRect(origin: .zero, size: size))) == structure, "morph: halfway path structure (\(style))")
        check(abs(mid.bottomRadius - (closed.bottomRadius + open.bottomRadius) / 2) < 0.01
              && abs(mid.topRadius - (closed.topRadius + open.topRadius) / 2) < 0.01
              && abs(mid.earRadius - (closed.earRadius + open.earRadius) / 2) < 0.01, "morph: corners and ears interpolate (\(style))")
        check(style == .attached ? (closed.earRadius > 0 && open.earRadius > closed.earRadius) : (closed.earRadius == 0 && open.earRadius == 0),
              "morph: only the attached notch has ears, and they grow as it opens (\(style))")
    }

    // Degenerate sizes keep the structure too (a path that disappears can't be interpolated).
    let any = IslandShape(topRadius: 20, bottomRadius: 20, earRadius: 10)
    check(elements(any.path(in: .zero)) == structure && elements(any.path(in: CGRect(x: 0, y: 0, width: 1, height: 1))) == structure,
          "morph: degenerate sizes keep the structure")

    // animatableData covers every stored value of the shape (width and height come from the animated frame).
    let from = IslandShape(topRadius: 1, bottomRadius: 2, earRadius: 3)
    let to = IslandShape(topRadius: 10, bottomRadius: 20, earRadius: 30)
    var moved = from
    moved.animatableData = to.animatableData
    check(moved == to, "morph: animatableData carries every value")
    check(Mirror(reflecting: from).children.count == 3,
          "morph: a new shape property must be added to animatableData and to this test")

    // Attached is flush with the screen edge; free-standing styles round all four corners.
    let attached = IslandGeometry.layout(presentation: .expanded, content: .commandPanel, notch: notch, style: .attached, floatingTopOffset: 0)
    let floating = IslandGeometry.layout(presentation: .expanded, content: .commandPanel, notch: notch, style: .floating, floatingTopOffset: 40)
    check(attached.topRadius == 0 && floating.topRadius == floating.bottomRadius, "morph: top corners per placement")

    // One clean motion.
    check(IslandMorphTiming.damping >= 0.95 && IslandMorphTiming.damping <= 1, "morph: no visible bounce")
    check(IslandMorphTiming.openResponse >= 0.35 && IslandMorphTiming.openResponse <= 0.45, "morph: opens in about 0.4 s")
    check(IslandMorphTiming.closeResponse + IslandMorphTiming.closeDelay < IslandMorphTiming.openResponse, "morph: closes a little faster")
    check(IslandMorphTiming.contentFadeInDelay >= IslandMorphTiming.openResponse * 0.4, "morph: content waits for the shape")
    check(IslandMorphTiming.contentFadeOut <= 0.12, "morph: content leaves first")
}

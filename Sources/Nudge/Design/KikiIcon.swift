import SwiftUI
import NudgeCore

/// One of HeyKiki's line icons (`IconArt`), with its soft second tone, in the current foreground colour.
/// Takes the SF Symbol name the models carry; a name with no drawing falls back to the system symbol.
struct KikiIcon: View {
    let symbol: String
    var size: CGFloat = 18
    /// Line weight on the 24-point grid.
    var weight: CGFloat = 1.75
    @Environment(\.uiScale) private var uiScale

    var body: some View {
        let size = size * uiScale
        return Group {
            if let art = IconArt.named(symbol) {
                let scale = CGAffineTransform(scaleX: size / IconArt.grid, y: size / IconArt.grid)
                ZStack {
                    Path(IconArt.path(art.tone)).applying(scale).fill(style: FillStyle(eoFill: true)).opacity(0.2)
                    Path(IconArt.path(art.lines)).applying(scale)
                        .stroke(style: StrokeStyle(lineWidth: weight * size / IconArt.grid, lineCap: .round, lineJoin: .round))
                    Path(IconArt.path(art.solid)).applying(scale).fill()
                }
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.8, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

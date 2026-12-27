import Foundation
import CoreGraphics

/// Sides/positions a window can snap to on the current screen.
public enum WindowSnapSide: String, Equatable, Sendable {
    case left, right, top, bottom, maximize, center

    public var spokenConfirmation: String {
        switch self {
        case .left: return "Snapped the window to the left."
        case .right: return "Snapped the window to the right."
        case .top: return "Snapped the window to the top."
        case .bottom: return "Snapped the window to the bottom."
        case .maximize: return "Maximized the window."
        case .center: return "Centered the window."
        }
    }
}

/// Parses spoken/typed window-snapping commands and computes target frames.
public enum WindowSnapCommand {
    public static func parse(_ raw: String) -> WindowSnapSide? {
        let q = raw.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .joined(separator: " ")
        guard !q.isEmpty else { return nil }
        let stripped = q.replacingOccurrences(
            of: #"^(hey kiki |kiki )?(please )?(can you |could you )?"#,
            with: "",
            options: .regularExpression
        )
        switch stripped {
        case "snap left", "snap window left", "snap this window left", "left half", "move window left", "tile left", "put window on the left":
            return .left
        case "snap right", "snap window right", "snap this window right", "right half", "move window right", "tile right", "put window on the right":
            return .right
        case "snap top", "snap window top", "top half":
            return .top
        case "snap bottom", "snap window bottom", "bottom half":
            return .bottom
        case "maximize", "maximize window", "maximize this window", "maximise", "maximise window", "fill screen", "full size window":
            return .maximize
        case "center window", "center this window", "centre window", "centre this window":
            return .center
        default:
            return nil
        }
    }

    /// Computes the target frame inside visibleFrame (top-left origin / Quartz coordinates).
    public static func targetFrame(side: WindowSnapSide, visibleFrame: CGRect) -> CGRect {
        let x = visibleFrame.origin.x
        let y = visibleFrame.origin.y
        let w = visibleFrame.width
        let h = visibleFrame.height
        switch side {
        case .left:
            return CGRect(x: x, y: y, width: floor(w / 2), height: h)
        case .right:
            let half = floor(w / 2)
            return CGRect(x: x + half, y: y, width: w - half, height: h)
        case .top:
            return CGRect(x: x, y: y, width: w, height: floor(h / 2))
        case .bottom:
            let half = floor(h / 2)
            return CGRect(x: x, y: y + half, width: w, height: h - half)
        case .maximize:
            return visibleFrame
        case .center:
            let cw = floor(w * 0.72)
            let ch = floor(h * 0.78)
            return CGRect(x: x + floor((w - cw) / 2), y: y + floor((h - ch) / 2), width: cw, height: ch)
        }
    }
}

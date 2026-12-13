import CoreGraphics
import Foundation

/// HeyKiki's own line icons, on a 24-point grid, in the same style as the website's (website/components/Icons.tsx).
/// Each is looked up by the SF Symbol name the models already carry, so a symbol without a drawing still shows
/// the system one. Pure, so the self-test can check that every icon the app asks for exists and fits its grid.
///
/// Several outlines follow Lucide (https://lucide.dev). Lucide is ISC licensed: Copyright (c) Lucide Contributors.
/// Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby
/// granted, provided that this copyright notice and this permission notice appear in all copies.
public struct IconArt: Sendable {
    public enum Shape: Sendable {
        /// SVG path data.
        case d(String)
        case circle(CGFloat, CGFloat, CGFloat)
        /// x, y, width, height, corner radius.
        case rect(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
    }

    /// Outlines, drawn with a round-ended line.
    public let lines: [Shape]
    /// The soft second tone behind the lines (filled even-odd, so a shape inside another cuts a hole).
    public let tone: [Shape]
    /// Small details filled in full.
    public let solid: [Shape]

    public static let grid: CGFloat = 24

    private init(_ lines: [Shape], tone: [Shape] = [], solid: [Shape] = []) {
        self.lines = lines
        self.tone = tone
        self.solid = solid
    }

    public static func path(_ shapes: [Shape]) -> CGPath {
        let out = CGMutablePath()
        for shape in shapes {
            switch shape {
            case .d(let d): out.addPath(SVGPath.parse(d))
            case .circle(let x, let y, let r): out.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            case .rect(let x, let y, let w, let h, let r):
                out.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r)
            }
        }
        return out
    }

    public static func named(_ symbol: String) -> IconArt? { all[symbol] }

    // MARK: Drawings

    private static let gear = "M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"
    private static let shield = "M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1Z"
    private static let bolt = "M4 14a1 1 0 0 1-.78-1.63l9.9-10.2a.5.5 0 0 1 .86.46l-1.92 6.02A1 1 0 0 0 13 10h7a1 1 0 0 1 .78 1.63l-9.9 10.2a.5.5 0 0 1-.86-.46l1.92-6.02A1 1 0 0 0 11 14z"
    private static let bellBody = "M3.26 15.33A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.67C19.41 13.96 18 12.5 18 8a6 6 0 0 0-12 0c0 4.5-1.41 5.96-2.74 7.33"
    private static let bellClapper = "M10.27 21a2 2 0 0 0 3.46 0"
    private static let speaker = "M11 4.7a.7.7 0 0 0-1.2-.5L6.4 7.6a1.4 1.4 0 0 1-1 .4H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.4a1.4 1.4 0 0 1 1 .4l3.4 3.4a.7.7 0 0 0 1.2-.5z"
    private static let flame = "M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.38-.5-2-1-3-1.07-2.14-.22-4.05 2-6 .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.15.43-2.29 1-3a2.5 2.5 0 0 0 2.5 2.5z"
    private static let folder = "M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"
    private static let moon = "M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"
    private static let seal = "M3.85 8.62a4 4 0 0 1 4.78-4.77 4 4 0 0 1 6.74 0 4 4 0 0 1 4.78 4.78 4 4 0 0 1 0 6.74 4 4 0 0 1-4.77 4.78 4 4 0 0 1-6.75 0 4 4 0 0 1-4.78-4.77 4 4 0 0 1 0-6.76Z"
    private static let star = "M11 3l1.9 5.6L18.5 10.5l-5.6 1.9L11 18l-1.9-5.6L3.5 10.5l5.6-1.9Z"
    private static let smallStar = "M18.5 15l.8 2.2 2.2.8-2.2.8-.8 2.2-.8-2.2-2.2-.8 2.2-.8Z"
    private static let keys = "M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8"

    private static let all: [String: IconArt] = {
        var icons: [String: IconArt] = [
            "gearshape.fill": IconArt([.d(gear), .circle(12, 12, 3)], tone: [.d(gear), .circle(12, 12, 3)]),
            // A screen with the notch at the top.
            "capsule.fill": IconArt([.rect(3, 4, 18, 16, 3.5)], tone: [.rect(3, 4, 18, 16, 3.5)],
                                    solid: [.d("M8 4h8v1.5a2.5 2.5 0 0 1-2.5 2.5h-3A2.5 2.5 0 0 1 8 5.5Z")]),
            "square.stack.3d.up.fill": IconArt([.d("M12 2.5 2.5 7.25 12 12l9.5-4.75Z"), .d("m2.5 12 9.5 4.75L21.5 12"),
                                                .d("m2.5 16.75 9.5 4.75 9.5-4.75")],
                                               tone: [.d("M12 2.5 2.5 7.25 12 12l9.5-4.75Z")]),
            "music.note": IconArt([.d("M9 18V5l11-2v13"), .circle(6, 18, 3), .circle(17, 16, 3)],
                                  tone: [.circle(6, 18, 3), .circle(17, 16, 3)]),
            "hand.raised.fill": IconArt([.d(shield), .d("m9 11.75 2.2 2.2 4-4.2")], tone: [.d(shield)]),
            "waveform": IconArt([.d("M2.5 10.5v3M6.3 7v10M10.1 3v18M13.9 8v8M17.7 5.5v13M21.5 10.5v3")]),
            "ear.fill": IconArt([.d("M6 8.5a6.5 6.5 0 1 1 13 0c0 6-6 6-6 10a3.5 3.5 0 1 1-7 0"),
                                 .d("M15 8.5a2.5 2.5 0 0 0-5 0v1a2 2 0 1 1 0 4")]),
            "sparkles": IconArt([.d(star), .d(smallStar)], tone: [.d(star)]),
            "bolt.fill": IconArt([.d(bolt)], tone: [.d(bolt)]),
            "questionmark.bubble.fill": IconArt([.d("M7.9 20A9 9 0 1 0 4 16.1L2 22Z"), .d("M9.1 9.2a3 3 0 0 1 5.8 1c0 2-2.9 2.6-2.9 3.3"),
                                                 .d("M12 16.8h.01")], tone: [.d("M7.9 20A9 9 0 1 0 4 16.1L2 22Z")]),
            "info.circle.fill": IconArt([.circle(12, 12, 9.5), .d("M12 16.5V11M12 7.75h.01")], tone: [.circle(12, 12, 9.5)]),

            "mic.fill": IconArt([.rect(9, 2.5, 6, 12, 3), .d("M19 10.5v1a7 7 0 0 1-14 0v-1"), .d("M12 18.5v3")],
                                tone: [.rect(9, 2.5, 6, 12, 3)]),
            "accessibility": IconArt([.circle(12, 12, 9.5), .d("M7 9.5l5 1.2 5-1.2"), .d("M12 10.7v3.6l-2.4 4M12 14.3l2.4 4")],
                                     tone: [.circle(12, 12, 9.5)], solid: [.circle(12, 6.8, 1.4)]),
            "music.note.list": IconArt([.d("M21 15.5V5"), .circle(18.5, 16, 2.5), .d("M3 6h13M3 12h10M3 18h9")],
                                       tone: [.circle(18.5, 16, 2.5)]),
            "globe": IconArt([.circle(12, 12, 9.5), .d("M12 2.5a14 14 0 0 0 0 19 14 14 0 0 0 0-19"), .d("M2.5 12h19")],
                             tone: [.circle(12, 12, 9.5)]),
            "bell.fill": IconArt([.d(bellBody), .d(bellClapper)], tone: [.d(bellBody + "Z")]),
            "bell.badge.fill": IconArt([.d("M13.9 2.31A6 6 0 0 0 6 8c0 4.5-1.41 5.96-2.74 7.33A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.67 9 9 0 0 1-.59-.67"),
                                        .d(bellClapper)], solid: [.circle(18, 7.5, 3.2)]),
            "calendar": IconArt([.rect(3, 4.5, 18, 17, 3.5), .d("M3 10h18M8 2.5v4M16 2.5v4")],
                                tone: [.d("M3 10V8a3.5 3.5 0 0 1 3.5-3.5h11A3.5 3.5 0 0 1 21 8v2Z")]),
            "headphones": IconArt([.d("M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a9 9 0 0 1 18 0v7a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3")],
                                  tone: [.d("M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"),
                                         .d("M21 14h-3a2 2 0 0 0-2 2v3a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2Z")]),
            "timer": IconArt([.circle(12, 14, 8), .d("M10 2.5h4M12 14l3-3")], tone: [.circle(12, 14, 8)]),
            "battery.75percent": IconArt([.rect(2, 7, 17, 10, 3), .d("M22 11v2"), .d("M6 10.5v3M9.5 10.5v3M13 10.5v3")],
                                         tone: [.rect(2, 7, 17, 10, 3)]),
            "battery.25": IconArt([.rect(2, 7, 17, 10, 3), .d("M22 11v2"), .d("M6 10.5v3")], tone: [.rect(2, 7, 17, 10, 3)]),
            "arrow.down.circle.fill": IconArt([.d("M12 3v12M7 10.5l5 5 5-5"), .d("M3.5 16v2.5a2.5 2.5 0 0 0 2.5 2.5h12a2.5 2.5 0 0 0 2.5-2.5V16")]),
            "doc.on.clipboard.fill": IconArt([.rect(8, 2.5, 8, 4, 1.5),
                                              .d("M16 4.5h1.5A2.5 2.5 0 0 1 20 7v12a2.5 2.5 0 0 1-2.5 2.5h-11A2.5 2.5 0 0 1 4 19V7a2.5 2.5 0 0 1 2.5-2.5H8"),
                                              .d("M8.5 12h7M8.5 16h4.5")], tone: [.rect(4, 4.5, 16, 17, 2.5)]),
            "speaker.wave.2.fill": IconArt([.d(speaker), .d("M16 9a5 5 0 0 1 0 6M19.4 18.4a9 9 0 0 0 0-12.8")], tone: [.d(speaker)]),
            "folder.fill": IconArt([.d(folder)], tone: [.d(folder)]),
            "lock.fill": IconArt([.rect(4, 10.5, 16, 11, 3), .d("M8 10.5V7a4 4 0 0 1 8 0v3.5"), .d("M12 15v2")],
                                 tone: [.rect(4, 10.5, 16, 11, 3)]),
            "power": IconArt([.d("M12 3v9"), .d("M18.4 6.6a9 9 0 1 1-12.8 0")]),

            "sunrise.fill": IconArt([.d("M12 10V3M8.5 6 12 2.5 15.5 6"), .d("m5 11 1.4 1.4M19 11l-1.4 1.4M2 18h2M20 18h2M2.5 21.5h19"),
                                     .d("M16 18a4 4 0 0 0-8 0")], tone: [.d("M8 18a4 4 0 0 1 8 0Z")]),
            "checklist": IconArt([.d("m3 17 2 2 4-4M3 7l2 2 4-4"), .d("M13 6h8M13 12h8M13 18h8")]),
            "moon.stars.fill": IconArt([.d(moon), .d("M19 3v4M21 5h-4")], tone: [.d(moon)]),
            "flame.fill": IconArt([.d(flame)], tone: [.d(flame)]),
            "calendar.badge.clock": IconArt([.d("M20 9V7a2.5 2.5 0 0 0-2.5-2.5h-12A2.5 2.5 0 0 0 3 7v12.5A2.5 2.5 0 0 0 5.5 22H8"),
                                             .d("M15.5 2.5v4M7.5 2.5v4M3 10h6"), .circle(16, 16, 5.5), .d("M16 13.8V16l1.6 1")],
                                            tone: [.circle(16, 16, 5.5)]),
            "arrowshape.turn.up.left.fill": IconArt([.d("M9 17l-5-5 5-5"), .d("M4 12h11a5 5 0 0 1 5 5v2")]),

            "bubble.left.and.text.bubble.right.fill": IconArt([.d("M14 9a2 2 0 0 1-2 2H6l-4 4V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2z"),
                                                               .d("M18 9h2a2 2 0 0 1 2 2v11l-4-4h-6a2 2 0 0 1-2-2v-1")],
                                                              tone: [.d("M14 9a2 2 0 0 1-2 2H6l-4 4V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2z")]),
            "text.cursor": IconArt([.d("M17 21.5h-1a4 4 0 0 1-4-4v-11a4 4 0 0 1 4-4h1"), .d("M7 21.5h1a4 4 0 0 0 4-4M7 2.5h1a4 4 0 0 1 4 4"), .d("M9.5 12h5")]),
            "keyboard.fill": IconArt([.rect(2, 5, 20, 14, 3), .d(keys)], tone: [.rect(2, 5, 20, 14, 3)]),
            "slider.horizontal.3": IconArt([.d("M3 6h7.5M15.5 6H21M3 12h3.5M11.5 12H21M3 18h9.5M17.5 18H21"),
                                            .circle(13, 6, 2.5), .circle(9, 12, 2.5), .circle(15, 18, 2.5)]),
            "sun.max.fill": IconArt([.circle(12, 12, 4), .d("M12 2v2.5M12 19.5V22M4.9 4.9l1.8 1.8M17.3 17.3l1.8 1.8M2 12h2.5M19.5 12H22M6.7 17.3l-1.8 1.8M19.1 4.9l-1.8 1.8")],
                                    tone: [.circle(12, 12, 4)]),

            "play.fill": IconArt([], solid: [.d("M7 5.2a1.2 1.2 0 0 1 1.83-1.02l11 6.8a1.2 1.2 0 0 1 0 2.04l-11 6.8A1.2 1.2 0 0 1 7 18.8Z")]),
            "sparkle": IconArt([.d("M12 3l2.1 6.9L21 12l-6.9 2.1L12 21l-2.1-6.9L3 12l6.9-2.1Z")],
                               tone: [.d("M12 3l2.1 6.9L21 12l-6.9 2.1L12 21l-2.1-6.9L3 12l6.9-2.1Z")]),
            "square.grid.2x2.fill": IconArt([.rect(3, 3, 7.5, 7.5, 2), .rect(13.5, 3, 7.5, 7.5, 2), .rect(3, 13.5, 7.5, 7.5, 2), .rect(13.5, 13.5, 7.5, 7.5, 2)],
                                            tone: [.rect(3, 3, 7.5, 7.5, 2), .rect(13.5, 13.5, 7.5, 7.5, 2)]),
            "bookmark.fill": IconArt([.d("m19 21-7-4.5L5 21V5.5A2.5 2.5 0 0 1 7.5 3h9A2.5 2.5 0 0 1 19 5.5Z")],
                                     tone: [.d("m19 21-7-4.5L5 21V5.5A2.5 2.5 0 0 1 7.5 3h9A2.5 2.5 0 0 1 19 5.5Z")]),
            "app.fill": IconArt([.rect(3, 3, 18, 18, 5.5), .d("M9 15l6-6M9.5 9H15v5.5")], tone: [.rect(3, 3, 18, 18, 5.5)]),
            "note.text": IconArt([.d("M5 5a2 2 0 0 1 2-2h8l4 4v12a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2Z"), .d("M14.5 3v4.5H19"), .d("M8.5 12.5h7M8.5 16.5h5")],
                                 tone: [.d("M5 5a2 2 0 0 1 2-2h8l4 4v12a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2Z")]),
            "macwindow.on.rectangle": IconArt([.rect(2, 4, 20, 16, 3), .d("M2 9.5h20"), .d("M6 6.8h.01M9.5 6.8h.01")],
                                              tone: [.d("M2 9.5V7a3 3 0 0 1 3-3h14a3 3 0 0 1 3 3v2.5Z")]),
            "checkmark.seal.fill": IconArt([.d(seal), .d("m9 12 2 2 4-4")], tone: [.d(seal)]),
            "eye": IconArt([.d("M2.5 12.4a1 1 0 0 1 0-.8C4.2 7.6 7.8 5 12 5s7.8 2.6 9.5 6.6a1 1 0 0 1 0 .8C19.8 16.4 16.2 19 12 19s-7.8-2.6-9.5-6.6Z"), .circle(12, 12, 3)]),
            // Copy, insert, save as note, done.
            "doc.on.doc": IconArt([.rect(8.5, 8.5, 12, 12, 2.5), .d("M4.5 15.5a1.5 1.5 0 0 1-1-1.4V5.5a2 2 0 0 1 2-2h8.6a1.5 1.5 0 0 1 1.4 1")]),
            "text.insert": IconArt([.d("M20 5v6a3 3 0 0 1-3 3H5"), .d("m9 10-4 4 4 4")]),
            "checkmark": IconArt([.d("M5 12.5 10 17.5 19 7")]),
            "xmark": IconArt([.d("M6 6l12 12M18 6 6 18")]),
            "arrow.clockwise": IconArt([.d("M19.5 12a7.5 7.5 0 1 1-2.2-5.3"), .d("M18 3.5v4h-4")]),
            "chevron.up": IconArt([.d("M5.5 15.5 12 9l6.5 6.5")]),
            "chevron.down": IconArt([.d("M5.5 8.5 12 15l6.5-6.5")]),
            "arrow.up.forward.square": IconArt([.d("M11 5H6a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-5"), .d("M14 4h6v6M20 4l-9 9")]),
        ]
        icons["keyboard"] = icons["keyboard.fill"]
        return icons
    }()
}

/// Just enough SVG path data for the icons: M L H V C S Q A Z, absolute and relative.
public enum SVGPath {
    public static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        var scanner = Scanner(d)
        var command: Character = " "
        var point = CGPoint.zero, start = CGPoint.zero
        /// Second control point of the last curve, for S.
        var lastControl: CGPoint?

        while !scanner.isAtEnd {
            if let c = scanner.command() { command = c } else if command == " " { break }
            let relative = command.isLowercase
            let origin = relative ? point : .zero
            func next() -> CGPoint? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            var control: CGPoint?
            switch command.uppercased() {
            case "M":
                guard let p = next() else { return path }
                path.move(to: p)
                point = p
                start = p
                command = relative ? "l" : "L"   // further pairs are lines
            case "L":
                guard let p = next() else { return path }
                path.addLine(to: p)
                point = p
            case "H", "V":
                guard let v = scanner.number() else { return path }
                if command.uppercased() == "H" { point.x = origin.x + v } else { point.y = origin.y + v }
                path.addLine(to: point)
            case "C":
                guard let c1 = next(), let c2 = next(), let p = next() else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                control = c2
                point = p
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * point.x - $0.x, y: 2 * point.y - $0.y) } ?? point
                guard let c2 = next(), let p = next() else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                control = c2
                point = p
            case "Q":
                guard let c = next(), let p = next() else { return path }
                path.addQuadCurve(to: p, control: c)
                point = p
            case "A":
                guard let rx = scanner.number(), let ry = scanner.number(), let rotation = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = next() else { return path }
                addArc(path, from: point, to: p, rx: rx, ry: ry, degrees: rotation, large: large, sweep: sweep)
                point = p
            case "Z":
                path.closeSubpath()
                point = start
                command = " "
            default:
                return path
            }
            lastControl = control
        }
        return path
    }

    /// SVG's endpoint arc, turned into cubic curves (SVG 1.1 implementation notes, F.6).
    private static func addArc(_ path: CGMutablePath, from: CGPoint, to: CGPoint, rx: CGFloat, ry: CGFloat,
                               degrees: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0, from != to else { path.addLine(to: to); return }
        let phi = degrees * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (from.x - to.x) / 2, dy = (from.y - to.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy, y1 = -sinPhi * dx + cosPhi * dy
        // Radii too small to reach the end point are scaled up.
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let factor = (large == sweep ? -1 : 1) * sqrt(max(0, numerator / denominator))
        let cx1 = factor * rx * y1 / ry, cy1 = -factor * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (from.x + to.x) / 2
        let cy = sinPhi * cx1 + cosPhi * cy1 + (from.y + to.y) / 2
        let startAngle = atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
        var delta = atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx) - startAngle
        if sweep && delta < 0 { delta += 2 * .pi }
        if !sweep && delta > 0 { delta -= 2 * .pi }

        let segments = max(1, Int(ceil(abs(delta) / (.pi / 2) - 0.0001)))
        let step = delta / CGFloat(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: cx + rx * x * cosPhi - ry * y * sinPhi, y: cy + rx * x * sinPhi + ry * y * cosPhi)
        }
        var angle = startAngle
        for i in 0..<segments {
            let end = angle + step
            path.addCurve(to: i == segments - 1 ? to : map(cos(end), sin(end)),
                          control1: map(cos(angle) - k * sin(angle), sin(angle) + k * cos(angle)),
                          control2: map(cos(end) + k * sin(end), sin(end) - k * cos(end)))
            angle = end
        }
    }

    private struct Scanner {
        private let chars: [Character]
        private var i = 0
        init(_ s: String) { chars = Array(s) }

        var isAtEnd: Bool {
            var j = i
            while j < chars.count, chars[j] == " " || chars[j] == "," { j += 1 }
            return j >= chars.count
        }

        private mutating func skipSeparators() {
            while i < chars.count, chars[i] == " " || chars[i] == "," { i += 1 }
        }

        mutating func command() -> Character? {
            skipSeparators()
            guard i < chars.count, chars[i].isLetter else { return nil }
            defer { i += 1 }
            return chars[i]
        }

        mutating func number() -> CGFloat? {
            skipSeparators()
            var text = ""
            var dot = false
            if i < chars.count, chars[i] == "-" || chars[i] == "+" { text.append(chars[i]); i += 1 }
            // A second "." starts the next number: "1.4.9" is 1.4 then 0.9.
            while i < chars.count, chars[i].isNumber || (chars[i] == "." && !dot) {
                if chars[i] == "." { dot = true }
                text.append(chars[i])
                i += 1
            }
            return Double(text).map { CGFloat($0) }
        }

        /// Arc flags are one digit and may touch the next number.
        mutating func flag() -> Bool? {
            skipSeparators()
            guard i < chars.count, chars[i] == "0" || chars[i] == "1" else { return nil }
            defer { i += 1 }
            return chars[i] == "1"
        }
    }
}

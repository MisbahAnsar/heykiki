import CoreGraphics
import CoreText
import Foundation

/// Lines of text as macOS actually wraps them, in the system font the answer card uses. Estimating from a character
/// count ran short for real sentences (word wrap and the medium weight take more room), so short answers were cut off.
public enum TextMeasure {
    /// `NSFont.Weight` raw values.
    public static let regular: CGFloat = 0, medium: CGFloat = 0.23, semibold: CGFloat = 0.3

    private static let cache = FontCache()

    public static func lines(_ text: String, width: CGFloat, fontSize: CGFloat, weight: CGFloat = regular) -> Int {
        guard !text.isEmpty else { return 1 }
        // A little narrower than the view, so a line that only just fits here still fits there.
        let w = max(20, width - 4)
        let font = cache.font(size: fontSize, weight: weight)
        var total = 0
        for line in text.components(separatedBy: "\n") {
            guard !line.isEmpty else { total += 1; continue }
            let s = NSAttributedString(string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            let setter = CTFramesetterCreateWithAttributedString(s)
            let path = CGPath(rect: CGRect(x: 0, y: 0, width: w, height: 1_000_000), transform: nil)
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
            total += max(1, CFArrayGetCount(CTFrameGetLines(frame)))
        }
        return max(1, total)
    }

    private final class FontCache: @unchecked Sendable {
        private let lock = NSLock()
        private var fonts: [String: CTFont] = [:]
        func font(size: CGFloat, weight: CGFloat) -> CTFont {
            let key = "\(size)-\(weight)"
            lock.lock(); defer { lock.unlock() }
            if let f = fonts[key] { return f }
            let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let traits = [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary
            let f = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), traits), size, nil)
            fonts[key] = f
            return f
        }
    }
}

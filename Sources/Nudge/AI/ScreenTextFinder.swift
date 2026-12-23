import AppKit
import ApplicationServices
import NudgeCore
import ScreenCaptureKit
import Vision

/// "How old is she?" with her page open: the words in the front window, read through Accessibility, or recognised on
/// this Mac from one picture of the window when the app shows Accessibility no text (a PDF, an image). The picture
/// never leaves the Mac and isn't kept.
enum ScreenTextFinder {
    /// One run of text and where it is on screen (Accessibility coordinates).
    struct Piece: @unchecked Sendable {
        var text: String
        var frame: CGRect
        var onScreen: Bool
        /// The Accessibility element, for the box of a few of its characters.
        var element: AXUIElement?
        /// A recognised line, for the box of a few of its characters.
        var line: VNRecognizedText?
    }

    struct Reading: @unchecked Sendable {
        var pieces: [Piece] = []
        var window: CGRect?
        var nodes = 0
        var ms = 0
        var visibleCharacters: Int { pieces.filter(\.onScreen).reduce(0) { $0 + $1.text.count } }
    }

    @MainActor static var lastDebug: [String: Any] = [:]

    private static let maxNodes = 40_000
    private static let budget: TimeInterval = 3

    /// The front window's title ("Taylor Swift - Wikipedia"), so a plain question can be matched to the page.
    static func windowTitle(pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var w: CFTypeRef?, t: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &w) == .success, let w,
              CFGetTypeID(w) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(w as! AXUIElement, kAXTitleAttribute as CFString, &t) == .success else { return nil }
        return t as? String
    }

    // MARK: Accessibility

    /// The text of the front window, top to bottom as Accessibility lists it; `onScreen` for what's in view.
    static func readText(pid: pid_t, screens: [CGRect], chromium: Bool = false) -> Reading {
        let started = Date()
        var out = Reading()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        // Chrome and Brave don't take that switch; they build the page's tree for a screen reader's one.
        if chromium { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
        }
        func element(_ v: CFTypeRef?) -> AXUIElement? {
            guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
            return (v as! AXUIElement)
        }
        // The focused window, unless it's a strip of toolbar (a full-screen browser keeps its toolbar in a window of
        // its own): then the biggest one.
        let focused = element(attr(app, kAXFocusedWindowAttribute)) ?? element(attr(app, kAXMainWindowAttribute))
        let all = ((attr(app, kAXChildrenAttribute) as? [AXUIElement]) ?? []).filter { (attr($0, kAXRoleAttribute) as? String) == "AXWindow" }
            .compactMap { w in frame(w).map { (w, $0) } }.filter { f in screens.contains { $0.intersects(f.1) } }
        let biggest = all.max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }
        var chosen = focused.flatMap { w in frame(w).map { (w, $0) } }
        if let b = biggest, chosen.map({ $0.1.width * $0.1.height < 0.4 * b.1.width * b.1.height }) ?? true { chosen = b }
        guard let (window, windowFrame) = chosen else { return out }
        out.window = windowFrame
        let names = [kAXRoleAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
        // In reading order (depth first, so a link's words stay inside their sentence): what's in view first, the
        // rest of the page after, while there's time.
        var stack: [(AXUIElement, CGRect)] = [(window, out.window ?? .infinite)], later: [(AXUIElement, CGRect)] = []
        var j = 0
        while out.nodes < maxNodes, Date().timeIntervalSince(started) < budget {
            let el: AXUIElement, clip: CGRect
            if let top = stack.popLast() { (el, clip) = top } else if j < later.count { stack.append(later[j]); j += 1; continue } else { break }
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(el, names, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
                  let list = values as? [AnyObject], list.count == 7 else { continue }
            out.nodes += 1
            let role = list[0] as? String ?? ""
            var f = CGRect.zero
            var p = CGPoint.zero, z = CGSize.zero
            if CFGetTypeID(list[4]) == AXValueGetTypeID(), CFGetTypeID(list[5]) == AXValueGetTypeID(),
               AXValueGetValue(list[4] as! AXValue, .cgPoint, &p), AXValueGetValue(list[5] as! AXValue, .cgSize, &z) { f = CGRect(origin: p, size: z) }
            let hasFrame = f.width > 0 && f.height > 0
            let visible = hasFrame && f.intersects(clip) && screens.contains { $0.intersects(f) }
            var clipHere = clip
            if hasFrame, role == "AXScrollArea" || role == "AXWebArea" { clipHere = clip.intersection(f) }
            if ["AXStaticText", "AXTextArea", "AXTextField"].contains(role) {
                let text = (list[1] as? String) ?? (role == "AXStaticText" ? (list[2] as? String) ?? (list[3] as? String) : nil)
                if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    out.pieces.append(Piece(text: t, frame: f, onScreen: visible, element: el))
                }
                if role != "AXStaticText" { continue }   // a text view's runs repeat its value
            }
            let children = list[6] as? [AXUIElement] ?? []
            if hasFrame && !visible { later.append(contentsOf: children.map { ($0, clipHere) }) }
            else { stack.append(contentsOf: children.reversed().map { ($0, clipHere) }) }
        }
        out.ms = Int(Date().timeIntervalSince(started) * 1000)
        return out
    }

    private static func frame(_ el: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, z: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &z) == .success, let p, let z else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(z as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    // MARK: Text recognition

    @MainActor static var mayCapture: Bool { !ScreenGrabber.devDenied && CGPreflightScreenCaptureAccess() }

    /// One picture of the app's front window, read by Vision on this Mac: each line and where it is on screen.
    @MainActor
    static func recognise(pid: pid_t) async -> Reading? {
        guard mayCapture else { return nil }
        let started = Date()
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
                  let id = list.first(where: { ($0[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 })?[kCGWindowNumber as String] as? Int,
                  let window = content.windows.first(where: { $0.windowID == CGWindowID(id) }) else { return nil }
            let rect = window.frame
            let scale = NSScreen.screens.first { $0.frame.width > 0 }?.backingScaleFactor ?? 2
            let config = SCStreamConfiguration()
            config.width = min(4096, Int(rect.width * scale))
            config.height = min(4096, Int(rect.height * scale))
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
            let lines = await Task.detached(priority: .userInitiated) { () -> [VNRecognizedText] in
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                return (request.results ?? []).compactMap { $0.topCandidates(1).first }
            }.value
            var out = Reading(window: rect)
            for line in lines {
                let box = (try? line.boundingBox(for: line.string.startIndex..<line.string.endIndex))?.boundingBox ?? .zero
                out.pieces.append(Piece(text: line.string, frame: OCRGeometry.screenRect(box, capture: rect), onScreen: true, line: line))
            }
            out.nodes = lines.count
            out.ms = Int(Date().timeIntervalSince(started) * 1000)
            return out
        } catch {
            Log.app.error("find on screen: capture failed: \(Redactor.redact(String(describing: error)), privacy: .public)")
            return nil
        }
    }

    // MARK: The box around the words

    /// The tightest box around the matched characters: the text's own bounds where the app gives them, else a share
    /// of a one-line piece, else the whole piece.
    static func box(_ hit: NeedleHit, in reading: Reading, capture: CGRect?) -> CGRect? {
        var boxes: [CGRect] = []
        for part in hit.parts {
            let piece = reading.pieces[part.piece]
            let chars = Array(piece.text)
            guard part.range.upperBound <= chars.count else { continue }
            let utf16Start = String(chars[..<part.range.lowerBound]).utf16.count
            let utf16Length = String(chars[part.range]).utf16.count
            if let line = piece.line, let capture {
                let s = piece.text.utf16
                if let lo = s.index(s.startIndex, offsetBy: utf16Start, limitedBy: s.endIndex),
                   let hi = s.index(lo, offsetBy: utf16Length, limitedBy: s.endIndex),
                   let a = String.Index(lo, within: piece.text), let b = String.Index(hi, within: piece.text),
                   let r = try? line.boundingBox(for: a..<b) {
                    boxes.append(OCRGeometry.screenRect(r.boundingBox, capture: capture)); continue
                }
            }
            let oneLine = piece.frame.height > 0 && piece.frame.height < 34
            if part.range.count == chars.count, piece.frame.width > 0 { boxes.append(piece.frame); continue }
            // WebKit gives short boxes for text that runs across inline elements ("1989 (age 37)"): only a box about as
            // wide as its characters is taken.
            if let el = piece.element, let r = bounds(el, location: utf16Start, length: utf16Length), r.width > 0, r.height > 0,
               piece.frame.width == 0 || piece.frame.insetBy(dx: -4, dy: -6).intersects(r),
               r.width >= (oneLine ? 0.6 * piece.frame.width * CGFloat(part.range.count) / CGFloat(max(1, chars.count)) : 3 * CGFloat(part.range.count)) {
                boxes.append(r); continue
            }
            if oneLine {
                boxes.append(OCRGeometry.part(of: piece.frame, characters: part.range, of: chars.count)); continue
            }
            if piece.frame.width > 0 { boxes.append(piece.frame) }
        }
        guard var u = boxes.first else { return nil }
        for b in boxes.dropFirst() { u = u.union(b) }
        return u
    }

    private static func bounds(_ el: AXUIElement, location: Int, length: Int) -> CGRect? {
        var range = CFRange(location: location, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, value, &out) == .success,
              let out, CFGetTypeID(out) == AXValueGetTypeID() else { return nil }
        var r = CGRect.zero
        return AXValueGetValue(out as! AXValue, .cgRect, &r) ? r : nil
    }

    /// The words for the model: pieces on one line joined by a space, lines by a new line.
    static func text(_ pieces: [Piece]) -> String {
        var out = "", last: CGRect?
        for p in pieces {
            if let l = last {
                let sameLine = abs(l.midY - p.frame.midY) < max(4, l.height / 2) && p.frame.height < 40
                // ", Lebanon" after a link's "Beirut" reads "Beirut, Lebanon".
                if !sameLine { out += "\n" } else if let c = p.text.first, !",.;:)!?".contains(c) { out += " " }
            }
            out += p.text
            last = p.frame
        }
        return out
    }
}

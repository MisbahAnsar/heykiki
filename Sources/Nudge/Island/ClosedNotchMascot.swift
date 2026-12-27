import SwiftUI
import AppKit
import QuartzCore
import NudgeCore

// The closed notch's ghost and "ready" dot. Both are Core Animation layers: the movement runs in the system's
// render server, so the app does no per-frame work. Animations stop while the screen sleeps or the Island is hidden.

/// The HeyKiki ghost, drawn as a vector from the same shape as the menu bar artwork (a 412 × 445 box).
enum KikiGhostPath {
    static let aspect: CGFloat = 412.0 / 445.0

    /// `size` is the box to fill; the origin is bottom-left (layer coordinates).
    static func body(in size: CGSize) -> CGPath {
        let s = size.height / 445
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 50) * s, y: (478 - y) * s) }
        let path = CGMutablePath()
        path.move(to: p(80, 212))
        path.addCurve(to: p(256, 35), control1: p(80, 114), control2: p(159, 35))
        path.addCurve(to: p(432, 212), control1: p(353, 35), control2: p(432, 114))
        path.addLine(to: p(432, 270))
        path.addCurve(to: p(460, 415), control1: p(432, 325), control2: p(460, 372))
        path.addCurve(to: p(411, 466), control1: p(460, 447), control2: p(439, 466))
        path.addCurve(to: p(341, 438), control1: p(381, 466), control2: p(369, 438))
        path.addCurve(to: p(256, 475), control1: p(312, 438), control2: p(293, 475))
        path.addCurve(to: p(171, 438), control1: p(219, 475), control2: p(200, 438))
        path.addCurve(to: p(101, 466), control1: p(143, 438), control2: p(131, 466))
        path.addCurve(to: p(52, 415), control1: p(73, 466), control2: p(52, 447))
        path.addCurve(to: p(80, 270), control1: p(52, 372), control2: p(80, 325))
        path.closeSubpath()
        return path
    }

    /// Eye rectangles (left, right) in the same coordinates.
    static func eyes(in size: CGSize) -> [CGRect] {
        let s = size.height / 445
        return [CGFloat(192), 320].map { x in CGRect(x: (x - 50 - 33) * s, y: (478 - 212 - 33) * s, width: 66 * s, height: 66 * s) }
    }
}

/// A layer-backed view whose animations run only while it can actually be seen.
class AmbientLayerView: NSView {
    var reduceMotion = false { didSet { if reduceMotion != oldValue { refresh() } } }
    private var asleep = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Clicks and hovering belong to the Island.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var shouldAnimate: Bool {
        guard let window, !reduceMotion, !asleep, !isHiddenOrHasHiddenAncestor else { return false }
        return window.occlusionState.contains(.visible)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        guard let window else { stopAnimations(); return }
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any?, _ change: @escaping @MainActor (AmbientLayerView) -> Void) {
            let o = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { change(self) } }
            }
            observers.append((center, o))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        watch(workspace, NSWorkspace.screensDidSleepNotification, nil) { $0.asleep = true; $0.refresh() }
        watch(workspace, NSWorkspace.screensDidWakeNotification, nil) { $0.asleep = false; $0.refresh() }
        watch(.default, NSWindow.didChangeOcclusionStateNotification, window) { $0.refresh() }
        refresh()
    }

    func refresh() {
        stopAnimations()
        if shouldAnimate { startAnimations() }
    }

    func startAnimations() {}
    func stopAnimations() {}
}

final class GhostLayerView: AmbientLayerView {
    private let figure = CALayer()
    private let body = CAShapeLayer()
    private let eyes = [CAShapeLayer(), CAShapeLayer()]
    var mood: KikiMood = .idle { didSet { if mood != oldValue { refresh() } } }
    var reaction: KikiReactionMood? = nil { didSet { if reaction != oldValue { refresh() } } }
    private var drawnSize = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        body.fillColor = NSColor.white.cgColor
        figure.addSublayer(body)
        eyes.forEach { $0.fillColor = NSColor.black.cgColor; figure.addSublayer($0) }
        layer?.addSublayer(figure)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        guard bounds.size != drawnSize, bounds.height > 0 else { return }
        drawnSize = bounds.size
        let size = CGSize(width: bounds.height * KikiGhostPath.aspect, height: bounds.height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        figure.bounds = CGRect(origin: .zero, size: size)
        figure.position = CGPoint(x: bounds.midX, y: bounds.midY)
        body.frame = figure.bounds
        body.path = KikiGhostPath.body(in: size)
        for (eye, rect) in zip(eyes, KikiGhostPath.eyes(in: size)) {
            eye.frame = rect   // centred on the eye, so a blink closes towards its middle
            eye.path = CGPath(ellipseIn: CGRect(origin: .zero, size: rect.size), transform: nil)
        }
        CATransaction.commit()
        refresh()
    }

    override func stopAnimations() {
        eyes.forEach { $0.removeAllAnimations() }
        body.removeAllAnimations()
        figure.removeAllAnimations()
        body.shadowOpacity = 0
    }

    override func startAnimations() {
        // Blink: three times in a 24-second loop (6.8 s, 9 s and 8.2 s apart).
        let cycle = 24.0
        var values: [CGFloat] = [1], times: [NSNumber] = [0]
        for at in [6.4, 15.4, 23.6] {
            values += [1, 0.1, 1]
            times += [NSNumber(value: (at - 0.09) / cycle), NSNumber(value: at / cycle), NSNumber(value: (at + 0.09) / cycle)]
        }
        values.append(1); times.append(1)
        let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
        blink.values = values; blink.keyTimes = times; blink.duration = cycle
        blink.repeatCount = .infinity; blink.isRemovedOnCompletion = false
        blink.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
        eyes.forEach { $0.add(blink, forKey: "blink") }

        switch mood {
        case .idle:
            switch reaction {
            case .happy:
                body.shadowColor = NSColor(calibratedRed: 0.35, green: 0.90, blue: 0.62, alpha: 1).cgColor
                body.shadowRadius = 4; body.shadowOffset = .zero; body.shadowOpacity = 0.75
                figure.add(pulse("transform.translation.y", from: 0, to: -1.5, seconds: 0.55), forKey: "react")
            case .playful:
                figure.add(pulse("transform.rotation.z", from: -0.09, to: 0.09, seconds: 0.45), forKey: "react")
            case .surprised:
                body.shadowColor = NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.32, alpha: 1).cgColor
                body.shadowRadius = 4; body.shadowOffset = .zero; body.shadowOpacity = 0.85
                figure.add(pulse("transform.scale", from: 0.96, to: 1.12, seconds: 0.35), forKey: "react")
            case .warm:
                body.shadowColor = NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.45, alpha: 1).cgColor
                body.shadowRadius = 3.5; body.shadowOffset = .zero; body.shadowOpacity = 0.65
                body.add(pulse("shadowOpacity", from: 0.25, to: 0.75, seconds: 0.9), forKey: "react")
            case .focused:
                body.shadowColor = NSColor(calibratedRed: 0.42, green: 0.74, blue: 1.0, alpha: 1).cgColor
                body.shadowRadius = 3.5; body.shadowOffset = .zero; body.shadowOpacity = 0.65
            case .neutral, nil:
                break
            }
        case .listening:   // a soft glow
            body.shadowColor = NSColor(calibratedRed: 0.62, green: 0.55, blue: 1, alpha: 1).cgColor
            body.shadowRadius = 4; body.shadowOffset = .zero; body.shadowOpacity = 0.9
            body.add(pulse("shadowOpacity", from: 0.25, to: 1, seconds: 0.9), forKey: "glow")
        case .thinking, .speaking:
            figure.add(pulse("transform.scale", from: 0.94, to: 1.07, seconds: mood == .speaking ? 0.45 : 0.8), forKey: "pulse")
        }
    }

    private func pulse(_ key: String, from: CGFloat, to: CGFloat, seconds: Double) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from; a.toValue = to; a.duration = seconds
        a.autoreverses = true; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
        return a
    }
}

final class ReadyDotLayerView: AmbientLayerView {
    private let dot = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        dot.backgroundColor = NSColor(calibratedWhite: 1, alpha: 0.55).cgColor
        layer?.addSublayer(dot)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        dot.frame = bounds
        dot.cornerRadius = bounds.height / 2
        CATransaction.commit()
    }

    override func stopAnimations() { dot.removeAllAnimations() }

    override func startAnimations() {
        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 1; breathe.toValue = 0.45; breathe.duration = 2.4
        breathe.autoreverses = true; breathe.repeatCount = .infinity; breathe.isRemovedOnCompletion = false
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // Slow and faint: a handful of frames a second is plenty.
        breathe.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
        dot.add(breathe, forKey: "breathe")
    }
}

struct ClosedGhost: NSViewRepresentable {
    var mood: KikiMood
    var reaction: KikiReactionMood? = nil
    var reduceMotion: Bool

    func makeNSView(context: Context) -> GhostLayerView { GhostLayerView(frame: .zero) }
    func updateNSView(_ view: GhostLayerView, context: Context) {
        view.reduceMotion = reduceMotion
        view.mood = mood
        view.reaction = reaction
    }
}

struct ReadyDot: NSViewRepresentable {
    var reduceMotion: Bool

    func makeNSView(context: Context) -> ReadyDotLayerView { ReadyDotLayerView(frame: .zero) }
    func updateNSView(_ view: ReadyDotLayerView, context: Context) { view.reduceMotion = reduceMotion }
}

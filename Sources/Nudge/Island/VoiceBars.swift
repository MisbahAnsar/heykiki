import SwiftUI
import AppKit
import QuartzCore
import NudgeCore

/// What the closed notch's voice bars are showing.
enum VoiceBarsMode: Equatable {
    /// Hands-free waiting for "Hey Kiki": slow, faint breathing.
    case armed
    /// Following the microphone level.
    case listening
    /// A gentle wave travelling across the bars.
    case thinking
    /// Following Kiki's voice.
    case speaking
}

/// Thin rounded bars in Kiki's purple, inside the closed notch's height.
///
/// Armed and thinking are Core Animation animations that run in the render server (no per-frame app work, like the
/// ready dot). Listening applies the level the session already publishes (about 15 Hz), smoothed. Speaking reads
/// Kiki's output meter about 30 times a second, and only while the bars can actually be seen.
struct VoiceBars: View {
    let mode: VoiceBarsMode
    var level: Double = 0
    /// Speaking: Kiki's current loudness (nil before her audio starts: a soft synthetic envelope is shown).
    var output: () -> Double? = { nil }
    var reduceMotion: Bool
    var bars = 5
    var height: CGFloat = 14
    var barWidth: CGFloat = 2.5
    var spacing: CGFloat = 2
    var tint: NSColor = VoiceBars.accent
    /// How much bars differ from each other (more for a wide waveform, so it reads as a voice rather than a dome).
    var variation: Double = 0.18

    /// The soft purple Kiki uses everywhere (`aiAccent`).
    static let accent = NSColor(calibratedRed: 0.62, green: 0.55, blue: 1.0, alpha: 1)

    var body: some View {
        VoiceBarsLayers(mode: mode, level: level, output: output, reduceMotion: reduceMotion, bars: bars, barWidth: barWidth,
                        spacing: spacing, tint: tint, variation: variation)
            .frame(width: CGFloat(bars) * barWidth + CGFloat(max(0, bars - 1)) * spacing, height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.label(mode))
    }

    static func label(_ mode: VoiceBarsMode) -> String {
        switch mode {
        case .armed: return VoiceState.wakeWordArmed.accessibilityLabel
        case .listening: return VoiceState.listening.accessibilityLabel
        case .thinking: return VoiceState.thinking.accessibilityLabel
        case .speaking: return VoiceState.speaking.accessibilityLabel
        }
    }
}

private struct VoiceBarsLayers: NSViewRepresentable {
    let mode: VoiceBarsMode
    let level: Double
    let output: () -> Double?
    let reduceMotion: Bool
    let bars: Int
    let barWidth: CGFloat
    let spacing: CGFloat
    let tint: NSColor
    let variation: Double

    func makeNSView(context: Context) -> VoiceBarsLayerView { VoiceBarsLayerView(frame: .zero) }
    func updateNSView(_ view: VoiceBarsLayerView, context: Context) {
        view.output = output
        view.variation = variation
        view.configure(count: bars, width: barWidth, spacing: spacing, tint: tint)
        view.reduceMotion = reduceMotion
        view.mode = mode
        view.level = level
    }
}

final class VoiceBarsLayerView: AmbientLayerView {
    var mode: VoiceBarsMode = .armed { didSet { if mode != oldValue { smoothed = 0; refresh() } } }
    /// Listening level (0…1) from the session.
    var level: Double = 0 { didSet { if mode == .listening, level != oldValue { applyLevel(level) } } }
    var output: () -> Double? = { nil }
    var variation = 0.18

    private var bars: [CALayer] = []
    private var barWidth: CGFloat = 2.5
    private var spacing: CGFloat = 2
    private var tint = VoiceBars.accent
    private var smoothed = 0.0
    private var lastLevelAt = Date.distantPast
    private var meter: Timer?
    private var drawnSize = CGSize.zero

    func configure(count: Int, width: CGFloat, spacing: CGFloat, tint: NSColor) {
        guard count != bars.count || width != barWidth || spacing != self.spacing || tint != self.tint else { return }
        bars.forEach { $0.removeFromSuperlayer() }
        bars = (0..<max(1, count)).map { _ in CALayer() }
        bars.forEach { layer?.addSublayer($0) }
        barWidth = width; self.spacing = spacing; self.tint = tint
        drawnSize = .zero
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.size != drawnSize, bounds.height > 0 else { return }
        drawnSize = bounds.size
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.position = CGPoint(x: CGFloat(i) * (barWidth + spacing) + barWidth / 2, y: bounds.midY)
            bar.cornerRadius = barWidth / 2
        }
        CATransaction.commit()
        refresh()
    }

    private func color(_ alpha: CGFloat) -> CGColor { tint.withAlphaComponent(alpha).cgColor }

    /// Sets every bar's height (0…1 of the view) at once.
    private func setHeights(_ values: [Double], animated: Bool, alpha: CGFloat = 1) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.09)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        for (bar, v) in zip(bars, values) {
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: max(barWidth, bounds.height * CGFloat(v)))
            bar.backgroundColor = color(alpha)
        }
        CATransaction.commit()
    }

    /// The pose each mode rests in when nothing moves (Reduce Motion, hidden, screen asleep).
    private func restingPose() {
        let n = bars.count
        switch mode {
        case .armed: setHeights(Array(repeating: VoiceLevels.breathRest + 0.06, count: n), animated: false, alpha: 0.7)
        case .listening: setHeights(VoiceLevels.barHeights(level: smoothed, count: n), animated: false)
        case .thinking: setHeights(VoiceLevels.barHeights(level: 0.45, count: n), animated: false, alpha: 0.85)
        case .speaking: setHeights(VoiceLevels.barHeights(level: 0.55, count: n), animated: false)
        }
    }

    override func stopAnimations() {
        meter?.invalidate(); meter = nil
        bars.forEach { $0.removeAllAnimations() }
        restingPose()
    }

    override func startAnimations() {
        switch mode {
        case .armed: breathe()
        case .thinking: shimmer()
        case .listening: applyLevel(level)
        case .speaking: startMeter()
        }
    }

    // Listening: follow the microphone, rising fast and falling slowly.
    private func applyLevel(_ raw: Double) {
        let now = Date()
        let dt = min(0.25, now.timeIntervalSince(lastLevelAt))
        lastLevelAt = now
        smoothed = VoiceLevels.smooth(previous: smoothed, input: raw, dt: dt)
        guard bounds.height > 0 else { return }
        let phase = shouldAnimate ? now.timeIntervalSinceReferenceDate : 0
        setHeights(VoiceLevels.barHeights(level: smoothed, count: bars.count, phase: phase, variation: variation), animated: shouldAnimate)
    }

    // Speaking: read Kiki's output meter while visible.
    private func startMeter() {
        meter?.invalidate()
        let t = Timer(timeInterval: 1 / VoiceLevels.maxUpdateRate, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.meterTick() }
        }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        meter = t
        meterTick()
    }

    private func meterTick() {
        guard shouldAnimate else { stopAnimations(); return }
        let now = Date()
        let raw = output() ?? VoiceLevels.speakingEnvelope(at: now.timeIntervalSinceReferenceDate)
        let dt = min(0.25, now.timeIntervalSince(lastLevelAt))
        lastLevelAt = now
        smoothed = VoiceLevels.smooth(previous: smoothed, input: raw, dt: dt, attack: 0.04, release: 0.16)
        setHeights(VoiceLevels.barHeights(level: smoothed, count: bars.count, phase: now.timeIntervalSinceReferenceDate, variation: variation), animated: true)
    }

    // Armed: every bar breathes slowly between two low heights, slightly out of step.
    private func breathe() {
        restingPose()
        let h = bounds.height
        for (i, bar) in bars.enumerated() {
            let a = CABasicAnimation(keyPath: "bounds.size.height")
            a.fromValue = max(barWidth, h * CGFloat(VoiceLevels.breathRest))
            a.toValue = max(barWidth, h * CGFloat(VoiceLevels.breathPeak) * (i == bars.count / 2 ? 1 : 0.85))
            a.duration = VoiceLevels.breathPeriod / 2
            a.autoreverses = true; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.timeOffset = Double(i) * 0.18
            // Slow and faint: a handful of frames a second is plenty.
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)
            bar.add(a, forKey: "breathe")
        }
    }

    // Thinking: a soft wave travelling left to right.
    private func shimmer() {
        restingPose()
        let h = bounds.height, period = 1.2
        for (bar, offset) in zip(bars, VoiceLevels.shimmerOffsets(count: bars.count)) {
            let a = CAKeyframeAnimation(keyPath: "bounds.size.height")
            a.values = [0.3, 0.3, 0.78, 0.3, 0.3].map { max(barWidth, h * CGFloat($0)) }
            a.keyTimes = [0, 0.2, 0.5, 0.8, 1]
            a.duration = period
            a.repeatCount = .infinity; a.isRemovedOnCompletion = false
            a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
            a.timeOffset = period * (1 - offset)
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            bar.add(a, forKey: "shimmer")
        }
    }
}

/// The closed notch's "working on it" mark: a small purple arc going round. A Core Animation rotation (render server,
/// no per-frame app work) that stops while hidden or the screen sleeps; a still arc under Reduce Motion.
struct ProcessingSpinner: View {
    var reduceMotion: Bool
    var size: CGFloat = 13
    var tint: NSColor = VoiceBars.accent

    var body: some View {
        SpinnerLayers(reduceMotion: reduceMotion, tint: tint)
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Kiki is working on it")
    }
}

private struct SpinnerLayers: NSViewRepresentable {
    let reduceMotion: Bool
    let tint: NSColor
    func makeNSView(context: Context) -> SpinnerLayerView { SpinnerLayerView(frame: .zero) }
    func updateNSView(_ view: SpinnerLayerView, context: Context) {
        view.tint = tint
        view.reduceMotion = reduceMotion
    }
}

final class SpinnerLayerView: AmbientLayerView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private var drawnSize = CGSize.zero
    var tint = VoiceBars.accent { didSet { if tint != oldValue { colour() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for l in [track, arc] {
            l.fillColor = nil
            l.lineCap = .round
            layer?.addSublayer(l)
        }
        colour()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func colour() {
        track.strokeColor = tint.withAlphaComponent(0.22).cgColor
        arc.strokeColor = tint.cgColor
    }

    override func layout() {
        super.layout()
        guard bounds.size != drawnSize, bounds.width > 0 else { return }
        drawnSize = bounds.size
        let line = max(1.6, bounds.width * 0.15)
        let rect = bounds.insetBy(dx: line / 2, dy: line / 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [track, arc] {
            l.frame = bounds
            l.lineWidth = line
            l.path = CGPath(ellipseIn: rect, transform: nil)
        }
        arc.strokeStart = 0
        arc.strokeEnd = 0.3
        CATransaction.commit()
        refresh()
    }

    override func stopAnimations() { arc.removeAllAnimations() }

    override func startAnimations() {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi   // clockwise in a flipped-free layer
        spin.duration = 0.9
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        spin.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        arc.add(spin, forKey: "spin")
    }
}

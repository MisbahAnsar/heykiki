import SwiftUI
import AppKit
import QuartzCore
import NudgeCore

extension MediaSourceKind {
    var tint: Color {
        switch self {
        case .spotify, .spotifyWeb: return Color(red: 0.12, green: 0.84, blue: 0.38)
        case .appleMusic: return Color(red: 0.98, green: 0.34, blue: 0.45)
        case .mock: return Color(red: 0.55, green: 0.62, blue: 1.0)
        }
    }
}

/// Animated equalizer. The bars are Core Animation layers, so the movement happens in the system's render server and
/// costs the app almost nothing; a SwiftUI timeline here re-laid out the whole Island 15 times a second.
struct EqualizerBars: View {
    let playing: Bool
    var tint: Color = .white
    var barCount = 4
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EqualizerLayers(moving: playing && !reduceMotion, still: playing, color: NSColor(tint), barCount: barCount, height: height)
            .frame(width: CGFloat(barCount) * 3 + CGFloat(max(0, barCount - 1)) * 2, height: height)
            .accessibilityHidden(true)
    }
}

private struct EqualizerLayers: NSViewRepresentable {
    let moving: Bool
    /// Not moving: show the resting pattern of a playing track (reduced motion) rather than flat bars.
    let still: Bool
    let color: NSColor
    let barCount: Int
    let height: CGFloat

    func makeNSView(context: Context) -> EqualizerNSView { EqualizerNSView() }
    func updateNSView(_ view: EqualizerNSView, context: Context) {
        view.apply(.init(moving: moving, still: still, color: color, barCount: barCount, height: height))
    }
}

private final class EqualizerNSView: NSView {
    struct Style: Equatable { var moving: Bool; var still: Bool; var color: NSColor; var barCount: Int; var height: CGFloat }

    private static let speeds: [Double] = [5.1, 6.7, 4.3, 7.4, 5.8]
    private static let phases: [Double] = [0, 1.3, 2.1, 0.7, 2.9]
    private static let resting: [CGFloat] = [0.5, 0.8, 0.6, 0.7, 0.5]
    private var bars: [CALayer] = []
    private var style: Style?

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Clicks go to the Island, not to the bars.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ next: Style) {
        guard next != style else { return }   // SwiftUI updates often; only a real change restarts the animation
        style = next
        rebuild()
    }

    /// Core Animation drops animations when a view leaves its window, so start them again when it returns.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { rebuild() }
    }

    private func rebuild() {
        guard let style, let root = layer else { return }
        bars.forEach { $0.removeFromSuperlayer() }
        bars = (0..<style.barCount).map { i in
            let bar = CALayer()
            let h = style.moving ? value(i, at: 0, style) : (style.still ? style.height * Self.resting[i % 5] : 3)
            bar.bounds = CGRect(x: 0, y: 0, width: 3, height: h)
            bar.position = CGPoint(x: CGFloat(i) * 5 + 1.5, y: style.height / 2)
            bar.cornerRadius = 1.5
            bar.backgroundColor = style.color.cgColor
            root.addSublayer(bar)
            if style.moving {
                // One full swing of |sin|, repeated forever.
                let period = 2 * Double.pi / Self.speeds[i % 5]
                let steps = 16
                let move = CAKeyframeAnimation(keyPath: "bounds.size.height")
                move.values = (0...steps).map { value(i, at: period * Double($0) / Double(steps), style) }
                move.duration = period
                move.repeatCount = .infinity
                move.isRemovedOnCompletion = false
                move.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 15)
                bar.add(move, forKey: "equalize")
            }
            return bar
        }
    }

    private func value(_ i: Int, at t: Double, _ style: Style) -> CGFloat {
        let v = abs(sin(t * Self.speeds[i % 5] / 2 + Self.phases[i % 5]))
        return 3 + (style.height - 3) * CGFloat(0.25 + 0.75 * v)
    }
}

/// Live waveform driven by a 0...1 level (voice listening / speaking).
struct VoiceWaveform: View {
    let level: Double
    var tint: Color = .white
    var bars = 5
    var height: CGFloat = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<bars, id: \.self) { i in
                    let wobble = 0.5 + 0.5 * sin(t * 9 + Double(i) * 1.1)
                    Capsule().fill(tint)
                        .frame(width: 3, height: max(3, height * CGFloat(min(1, level * (0.45 + 0.55 * wobble)))))
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// Spinning arc used for "thinking".
struct ThinkingIndicator: View {
    var tint: Color = .white
    var size: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { ctx in
            let angle = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1 * 360
            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(AngularGradient(colors: [tint.opacity(0), tint], center: .center),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(reduceMotion ? 0 : angle))
                .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}

struct ProgressRing: View {
    let progress: Double?
    var tint: Color = .white
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.2)
            if let progress {
                Circle().trim(from: 0, to: max(0.02, progress))
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            } else {
                ThinkingIndicator(tint: tint, size: size)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Circular, borderless control with clear hover and pressed feedback.
struct IslandButtonStyle: ButtonStyle {
    var diameter: CGFloat = 34
    func makeBody(configuration: Configuration) -> some View {
        IslandButtonBody(label: configuration.label, isPressed: configuration.isPressed, diameter: diameter)
    }
}

private struct IslandButtonBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let diameter: CGFloat
    @LocalState private var hovering = false

    var body: some View {
        label
            .foregroundStyle(Color.white.opacity(isPressed ? 0.6 : 0.95))
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(Color.white.opacity(isPressed ? 0.16 : (hovering ? 0.1 : 0))))
            .scaleEffect(isPressed ? 0.88 : 1)
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Elapsed / remaining with a scrubbable bar. Uses a 1 s timeline only while playing.
struct PlaybackProgress: View {
    let item: NowPlaying
    let tint: Color
    let onSeek: (TimeInterval) -> Void
    @LocalState private var dragFraction: Double? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: item.isPlaying ? 0.5 : 3600)) { ctx in
            let duration = item.duration ?? 0
            let elapsed = item.currentElapsed(at: ctx.date) ?? 0
            let fraction = dragFraction ?? (duration > 0 ? min(1, elapsed / duration) : 0)
            HStack(spacing: 10) {
                Text(TimeFormatting.clock(dragFraction.map { $0 * duration } ?? elapsed))
                    .frame(width: 38, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule().fill(Color.white.opacity(0.88))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                    .frame(height: dragFraction == nil ? 4 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard item.canSeek, duration > 0 else { return }
                            dragFraction = min(1, max(0, v.location.x / max(1, geo.size.width)))
                        }
                        .onEnded { _ in
                            if let f = dragFraction, duration > 0 { onSeek(f * duration) }
                            dragFraction = nil
                        })
                    .animation(.easeOut(duration: 0.15), value: dragFraction == nil)
                }
                .frame(height: 16)
                Text(duration > 0 ? "-" + TimeFormatting.clock(max(0, duration - elapsed)) : "--:--")
                    .frame(width: 42, alignment: .leading)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.5))
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(TimeFormatting.clock(item.currentElapsed() ?? 0))
    }
}

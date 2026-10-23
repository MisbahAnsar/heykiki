import SwiftUI
import NudgeCore

extension MediaSourceKind {
    var tint: Color {
        switch self {
        case .spotify: return Color(red: 0.12, green: 0.84, blue: 0.38)
        case .mock: return Color(red: 0.55, green: 0.62, blue: 1.0)
        }
    }
}

/// Animated equalizer. Rendered at ~15 fps only while playing; fully paused (zero cost) otherwise.
struct EqualizerBars: View {
    let playing: Bool
    var tint: Color = .white
    var barCount = 4
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let speeds: [Double] = [5.1, 6.7, 4.3, 7.4, 5.8]
    private let phases: [Double] = [0, 1.3, 2.1, 0.7, 2.9]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !playing || reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule()
                        .fill(tint)
                        .frame(width: 3, height: barHeight(i, t))
                }
            }
            .frame(height: height)
            .animation(.linear(duration: 1.0 / 15.0), value: t)
        }
        .accessibilityHidden(true)
    }

    private func barHeight(_ i: Int, _ t: Double) -> CGFloat {
        guard playing else { return 3 }
        if reduceMotion { return height * [0.5, 0.8, 0.6, 0.7, 0.5][i % 5] }
        let v = abs(sin(t * speeds[i % speeds.count] / 2 + phases[i % phases.count]))
        return 3 + (height - 3) * CGFloat(0.25 + 0.75 * v)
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

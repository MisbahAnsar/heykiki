import SwiftUI
import NudgeCore

// The developer-mode assistant demo (MockAssistantService). Real Kiki sessions render in AISessionView.

struct CompactAssistantView: View {
    let phase: AssistantPhase
    let layout: IslandLayout
    let attached: Bool
    private let accent = Color(red: 0.62, green: 0.55, blue: 1.0)

    var body: some View {
        Wings(layout: layout, attached: attached) {
            Image(systemName: leadingSymbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(leadingColor)
                .symbolRenderingMode(.hierarchical)
        } trailing: {
            switch phase {
            case .listening(let level): VoiceWaveform(level: level, tint: accent, bars: 4, height: 14)
            case .thinking: ThinkingIndicator(tint: accent, size: 13)
            case .speaking: VoiceWaveform(level: 0.7, tint: .white, bars: 4, height: 12)
            case .working(let t): ProgressRing(progress: t.status == .running ? t.progress : 1, tint: t.status == .failed ? .red : accent, size: 15)
            case .error: Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.orange)
            case .idle, .session: EmptyView()
            }
        }
    }

    private var leadingSymbol: String {
        switch phase {
        case .listening: return "mic.fill"
        case .working(let t): return t.status == .succeeded ? "checkmark.circle.fill" : "sparkles"
        case .error: return "exclamationmark.triangle.fill"
        default: return "sparkles"
        }
    }

    private var leadingColor: Color {
        switch phase {
        case .working(let t) where t.status == .succeeded: return .green
        case .error: return .orange
        default: return accent
        }
    }
}

struct ExpandedAssistantView: View {
    let phase: AssistantPhase
    let topInset: CGFloat
    let cancel: () -> Void
    private let accent = Color(red: 0.62, green: 0.55, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(accent.opacity(0.18))
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                    Text("Kiki").font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.45))
                }
                Spacer()
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 26))
                .accessibilityLabel("Stop assistant")
            }
            detail
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset > 0 ? topInset + 6 : 16)
        .padding(.bottom, 12)
    }

    private var symbol: String {
        switch phase {
        case .listening: return "mic.fill"
        case .speaking: return "waveform"
        case .error: return "exclamationmark.triangle.fill"
        default: return "sparkles"
        }
    }

    private var title: String {
        switch phase {
        case .listening: return "Listening…"
        case .thinking: return "Thinking…"
        case .speaking: return "Speaking"
        case .working(let t): return t.title
        case .error: return "Something went wrong"
        case .idle, .session: return ""
        }
    }

    @ViewBuilder private var detail: some View {
        switch phase {
        case .listening(let level):
            VoiceWaveform(level: level, tint: accent, bars: 28, height: 26).frame(maxWidth: .infinity)
        case .thinking:
            HStack(spacing: 8) {
                ThinkingIndicator(tint: accent, size: 14)
                Text("Working out an answer").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.6))
            }
            .frame(height: 26)
        case .speaking(let text):
            Text(text).font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.85)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .working(let task):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(task.detail).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.7)).lineLimit(1)
                    Spacer()
                    if let total = task.totalSteps {
                        Text("Step \(task.step) of \(total)").font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(task.status == .succeeded ? Color.green : accent)
                            .frame(width: max(6, geo.size.width * (task.progress ?? 0.1)))
                    }
                }
                .frame(height: 5)
            }
        case .error(let message):
            Text(message).font(.system(size: 12)).foregroundStyle(Color.orange.opacity(0.9)).lineLimit(2)
        case .idle, .session:
            EmptyView()
        }
    }
}

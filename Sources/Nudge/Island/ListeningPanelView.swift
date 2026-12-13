import SwiftUI
import NudgeCore

/// The expanded Island while Kiki listens and thinks: compact, the waveform is the hero, and what you say appears live.
/// One view for listening → transcribing → thinking, so nothing is swapped out between stages: the bars settle into a
/// shimmer, the words stay where they were, and only the actions change. Sized by `ListeningLayout`.
struct ListeningPanelView: View {
    let s: AISnapshot
    let topInset: CGFloat
    let ai: AIControls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func handles(_ s: AISnapshot) -> Bool { ListeningLayout.handles(s) }

    private var thinking: Bool { s.stage == .thinking }
    private var transcript: String { s.transcript.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
            words
                .padding(.top, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if !s.listed.isEmpty {
                ChoiceList(choices: s.listed, pick: ai.pickChoice).padding(.top, 10)
            }
            actions
                .padding(.top, 10)
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset > 0 ? topInset + 4 : 12)
        .padding(.bottom, 10)
        .animation(IslandMotion.content(reduceMotion: reduceMotion), value: s.stage)
        .animation(IslandMotion.resize(reduceMotion: reduceMotion), value: ListeningLayout.lines(for: s))
    }

    // MARK: Waveform row

    private var hero: some View {
        HStack(spacing: 12) {
            ClosedGhost(mood: thinking ? .thinking : .listening, reduceMotion: reduceMotion)
                .frame(width: 20, height: 18)
                .accessibilityHidden(true)
            VoiceBars(mode: thinking ? .thinking : .listening, level: s.level, reduceMotion: reduceMotion,
                      bars: 31, height: 28, barWidth: 2.5, spacing: 3, variation: 0.4)
                .frame(maxWidth: .infinity)
            Button(action: ai.cancel) {
                Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold))
            }
            .buttonStyle(IslandButtonStyle(diameter: 22))
            .foregroundStyle(Color.white.opacity(0.55))
            .accessibilityLabel("Cancel")
            .help("Cancel (esc)")
        }
        .frame(height: 30)
    }

    // MARK: Live transcript

    @ViewBuilder private var words: some View {
        if transcript.isEmpty {
            Text(thinking ? "" : "Listening…")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.42))
                .lineLimit(1)
                .accessibilityLabel(thinking ? "Kiki is working on it" : "Kiki is listening")
        } else {
            Text(thinking ? "“\(transcript)”" : transcript)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.white.opacity(thinking ? 0.7 : 0.94))
                .lineSpacing(0)
                .lineLimit(thinking ? ListeningLayout.maxThinkingLines : ListeningLayout.maxListeningLines)
                .truncationMode(.head)   // while speaking, the newest words matter most
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .accessibilityLabel(thinking ? "You asked: \(transcript)" : "You said: \(transcript)")
        }
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 6) {
            if thinking {
                Spacer(minLength: 6)
                QuietButton(title: "Cancel", symbol: nil, action: ai.cancel)
                    .accessibilityLabel("Cancel")
            } else {
                QuietButton(title: "Type", symbol: "keyboard", action: ai.startTyping)
                    .accessibilityLabel("Type instead")
                Spacer(minLength: 6)
                EscHint()
                QuietButton(title: "Done", symbol: nil, emphasised: true, action: ai.finishListening)
                    .accessibilityLabel("Done, send what I said")
            }
        }
        .frame(height: 22)
    }
}

/// A light text button: no box until you hover it.
private struct QuietButton: View {
    let title: String
    let symbol: String?
    var emphasised = false
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 9).frame(height: 22)
            .foregroundStyle(Color.white.opacity(emphasised ? 0.95 : (hovering ? 0.9 : 0.6)))
            .background(Capsule().fill(Color.white.opacity(emphasised ? (hovering ? 0.2 : 0.13) : (hovering ? 0.08 : 0))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// "esc to cancel", drawn as a small key.
private struct EscHint: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("esc")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4).frame(height: 14)
                .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.white.opacity(0.22), lineWidth: 0.8))
            Text("to cancel").font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(Color.white.opacity(0.32))
        .padding(.trailing, 4)
        .accessibilityHidden(true)
    }
}

import SwiftUI
import NudgeCore

struct CompactMediaView: View {
    let item: NowPlaying
    let layout: IslandLayout
    let attached: Bool

    var body: some View {
        Wings(layout: layout, attached: attached) {
            ArtworkView(url: item.artworkURL, source: item.source, size: attached ? 20 : 22, cornerRadius: 6)
                .opacity(item.isPlaying ? 1 : 0.7)
        } trailing: {
            if item.isPlaying {
                EqualizerBars(playing: true, tint: item.source.tint, height: 13)
            } else {
                Image(systemName: "pause.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .overlay {
            if !attached {
                Text(item.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, layout.wingWidth + 4)
            }
        }
    }
}

/// The banner under the closed notch while Kiki takes and reads one picture of the screen, or searches the web.
struct LookingBanner: View {
    let line: String
    let symbol: String
    let layout: IslandLayout
    let attached: Bool
    let reduceMotion: Bool

    var body: some View {
        if attached {
            VStack(spacing: 0) {
                Wings(layout: layout, attached: true) {
                    KikiIcon(symbol: symbol, size: 15).foregroundStyle(Color.white)
                } trailing: {
                    ProcessingSpinner(reduceMotion: reduceMotion)
                }
                title.frame(height: layout.size.height - layout.notchInset - 4)
            }
        } else {
            HStack(spacing: 10) {
                KikiIcon(symbol: symbol, size: 16).foregroundStyle(Color.white)
                title
                Spacer(minLength: 4)
                ProcessingSpinner(reduceMotion: reduceMotion)
            }
            .padding(.horizontal, 16)
            .frame(height: layout.size.height)
        }
    }

    private var title: some View {
        Text(line)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
    }
}

struct MediaBumpView: View {
    let item: NowPlaying
    let layout: IslandLayout
    let attached: Bool

    var body: some View {
        if attached {
            VStack(spacing: 0) {
                Wings(layout: layout, attached: true) {
                    ArtworkView(url: item.artworkURL, source: item.source, size: 20, cornerRadius: 6)
                } trailing: {
                    EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 13)
                }
                titleLine.padding(.horizontal, 18).frame(height: layout.size.height - layout.notchInset - 4)
            }
        } else {
            HStack(spacing: 10) {
                ArtworkView(url: item.artworkURL, source: item.source, size: 32, cornerRadius: 8)
                titleLine
                Spacer(minLength: 4)
                EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 13)
            }
            .padding(.horizontal, 12)
            .frame(height: layout.size.height)
        }
    }

    private var titleLine: some View {
        HStack(spacing: 5) {
            Text(item.title).foregroundStyle(Color.white)
            if !item.artist.isEmpty {
                Text("·").foregroundStyle(Color.white.opacity(0.4))
                Text(item.artist).foregroundStyle(Color.white.opacity(0.6)).layoutPriority(-1)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: attached ? .center : .leading)
    }
}

// MARK: - Expanded

struct ExpandedMediaView: View {
    let item: NowPlaying
    let topInset: CGFloat
    let actions: IslandActions
    var voiceEnabled = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkView(url: item.artworkURL, source: item.source, size: 58, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.58))
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
                Spacer(minLength: 6)
                if voiceEnabled {
                    Button(action: actions.ai.startVoice) {
                        Image(systemName: "mic.fill").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(IslandButtonStyle(diameter: 28))
                    .help("Ask Kiki (hold ⌃Space to talk, let go to send)")
                    .accessibilityLabel("Ask Kiki")
                }
                VStack(alignment: .trailing, spacing: 8) {
                    Image(systemName: item.source.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(item.source.tint)
                        .accessibilityLabel(item.source.displayName)
                    EqualizerBars(playing: item.isPlaying, tint: item.source.tint, height: 12)
                }
            }
            if item.duration != nil {
                PlaybackProgress(item: item, tint: item.source.tint) { actions.perform(.seek($0)) }
            } else {
                Color.clear.frame(height: 16)
            }
            HStack(spacing: 26) {
                Button { actions.perform(.previous) } label: {
                    Image(systemName: "backward.fill").font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .disabled(!item.canSkip)
                .accessibilityLabel("Previous track")

                Button { actions.perform(.togglePlayPause) } label: {
                    Image(systemName: item.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IslandButtonStyle(diameter: 38))
                .accessibilityLabel(item.isPlaying ? "Pause" : "Play")

                Button { actions.perform(.next) } label: {
                    Image(systemName: "forward.fill").font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(IslandButtonStyle(diameter: 32))
                .disabled(!item.canSkip)
                .accessibilityLabel("Next track")
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset > 0 ? topInset + 6 : 16)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if item.isAdvertisement { return "Advertisement" }
        let parts = [item.artist, item.album].filter { !$0.isEmpty && $0 != item.title }
        return parts.isEmpty ? item.source.displayName : parts.joined(separator: " - ")
    }
}

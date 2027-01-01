import SwiftUI
import NudgeCore

/// A monitor just connected. The notch opens into this card and waits for a choice.
struct DisplayAskView: View {
    let ask: DisplayAsk
    let topInset: CGFloat
    var stacked = false
    let chooseMonitor: () -> Void
    let keepMac: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: stacked ? 14 : 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "display")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monitor connected")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text("Where should Kiki show up?")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 0)
            }
            Group {
                if stacked {
                    VStack(spacing: 8) { choices }
                } else {
                    HStack(spacing: 8) { choices }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, topInset + 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Monitor connected. Where should Kiki show up?")
    }

    @ViewBuilder private var choices: some View {
        DisplayChoiceButton(title: "This Mac", symbol: "laptopcomputer", prominent: false, action: keepMac)
        DisplayChoiceButton(title: ask.monitorTitle, symbol: "display", prominent: true, action: chooseMonitor)
    }
}

/// One place Kiki can sit. The monitor is the filled choice; this Mac stays quiet until it is picked.
private struct DisplayChoiceButton: View {
    let title: String
    let symbol: String
    let prominent: Bool
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.92))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                Capsule().fill(prominent
                    ? Color.white.opacity(hovering ? 1 : 0.92)
                    : Color.white.opacity(hovering ? 0.18 : 0.1))
            )
            .overlay {
                if !prominent {
                    Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.75)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(prominent ? "Show Kiki on \(title)" : "Keep Kiki on this Mac")
    }
}

import NudgeCore
import SwiftUI

/// The options Kiki found: tap one (or say "the second one") and only that one opens.
struct ChoiceList: View {
    let choices: [KikiChoice]
    let pick: (Int) -> Void

    var body: some View {
        VStack(spacing: AISizing.choiceGap) {
            ForEach(Array(choices.enumerated()), id: \.offset) { i, c in
                ChoiceRow(number: i + 1, choice: c) { pick(i) }
            }
        }
    }
}

private struct ChoiceRow: View {
    let number: Int
    let choice: KikiChoice
    let open: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Text("\(number)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.white.opacity(0.1)))
                Text(choice.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(choice.source)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .lineLimit(1)
                    .layoutPriority(-1)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(hovering ? 0.9 : 0.3))
            }
            .padding(.horizontal, 9)
            .frame(height: AISizing.choiceRow)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovering ? 0.13 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Option \(number): \(choice.name), \(choice.source)")
        .accessibilityHint("Opens it in your browser")
    }
}

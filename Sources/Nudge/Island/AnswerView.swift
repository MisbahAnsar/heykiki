import SwiftUI
import NudgeCore

/// The body of a finished Kiki answer: Markdown-lite blocks in white on black, wrapped to the card, scrolling inside
/// the Island's max size with soft fades at the edges that have more text. Very long answers show their summary
/// until "Show more" (`showAll`).
struct AnswerView: View {
    let text: String
    /// Short replies use the larger "Kiki speaking" type.
    let large: Bool
    let showAll: Bool
    var reduceMotion = false
    /// The user scrolled the body (holds the auto-dismiss).
    var onScroll: () -> Void = {}

    @LocalState private var offset: CGFloat = 0
    @LocalState private var contentHeight: CGFloat = 0
    @LocalState private var viewport: CGFloat = 0

    private var fontSize: CGFloat { large ? AISizing.shortAnswerFont : AISizing.longAnswerFont }

    private var shownBlocks: [AnswerBlock] {
        let all = AnswerFormatting.blocks(text)
        return !showAll && AnswerFormatting.needsSummary(text) ? AnswerFormatting.summary(all) : all
    }

    var body: some View {
        let blocks = shownBlocks
        GeometryReader { outer in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    if blocks.isEmpty {
                        Text("No answer to show.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.white.opacity(0.5))
                    }
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                        AnswerBlockView(block: b, fontSize: fontSize, large: large)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, large ? 0 : 8)   // room for the overlay scroller
                .textSelection(.enabled)
                .background(GeometryReader { g in
                    Color.clear.preference(key: AnswerScrollKey.self,
                                           value: [g.frame(in: .named(Self.space)).minY, g.size.height])
                })
            }
            .coordinateSpace(name: Self.space)
            // A card that grows into place must open on the first line, not wherever the old size left it.
            .defaultScrollAnchor(.top)
            .scrollIndicators(overflows ? .automatic : .hidden)
            .scrollDisabled(!overflows)
            .onPreferenceChange(AnswerScrollKey.self) { v in
                guard v.count == 2 else { return }
                if abs(v[0] - offset) > 0.5 {
                    let userScrolled = contentHeight > 0 && abs(v[1] - contentHeight) < 0.5
                    offset = v[0]
                    if userScrolled { onScroll() }
                }
                if abs(v[1] - contentHeight) > 0.5 { contentHeight = v[1] }
            }
            .onAppear { viewport = outer.size.height }
            .onChange(of: outer.size.height) { _, h in viewport = h }
            .mask(fadeMask)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(showAll || !AnswerFormatting.needsSummary(text) ? "Answer" : "Answer summary")
    }

    private static let space = "answer.scroll"

    private var overflows: Bool { contentHeight > viewport + 1 }
    private var fadeTop: Bool { overflows && offset < -1 }
    private var fadeBottom: Bool { overflows && contentHeight + offset > viewport + 1 }

    private var fadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: fadeTop ? 14 : 0)
            Rectangle().fill(Color.black)
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: fadeBottom ? 18 : 0)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: fadeTop)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: fadeBottom)
    }
}

private struct AnswerScrollKey: PreferenceKey {
    static let defaultValue: [CGFloat] = []
    static func reduce(value: inout [CGFloat], nextValue: () -> [CGFloat]) {
        let n = nextValue()
        if !n.isEmpty { value = n }
    }
}

/// One block. Right-to-left paragraphs (Arabic, Hebrew …) lay out from the right; code always reads left to right.
private struct AnswerBlockView: View {
    let block: AnswerBlock
    let fontSize: CGFloat
    let large: Bool

    private var textColor: Color { Color.white.opacity(large ? 0.94 : 0.88) }
    private var weight: Font.Weight { large ? .medium : .regular }

    var body: some View {
        switch block {
        case .paragraph(let t):
            styled(t).directional(t)
        case .heading(let t, let level):
            Text(AnswerInline.styled(t, size: fontSize + (level <= 2 ? 1 : 0), weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)
                .directional(t)
        case .bullet(let t, let depth):
            row(marker: "•", t, depth: depth)
        case .numbered(let t, let n, let depth):
            row(marker: n, t, depth: depth)
        case .code(let t, _):
            Text(t)
                .font(.system(size: fontSize - 1.5, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.86))
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                .environment(\.layoutDirection, .leftToRight)
        case .quote(let t):
            HStack(alignment: .top, spacing: 8) {
                Capsule().fill(Color.white.opacity(0.22)).frame(width: 2)
                styled(t).foregroundStyle(Color.white.opacity(0.68))
            }
            .fixedSize(horizontal: false, vertical: true)
            .directional(t)
        case .rule:
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1).padding(.vertical, 4)
        }
    }

    private func styled(_ t: String) -> some View {
        Text(AnswerInline.styled(t, size: fontSize, weight: weight))
            .foregroundStyle(textColor)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(marker: String, _ t: String, depth: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(marker)
                .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.5))
            styled(t)
        }
        .padding(.leading, CGFloat(depth) * 14)
        .directional(t)
    }
}

private extension View {
    /// Lays the block out right to left when its text is.
    func directional(_ text: String) -> some View {
        environment(\.layoutDirection, AnswerFormatting.isRightToLeft(text) ? .rightToLeft : .leftToRight)
    }
}

/// Inline Markdown runs styled for the dark card.
enum AnswerInline {
    static func styled(_ text: String, size: CGFloat, weight: Font.Weight) -> AttributedString {
        var a = AnswerFormatting.inline(text)
        a.font = .system(size: size, weight: weight)
        for run in a.runs {
            let r = run.range
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    a[r].font = .system(size: size - 1, weight: .regular, design: .monospaced)
                    a[r].backgroundColor = Color.white.opacity(0.1)
                } else if intent.contains(.stronglyEmphasized) {
                    a[r].font = .system(size: size, weight: .semibold)
                    if intent.contains(.emphasized) { a[r].font = .system(size: size, weight: .semibold).italic() }
                } else if intent.contains(.emphasized) {
                    a[r].font = .system(size: size, weight: weight).italic()
                }
                if intent.contains(.strikethrough) { a[r].strikethroughStyle = .single }
            }
            if run.link != nil {
                a[r].underlineStyle = .single
                a[r].foregroundColor = Color.white
            }
        }
        return a
    }
}

import NudgeCore
import SwiftUI

/// The pages an answer from the web came from, as links under it. Each names its site; hovering shows the page's title
/// and its whole address.
struct SourceLinks: View {
    let sources: [WebSource]
    let open: (WebSource) -> Void

    var body: some View {
        // Narrow cards (side placement) drop the word first, then shorten the names.
        ViewThatFits(in: .horizontal) {
            row(labelled: true, whole: true)
            row(labelled: false, whole: true)
            row(labelled: false, whole: false)
        }
        .frame(height: AISizing.sourceRow)
    }

    private func row(labelled: Bool, whole: Bool) -> some View {
        HStack(spacing: 6) {
            if labelled {
                Text("From the web").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.5)).fixedSize()
            }
            ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                SourceLink(source: source) { open(source) }.fixedSize(horizontal: whole, vertical: false)
            }
            if !whole { Spacer(minLength: 0) }
        }
    }
}

private struct SourceLink: View {
    let source: WebSource
    let open: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                // Cut at the front: the end of the name is what says whose site it is.
                Text(source.site).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.head)
                Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold)).opacity(hovering ? 1 : 0.55)
            }
            .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.85))
            .padding(.horizontal, 9)
            .frame(height: AISizing.sourceRow)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.2 : 0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(source.title)\n\(source.url)")
        .accessibilityLabel("Source: \(source.title), \(source.site)")
        .accessibilityHint("Opens the page in your browser")
        .accessibilityAddTraits(.isLink)
    }
}

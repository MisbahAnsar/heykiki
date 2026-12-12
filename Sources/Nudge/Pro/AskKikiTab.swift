import SwiftUI
import NudgeCore

/// Lets other parts of the app run an example sentence as if you had said it.
@MainActor
enum KikiTry {
    static var submit: (String) -> Void = { _ in }
}

/// Settings › Ask Kiki: everything she can do, as sentences you can try with one click.
struct AskKikiTab: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hold ⌃Space (or tap the mic in the notch), say it, then let go.").kfont(14, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                    Text("Press Try to run an example. Ones about your selected text need a selection first.").kfont(12).foregroundStyle(Kiki.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).kpadding(15).kikiGlass(radius: 16, opacity: 0.72)
                KikiColumns { ForEach(KikiExamples.groups) { g in group(g) } }
            }
            .kpadding(.horizontal, 28).kpadding(.top, 6).kpadding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private func group(_ g: KikiExampleGroup) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                KikiIconTile(symbol: g.symbol, tint: .purple, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.title).kfont(13.5, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                    Text(g.blurb).kfont(11.5).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(g.items) { e in
                HStack(spacing: 8) {
                    Text("“\(e.text)”").kfont(12.5, .medium).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if e.tryable { Button("Try") { KikiTry.submit(e.text) }.buttonStyle(KikiSecondaryButton(compact: true)) }
                    else { Text("select text first").kfont(11).foregroundStyle(Kiki.ink3) }
                }
                .kpadding(.leading, 40)
            }
        }
        .kpadding(15).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).kikiGlass(radius: 16, opacity: 0.72)
    }
}

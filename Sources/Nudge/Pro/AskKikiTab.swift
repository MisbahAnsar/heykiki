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
                    Text("Hold ⌃Space (or tap the mic in the notch), say it, then let go.").font(Kiki.heading(14)).foregroundStyle(Kiki.ink)
                    Text("Press Try to run an example. Ones about your selected text need a selection first.").font(.system(size: 12)).foregroundStyle(Kiki.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(15).kikiGlass(radius: 16, opacity: 0.72)
                ForEach(KikiExamples.groups) { g in group(g) }
            }
            .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private func group(_ g: KikiExampleGroup) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                KikiIconTile(symbol: g.symbol, tint: .purple, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.title).font(Kiki.heading(13.5)).foregroundStyle(Kiki.ink)
                    Text(g.blurb).font(.system(size: 11.5)).foregroundStyle(Kiki.ink3).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(g.items) { e in
                HStack(spacing: 8) {
                    Text("“\(e.text)”").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Kiki.ink2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if e.tryable { Button("Try") { KikiTry.submit(e.text) }.buttonStyle(KikiSecondaryButton(compact: true)) }
                    else { Text("select text first").font(.system(size: 11)).foregroundStyle(Kiki.ink3) }
                }
                .padding(.leading, 40)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading).kikiGlass(radius: 16, opacity: 0.72)
    }
}

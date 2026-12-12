import SwiftUI
import AppKit

/// Layout that follows the window's size (`LayoutScale`). Each window sets these; everything else (the notch
/// included) keeps the defaults and is drawn exactly as before.
private struct UIScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
private struct KikiColumnsKey: EnvironmentKey { static let defaultValue = 1 }
private struct KikiIsRoomyKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
    var kikiColumns: Int {
        get { self[KikiColumnsKey.self] }
        set { self[KikiColumnsKey.self] = newValue }
    }
    /// The window is noticeably bigger than it opened.
    var kikiIsRoomy: Bool {
        get { self[KikiIsRoomyKey.self] }
        set { self[KikiIsRoomyKey.self] = newValue }
    }
}

private struct ScaledFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    @Environment(\.uiScale) private var scale

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight, design: design))
    }
}

private struct ScaledPadding: ViewModifier {
    let edges: Edge.Set
    let length: CGFloat
    @Environment(\.uiScale) private var scale

    func body(content: Content) -> some View { content.padding(edges, length * scale) }
}

private struct ScaledFrame: ViewModifier {
    var width: CGFloat?, height: CGFloat?, minWidth: CGFloat?, minHeight: CGFloat?
    @Environment(\.uiScale) private var scale

    func body(content: Content) -> some View {
        content
            .frame(width: width.map { $0 * scale }, height: height.map { $0 * scale })
            .frame(minWidth: minWidth.map { $0 * scale }, minHeight: minHeight.map { $0 * scale })
    }
}

extension View {
    /// A system font that grows with the window.
    func kfont(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design))
    }
    func kpadding(_ edges: Edge.Set, _ length: CGFloat) -> some View { modifier(ScaledPadding(edges: edges, length: length)) }
    func kpadding(_ length: CGFloat) -> some View { modifier(ScaledPadding(edges: .all, length: length)) }
    func kframe(width: CGFloat? = nil, height: CGFloat? = nil, minWidth: CGFloat? = nil, minHeight: CGFloat? = nil) -> some View {
        modifier(ScaledFrame(width: width, height: height, minWidth: minWidth, minHeight: minHeight))
    }
}

/// Cards in one column, or two side by side when the window is wide. Reads left to right, then down, and the cards
/// in a row are the same height.
struct KikiColumns<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content
    @Environment(\.kikiColumns) private var columns

    var body: some View {
        Rows(columns: columns, spacing: spacing) { content() }
    }

    private struct Rows: Layout {
        let columns: Int
        let spacing: CGFloat

        private func rows(_ width: CGFloat, _ subviews: Subviews) -> [(views: ArraySlice<LayoutSubview>, height: CGFloat)] {
            let all = Array(subviews)
            let cell = ProposedViewSize(width: cellWidth(width), height: nil)
            return stride(from: 0, to: all.count, by: max(1, columns)).map { start in
                let row = all[start..<min(start + max(1, columns), all.count)]
                return (row, row.map { $0.sizeThatFits(cell).height }.max() ?? 0)
            }
        }

        private func cellWidth(_ width: CGFloat) -> CGFloat {
            max(0, (width - spacing * CGFloat(max(1, columns) - 1)) / CGFloat(max(1, columns)))
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions().width
            let rows = rows(width, subviews)
            let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
            return CGSize(width: width, height: height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
            var y = bounds.minY
            for row in rows(bounds.width, subviews) {
                var x = bounds.minX
                for view in row.views {
                    view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: cellWidth(bounds.width), height: row.height))
                    x += cellWidth(bounds.width) + spacing
                }
                y += row.height + spacing
            }
        }
    }
}

/// Tells a view whether its own window is full screen (the window controls are hidden there).
struct FullScreenReader: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) {
        view.onChange = { isFullScreen = $0 }
        view.report()
    }

    final class Reader: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            for (name, full) in [(NSWindow.willEnterFullScreenNotification, true), (NSWindow.willExitFullScreenNotification, false)] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onChange?(full) }
                })
            }
            report()
        }

        func report() {
            guard let window else { return }
            let full = window.styleMask.contains(.fullScreen)
            DispatchQueue.main.async { [weak self] in self?.onChange?(full) }
        }
    }
}

/// A settings form that splits into two side by side when the window is wide. One grouped Form keeps its sections
/// to a fixed width, which would leave them stranded in the middle of a big window.
struct KikiFormColumns<Left: View, Right: View>: View {
    @ViewBuilder var left: () -> Left
    @ViewBuilder var right: () -> Right
    @Environment(\.kikiColumns) private var columns

    var body: some View {
        if columns > 1 {
            HStack(alignment: .top, spacing: 0) {
                Form { left() }.formStyle(.grouped)
                Form { right() }.formStyle(.grouped)
            }
        } else {
            Form { left(); right() }.formStyle(.grouped)
        }
    }
}

/// A section that needs a heading only when it sits beside another one, so the two columns start level.
struct KikiColumnSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.kikiColumns) private var columns

    var body: some View {
        if columns > 1 { Section(title) { content() } } else { Section { content() } }
    }
}

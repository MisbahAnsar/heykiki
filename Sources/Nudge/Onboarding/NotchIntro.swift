import AppKit
import SwiftUI
import NudgeCore

/// First launch: the notch opens, Kiki says hello in white-on-black text, and the notch closes again before the
/// welcome window appears. About five seconds; a click skips it. Pure black so it reads as the hardware notch growing.
/// Reduce Motion: a short fade with the text shown whole. Nothing runs once it has finished (the window is closed).
@MainActor
final class NotchIntroController {
    private var window: NSWindow?
    private var finish: (() -> Void)?

    var isPlaying: Bool { window != nil }

    /// Plays the hello on `screen` (or the notched / main screen) and calls `completion` when it is over or skipped.
    func play(on screen: NSScreen? = nil, completion: @escaping () -> Void) {
        if window != nil { stop() }
        guard let screen = screen ?? Self.notchedScreen() else { completion(); return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let script = NotchIntroScript(reduceMotion: reduceMotion)
        let geo = Self.geometry(for: screen)

        let size = NotchIntroView.canvas
        let frame = NSRect(x: (geo.centerX - size.width / 2).rounded(), y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        let w = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)   // just above the Island panel
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        w.title = "Kiki says hello"
        w.setAccessibilityRole(.popover)
        finish = completion
        w.contentView = NSHostingView(rootView: NotchIntroView(
            script: script, notch: geo.notch, attached: geo.attached, reduceMotion: reduceMotion,
            onFinished: { [weak self] in self?.stop() }))
        window = w
        w.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: script.lines.joined(separator: " "),
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Ends the hello now (finished, clicked, or the tour was closed) and runs the completion once, unless told not to.
    func stop(runCompletion: Bool = true) {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        let f = finish
        finish = nil
        if runCompletion { f?() }
    }

    /// The built-in (notched) display when there is one, else the main display.
    static func notchedScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Where the notch is on `screen` and how big it is. Non-notch screens start from a small pill under the menu bar.
    static func geometry(for screen: NSScreen) -> (centerX: CGFloat, notch: CGSize, attached: Bool) {
        let frame = screen.frame
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        let info = NotchInfo.detect(screenWidth: frame.width, safeAreaTop: screen.safeAreaInsets.top,
                                    auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
                                    auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width,
                                    menuBarHeight: menuBar)
        var centerX = frame.midX
        if info.hasNotch, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            let c = frame.minX + (l.maxX + r.minX) / 2 - l.minX
            if (frame.minX...frame.maxX).contains(c) { centerX = c }
        }
        if info.hasNotch { return (centerX, CGSize(width: info.width, height: info.height), true) }
        return (centerX, CGSize(width: 120, height: menuBar), false)
    }
}

struct NotchIntroView: View {
    let script: NotchIntroScript
    /// The hardware notch (or, without one, the menu bar height and a small starting width).
    let notch: CGSize
    /// True on a notched screen: the shape hangs from the top edge. False: a floating pill under the menu bar.
    let attached: Bool
    let reduceMotion: Bool
    var onFinished: () -> Void

    /// The window is a fixed transparent canvas; the black shape grows inside it.
    static let canvas = CGSize(width: 520, height: 230)
    static let open = CGSize(width: 392, height: 128)

    @LocalState private var start = Date()
    @LocalState private var done = false

    var body: some View {
        TimelineView(.animation(paused: done)) { context in
            let t = context.date.timeIntervalSince(start)
            frame(at: t)
                .onChange(of: script.phase(at: t) == .finished) { _, finished in
                    if finished && !done { done = true; onFinished() }
                }
        }
        .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture { if !done { done = true; onFinished() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(script.lines.joined(separator: " "))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityAction(named: "Skip") { if !done { done = true; onFinished() } }
    }

    @ViewBuilder private func frame(at t: Double) -> some View {
        let o = script.openness(at: t)
        // Reduce Motion: the shape doesn't grow, it only fades.
        let grow = reduceMotion ? 1 : o
        let topGap: CGFloat = attached ? 0 : notch.height + 6
        let w = notch.width + (Self.open.width - notch.width) * grow
        let h = (attached ? notch.height : 34) + (Self.open.height - (attached ? notch.height : 34)) * grow
        let bottomRadius = 10 + 22 * grow
        let topRadius: CGFloat = attached ? 0 : bottomRadius
        let content = reduceMotion ? o : max(0, (o - 0.55) / 0.45)
        let lines = script.visibleLines(at: t)

        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
                                   bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius, style: .continuous)
                .fill(Color.black)
                .frame(width: w, height: h)
                .shadow(color: .black.opacity(0.35 * grow), radius: 18 * grow, y: 8 * grow)
            HStack(alignment: .center, spacing: 14) {
                ghost(t: t)
                VStack(alignment: .leading, spacing: 4) {
                    Text(lines.first ?? "").font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Text(lines.count > 1 ? lines[1] : "").font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white.opacity(0.72))
                }
                .frame(width: 250, alignment: .leading)
            }
            .frame(width: Self.open.width - 40, height: Self.open.height - (attached ? notch.height : 0), alignment: .leading)
            .padding(.top, attached ? notch.height - 6 : 0)
            .opacity(content)
            .scaleEffect(reduceMotion ? 1 : 0.94 + 0.06 * content, anchor: .top)
        }
        .opacity(reduceMotion ? o : 1)
        .padding(.top, topGap)
        .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .top)
    }

    /// The white ghost; a small wave while she talks (none with Reduce Motion).
    private func ghost(t: Double) -> some View {
        let talking = !reduceMotion && script.phase(at: t) == .talking
        let wave = talking ? sin((t - script.talkStart) * 9) * 6 : 0
        return Group {
            if let img = KikiGhost.image {
                Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "face.dashed").resizable().scaledToFit()
            }
        }
        .foregroundStyle(.white)
        .frame(width: 46, height: 46)
        .rotationEffect(.degrees(wave), anchor: .bottom)
        .shadow(color: Color(red: 0.72, green: 0.62, blue: 1).opacity(0.55), radius: 10)
    }
}

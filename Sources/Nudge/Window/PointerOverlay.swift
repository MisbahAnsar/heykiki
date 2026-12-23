import AppKit
import NudgeCore
import SwiftUI

/// The ring Kiki draws around what she's pointing at: borderless, click-through, never activates, on every Space and
/// above other apps and the Island. It fades after a few seconds.
@MainActor
final class PointerOverlay {
    static let shared = PointerOverlay()

    private var window: NSWindow?
    private var hideTask: Task<Void, Never>?
    /// Developer diagnostics: where the last ring was drawn (AppKit coordinates).
    private(set) var lastWindowFrame: CGRect?
    private(set) var lastRing: CGRect?
    private let margin: CGFloat = 26

    /// - Parameter axFrame: the element in Accessibility coordinates (top-left of the main display).
    func show(axFrame: CGRect, hold: TimeInterval = 4.5) {
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let ring = PointGeometry.ring(around: PointGeometry.appKitRect(axFrame, primaryScreenHeight: mainHeight))
        let frame = ring.insetBy(dx: -margin, dy: -margin)
        let w = window ?? makeWindow()
        window = w
        hideTask?.cancel()
        w.setFrame(frame, display: false)
        w.contentView = NSHostingView(rootView: PointerRingView(ring: ring.size, margin: margin))
        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; w.animator().alphaValue = 1 }
        lastWindowFrame = frame
        lastRing = ring
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.6; w.animator().alphaValue = 0 }, completionHandler: {
                MainActor.assumeIsolated { if self?.hideTask?.isCancelled == false || self?.hideTask == nil { w.orderOut(nil) } }
            })
        }
    }

    func hide() {
        hideTask?.cancel()
        window?.orderOut(nil)
    }

    var isVisible: Bool { window?.isVisible == true }

    /// Developer mode: the ring as a PNG (our own window only).
    func snapshot(to url: URL) -> Bool {
        guard let v = window?.contentView, v.bounds.width > 1, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return false }
        v.cacheDisplay(in: v.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }

    /// A non-activating panel, like the Island: macOS keeps a plain window out of another app's full-screen Space
    /// (Brave or Safari in full screen showed no ring at all).
    private func makeWindow() -> NSWindow {
        let w = PointerWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isFloatingPanel = true
        w.hidesOnDeactivate = false
        w.becomesKeyOnlyIfNeeded = true
        // After `isFloatingPanel`, which drops the level to "floating". Above the Island (+3): its answer card can sit
        // right over a control at the top of the screen (Safari's Share button), and the ring is gone in seconds.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        return w
    }
}

private final class PointerWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private struct PointerRingView: View {
    let ring: CGSize
    let margin: CGFloat
    @LocalState private var settled = false
    private let color = Color(red: 1.0, green: 0.82, blue: 0.22)

    var body: some View {
        let corner = min(12, min(ring.width, ring.height) / 2)
        ZStack {
            RoundedRectangle(cornerRadius: corner + 8)
                .stroke(color.opacity(settled ? 0 : 0.85), lineWidth: 3)
                .frame(width: ring.width + (settled ? 0 : margin * 1.4), height: ring.height + (settled ? 0 : margin * 1.4))
            RoundedRectangle(cornerRadius: corner)
                .stroke(Color.black.opacity(0.35), lineWidth: 7)
                .frame(width: ring.width, height: ring.height)
            RoundedRectangle(cornerRadius: corner)
                .stroke(color, lineWidth: 3.5)
                .frame(width: ring.width, height: ring.height)
        }
        .frame(width: ring.width + margin * 2, height: ring.height + margin * 2)
        .onAppear { withAnimation(.easeOut(duration: 0.8).repeatCount(3, autoreverses: false)) { settled = true } }
    }
}

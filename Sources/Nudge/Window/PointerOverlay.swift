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

/// A thin violet line (the Island's accent) a few points off the target, drawn on, over a white under-stroke with a
/// dark hairline inside and a soft glow outside, so it holds on white pages and black ones.
private struct PointerRingView: View {
    let ring: CGSize
    let margin: CGFloat
    @LocalState private var shown = false
    private let violet = Color(red: 0.62, green: 0.55, blue: 1.0)
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var contrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    /// `ring` carries 6 points of padding: the mark sits 4.5 off the target, clear of the glyphs.
    private var size: CGSize { CGSize(width: max(24, ring.width - 3), height: max(24, ring.height - 3)) }
    /// Small controls are pills or rounded squares; text and big areas get a gentle corner.
    private var corner: CGFloat { size.height <= 40 ? min(size.height / 2, 10) : 8 }
    private var line: CGFloat { contrast ? 2.5 : 1.75 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: corner, style: .continuous) }

    var body: some View {
        ZStack {
            shape.stroke(violet.opacity(0.35), lineWidth: 6).blur(radius: 5).opacity(shown ? 1 : 0)
            shape.trim(from: 0, to: shown ? 1 : 0).stroke(Color.white.opacity(contrast ? 1 : 0.85), style: StrokeStyle(lineWidth: line + 2, lineCap: .round))
            shape.trim(from: 0, to: shown ? 1 : 0).stroke(violet, style: StrokeStyle(lineWidth: line, lineCap: .round))
            shape.inset(by: line / 2 + 0.75).stroke(Color.black.opacity(contrast ? 0.7 : 0.35), lineWidth: 0.75).opacity(shown ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(180))
        .frame(width: ring.width + margin * 2, height: ring.height + margin * 2)
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(.easeOut(duration: 0.45)) { shown = true } }
        }
    }
}

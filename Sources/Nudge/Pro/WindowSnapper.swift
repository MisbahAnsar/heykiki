import AppKit
import ApplicationServices
import NudgeCore

/// Snaps or maximizes the frontmost (or target) window using Accessibility when already granted.
/// Never prompts for Accessibility permission on its own.
@MainActor
enum WindowSnapper {
    static func snap(_ side: WindowSnapSide, pid: pid_t?) -> String {
        guard AccessibilityAccess.isTrusted else {
            return "Choose the app in HeyKiki Settings so I can resize its windows."
        }
        let targetPID = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let targetPID, targetPID != ProcessInfo.processInfo.processIdentifier else {
            return "I couldn't find an app window to snap."
        }
        guard AccessibilityAccess.canControl(pid: targetPID) else {
            return "Choose that app for HeyKiki in System Settings so I can resize its windows."
        }
        let app = AXUIElementCreateApplication(targetPID)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef, CFGetTypeID(winRef) == AXUIElementGetTypeID() else {
            return "I couldn't find an active window to snap."
        }
        let window = winRef as! AXUIElement

        // Pick the screen that holds the window (or main screen).
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return "I couldn't read the display size." }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let vis = screen.visibleFrame
        // Convert AppKit bottom-left visibleFrame to Quartz top-left coordinates used by AXUIElement.
        let quartzVisible = CGRect(
            x: vis.origin.x,
            y: primaryHeight - vis.maxY,
            width: vis.width,
            height: vis.height
        )
        let target = WindowSnapCommand.targetFrame(side: side, visibleFrame: quartzVisible)

        var pos = CGPoint(x: target.origin.x, y: target.origin.y)
        var size = CGSize(width: target.width, height: target.height)
        if let posVal = AXValueCreate(.cgPoint, &pos) {
            _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            _ = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        // Re-apply position once after size in case macOS clamped the window while growing.
        if let posVal = AXValueCreate(.cgPoint, &pos) {
            _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        return side.spokenConfirmation
    }
}

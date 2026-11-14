import Foundation

struct AppleScriptFailure: Error {
    let code: Int
    let message: String
    /// -1743: the user denied (or hasn't granted) Automation permission.
    var isPermissionDenied: Bool { code == -1743 || code == -10004 }
    /// macOS hasn't asked yet; HeyKiki waits for the user to tap Allow.
    var needsConsent: Bool { code == -1744 }
}

/// Runs AppleScript off the main thread on a single serial queue (NSAppleScript is not thread-safe
/// across concurrent use) and hops back to the main actor with the result.
final class AppleScriptRunner: @unchecked Sendable {
    static let shared = AppleScriptRunner()
    private let queue = DispatchQueue(label: "com.misbah.nudge.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]
    /// Apps we've confirmed HeyKiki may automate (checked without prompting).
    private var allowedTargets: Set<String> = []

    /// Runs `source` off the main thread.
    /// `target`: the bundle id the script talks to. Background reads never trigger the macOS Automation prompt:
    /// until the user taps Allow (Settings › Permissions or the welcome tour) they fail fast with -1744.
    /// `allowPrompt`: true only for actions the user just took (e.g. pressing play in the Island).
    func run(_ source: String, target: String? = nil, allowPrompt: Bool = false,
             completion: (@MainActor @Sendable (Result<String, AppleScriptFailure>) -> Void)? = nil) {
        queue.async { [self] in
            if let target, !allowPrompt, !allowedTargets.contains(target) {
                let status = PermissionCenter.determineAutomation(bundleID: target, ask: false)
                if status == 0 {
                    allowedTargets.insert(target)
                } else if status == -1744 {   // errAEEventWouldRequireUserConsent: not asked yet
                    let r: Result<String, AppleScriptFailure> = .failure(AppleScriptFailure(code: -1744, message: "Waiting for the user to allow Automation"))
                    Task { @MainActor in completion?(r) }
                    return
                }
            }
            let script: NSAppleScript
            if let cached = compiled[source] {
                script = cached
            } else if let s = NSAppleScript(source: source) {
                script = s
                compiled[source] = s
            } else {
                let r: Result<String, AppleScriptFailure> = .failure(AppleScriptFailure(code: -1, message: "Could not create script"))
                Task { @MainActor in completion?(r) }
                return
            }
            var error: NSDictionary?
            let output = script.executeAndReturnError(&error)
            let result: Result<String, AppleScriptFailure>
            if let error {
                let code = (error[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? -1
                let msg = error[NSAppleScript.errorMessage] as? String ?? "AppleScript error"
                result = .failure(AppleScriptFailure(code: code, message: msg))
                if code == -1743, let target { allowedTargets.remove(target) }
            } else {
                result = .success(output.stringValue ?? "")
            }
            Task { @MainActor in completion?(result) }
        }
    }
}

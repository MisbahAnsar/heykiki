import Foundation

struct AppleScriptFailure: Error {
    let code: Int
    let message: String
    /// -1743: the user denied (or hasn't granted) Automation permission.
    var isPermissionDenied: Bool { code == -1743 || code == -10004 }
}

/// Runs AppleScript off the main thread on a single serial queue (NSAppleScript is not thread-safe
/// across concurrent use) and hops back to the main actor with the result.
final class AppleScriptRunner: @unchecked Sendable {
    static let shared = AppleScriptRunner()
    private let queue = DispatchQueue(label: "com.misbah.nudge.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]

    func run(_ source: String, completion: (@MainActor @Sendable (Result<String, AppleScriptFailure>) -> Void)? = nil) {
        queue.async { [self] in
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
            } else {
                result = .success(output.stringValue ?? "")
            }
            Task { @MainActor in completion?(result) }
        }
    }
}

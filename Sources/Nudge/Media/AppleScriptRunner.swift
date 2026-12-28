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
    private let queue = DispatchQueue(label: "lol.heykiki.app.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]
    /// Apps we've confirmed HeyKiki may automate (checked without prompting).
    private var allowedTargets: Set<String> = []

    /// Targets confirmed as allowed. Touched from several threads, so guarded.
    private let lock = NSLock()
    private var checking: Set<String> = []
    private static let allowedKey = "AutomationAllowedTargets"
    private func isAllowed(_ t: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if allowedTargets.isEmpty { allowedTargets = Set(UserDefaults.standard.stringArray(forKey: Self.allowedKey) ?? []).union(["\u{0}"]) }
        return allowedTargets.contains(t)
    }
    /// A script to this app ran fine, so access is granted: remembered across launches (no more checks, no more waiting).
    private func markAllowed(_ t: String) {
        lock.lock(); allowedTargets.insert(t); let all = allowedTargets.subtracting(["\u{0}"]); lock.unlock()
        UserDefaults.standard.set(Array(all), forKey: Self.allowedKey)
    }
    /// Whether HeyKiki saw Automation of this target allowed before (kept across launches). Used by the Permissions page
    /// when the target app is closed, because macOS only answers the Automation question while that app runs.
    static func rememberedAllowed(_ t: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: allowedKey) ?? []).contains(t)
    }

    /// Records what macOS answered while the target app was running, so a later launch with it closed shows the truth.
    static func rememberPermission(_ t: String, allowed: Bool) {
        var all = Set(UserDefaults.standard.stringArray(forKey: allowedKey) ?? [])
        if allowed { all.insert(t) } else { all.remove(t) }
        UserDefaults.standard.set(Array(all), forKey: allowedKey)
        shared.lock.lock(); shared.allowedTargets = all.union(["\u{0}"]); shared.lock.unlock()
    }

    private func markDenied(_ t: String) {
        lock.lock(); allowedTargets.remove(t); let all = allowedTargets.subtracting(["\u{0}"]); lock.unlock()
        UserDefaults.standard.set(Array(all), forKey: Self.allowedKey)
    }

    private final class Once: @unchecked Sendable {
        private let l = NSLock(); private var done = false
        func fire(_ f: () -> Void) { l.lock(); let first = !done; done = true; l.unlock(); if first { f() } }
    }

    /// Asks macOS whether Automation of `target` is allowed, WITHOUT using the script queue: that call can take seconds
    /// (an app that is starting or busy), and while it waited on the queue every pause/play/volume command waited too.
    /// Gives up after 3 seconds with "not answering" (-1712); callers try again later.
    private func permission(for target: String, _ done: @escaping @Sendable (Int32) -> Void) {
        lock.lock()
        if checking.contains(target) { lock.unlock(); done(-1712); return }   // already asking; don't pile up
        checking.insert(target); lock.unlock()
        let once = Once()
        let finish: @Sendable (Int32) -> Void = { [weak self] status in
            once.fire {
                self?.lock.lock(); self?.checking.remove(target); self?.lock.unlock()
                done(status)
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { finish(PermissionCenter.determineAutomation(bundleID: target, ask: false)) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 3) { finish(-1712) }
    }

    /// Runs `source` off the main thread.
    /// `target`: the bundle id the script talks to. Background reads never trigger the macOS Automation prompt:
    /// until the user taps Allow (Settings › Permissions or the welcome tour) they fail fast with -1744.
    /// `allowPrompt`: true only for actions the user just took (e.g. pressing play in the Island).
    func run(_ source: String, target: String? = nil, allowPrompt: Bool = false,
             completion: (@MainActor @Sendable (Result<String, AppleScriptFailure>) -> Void)? = nil) {
        if let target, !allowPrompt, !isAllowed(target) {
            permission(for: target) { [self] status in
                if status == 0 || status == -1712 {
                    // -1712: macOS didn't answer the question in time (Spotify can sit on it for many seconds). Run the
                    // script anyway: if access was never granted it fails with a permission error and is handled below.
                    execute(source, target: target, completion: completion)
                } else {
                    // -1744: not asked yet: wait for the user's Allow (Settings › Permissions).
                    let r: Result<String, AppleScriptFailure> = .failure(AppleScriptFailure(code: Int(status), message: "Waiting for the user to allow Automation"))
                    Task { @MainActor in completion?(r) }
                }
            }
            return
        }
        execute(source, target: target, completion: completion)
    }

    private func execute(_ source: String, target: String?, completion: (@MainActor @Sendable (Result<String, AppleScriptFailure>) -> Void)?) {
        queue.async { [self] in
            let script: NSAppleScript
            if let cached = compiled[source] {
                script = cached
            } else if let s = NSAppleScript(source: source) {
                script = s
                // Kept for the scripts that run all day. Ones with a song or an address in them would pile up.
                if compiled.count >= 40 { compiled.removeAll() }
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
                if code == -1743 || code == -1744, let target { markDenied(target) }
            } else {
                result = .success(output.stringValue ?? "")
                if let target { markAllowed(target) }
            }
            Task { @MainActor in completion?(result) }
        }
    }
}

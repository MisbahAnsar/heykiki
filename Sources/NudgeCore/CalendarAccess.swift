import EventKit
import Foundation

/// Calendar access as HeyKiki reads it.
///
/// EventKit answers `authorizationStatus(for: .event)` from the value it cached when the app first asked: a grant
/// made in System Settings while the app runs is not seen until the next launch, and neither is access turned off
/// (seen on macOS 27). Asking again for full access answers with the live state and shows no prompt once the person
/// has decided, so its answer is remembered here and wins over EventKit's cached status.
public enum CalendarAccess {
    /// The last live answer from `requestFullAccessToEvents`, when there is one.
    @MainActor private static var live: Bool?

    /// The Permissions screen's state for EventKit's answer, with a live answer applied when there is one.
    public static func state(_ status: EKAuthorizationStatus, live: Bool? = nil) -> PermissionState {
        if let live { return live ? .granted : .denied }
        if status == .fullAccess { return .granted }
        if status == .notDetermined { return .notDetermined }
        return .denied
    }

    /// What the app should act on right now.
    @MainActor public static var current: PermissionState {
        state(EKEventStore.authorizationStatus(for: .event), live: live)
    }

    @MainActor public static var isGranted: Bool { current == .granted }

    /// Whether a new event can be saved: full access, or add-only (write-only) access.
    @MainActor public static var canAdd: Bool {
        if let live { return live }
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .fullAccess || s == .writeOnly
    }

    /// Whether EventKit can be asked again: only once the person has decided (a refusal or a grant); asking while
    /// undecided would show its prompt.
    @MainActor public static var canRecheck: Bool {
        live != nil || EKEventStore.authorizationStatus(for: .event) != .notDetermined
    }

    /// Remember a live answer from `requestFullAccessToEvents`.
    @MainActor public static func record(_ granted: Bool) { live = granted }
}

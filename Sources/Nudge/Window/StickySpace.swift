import AppKit

/// Keeps the Island visually pinned at the notch while macOS switches Spaces or animates into
/// full-screen apps.
///
/// `.canJoinAllSpaces + .stationary` alone is not reliable on recent macOS: during a three-finger
/// swipe / Ctrl-Arrow the window is redrawn on the incoming Space and slides with the desktop.
/// The fix used by other notch apps is to put the window in its own window-server "space" with an
/// absolute level above every desktop, so Space transitions never move it (like the menu bar).
///
/// Uses private SkyLight calls, resolved at runtime with dlsym: if any symbol is missing on a
/// future macOS, this silently does nothing and the normal collection behaviour still applies.
/// Local app only (not App Store). Disable with `defaults write com.misbah.nudge IslandStickySpace -bool NO`.
@MainActor
final class StickySpace {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesOp = @convention(c) (Int32, CFArray) -> Int32
    private typealias WindowsOp = @convention(c) (Int32, CFArray, CFArray) -> Int32
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Int32

    private struct API {
        let connection: DefaultConnection
        let create: SpaceCreate
        let setLevel: SpaceSetLevel
        let show: SpacesOp
        let hide: SpacesOp
        let addWindows: WindowsOp
        let removeWindows: WindowsOp
        let destroy: SpaceDestroy
    }

    private static let api: API? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func sym<T>(_ name: String, _: T.Type) -> T? { dlsym(h, name).map { unsafeBitCast($0, to: T.self) } }
        guard let c = sym("_CGSDefaultConnection", DefaultConnection.self) ?? sym("CGSMainConnectionID", DefaultConnection.self),
              let cr = sym("CGSSpaceCreate", SpaceCreate.self),
              let lv = sym("CGSSpaceSetAbsoluteLevel", SpaceSetLevel.self),
              let sh = sym("CGSShowSpaces", SpacesOp.self),
              let hi = sym("CGSHideSpaces", SpacesOp.self),
              let aw = sym("CGSAddWindowsToSpaces", WindowsOp.self),
              let rw = sym("CGSRemoveWindowsFromSpaces", WindowsOp.self),
              let de = sym("CGSSpaceDestroy", SpaceDestroy.self) else { return nil }
        return API(connection: c, create: cr, setLevel: lv, show: sh, hide: hi, addWindows: aw, removeWindows: rw, destroy: de)
    }()

    static var isEnabledByUser: Bool {
        UserDefaults.standard.object(forKey: "IslandStickySpace") as? Bool ?? true
    }

    private var space: UInt64 = 0
    private var windowNumbers: [Int] = []
    private(set) var active = false

    /// Moves `window` into a dedicated top-level space. Returns false if unavailable.
    @discardableResult
    func attach(_ window: NSWindow) -> Bool {
        guard Self.isEnabledByUser, let api = Self.api, window.windowNumber > 0 else { return false }
        let cid = api.connection()
        if space == 0 {
            space = api.create(cid, 1, nil)   // flag 1: a plain space (other values make Finder draw desktop icons)
            guard space != 0 else { return false }
            _ = api.setLevel(cid, space, Int32.max)
            _ = api.show(cid, [NSNumber(value: space)] as CFArray)
        }
        guard !windowNumbers.contains(window.windowNumber) else { return true }
        _ = api.addWindows(cid, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
        windowNumbers.append(window.windowNumber)
        active = true
        Log.window.info("Island pinned in its own space")
        return true
    }

    func detachAll() {
        guard let api = Self.api, space != 0 else { return }
        let cid = api.connection()
        if !windowNumbers.isEmpty {
            _ = api.removeWindows(cid, windowNumbers.map { NSNumber(value: $0) } as CFArray, [NSNumber(value: space)] as CFArray)
        }
        _ = api.hide(cid, [NSNumber(value: space)] as CFArray)
        _ = api.destroy(cid, space)
        space = 0; windowNumbers = []; active = false
    }
}

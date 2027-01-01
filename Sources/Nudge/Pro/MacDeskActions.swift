import AppKit
import ApplicationServices
import Foundation
import NudgeCore

/// Runs a `MacDesk` action on this Mac. Lock uses the system shortcut; a screenshot needs Screen Recording.
@MainActor
enum MacDeskActions {
    static func run(_ action: MacDesk.Action, prefs: NudgePreferences) async -> String {
        switch action {
        case .openFolder(let name):
            let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return "I couldn't find your \(name) folder." }
            NSWorkspace.shared.open(url)
            return "Opened \(name)."
        case .findFile(let name):
            return await findFile(name)
        case .lock:
            guard AXIsProcessTrusted() else {
                return "I need Accessibility permission to lock the Mac."
            }
            let source = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: down) // Q
                event?.flags = [.maskCommand, .maskControl]
                event?.post(tap: .cghidEventTap)
            }
            return "Locking your Mac."
        case .screenshot:
            return await screenshot()
        case .appearance(let dark):
            let script = dark
                ? "tell application \"System Events\" to tell appearance preferences to set dark mode to true"
                : "tell application \"System Events\" to tell appearance preferences to set dark mode to false"
            var error: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&error)
            if error != nil { return "I couldn't change the appearance. Allow HeyKiki to control System Events." }
            return dark ? "Dark mode is on." : "Light mode is on."
        case .showKiki(let onMonitor):
            let screens = NSScreen.screens
            let builtIn = screens.contains { screen in
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
                return id != 0 && CGDisplayIsBuiltin(id) != 0
            }
            let external = screens.contains { screen in
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
                return id == 0 || CGDisplayIsBuiltin(id) == 0
            }
            if onMonitor {
                guard external else { return "No monitor is connected." }
                prefs.display = .external
                return "I'm on the monitor now."
            }
            prefs.display = .builtIn
            return builtIn ? "I'm on this Mac now." : "The Mac display isn't available, so I stayed where I am."
        }
    }

    private static func screenshot() async -> String {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .appendingPathComponent("HeyKiki Screenshot \(stamp).png")
        let ok = await Task.detached {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-x", url.path]
            do {
                try task.run()
                task.waitUntilExit()
                return task.terminationStatus == 0 && FileManager.default.fileExists(atPath: url.path)
            } catch {
                return false
            }
        }.value
        return ok ? "Saved a screenshot to the Desktop."
            : "I couldn't take a screenshot. Allow Screen Recording for HeyKiki in System Settings."
    }

    private static func findFile(_ name: String) async -> String {
        let safe = name.replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\\", with: "")
        guard !safe.isEmpty else { return "Tell me the file name." }
        let hits = await Task.detached { () -> [String] in
            let task = Process()
            let pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            task.arguments = ["-name", safe]
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            do { try task.run() } catch { return [] }
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self)
            return text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        }.value
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let mine = hits.filter { $0.hasPrefix(home + "/") && !$0.contains("/Library/") }
        guard let first = mine.first else { return "I couldn't find \(name) on this Mac." }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: first)])
        if mine.count == 1 { return "Found \(URL(fileURLWithPath: first).lastPathComponent)." }
        return "Found \(mine.count) files named like \(name). I opened the first one in Finder."
    }
}

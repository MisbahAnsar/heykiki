import Foundation

/// Tabs in the notch command panel (click to open, hover only peeks).
public enum CommandPanelTab: String, CaseIterable, Sendable, Identifiable {
    case commands, music, timer, saved, files, ask
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ask: return "Ask"
        case .commands: return "Commands"
        case .music: return "Music"
        case .timer: return "Timer"
        case .saved: return "Saved"
        case .files: return "Files"
        }
    }

    public var symbol: String {
        switch self {
        case .ask: return "sparkle"
        case .commands: return "square.grid.2x2.fill"
        case .music: return "music.note"
        case .timer: return "timer"
        case .saved: return "bookmark.fill"
        case .files: return "folder.fill"
        }
    }

    public var searchPrompt: String {
        switch self {
        case .ask: return "Ask Kiki anything or tell her what to do"
        case .commands: return "Search commands"
        case .music: return "Search music"
        case .timer: return "Search timers"
        case .saved: return "Search saved"
        case .files: return "Search dropped files"
        }
    }

    public func next(_ delta: Int) -> CommandPanelTab {
        let all = Self.allCases
        guard let i = all.firstIndex(of: self), !all.isEmpty else { return self }
        let n = all.count
        return all[((i + delta) % n + n) % n]
    }
}

/// Tiles on the Commands tab. Each maps to something HeyKiki already does.
public enum CommandTile: String, CaseIterable, Sendable, Identifiable {
    case searchWeb, openApp, playMusic, focusTimer, saveNote, browserTabs, settings
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .searchWeb: return "Search web"
        case .openApp: return "Open app"
        case .playMusic: return "Play music"
        case .focusTimer: return "Focus timer"
        case .saveNote: return "Save note"
        case .browserTabs: return "Browser tabs"
        case .settings: return "Settings"
        }
    }

    public var symbol: String {
        switch self {
        case .searchWeb: return "globe"
        case .openApp: return "app.fill"
        case .playMusic: return "play.fill"
        case .focusTimer: return "timer"
        case .saveNote: return "note.text"
        case .browserTabs: return "macwindow.on.rectangle"
        case .settings: return "gearshape.fill"
        }
    }

    /// What the row does, in a few words.
    public var hint: String {
        switch self {
        case .searchWeb: return "Look anything up"
        case .openApp: return "Any app on this Mac"
        case .playMusic: return "Songs and controls"
        case .focusTimer: return "5 to 50 minutes"
        case .saveNote: return "Keep a thought"
        case .browserTabs: return "See what\u{2019}s open"
        case .settings: return "Make it yours"
        }
    }

    /// The Commands list is this many rows wide.
    public static let columns = 2

    /// Shortcut shown on the tile, if HeyKiki already has one.
    public var shortcut: String? {
        switch self {
        case .settings: return "\u{2318},"
        case .focusTimer: return nil
        default: return nil
        }
    }

    public var askPrompt: String? {
        switch self {
        case .searchWeb: return "Search the web for "
        case .openApp: return "Open "
        case .playMusic: return "Play "
        case .focusTimer: return nil
        case .saveNote: return "Save this: "
        case .browserTabs: return "What tabs do I have open"
        case .settings: return nil
        }
    }

    public static func matching(_ query: String) -> [CommandTile] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return allCases }
        return allCases.filter {
            $0.title.lowercased().contains(q) || $0.rawValue.lowercased().contains(q)
        }
    }
}

public enum CommandPanelKeys {
    /// Open morph (spring response). Closing is a little quicker (`IslandMorphTiming`).
    public static let openMs = 400
    /// Only the keys that do something on this tab.
    public static func hints(for tab: CommandPanelTab) -> String {
        let shared = "\u{2318}\u{21E7}[ ] tabs  esc close"
        switch tab {
        case .commands: return "\u{2191}\u{2193} select  \u{21B5} run  " + shared
        case .ask: return "\u{21B5} send  " + shared
        case .music, .timer, .saved: return shared
        case .files: return "drag out to any app  " + shared
        }
    }
    public static let timerPresets = [5, 15, 25, 50]
}

public enum PreferredMusicApp: String, CaseIterable, Sendable, Identifiable {
    case automatic, spotify, music
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .spotify: return "Spotify"
        case .music: return "Apple Music"
        }
    }

    /// Pick Spotify if it is installed or running, otherwise Music, otherwise Spotify (Island still works empty).
    public static func resolved(preference: PreferredMusicApp, spotifyPresent: Bool, musicPresent: Bool,
                                spotifyRunning: Bool, musicRunning: Bool) -> PreferredMusicApp {
        switch preference {
        case .spotify, .music: return preference
        case .automatic:
            if spotifyRunning { return .spotify }
            if musicRunning { return .music }
            if spotifyPresent { return .spotify }
            if musicPresent { return .music }
            return .spotify
        }
    }
}

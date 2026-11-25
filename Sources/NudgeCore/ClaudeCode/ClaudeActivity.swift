import Foundation
import CoreGraphics

// What the Island shows for Claude Code, and the order requests are shown in.

/// A permission request on screen.
public struct ClaudePermissionCard: Equatable, Sendable, Identifiable {
    public var id: String
    public var sessionID: String
    public var project: String
    public var tool: String
    public var detail: String
    public var truncated: Bool
    /// nil: Claude Code suggested no rule, so there is no "Always allow".
    public var alwaysDescription: String?
    /// When HeyKiki stops waiting and Claude Code asks in the terminal instead.
    public var expires: Date
    /// Which app Claude Code is running in, for "Open Terminal".
    public var terminal: String?
    /// How many more requests are waiting behind this one.
    public var waiting: Int

    public init(id: String = UUID().uuidString, event: ClaudeHookEvent, terminal: String? = nil, expires: Date, waiting: Int = 0) {
        self.id = id; sessionID = event.sessionID; project = event.project; tool = event.toolName
        detail = event.detail; truncated = event.detailTruncated; alwaysDescription = event.alwaysDescription
        self.expires = expires; self.terminal = terminal; self.waiting = waiting
    }

    /// Card size: enough for the command, more for the rule line; long commands scroll.
    public var sizeHint: AISizeHint {
        let lines = Swift.min(6, Swift.max(1, AISizing.lines(detail, perLine: 62)))
        let body = CGFloat(lines) * 14 + 14
        return AISizeHint(contentHeight: body + (alwaysDescription == nil ? 0 : 18) + 18, width: 490)
    }
}

/// Requests from several sessions wait in line; one is shown at a time.
public struct ClaudePermissionQueue: Sendable {
    public private(set) var items: [ClaudePermissionCard] = []
    public init() {}

    public var current: ClaudePermissionCard? {
        guard var c = items.first else { return nil }
        c.waiting = items.count - 1
        return c
    }

    public mutating func add(_ c: ClaudePermissionCard) { items.append(c) }

    @discardableResult
    public mutating func remove(_ id: String) -> Bool {
        let before = items.count
        items.removeAll { $0.id == id }
        return items.count != before
    }

    /// A session moved on (finished, or is idle): its requests are no longer waiting for an answer.
    public mutating func removeSession(_ session: String) -> [String] {
        let ids = items.filter { $0.sessionID == session }.map(\.id)
        items.removeAll { $0.sessionID == session }
        return ids
    }

    public func hasRequest(session: String) -> Bool { items.contains { $0.sessionID == session } }
}

public enum ClaudeMessages {
    public static func notice(finished: Bool, event: ClaudeHookEvent, terminal: String?) -> IslandNotice {
        IslandNotice(id: "claude.\(finished ? "finished" : "needs").\(event.sessionID)",
                     symbol: finished ? "checkmark.circle.fill" : "exclamationmark.bubble.fill",
                     title: "Claude Code · \(event.project)", subtitle: finished ? "Done" : "Needs you",
                     tone: finished ? .positive : .warning, duration: finished ? 6 : 12,
                     isTransient: finished, action: .openTerminal(bundleID: terminal), buttonTitle: "Open Terminal")
    }

    public enum Spoken { case finished, needsYou, permission }

    public static func spoken(_ s: Spoken, project: String) -> String {
        let name = project.replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
        switch s {
        case .finished: return "Claude finished in \(name)."
        case .needsYou: return "Claude needs you in \(name)."
        case .permission: return "Claude needs permission in \(name)."
        }
    }
}

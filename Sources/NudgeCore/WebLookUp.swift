import Foundation

// MARK: - Answers from the web
//
// For live things (the weather, the news, a score) Kiki's server searches the web and sends the answer together with the
// pages it came from (website/lib/chat-lookup.ts), and counts it against the plan. The app says that she is looking,
// shows the pages under the answer, and says so when the plan's look-ups are used up.

/// A page an answer came from: shown under it as a link, and kept with it in the chat history.
public struct WebSource: Codable, Equatable, Sendable {
    /// Links under one answer.
    public static let limit = 3

    public var title: String
    public var url: String

    /// Nil unless it is an ordinary page on the internet.
    public init?(title: String?, url: String?) {
        guard let url, let page = Self.page(url) else { return nil }
        self.url = url
        let words = (title ?? "").split { $0.isWhitespace || $0.isNewline }.joined(separator: " ")
        self.title = words.isEmpty ? Self.site(page) : String(words.prefix(120))
    }

    /// What opens when it is clicked. Looked at again each time, because old chats are read back from a file.
    public var link: URL? { Self.page(url) }

    /// "bbc.com". The link says this rather than the title, which a page can make say anything.
    public var site: String { link.map(Self.site) ?? "" }

    private static func site(_ page: URL) -> String {
        let host = page.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Never this Mac, something on the user's own network, or an address that carries a name and password.
    private static func page(_ s: String) -> URL? {
        guard s.count <= 2_000, let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.user == nil, url.password == nil, let host = url.host?.lowercased(),
              host.range(of: #"^[a-z0-9.-]+\.[a-z][a-z0-9-]*$"#, options: .regularExpression) != nil,
              let end = host.split(separator: ".").last, !["local", "localhost", "internal", "lan", "home", "arpa"].contains(end) else { return nil }
        return url
    }
}

/// How the plan's web look-ups stood for a question, as the server says in a header. Without the header the question had
/// no use for one, or they are switched off.
public enum LookUps: String, Equatable, Sendable {
    /// She could look it up.
    case on
    case usedUpToday = "day"
    case usedUpThisMonth = "month"

    public static let header = "x-heykiki-lookups"

    private var usedUp: String? {
        switch self {
        case .on: return nil
        case .usedUpToday: return "Today's web look-ups are used up"
        case .usedUpThisMonth: return "This month's web look-ups are used up"
        }
    }

    /// What has to be added to a reply about something live that she didn't look up, if anything.
    /// - Parameter openedSearch: she opened a search in the browser instead.
    public static func remark(question: String, reply: String, lookUps: LookUps?, acted: Bool, openedSearch: Bool) -> String? {
        if openedSearch { return lookUps?.usedUp.map { $0 + "." } }
        let said = reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        guard !acted, lookUps != .on, ChatPrompt.needsLiveData(question), !said.contains("can't"), !said.contains("cannot") else { return nil }
        return (lookUps?.usedUp ?? "I can't check live information") + ", so double-check that."
    }
}

extension AISnapshot {
    /// The step detail shown while the server searches the web for an answer.
    public static let lookingUpDetail = "Looking it up\u{2026}"
    public var isLookingUp: Bool { stage == .running && currentStep?.detail == Self.lookingUpDetail }

    /// What she is doing when it is more than thinking: said in the closed notch and in the Ask panel too.
    public var doing: (line: String, symbol: String)? {
        if isLooking { return (Self.lookingDetail, "eye") }
        return isLookingUp ? (Self.lookingUpDetail, "globe") : nil
    }
}

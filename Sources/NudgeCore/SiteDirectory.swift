import Foundation

/// Well-known websites by the name people say ("github", "whatsapp", "x"), with the address to open and the host
/// names that identify an already-open tab of it.
public struct Site: Equatable, Sendable {
    public var name: String
    public var url: String
    /// A tab whose address contains any of these is "already open".
    public var hosts: [String]
}

public enum SiteDirectory {
    private static let table: [String: (url: String, hosts: [String])] = [
        "github": ("https://github.com", ["github.com"]), "gitlab": ("https://gitlab.com", ["gitlab.com"]),
        "x": ("https://x.com", ["x.com", "twitter.com"]), "twitter": ("https://x.com", ["x.com", "twitter.com"]),
        "whatsapp": ("https://web.whatsapp.com", ["web.whatsapp.com", "whatsapp.com"]), "whatsapp web": ("https://web.whatsapp.com", ["web.whatsapp.com"]),
        "discord": ("https://discord.com/app", ["discord.com"]), "telegram": ("https://web.telegram.org", ["web.telegram.org", "telegram.org"]),
        "youtube": ("https://www.youtube.com", ["youtube.com"]), "gmail": ("https://mail.google.com", ["mail.google.com"]),
        "google": ("https://www.google.com", ["google.com/search", "www.google.com"]), "google drive": ("https://drive.google.com", ["drive.google.com"]),
        "google docs": ("https://docs.google.com/document", ["docs.google.com"]), "google sheets": ("https://docs.google.com/spreadsheets", ["docs.google.com/spreadsheets"]),
        "google calendar": ("https://calendar.google.com", ["calendar.google.com"]), "google maps": ("https://maps.google.com", ["maps.google.com", "google.com/maps"]),
        "maps": ("https://maps.google.com", ["maps.google.com"]), "calendar": ("https://calendar.google.com", ["calendar.google.com"]),
        "linkedin": ("https://www.linkedin.com", ["linkedin.com"]), "reddit": ("https://www.reddit.com", ["reddit.com"]),
        "instagram": ("https://www.instagram.com", ["instagram.com"]), "facebook": ("https://www.facebook.com", ["facebook.com"]),
        "messenger": ("https://www.messenger.com", ["messenger.com"]), "netflix": ("https://www.netflix.com", ["netflix.com"]),
        "amazon": ("https://www.amazon.in", ["amazon."]), "notion": ("https://www.notion.so", ["notion.so"]), "figma": ("https://www.figma.com", ["figma.com"]),
        "slack": ("https://app.slack.com", ["slack.com"]), "vercel": ("https://vercel.com/dashboard", ["vercel.com"]), "supabase": ("https://supabase.com/dashboard", ["supabase.com"]),
        "chatgpt": ("https://chatgpt.com", ["chatgpt.com", "chat.openai.com"]), "chat gpt": ("https://chatgpt.com", ["chatgpt.com"]),
        "grok": ("https://grok.com", ["grok.com"]), "gemini": ("https://gemini.google.com", ["gemini.google.com"]),
        "perplexity": ("https://www.perplexity.ai", ["perplexity.ai"]), "stack overflow": ("https://stackoverflow.com", ["stackoverflow.com"]),
        "stackoverflow": ("https://stackoverflow.com", ["stackoverflow.com"]), "hacker news": ("https://news.ycombinator.com", ["news.ycombinator.com"]),
        "pinterest": ("https://www.pinterest.com", ["pinterest.com"]), "twitch": ("https://www.twitch.tv", ["twitch.tv"]),
        "spotify": ("https://open.spotify.com", ["open.spotify.com"]), "product hunt": ("https://www.producthunt.com", ["producthunt.com"]),
        "wikipedia": ("https://www.wikipedia.org", ["wikipedia.org"]), "zoom": ("https://zoom.us", ["zoom.us"]), "google meet": ("https://meet.google.com", ["meet.google.com"]),
        "outlook": ("https://outlook.live.com", ["outlook.live.com", "outlook.office.com"]), "drive": ("https://drive.google.com", ["drive.google.com"]),
        "heykiki": ("https://heykiki.lol", ["heykiki.lol"]), "dodo payments": ("https://app.dodopayments.com", ["dodopayments.com"]),
    ]

    private static func tidy(_ s: String) -> String {
        var t = s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\"“”'"))
        for lead in ["the ", "my "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        for tail in [" website", " site", " web", " page", " tab", " dot com"] where t.hasSuffix(tail) { t = String(t.dropLast(tail.count)) }
        return t
    }

    /// A website for what the user said, or nil when it isn't a known name or an address.
    /// `guess`: also treat a single unknown word as "word.com".
    public static func resolve(_ spoken: String, guess: Bool = false) -> Site? {
        let t = tidy(spoken).replacingOccurrences(of: " dot ", with: ".")
        guard !t.isEmpty, t.count <= 80 else { return nil }
        if let e = table[t] { return Site(name: t, url: e.url, hosts: e.hosts) }
        // an address: github.com, x.com/home, https://…
        let bare = t.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        if !bare.contains(" "), let dot = bare.firstIndex(of: "."), bare.distance(from: dot, to: bare.endIndex) >= 3 {
            // It goes into a script for the browser: the host in plain characters, and the rest escaped.
            guard RuleValidator.isSafeURL("https://" + bare), let url = URL(string: "https://" + bare), let host = url.host,
                  host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }) else { return nil }
            return Site(name: host, url: url.absoluteString, hosts: [host.hasPrefix("www.") ? String(host.dropFirst(4)) : host])
        }
        if guess, !t.contains(" "), t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }), t.count >= 3 {
            return Site(name: t, url: "https://\(t).com", hosts: ["\(t).com"])
        }
        return nil
    }
}

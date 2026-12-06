import Foundation

/// Where "Report a bug" and "Suggest a feature" send the user, and the short diagnostic pasted into a bug report.
/// Change `xHandle` and the recipient id inside `xDM` to point these at another X account.
public enum SupportLinks {
    /// X handle, without @.
    public static let xHandle = "Misbahtwts"
    /// DM compose link. A missing or non-numeric recipient id makes `contactURL` open the profile instead.
    public static let xDM = URL(string: "https://x.com/messages/compose?recipient_id=1740615395642421248")

    public static let copiedNotice = "Details copied, paste them in the DM"

    /// The page the buttons open: the DM compose link when it has a numeric recipient id, otherwise the profile.
    public static func contactURL(handle: String = xHandle, directMessage: URL? = xDM) -> URL? {
        if let directMessage, hasNumericRecipient(directMessage) { return directMessage }
        return profileURL(handle: handle)
    }

    public static func profileURL(handle: String) -> URL? {
        let trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
        guard isRealHandle(bare) else { return nil }
        guard let url = URL(string: "https://x.com/\(bare)"), url.scheme == "https", url.host == "x.com", url.path == "/\(bare)" else { return nil }
        return url
    }

    /// App version and build, macOS version, Mac model, and whether hands-free and Claude Code are on.
    /// Free-form fields are reduced to a short plain line so a path, address, transcript or key cannot come along.
    public static func diagnostic(version: String, macOS: String, model: String, handsFree: Bool, claudeCode: Bool) -> String {
        [
            "HeyKiki \(field(version))",
            "macOS \(field(macOS))",
            "Model \(field(model))",
            "Hands-free: \(handsFree ? "on" : "off")",
            "Claude Code: \(claudeCode ? "on" : "off")",
        ].joined(separator: "\n")
    }

    static func hasNumericRecipient(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host == "x.com" else { return false }
        guard let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "recipient_id" })?.value else { return false }
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...25).contains(trimmed.count), trimmed.allSatisfy(\.isNumber) else { return false }
        return !trimmed.localizedCaseInsensitiveContains("replace")
    }

    private static func isRealHandle(_ handle: String) -> Bool {
        guard (1...15).contains(handle.count) else { return false }
        guard handle.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return false }
        return !handle.localizedCaseInsensitiveContains("replace_with")
    }

    /// Letters, digits and the punctuation that appears in a version or a model identifier. Nothing else.
    private static func field(_ raw: String) -> String {
        var s = raw
        for secret in ["github_pat_", "sk_live_", "sk_test_", "rk_live_", "sk-", "ghp_", "xox", "xai-"] {
            s = s.replacingOccurrences(of: secret, with: "", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: ".json", with: "", options: .caseInsensitive)
        for word in ["transcripts", "transcript", "clipboard", "license", "licence", "calendar"] {
            s = s.replacingOccurrences(of: word, with: "", options: .caseInsensitive)
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " .(),"))
        let kept = String(String.UnicodeScalarView(s.unicodeScalars.filter { allowed.contains($0) }))
        let collapsed = kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if collapsed.isEmpty { return "unknown" }
        return collapsed.count > 120 ? String(collapsed.prefix(120)) : collapsed
    }
}

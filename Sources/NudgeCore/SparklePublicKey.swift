import Foundation

/// EdDSA public key Sparkle embeds as `SUPublicEDKey`. The matching private key lives only in the
/// login Keychain (or an off-repo backup). Never put the private key in this module or the repo.
public enum SparklePublicKey {
    public static let placeholderTokens = ["REPLACE_ME", "placeholder", "YOUR_PUBLIC_KEY"]

    /// Trim comments and whitespace from `Config/sparkle-public-key.txt`.
    public static func parse(_ raw: String) -> String {
        for line in raw.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && !trimmed.hasPrefix("#") { return trimmed }
        }
        return ""
    }

    /// A Sparkle EdDSA public key is 32 raw bytes, typically 44 characters of base64.
    public static func isUsable(_ raw: String) -> Bool {
        let key = parse(raw)
        guard !key.isEmpty else { return false }
        let lower = key.lowercased()
        if placeholderTokens.contains(where: { lower.contains($0.lowercased()) }) { return false }
        guard let data = Data(base64Encoded: key) else { return false }
        return data.count == 32
    }
}

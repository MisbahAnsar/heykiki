import Foundation

// MARK: - Secret redaction (logs, prompts, and anything shown as "context to be sent")

/// Credentials and personal numbers removed before text leaves the Mac or reaches a log: API keys, tokens, passwords,
/// .env-style assignments, private keys, JWTs, credentials in connection strings, card, Aadhaar and PAN numbers and
/// one-time codes. Mirrors the server's `website/lib/redact.ts` case for case (same tests in NudgeSelfTest), so the
/// Ollama and OpenAI-compatible providers, which never pass through that server, get the same protection.
public enum Redactor {
    public static let redacted = "[REDACTED]"

    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out = text
        for rule in tokenRules { out = rule.apply(out) }
        out = redactAssignments(out)
        for rule in personalRules { out = rule.apply(out) }
        return out
    }

    // MARK: Rules

    private struct Rule {
        let re: NSRegularExpression
        let replace: (_ groups: [String?]) -> String

        init(_ pattern: String, caseInsensitive: Bool = false, template: String) {
            self.init(pattern, caseInsensitive: caseInsensitive) { g in
                var out = template
                for i in stride(from: 9, through: 1, by: -1) where out.contains("$\(i)") {
                    out = out.replacingOccurrences(of: "$\(i)", with: i < g.count ? (g[i] ?? "") : "")
                }
                return out
            }
        }

        init(_ pattern: String, caseInsensitive: Bool = false, replace: @escaping (_ groups: [String?]) -> String) {
            re = try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
            self.replace = replace
        }

        func apply(_ text: String) -> String {
            let ns = text as NSString
            let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { return text }
            var out = ""
            var copied = 0
            for m in matches {
                let groups: [String?] = (0..<m.numberOfRanges).map { i in
                    let r = m.range(at: i)
                    return r.location == NSNotFound ? nil : ns.substring(with: r)
                }
                out += ns.substring(with: NSRange(location: copied, length: m.range.location - copied)) + replace(groups)
                copied = m.range.location + m.range.length
            }
            return out + ns.substring(from: copied)
        }
    }

    /// Tokens whose format alone says what they are.
    private static let tokenRules: [Rule] = [
        Rule(#"-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|$)"#,
             template: "[REDACTED PRIVATE KEY]"),
        // Authorization headers: anything after a scheme, or a bare token ("Authorization: the act of..." stays).
        Rule(#"\b((?:Proxy-)?Authorization["']?[ \t]*[:=][ \t]*["']?)((?:Bearer|Basic|Digest|Token|Bot)[ \t]+)?([^\s"',;]+)"#,
             caseInsensitive: true) { g in
            let scheme = g[2]
            return scheme != nil || looksLikeToken(g[3] ?? "") ? (g[1] ?? "") + (scheme ?? "") + redacted : g[0] ?? ""
        },
        Rule(#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, template: "[REDACTED JWT]"),
        Rule(#"\bsk-(?:proj-|ant-|svcacct-|admin-|free-|or-v1-)?[A-Za-z0-9_-]{16,}"#, template: redacted),
        Rule(#"\b(?:sk|rk|pk)_(?:live|test|prod|car)_[A-Za-z0-9_-]{10,}"#, template: redacted),
        Rule(#"\bwhsec_[A-Za-z0-9+/=_-]{16,}"#, template: redacted),
        Rule(#"\bgh[pousr]_[A-Za-z0-9]{20,}"#, template: redacted),
        Rule(#"\bgithub_pat_[A-Za-z0-9_]{20,}"#, template: redacted),
        Rule(#"\bglpat-[A-Za-z0-9_-]{20,}"#, template: redacted),
        Rule(#"\bxox[abposer]-[A-Za-z0-9-]{10,}"#, template: redacted),
        Rule(#"\bhooks\.slack\.com/services/[A-Za-z0-9/]+"#, template: "hooks.slack.com/services/" + redacted),
        Rule(#"\b(?:AKIA|ASIA|AGPA|AIDA|AROA|ANPA|ANVA|AIPA)[0-9A-Z]{16}\b"#, template: redacted),
        Rule(#"\bAIza[0-9A-Za-z_-]{30,}"#, template: redacted),
        Rule(#"\bya29\.[0-9A-Za-z_-]{20,}"#, template: redacted),
        Rule(#"\bnpm_[A-Za-z0-9]{30,}"#, template: redacted),
        Rule(#"\bpypi-[A-Za-z0-9_-]{40,}"#, template: redacted),
        Rule(#"\bhf_[A-Za-z0-9]{30,}"#, template: redacted),
        Rule(#"\bsb_secret_[A-Za-z0-9_-]{16,}"#, template: redacted),
        Rule(#"\bdodo_(?:live|test)_[A-Za-z0-9_-]{10,}"#, template: redacted),
        Rule(#"\bSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}"#, template: redacted),
        Rule(#"\bshp(?:at|ca|pa|ss)_[a-fA-F0-9]{32}\b"#, template: redacted),
        Rule(#"\bdop_v1_[a-f0-9]{64}\b"#, template: redacted),
        Rule(#"\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}\b"#, template: redacted),
        // user:password@ in a connection string or URL (postgres://, mongodb+srv://, redis://:pw@, https://u:p@).
        Rule(#"\b([a-z][a-z0-9+.-]*://[^\s:/@]*:)[^\s@/]+@"#, caseInsensitive: true, template: "$1" + redacted + "@"),
        // A bearer token anywhere else. It has a digit in it (or is long and mixed-case), so "Bearer bonds" stays.
        Rule(#"\b(Bearer)(\s+)([A-Za-z0-9._~+/-]{12,}=*)"#) { g in
            looksLikeToken(g[3] ?? "") ? (g[1] ?? "") + (g[2] ?? "") + redacted : g[0] ?? ""
        },
    ]

    /// Card numbers, Aadhaar and PAN numbers, and one-time codes.
    private static let personalRules: [Rule] = [
        // 13 to 19 digits with an issuer's first digit (2-6, or 81/82 RuPay), spaces or dashes allowed, Luhn-valid.
        Rule(#"\b(?:[2-6]|8[12])[0-9](?:[ -]?[0-9]){11,17}\b"#) { g in
            let d = digits(g[0] ?? "")
            return (13...19).contains(d.count) && luhn(d) ? redacted : g[0] ?? ""
        },
        // Aadhaar: 12 digits starting 2-9 with a Verhoeff check digit, written 4-4-4, or run together after the word.
        Rule(#"\b[2-9][0-9]{3}([ -])[0-9]{4}\1[0-9]{4}\b"#) { g in verhoeff(digits(g[0] ?? "")) ? redacted : g[0] ?? "" },
        Rule(#"(\b(?:aadhaa?r|uidai|uid)\b[^0-9\n]{0,20})([2-9][0-9]{11})\b"#, caseInsensitive: true) { g in
            verhoeff(digits(g[2] ?? "")) ? (g[1] ?? "") + redacted : g[0] ?? ""
        },
        // PAN: five letters (the fourth says who holds it), four digits, a letter.
        Rule(#"\b[A-Z]{3}[ABCFGHJLPT][A-Z][0-9]{4}[A-Z]\b"#, template: redacted),
        // One-time codes and PINs: "OTP is 482913", "verification code: 4821", "PIN 4821", "482913 is your code".
        Rule(#"(\b(?:OTP|PIN|passcode|one[- ]time (?:password|passcode|code)|(?:verification|security|login|sign[- ]?in|auth(?:entication)?|confirmation|2FA|access|one[- ]time|your) code)(?:[ \t]*(?:is|was|:|=|-)?[ \t]*))([0-9]{4,8})\b"#,
             caseInsensitive: true, template: "$1" + redacted),
        Rule(#"\b[0-9]{4,8}(?=[ \t]+is[ \t]+your[ \t]+(?:[A-Za-z-]+[ \t]+){0,2}(?:OTP|code|passcode|password|PIN)\b)"#,
             caseInsensitive: true, template: redacted),
    ]

    // MARK: Checks

    private static func digits(_ s: String) -> [Int] { s.compactMap { $0.isASCII ? $0.wholeNumberValue : nil } }

    /// Luhn check, so only real-looking card numbers are removed (not order numbers or timestamps).
    static func luhn(_ d: [Int]) -> Bool {
        var sum = 0
        for (i, digit) in d.reversed().enumerated() {
            var x = digit
            if i % 2 == 1 { x *= 2; if x > 9 { x -= 9 } }
            sum += x
        }
        return sum % 10 == 0
    }

    private static let verhoeffD: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 4, 0, 6, 7, 8, 9, 5], [2, 3, 4, 0, 1, 7, 8, 9, 5, 6], [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
        [4, 0, 1, 2, 3, 9, 5, 6, 7, 8], [5, 9, 8, 7, 6, 0, 4, 3, 2, 1], [6, 5, 9, 8, 7, 1, 0, 4, 3, 2], [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
        [8, 7, 6, 5, 9, 3, 2, 1, 0, 4], [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
    ]
    private static let verhoeffP: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 5, 7, 6, 2, 8, 3, 0, 9, 4], [5, 8, 0, 3, 7, 9, 6, 1, 4, 2], [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
        [9, 4, 5, 3, 1, 2, 6, 8, 7, 0], [4, 2, 8, 6, 5, 7, 3, 9, 0, 1], [2, 7, 9, 3, 8, 0, 6, 4, 1, 5], [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
    ]

    /// Verhoeff check (Aadhaar's last digit).
    static func verhoeff(_ d: [Int]) -> Bool {
        var c = 0
        for (i, digit) in d.reversed().enumerated() { c = verhoeffD[c][verhoeffP[i % 8][digit]] }
        return c == 0
    }

    private static func has(_ s: String, _ pattern: String, _ options: NSRegularExpression.Options = []) -> Bool {
        s.range(of: pattern, options: options.contains(.caseInsensitive) ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil
    }

    static func looksLikeToken(_ v: String) -> Bool {
        if has(v, "[0-9]"), has(v, "[A-Za-z]") { return true }
        return v.utf16.count >= 24 && has(v, "[a-z]") && has(v, "[A-Z]")
    }

    static func looksSecret(_ value: String) -> Bool {
        let n = value.utf16.count
        if n < 6 { return false }
        let digit = has(value, "[0-9]"), letter = has(value, "[A-Za-z]"), lower = has(value, "[a-z]"), upper = has(value, "[A-Z]")
        if digit && letter { return true }
        if has(value, #"[^A-Za-z0-9\s]"#), letter, n >= 8, !has(value, #"^[a-z]+(?:[._-][a-z]+)*[.!?]?$"#, .caseInsensitive) { return true }
        return n >= 16 && lower && upper
    }

    // MARK: name = value

    /// Names whose value is a credential whatever it looks like.
    private static let strongName = #"(api[_-]?key|apikey|secret|token|passw(?:or)?d|passwd|passphrase|pwd|credential|creds|private[_-]?key|privatekey|access[_-]?key|accesskey|auth[_-]?key|signing[_-]?key|encryption[_-]?key|master[_-]?key|session[_-]?key)"#
    /// Name parts that are only a credential when the value looks like one (`sort_key=name` and `key: Enter` stay).
    private static let weakParts: Set<String> = ["key", "pass", "pw", "auth", "authorization", "cookie", "session", "sessionid", "sid",
                                                 "sig", "signature", "dsn", "pin", "otp", "salt", "jwt", "bearer", "license", "licence"]
    /// Counters and settings that merely mention tokens (`max_tokens = 400`).
    private static let notSecretName = #"(?:^|[_.-])(?:max|num|total|count|limit|type|length|size|ttl|expiry|expires|endpoint|url|uri|path|file|name|id|header|prefix|format|usage|budget)(?:$|[_.-])|tokenizer|tokens?_?(?:count|limit|used|budget|usage|per)"#
    private static let placeholder = #"^(?:null|none|nil|undefined|true|false|yes|no|on|off|required|optional|string|\*+|x{3,}|\.{2,}|<[^>]*>|\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|%[A-Za-z_][A-Za-z0-9_]*%|\{\{[^\}]*\}\}|\[REDACTED[^\]]*\]|(?:process\.env|os\.environ|os\.getenv|ENV|env|import\.meta\.env|System\.getenv|Deno\.env)\b.*)$"#

    private enum Strength { case strong, weak }

    private static func nameParts(_ name: String) -> [String] {
        name.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1_$2", options: .regularExpression).lowercased()
            .split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).map(String.init)
    }

    private static func secretName(_ name: String) -> Strength? {
        if has(name, strongName, .caseInsensitive) { return has(name, notSecretName, .caseInsensitive) ? nil : .strong }
        return nameParts(name).contains { weakParts.contains($0) } ? .weak : nil
    }

    private static let nameSep = try! NSRegularExpression(pattern: #"(["']?)([A-Za-z_][A-Za-z0-9_.-]{0,80})\1([ \t]*(?::=|=>|=|:)[ \t]*)"#)
    private static let quotedValue = try! NSRegularExpression(pattern: #"(?:"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`\n]*`)"#)
    private static let bareValue = try! NSRegularExpression(pattern: #"[^\s,;&#"'`()\{\}\[\]<>]+"#)
    /// What may follow a bare value in a config line, a query string or a connection string (not more code).
    private static let valueEnd = #"^[ \t]*(?:$|[\r\n&;,#"'`)\}\]<>|])"#
    private static let identifier = #"^[A-Za-z_][A-Za-z_.]*$"#

    private static func isSecretValue(_ kind: Strength, name: String, sep: String, value: String, quoted: Bool, after: String, lineHead: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || has(trimmed, placeholder, .caseInsensitive) || has(value, #"^(?:bearer|basic|digest|token)$"#, .caseInsensitive) { return false }
        if has(name, "credentials$", .caseInsensitive), ["same-origin", "include", "omit"].contains(value) { return false }
        if has(value, "^[0-9]+$") { return has(value, "^[0-9]{4,8}$") && has(name, "pin|otp|pass|pwd|code", .caseInsensitive) }
        if kind == .weak { return looksSecret(value) }
        if quoted { return true }
        // Code that reads a value (`token = getToken()`, `password = os.environ["PW"]`) is not a credential.
        if has(after, #"^[(\[.]"#) { return false }
        if sep.trimmingCharacters(in: .whitespaces) == ":" {
            // "Token: the smallest unit" and "The secret: love." are prose; "password: hunter2" and a YAML line are not.
            if looksSecret(value) { return true }
            let firstLine = after.components(separatedBy: "\n")[0].trimmingCharacters(in: .whitespacesAndNewlines)
            return firstLine.isEmpty && has(lineHead, #"^[ \t]*(?:-[ \t]*)?["']?$"#)
        }
        // KEY=value with nothing around the `=` is an .env line or a query string: always a credential.
        if !has(sep, #"\s"#) { return true }
        // `token = await fetchToken()` and `self.token = token` are code; `password = hunter2` in a config file is not.
        if !has(after, valueEnd) { return false }
        return !has(value, identifier) || looksSecret(value)
    }

    private static func redactAssignments(_ text: String) -> String {
        let ns = text as NSString
        let length = ns.length
        var out = ""
        var copied = 0
        var from = 0
        while from < length,
              let m = nameSep.firstMatch(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds],
                                         range: NSRange(location: from, length: length - from)) {
            from = m.range.location + m.range.length
            let name = ns.substring(with: m.range(at: 2)), sep = ns.substring(with: m.range(at: 3))
            let start = from
            guard let kind = secretName(name) else { continue }
            let restRange = NSRange(location: start, length: length - start)
            let q = quotedValue.firstMatch(in: text, options: [.anchored, .withTransparentBounds], range: restRange)
            let b = q == nil ? bareValue.firstMatch(in: text, options: [.anchored, .withTransparentBounds], range: restRange) : nil
            guard let valueMatch = q ?? b, valueMatch.range.length > 0 else { continue }
            var raw = ns.substring(with: valueMatch.range)
            let lineStart = ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: m.range.location)).location
            let lineHead = ns.substring(with: NSRange(location: lineStart == NSNotFound ? 0 : lineStart + 1,
                                                      length: m.range.location - (lineStart == NSNotFound ? 0 : lineStart + 1)))
            // An unquoted .env value runs to the end of its line (minus a trailing comment).
            if b != nil, !has(sep, #"\s"#), sep.trimmingCharacters(in: .whitespaces) == "=", has(lineHead, #"^[ \t]*(?:export[ \t]+)?$"#) {
                let rest = ns.substring(from: start)
                var line = rest.components(separatedBy: "\n")[0]
                if line.hasSuffix("\r") { line.removeLast() }
                raw = line.replacingOccurrences(of: #"[ \t]+#.*$"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
            }
            let rawLength = (raw as NSString).length
            let quoted = q != nil
            let value = quoted ? (raw as NSString).substring(with: NSRange(location: 1, length: rawLength - 2)) : raw
            let after = ns.substring(from: start + rawLength)
            guard isSecretValue(kind, name: name, sep: sep, value: value, quoted: quoted, after: after, lineHead: lineHead) else { continue }
            let replaced = quoted ? (raw as NSString).substring(to: 1) + redacted + (raw as NSString).substring(from: rawLength - 1) : redacted
            out += ns.substring(with: NSRange(location: copied, length: start - copied)) + replaced
            copied = start + rawLength
            from = copied
        }
        return out + ns.substring(from: copied)
    }
}

// MARK: - Folder rules

public enum FolderRules {
    public static let skippedDirectories: Set<String> = [
        ".git", "node_modules", ".build", "build", "dist", "DerivedData", "Pods", ".venv", "venv", "__pycache__",
        ".next", ".nuxt", ".turbo", ".cache", "target", ".gradle", ".idea", ".swiftpm", "vendor", "coverage", ".svn", ".hg",
    ]
    public static let binaryExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "ico", "icns", "pdf", "zip", "gz", "tgz", "tar", "7z", "rar", "dmg", "pkg",
        "mp3", "mp4", "mov", "wav", "aiff", "m4a", "o", "a", "dylib", "so", "dll", "exe", "bin", "class", "jar", "wasm",
        "sqlite", "db", "ttf", "otf", "woff", "woff2", "psd", "sketch", "car",
    ]
    public static let maxFileBytes = 64 * 1024
    public static let maxFilesListed = 400
    public static let maxDepth = 6

    /// Names Kiki never reads, lists contents of, sends or writes.
    public static func isSecretLooking(_ name: String) -> Bool {
        let n = name.lowercased()
        if n == ".env" || n.hasPrefix(".env.") || n.hasSuffix(".env") { return true }
        if ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", ".npmrc", ".pypirc", ".netrc", ".git-credentials", "credentials",
            "credentials.json", "secrets.json", "secrets.yml", "secrets.yaml", "service-account.json", ".htpasswd", "keychain"].contains(n) { return true }
        let ext = (n as NSString).pathExtension
        if ["pem", "key", "p12", "pfx", "keystore", "jks", "mobileprovision", "kdbx", "gpg", "asc"].contains(ext) { return true }
        return n.contains("secret") || n.contains("credential") || n.contains("private_key") || n.contains("privatekey") || ["token", "tokens", ".token", "auth.json"].contains((n as NSString).deletingPathExtension) || n == "auth.json"
    }

    public static func isBinaryName(_ name: String) -> Bool {
        binaryExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Small text files whose first lines are worth giving to the model.
    public static func isKeyFile(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["readme.md", "readme", "package.swift", "package.json", "cargo.toml", "pyproject.toml", "go.mod",
                "gemfile", "build.gradle", "pom.xml", "makefile", "dockerfile", "requirements.txt", "tsconfig.json"].contains(n)
    }
}

// MARK: - Read-only folder scan

public struct FolderSummary: Equatable, Sendable {
    public var rootName: String
    public var fileCount = 0
    public var directoryCount = 0
    public var totalBytes: Int64 = 0
    public var skippedDirectories: [String] = []
    public var skippedSecrets = 0
    public var skippedBinary = 0
    public var skippedLarge = 0
    public var truncated = false
    public var extensionCounts: [String: Int] = [:]
    /// Relative paths (depth-limited) for the tree outline.
    public var paths: [String] = []
    /// Relative path -> first lines of key files (README, manifests), already redacted.
    public var keyFiles: [String: String] = [:]

    public var topExtensions: [(String, Int)] {
        extensionCounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(8).map { ($0.key, $0.value) }
    }

    /// Compact text sent to the model (fits the on-device context window).
    public func promptText(maxChars: Int = 6_000) -> String {
        var lines = ["Project folder: \(rootName)",
                     "\(fileCount) files, \(directoryCount) folders. Main file types: " +
                        topExtensions.map { "\($0.0.isEmpty ? "(none)" : "." + $0.0) ×\($0.1)" }.joined(separator: ", ")]
        if !skippedDirectories.isEmpty { lines.append("Skipped: " + skippedDirectories.sorted().joined(separator: ", ")) }
        lines.append("Tree:")
        var tree = ""
        for p in paths {
            let depth = p.split(separator: "/").count - 1
            let line = String(repeating: "  ", count: depth) + (p.split(separator: "/").last.map(String.init) ?? p) + "\n"
            if tree.count + line.count > maxChars / 2 { tree += "  …\n"; break }
            tree += line
        }
        lines.append(tree)
        var budget = maxChars - lines.joined(separator: "\n").count
        for key in keyFiles.keys.sorted() {
            guard budget > 200, let body = keyFiles[key] else { break }
            let chunk = "--- \(key) ---\n" + String(body.prefix(min(1_200, budget - 50)))
            lines.append(chunk); budget -= chunk.count
        }
        return lines.joined(separator: "\n")
    }
}

public enum FolderScanner {
    /// Walks `root` read-only. Skips VCS/dependency/build folders, hidden files, binaries, large and
    /// secret-looking files. Checks `Task.isCancelled` so cancellation stops the walk promptly.
    public static func scan(_ root: URL, maxDepth: Int = FolderRules.maxDepth) throws -> FolderSummary {
        var s = FolderSummary(rootName: root.lastPathComponent)
        let fm = FileManager.default
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        // Relative paths are built from names (not by trimming absolute paths: /var vs /private/var differ).
        var stack: [(URL, Int, String)] = [(base, 0, "")]
        while let (dir, depth, dirRel) = stack.popLast() {
            try Task.checkCancellation()
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey],
                                                         options: []) else { continue }
            for url in items.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
                let name = url.lastPathComponent
                let rel = dirRel.isEmpty ? name : dirRel + "/" + name
                let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey])
                if v?.isSymbolicLink == true { continue }
                if v?.isDirectory == true {
                    if FolderRules.skippedDirectories.contains(name) || (name.hasPrefix(".") && name != ".github") {
                        if !s.skippedDirectories.contains(name) { s.skippedDirectories.append(name) }
                        continue
                    }
                    s.directoryCount += 1
                    if s.paths.count < FolderRules.maxFilesListed { s.paths.append(rel + "/") } else { s.truncated = true }
                    if depth + 1 < maxDepth { stack.append((url, depth + 1, rel)) } else { s.truncated = true }
                    continue
                }
                if FolderRules.isSecretLooking(name) { s.skippedSecrets += 1; continue }
                if name.hasPrefix(".") && ![".gitignore", ".editorconfig"].contains(name) { continue }
                let size = v?.fileSize ?? 0
                s.fileCount += 1
                s.totalBytes += Int64(size)
                s.extensionCounts[(name as NSString).pathExtension.lowercased(), default: 0] += 1
                if s.paths.count < FolderRules.maxFilesListed { s.paths.append(rel) } else { s.truncated = true }
                if FolderRules.isBinaryName(name) { s.skippedBinary += 1; continue }
                if size > FolderRules.maxFileBytes { s.skippedLarge += 1; continue }
                if FolderRules.isKeyFile(name) && depth <= 1, s.keyFiles.count < 4,
                   let text = try? String(contentsOf: url, encoding: .utf8) {
                    s.keyFiles[rel] = Redactor.redact(text.split(separator: "\n", omittingEmptySubsequences: false).prefix(40).joined(separator: "\n"))
                }
            }
        }
        s.paths.sort()
        return s
    }
}

// MARK: - Line diff for approval review

public enum LineDiff {
    /// Minimal line diff (LCS). Large inputs fall back to "all removed / all added".
    public static func diff(old: String, new: String, context: Int = 2) -> [DiffLine] {
        let a = old.isEmpty ? [] : old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        if a.isEmpty { return b.map { DiffLine(.added, $0) } }
        guard a.count * b.count <= 400_000 else { return a.map { DiffLine(.removed, $0) } + b.map { DiffLine(.added, $0) } }
        var lcs = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var out: [DiffLine] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] { out.append(DiffLine(.context, a[i])); i += 1; j += 1 }
            else if i < a.count, j == b.count || lcs[i + 1][j] >= lcs[i][j + 1] { out.append(DiffLine(.removed, a[i])); i += 1 }
            else { out.append(DiffLine(.added, b[j])); j += 1 }
        }
        // Trim unchanged runs to `context` lines around changes.
        let changed = out.indices.filter { out[$0].kind != .context }
        guard !changed.isEmpty else { return [] }
        var keep = Set<Int>()
        for c in changed { for k in max(0, c - context)...min(out.count - 1, c + context) { keep.insert(k) } }
        var trimmed: [DiffLine] = []
        var last = -1
        for k in keep.sorted() {
            if last >= 0 && k > last + 1 { trimmed.append(DiffLine(.context, "⋯")) }
            trimmed.append(out[k]); last = k
        }
        return trimmed
    }

    public static func stats(_ lines: [DiffLine]) -> (added: Int, removed: Int) {
        (lines.filter { $0.kind == .added }.count, lines.filter { $0.kind == .removed }.count)
    }
}

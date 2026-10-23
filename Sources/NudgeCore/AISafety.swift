import Foundation

// MARK: - Secret redaction (logs and anything shown as "context to be sent")

public enum Redactor {
    private static let patterns: [(String, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#, "[REDACTED PRIVATE KEY]"),
        (#"\bsk-(?:proj-|ant-)?[A-Za-z0-9_\-]{16,}"#, "[REDACTED]"),
        (#"\bgh[pousr]_[A-Za-z0-9]{20,}"#, "[REDACTED]"),
        (#"\bgithub_pat_[A-Za-z0-9_]{20,}"#, "[REDACTED]"),
        (#"\bxox[abprs]-[A-Za-z0-9\-]{10,}"#, "[REDACTED]"),
        (#"\bAKIA[0-9A-Z]{16}\b"#, "[REDACTED]"),
        (#"\bAIza[0-9A-Za-z_\-]{30,}"#, "[REDACTED]"),
        (#"(?i)\bBearer\s+[A-Za-z0-9._\-+/=]{12,}"#, "Bearer [REDACTED]"),
        (#"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}"#, "[REDACTED JWT]"),
        (#"(?i)\b((?:api[_-]?key|secret|token|password|passwd|pwd|client[_-]?secret|access[_-]?key|private[_-]?key)["']?\s*[:=]\s*["']?)[^\s"',;]{4,}"#, "$1[REDACTED]"),
        (#"(?i)(\b[a-z][a-z0-9+.\-]*://[^\s:/@]+:)[^\s@/]+@"#, "$1[REDACTED]@"),
    ]

    public static func redact(_ text: String) -> String {
        var out = text
        for (p, template) in patterns {
            guard let re = try? NSRegularExpression(pattern: p) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: template)
        }
        return out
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

    /// Names Nudge never reads, lists contents of, sends or writes.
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

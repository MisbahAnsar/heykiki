import Foundation

/// Pure helpers for the optional artwork lookup (iTunes Search API, public, no auth).
/// Only the song title and artist are ever sent; matching is strict so a wrong cover is rarer than none.
public enum ArtworkMatching {
    public struct Candidate: Equatable, Sendable {
        public var track: String
        public var artist: String
        public var artwork100: String
        public init(track: String, artist: String, artwork100: String) {
            self.track = track; self.artist = artist; self.artwork100 = artwork100
        }
    }

    /// Lowercased, diacritics folded, bracketed parts ("(From …)", "[Remastered]", "(feat. …)") removed,
    /// " - Remastered 2011" style suffixes and trailing "feat./ft." credits dropped, punctuation collapsed.
    public static func normalize(_ raw: String) -> String {
        var t = raw.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        t = t.replacingOccurrences(of: #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#, with: " ", options: .regularExpression)
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"\s+(feat\.?|ft\.?|featuring)\s+.*$"#, with: "", options: .regularExpression)
        let mapped = t.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// "A, B & C feat. D" -> ["a", "b", "c", "d"].
    public static func artists(_ raw: String) -> [String] {
        let lowered = raw.lowercased()
        let unified = lowered.replacingOccurrences(of: #"\s+(feat\.?|ft\.?|featuring|x|and|with)\s+|\s*[,&/;]\s*"#,
                                                   with: "|", options: .regularExpression)
        return unified.split(separator: "|").map { normalize(String($0)) }.filter { !$0.isEmpty }
    }

    public static func cacheKey(title: String, artist: String) -> String {
        "\(normalize(title))|\(normalize(artist))"
    }

    public static func searchTerm(title: String, artist: String) -> String {
        [normalize(title), artists(artist).first ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Parses `{"results":[{"trackName","artistName","artworkUrl100"}]}`.
    public static func parseSearch(_ data: Data) -> [Candidate] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = o["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { r in
            guard let track = r["trackName"] as? String, let art = r["artworkUrl100"] as? String, !art.isEmpty else { return nil }
            return Candidate(track: track, artist: r["artistName"] as? String ?? "", artwork100: art)
        }
    }

    /// 0 = no match. Title must match (exact, or one a prefix of the other) AND an artist must overlap.
    public static func score(_ c: Candidate, title: String, artist: String) -> Int {
        let nt = normalize(title), ct = normalize(c.track)
        guard !nt.isEmpty, !ct.isEmpty else { return 0 }
        let titleScore: Int
        if nt == ct { titleScore = 3 }
        else if min(nt.count, ct.count) >= 3, ct.hasPrefix(nt) || nt.hasPrefix(ct) { titleScore = 2 }
        else { return 0 }
        let wanted = artists(artist)
        guard !wanted.isEmpty else { return titleScore == 3 ? 3 : 0 }
        let have = normalize(c.artist)
        let haveList = artists(c.artist)
        let artistHit = wanted.contains { w in have.contains(w) || haveList.contains { $0.contains(w) || w.contains($0) } }
        return artistHit ? titleScore + 3 : 0
    }

    public static func bestMatch(_ candidates: [Candidate], title: String, artist: String) -> Candidate? {
        var best: (Candidate, Int)?
        for c in candidates {
            let s = score(c, title: title, artist: artist)
            if s > 0, s > (best?.1 ?? 0) { best = (c, s) }   // ties keep the earlier (more relevant) result
        }
        return best?.0
    }

    /// ".../100x100bb.jpg" -> ".../600x600bb.jpg".
    public static func upscaled(_ artwork: String, to side: Int = 600) -> URL? {
        let s = artwork.replacingOccurrences(of: #"/\d+x\d+bb\."#, with: "/\(side)x\(side)bb.", options: .regularExpression)
        return URL(string: s)
    }

    /// Picks the largest artwork from a media-session list of (src, sizes) such as ("…", "640x640").
    public static func largest(_ items: [(src: String, sizes: String)]) -> String? {
        func area(_ s: String) -> Int {
            s.split(separator: " ").compactMap { part -> Int? in
                let wh = part.lowercased().split(separator: "x").compactMap { Int($0) }
                return wh.count == 2 ? wh[0] * wh[1] : nil
            }.max() ?? 0
        }
        return items.filter { !$0.src.isEmpty }.max { area($0.sizes) < area($1.sizes) }?.src ?? items.last?.src
    }
}

import Foundation

/// "What's playing?" answered from the current track, never guessed.
public enum NowPlayingQuery: Equatable, Sendable {
    case title
    case artist
    case album

    public static func parse(_ utterance: String) -> NowPlayingQuery? {
        let q = utterance.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(please |can you |could you |tell me )+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = [
            "what's playing", "whats playing", "what is playing", "what song is this",
            "what song is playing", "name of this song", "current track", "what's this song",
            "whats this song", "what is this song",
        ]
        if title.contains(q) { return .title }
        let artist = ["who's singing", "whos singing", "who is singing", "who's the artist", "whos the artist",
                      "who is the artist", "who sings this", "who sings this song"]
        if artist.contains(q) { return .artist }
        let album = ["what album is this", "what album is this from", "which album is this"]
        if album.contains(q) { return .album }
        return nil
    }

    public static func answer(_ query: NowPlayingQuery, title: String, artist: String, album: String) -> String {
        let song = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !song.isEmpty else { return "Nothing is playing right now." }
        switch query {
        case .title:
            if artist.isEmpty { return "\(song) is playing." }
            return "\(song) by \(artist)."
        case .artist:
            return artist.isEmpty ? "I don't have the artist for \(song)." : "\(artist)."
        case .album:
            return album.isEmpty ? "I don't have the album for \(song)." : "\(album)."
        }
    }
}

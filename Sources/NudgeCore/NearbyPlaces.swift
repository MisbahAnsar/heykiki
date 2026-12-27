import Foundation

/// Parses "coffee shops near me" / "nearby pharmacies" queries without a hardcoded city.
public struct NearbyPlaceQuery: Equatable, Sendable {
    public let topic: String
    public let searchTerm: String

    public init(topic: String, searchTerm: String) {
        self.topic = topic
        self.searchTerm = searchTerm
    }

    private static let aliases: [(pattern: String, searchTerm: String)] = [
        (#"\b(?:coffee(?:\s+shops?)?|cafes?|cafés?)\b"#, "cafe"),
        (#"\b(?:restaurants?|food|dining|eateries|places\s+to\s+eat)\b"#, "restaurant"),
        (#"\b(?:pharmacies|pharmacy|chemists?|medical\s+stores?)\b"#, "pharmacy"),
        (#"\b(?:hospitals?)\b"#, "hospital"),
        (#"\b(?:clinics?|doctors?)\b"#, "clinic"),
        (#"\b(?:atms?)\b"#, "atm"),
        (#"\b(?:banks?)\b"#, "bank"),
        (#"\b(?:gyms?|fitness(?:\s+centers?|\s+centres?)?)\b"#, "gym"),
        (#"\b(?:salons?|barbers?(?:\s+shops?)?|haircuts?|hairdressers?)\b"#, "salon"),
        (#"\b(?:supermarkets?|grocery(?:\s+stores?)?|groceries)\b"#, "supermarket"),
        (#"\b(?:gas\s+stations?|petrol\s+pumps?|fuel\s+stations?)\b"#, "fuel"),
        (#"\b(?:hotels?)\b"#, "hotel"),
        (#"\b(?:parks?)\b"#, "park"),
        (#"\b(?:bakeries|bakery)\b"#, "bakery"),
        (#"\b(?:libraries|library)\b"#, "library"),
        (#"\b(?:cinemas?|movie\s+theat(?:er|re)s?)\b"#, "cinema"),
    ]

    public static func parse(_ raw: String) -> NearbyPlaceQuery? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 100 else { return nil }
        let lower = trimmed.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(?:hey kiki|kiki|please|can you|could you)\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if lower.contains(" and ") || lower.contains(" vs ") || lower.contains("compare") {
            return nil
        }

        let patterns = [
            #"^(?:find|show|search for|what(?:'s| are)(?: the)?(?: best| good)?|any|where(?:'s| is| are)(?: the)?)?\s*(.+?)\s+(?:near me|nearby|around me|close to me|around here)$"#,
            #"^(?:find|show|what(?:'s| are)(?: the)?)?\s*(?:nearby|nearest|closest)\s+(.+)$"#,
        ]

        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
                  let r = Range(m.range(at: 1), in: lower) else { continue }
            var topic = String(lower[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            topic = topic.replacingOccurrences(of: #"^(?:some|any|a|an|the|good|best)\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard topic.count >= 2, topic.count <= 40 else { continue }
            // Avoid catching abstract questions like "what happened near me" or "news near me".
            if ["news", "events", "weather", "time", "people", "friends", "happened", "going on"].contains(topic) {
                return nil
            }
            let searchTerm = canonicalSearchTerm(for: topic)
            return NearbyPlaceQuery(topic: topic, searchTerm: searchTerm)
        }
        return nil
    }

    private static func canonicalSearchTerm(for topic: String) -> String {
        for (pattern, term) in aliases {
            if topic.range(of: pattern, options: .regularExpression) != nil {
                return term
            }
        }
        return topic
    }

    /// Great-circle distance in kilometers between two coordinates.
    public static func distanceKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(max(0, 1 - a)))
    }

    public static func formatDistance(_ km: Double) -> String {
        if km < 1 {
            let meters = max(50, Int((km * 1000 / 50).rounded()) * 50)
            return "\(meters) m"
        }
        return String(format: "%.1f km", km)
    }

    public static func formatAnswer(area: String, hits: [(name: String, km: Double)]) -> String? {
        guard !hits.isEmpty else { return nil }
        let top = hits.prefix(3).map { "\($0.name) (\(formatDistance($0.km)))" }.joined(separator: ", ")
        return "Near \(area): \(top)."
    }
}

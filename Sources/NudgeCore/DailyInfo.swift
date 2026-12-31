import Foundation

/// Local-first weather and currency queries answered via free public APIs without spending an AI turn.
public enum DailyInfoQuery: Equatable, Sendable {
    case weather(city: String?, tomorrow: Bool)
    case currency(amount: Double, from: String, to: String)

    public var isWeather: Bool {
        if case .weather = self { return true }
        return false
    }

    private static let currencyAliases: [String: String] = [
        "usd": "USD", "dollar": "USD", "dollars": "USD", "us dollar": "USD", "us dollars": "USD", "buck": "USD", "bucks": "USD",
        "inr": "INR", "rupee": "INR", "rupees": "INR", "rs": "INR",
        "eur": "EUR", "euro": "EUR", "euros": "EUR",
        "gbp": "GBP", "pound": "GBP", "pounds": "GBP",
        "jpy": "JPY", "yen": "JPY",
        "cad": "CAD", "aud": "AUD", "sgd": "SGD", "aed": "AED", "dirham": "AED", "dirhams": "AED",
        "chf": "CHF", "cny": "CNY", "yuan": "CNY", "krw": "KRW", "won": "KRW",
    ]

    public static func currencyCode(for raw: String) -> String? {
        let key = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return currencyAliases[key]
    }

    public static func parse(_ raw: String) -> DailyInfoQuery? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else { return nil }
        let lower = trimmed.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^(hey kiki|kiki|please|can you|could you|tell me)\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let curr = parseCurrency(lower) { return curr }
        if let w = parseWeather(lower) { return w }
        return nil
    }

    private static func parseCurrency(_ q: String) -> DailyInfoQuery? {
        let pattern = #"^(?:convert\s+|what(?:'s| is)\s+)?(\d+(?:[.,]\d+)?)\s+([a-z]+(?:\s+[a-z]+)?)\s+(?:to|in|into)\s+([a-z]+(?:\s+[a-z]+)?)(?:\s+rate)?$"#
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
           let rAmt = Range(m.range(at: 1), in: q),
           let rFrom = Range(m.range(at: 2), in: q),
           let rTo = Range(m.range(at: 3), in: q) {
            let amtStr = String(q[rAmt]).replacingOccurrences(of: ",", with: "")
            if let amt = Double(amtStr), amt > 0, amt < 1e12,
               let from = currencyCode(for: String(q[rFrom])),
               let to = currencyCode(for: String(q[rTo])),
               from != to {
                return .currency(amount: amt, from: from, to: to)
            }
        }
        let strippedRate = q.replacingOccurrences(of: #"\s+(?:exchange )?rate$"#, with: "", options: .regularExpression)
        let ratePattern = #"^(?:(?:what(?:'s| is) the )?(?:exchange )?rate (?:for |of )?)?([a-z]+(?:\s+[a-z]+)?)\s+(?:to|in)\s+([a-z]+(?:\s+[a-z]+)?)$"#
        if let re = try? NSRegularExpression(pattern: ratePattern),
           let m = re.firstMatch(in: strippedRate, range: NSRange(strippedRate.startIndex..., in: strippedRate)),
           let rFrom = Range(m.range(at: 1), in: strippedRate),
           let rTo = Range(m.range(at: 2), in: strippedRate),
           let from = currencyCode(for: String(strippedRate[rFrom])),
           let to = currencyCode(for: String(strippedRate[rTo])),
           from != to {
            return .currency(amount: 1, from: from, to: to)
        }
        return nil
    }

    private static func parseWeather(_ q: String) -> DailyInfoQuery? {
        if q.contains(" and ") || q.contains("compare") || q.contains(" vs ") || q.contains("open ") {
            return nil
        }
        let tomorrow = q.contains("tomorrow")
        if q == "weather" || q == "what's the weather" || q == "whats the weather" || q == "what is the weather"
            || q == "weather today" || q == "what's the weather today" || q == "what is the weather today"
            || q == "weather tomorrow" || q == "what's the weather tomorrow" || q == "what is the weather tomorrow"
            || q == "how's the weather" || q == "how is the weather" || q == "what's the temperature" || q == "what is the temperature"
            || q == "how hot is it outside" || q == "current temperature" || q == "whats the weather today" {
            return .weather(city: nil, tomorrow: tomorrow)
        }
        let cityPattern = #"^(?:what(?:'s| is) the |how(?:'s| is) the )?(?:weather|temperature|forecast)(?:\s+(?:today|tomorrow|right now))?\s+(?:in|for|at)\s+([a-z][a-z\s\-']{1,40})(?:\s+(?:today|tomorrow))?$"#
        if let re = try? NSRegularExpression(pattern: cityPattern),
           let m = re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
           let rCity = Range(m.range(at: 1), in: q) {
            let city = String(q[rCity])
                .replacingOccurrences(of: #"\s+(today|tomorrow|right now)$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !city.isEmpty {
                return .weather(city: city, tomorrow: tomorrow)
            }
        }
        return nil
    }

    public static func weatherDescription(wmoCode: Int) -> String {
        switch wmoCode {
        case 0: return "clear"
        case 1, 2: return "partly cloudy"
        case 3: return "overcast"
        case 45, 48: return "foggy"
        case 51, 53, 55, 56, 57: return "drizzly"
        case 61, 63, 65, 66, 67: return "rainy"
        case 71, 73, 75, 77: return "snowy"
        case 80, 81, 82: return "rain showers"
        case 85, 86: return "snow showers"
        case 95, 96, 99: return "thunderstorms"
        default: return "mixed skies"
        }
    }

    public static func formatCurrency(amount: Double, from: String, to: String, rate: Double) -> String {
        let converted = amount * rate
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        fmt.maximumFractionDigits = converted >= 100 ? 2 : 3
        fmt.minimumFractionDigits = 0
        let inStr = amount == floor(amount) ? String(Int(amount)) : String(format: "%.2f", amount)
        let outStr = fmt.string(from: NSNumber(value: converted)) ?? String(format: "%.2f", converted)
        return "\(inStr) \(from) is about \(outStr) \(to)."
    }
}

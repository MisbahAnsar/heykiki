import Foundation

/// Safe arithmetic and a few unit conversions. No model, no eval of arbitrary code.
public enum LocalCalc {
    public static func answer(_ utterance: String) -> String? {
        let q = normalize(utterance)
        guard !q.isEmpty, q.count <= 80 else { return nil }
        if let line = percent(q) { return line }
        if let line = discount(q) { return line }
        if let line = units(q) { return line }
        if let line = arithmetic(q) { return line }
        return nil
    }

    private static func normalize(_ utterance: String) -> String {
        var q = utterance.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: #"[?!.,]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        q = q.replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: .regularExpression)
        q = q.replacingOccurrences(of: #"^(please |can you |could you |what(?:'s| is) |calculate |compute |whats )+"#, with: "", options: .regularExpression)
        return q.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func percent(_ q: String) -> String? {
        let pattern = #"^(\d+(?:\.\d+)?)\s*(?:percent|%)\s+of\s+(\d+(?:\.\d+)?)$"#
        guard let m = match(q, pattern), let p = Double(m[1]), let n = Double(m[2]) else { return nil }
        return "\(trim(p))% of \(trim(n)) is \(trim(n * p / 100))."
    }

    private static func discount(_ q: String) -> String? {
        let pattern = #"^(\d+(?:\.\d+)?)\s*(?:percent|%)\s+off\s+(\d+(?:\.\d+)?)$"#
        guard let m = match(q, pattern), let p = Double(m[1]), let n = Double(m[2]), p >= 0, p <= 100 else { return nil }
        return "\(trim(p))% off \(trim(n)) is \(trim(n * (1 - p / 100)))."
    }

    private static func units(_ q: String) -> String? {
        let pattern = #"^(?:convert\s+)?(\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:to|in)\s+([a-z]+)$"#
        guard let m = match(q, pattern), let value = Double(m[1]) else { return nil }
        let from = m[2], to = m[3]
        guard let converted = convert(value, from: from, to: to) else { return nil }
        return "\(trim(value)) \(from) is \(trim(converted)) \(to)."
    }

    private static func convert(_ value: Double, from: String, to: String) -> Double? {
        let pair = (canon(from), canon(to))
        switch pair {
        case ("km", "mi"): return value * 0.621371
        case ("mi", "km"): return value / 0.621371
        case ("kg", "lb"): return value * 2.20462
        case ("lb", "kg"): return value / 2.20462
        case ("c", "f"): return value * 9 / 5 + 32
        case ("f", "c"): return (value - 32) * 5 / 9
        case ("m", "ft"): return value * 3.28084
        case ("ft", "m"): return value / 3.28084
        default: return nil
        }
    }

    private static func canon(_ unit: String) -> String {
        switch unit {
        case "km", "kilometer", "kilometers", "kilometre", "kilometres": return "km"
        case "mi", "mile", "miles": return "mi"
        case "kg", "kilogram", "kilograms": return "kg"
        case "lb", "lbs", "pound", "pounds": return "lb"
        case "c", "celsius": return "c"
        case "f", "fahrenheit": return "f"
        case "m", "meter", "meters", "metre", "metres": return "m"
        case "ft", "foot", "feet": return "ft"
        default: return unit
        }
    }

    private static func arithmetic(_ q: String) -> String? {
        var expr = q
            .replacingOccurrences(of: "plus", with: "+")
            .replacingOccurrences(of: "minus", with: "-")
            .replacingOccurrences(of: "times", with: "*")
            .replacingOccurrences(of: "multiplied by", with: "*")
            .replacingOccurrences(of: "divided by", with: "/")
            .replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "×", with: "*")
        expr = expr.replacingOccurrences(of: " ", with: "")
        guard expr.range(of: #"^[0-9+\-*/().]+$"#, options: .regularExpression) != nil,
              expr.range(of: #"[+\-*/]"#, options: .regularExpression) != nil else { return nil }
        var parser = Parser(expr)
        guard let value = parser.parse(), parser.done, value.isFinite else { return nil }
        return "\(trim(value))."
    }

    private static func match(_ q: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)) else { return nil }
        return (0..<m.numberOfRanges).compactMap { i in
            guard let r = Range(m.range(at: i), in: q) else { return nil }
            return String(q[r])
        }
    }

    private static func trim(_ n: Double) -> String {
        if n == floor(n), abs(n) < 1e12 { return String(Int(n)) }
        return String(format: "%.4g", n)
    }

    private struct Parser {
        let chars: [Character]
        var i = 0
        init(_ s: String) { chars = Array(s) }
        var done: Bool { i >= chars.count }

        mutating func parse() -> Double? { expr() }

        mutating func expr() -> Double? {
            guard var left = term() else { return nil }
            while let op = peek(), op == "+" || op == "-" {
                i += 1
                guard let right = term() else { return nil }
                left = op == "+" ? left + right : left - right
            }
            return left
        }

        mutating func term() -> Double? {
            guard var left = factor() else { return nil }
            while let op = peek(), op == "*" || op == "/" {
                i += 1
                guard let right = factor() else { return nil }
                if op == "/" {
                    guard right != 0 else { return nil }
                    left /= right
                } else {
                    left *= right
                }
            }
            return left
        }

        mutating func factor() -> Double? {
            if peek() == "+" { i += 1; return factor() }
            if peek() == "-" { i += 1; return factor().map { -$0 } }
            if peek() == "(" {
                i += 1
                guard let v = expr(), peek() == ")" else { return nil }
                i += 1
                return v
            }
            return number()
        }

        mutating func number() -> Double? {
            let start = i
            while let c = peek(), c.isNumber || c == "." { i += 1 }
            guard i > start else { return nil }
            return Double(String(chars[start..<i]))
        }

        func peek() -> Character? { i < chars.count ? chars[i] : nil }
    }
}

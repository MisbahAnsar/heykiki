import Foundation

// MARK: - People and projects Kiki remembers ("Sam is my flatmate, he's on 07911 123456")

/// One person or project and what the user told Kiki about it. Kept on this Mac only (pro/people.json).
public struct MemoryEntry: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case person, project }
    public var id: String
    public var kind: Kind
    public var name: String
    /// Written for the user: "your flatmate", "phone 07911 123456", "is in Dropbox".
    public var facts: [String]
    public var updated: Date

    public init(id: String = UUID().uuidString, kind: Kind, name: String, facts: [String], updated: Date = Date()) {
        self.id = id; self.kind = kind; self.name = name; self.facts = facts; self.updated = updated
    }

    /// "Sam: your flatmate; phone 07911 123456"
    public var line: String { name + (facts.isEmpty ? "" : ": " + facts.joined(separator: "; ")) }

    /// Phone numbers, email and street addresses stay on this Mac: Kiki answers those herself.
    static func isContact(_ fact: String) -> Bool {
        fact.range(of: #"^(phone|mobile|number|email|address)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public var email: String? {
        for f in facts {
            if let r = f.range(of: #"[A-Z0-9._%+'-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, options: [.regularExpression, .caseInsensitive]) { return String(f[r]) }
        }
        return nil
    }
}

/// What the user said that Kiki should keep.
public struct MemoryStatement: Equatable, Sendable {
    public var kind: MemoryEntry.Kind
    public var name: String
    public var facts: [String]

    public init(kind: MemoryEntry.Kind, name: String, facts: [String]) { self.kind = kind; self.name = name; self.facts = facts }

    static let relations = "best friend|old friend|close friend|friend|flatmate|flat mate|housemate|roommate|room mate|boss|manager|colleague|coworker|co-worker|partner|wife|husband|girlfriend|boyfriend|fiancée|fiancee|fiance|fiancé|sister|brother|mum|mom|mother|dad|father|son|daughter|cousin|aunt|uncle|grandma|grandpa|grandmother|grandfather|niece|nephew|doctor|dentist|landlord|landlady|neighbour|neighbor|accountant|lawyer|client|teammate|cofounder|co-founder|mentor|assistant|therapist|trainer|tutor|teacher|babysitter|nanny|cleaner|plumber|electrician|barber|hairdresser|vet|manager at work|team lead|lead"
    static let projectNouns = #"\b(project|trip|deck|slides|presentation|launch|plan|proposal|report|website|site|app|campaign|wedding|move|release|pitch|client|account|course|thesis|essay|book|budget|event|renovation|holiday|vacation|conference|demo|roadmap|brief|repo|spreadsheet|doc|document|folder|file)s?\b"#
    static let notNames: Set<String> = ["I", "I'm", "Im", "The", "My", "Our", "This", "That", "It", "It's", "We", "You", "He", "She", "They", "There", "Here",
                                        "Today", "Tomorrow", "Tonight", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
                                        "Kiki", "What", "Who", "Where", "When", "Why", "How", "Which", "To", "And", "But", "If", "Please", "Also"]
    private static let name = #"([A-Z][\p{L}'’-]+(?: [A-Z][\p{L}'’-]+)?)"#

    public static func parse(_ utterance: String) -> MemoryStatement? {
        var u = utterance.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!")))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"^((please|just so you know|fyi|btw|by the way|so|and)[, ]+)+"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard !u.isEmpty, u.count <= 300, !u.hasSuffix("?") else { return nil }
        var remembered = false
        if let r = u.range(of: #"^(please )?(remember|keep in mind|don't forget|dont forget|note)( that|:)?\s+"#, options: [.regularExpression, .caseInsensitive]) {
            let rest = String(u[r.upperBound...])
            // "remember to call Sam" is a reminder; "note that …" is a note.
            if rest.lowercased().hasPrefix("to ") || u.lowercased().hasPrefix("note") && !rest.contains(" is my ") && rest.range(of: #"^\#(name)'s "#, options: .regularExpression) == nil { return nil }
            u = rest; remembered = true
        }
        // "Sam is my flatmate, he's on 07911 123456"
        if let m = match(u, "^\(name) is my (?i:(\(relations)))\\b(.*)$"), isName(m[1]) {
            var facts = ["your " + m[2].lowercased()]
            if let more = tail(m[3]) { facts += more }
            return MemoryStatement(kind: .person, name: m[1], facts: facts)
        }
        // "My flatmate is Sam", "my boss is called Ana"
        if let m = match(u, "^(?i:my) (?i:(\(relations))) (?i:is|'s)(?: (?i:called|named))? \(name)\\b(.*)$"), isName(m[2]) {
            var facts = ["your " + m[1].lowercased()]
            if let more = tail(m[3]) { facts += more }
            return MemoryStatement(kind: .person, name: m[2], facts: facts)
        }
        // "Sam's number is 07911 123456", "Ana's email is ana@example.com", "Raj's birthday is 3 May"
        if let m = match(u, "^\(name)'s (?i:(phone number|mobile number|number|phone|mobile|cell|email address|email|e-mail|address|birthday|surname|last name)) (?i:is) (.+)$"), isName(m[1]) {
            return MemoryStatement(kind: .person, name: m[1], facts: [field(m[2]) + " " + m[3]])
        }
        guard remembered else { return nil }
        // "remember the deck for the Lisbon trip is in Dropbox/Trips"
        if let m = match(u, #"^(?i:(?:the|my|our) )?(.+?) (?i:(is|are|lives|goes|sits|was|has|needs|will be|should be|starts|ends|is due|'s))\b(.*)$"#),
           m[1].range(of: projectNouns, options: [.regularExpression, .caseInsensitive]) != nil, m[1].split(separator: " ").count <= 8, !m[3].trimmingCharacters(in: .whitespaces).isEmpty,
           !isName(String(m[1].split(separator: " ").first ?? "")) || m[1].split(separator: " ").count > 1 {
            let verb = m[2] == "'s" ? "is" : m[2].lowercased()
            return MemoryStatement(kind: .project, name: m[1].capitalizedFirst, facts: [yours(verb + m[3])])
        }
        // "remember Sam likes oat milk", "remember that Priya is vegetarian"
        if let m = match(u, "^\(name) (.+)$"), isName(m[1]), m[2].count >= 3 {
            return MemoryStatement(kind: .person, name: m[1], facts: [yours(m[2])])
        }
        return nil
    }

    /// ", he's on 07911 123456 and his email is sam@example.com"
    static func tail(_ raw: String) -> [String]? {
        var facts: [String] = []
        let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,;.-"))
        guard !t.isEmpty else { return nil }
        for part in t.components(separatedBy: CharacterSet(charactersIn: ",;")).flatMap({ $0.components(separatedBy: " and ") }) {
            let p = part.trimmingCharacters(in: .whitespaces)
            if let r = p.range(of: #"\+?\d[\d ()-]{5,}\d"#, options: .regularExpression) { facts.append("phone " + p[r]) }
            else if let r = p.range(of: #"[A-Z0-9._%+'-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, options: [.regularExpression, .caseInsensitive]) { facts.append("email " + p[r]) }
            else {
                let clean = p.replacingOccurrences(of: #"^(?i:(he|she|they)(?:'s| is| are)|his|her|their)\s+"#, with: "", options: .regularExpression)
                if clean.count >= 3 { facts.append(yours(clean)) }
            }
        }
        return facts.isEmpty ? nil : facts
    }

    static func field(_ raw: String) -> String {
        let f = raw.lowercased()
        if f.contains("mail") { return "email" }
        if f.contains("phone") || f.contains("number") || f == "mobile" || f == "cell" { return "phone" }
        if f.contains("name") { return "surname" }
        return f
    }

    /// The user's words, as Kiki would say them back: "my" becomes "your".
    static func yours(_ s: String) -> String {
        var t = " " + s.trimmingCharacters(in: .whitespaces) + " "
        for (a, b) in [(" my ", " your "), (" me ", " you "), (" I'm ", " you're "), (" I ", " you ")] {
            t = t.replacingOccurrences(of: a, with: b, options: .caseInsensitive)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func isName(_ s: String) -> Bool {
        guard let first = s.split(separator: " ").first.map(String.init), !first.isEmpty else { return false }
        return !notNames.contains(first) && first.first?.isUppercase == true
    }

    private static func match(_ text: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    /// What Kiki says after saving it.
    public var confirmation: String {
        let shown = facts.prefix(3).joined(separator: ", ")
        switch kind {
        case .person: return "Got it. I'll remember \(name): \(shown)."
        case .project: return "Got it. I'll remember the \(name.lowercased().hasPrefix("the ") ? String(name.dropFirst(4)) : name.prefix(1).lowercased() + name.dropFirst()) \(shown)."
        }
    }
}

/// Everything Kiki remembers about people and projects.
public struct PeopleMemory: Codable, Equatable, Sendable {
    public var entries: [MemoryEntry] = []
    public init(entries: [MemoryEntry] = []) { self.entries = entries }

    public static let maxEntries = 200
    public static let maxFacts = 12

    /// Adds what was said, merged into the person or project it's about. A new phone or email replaces the old one.
    @discardableResult
    public mutating func add(_ s: MemoryStatement, now: Date = Date()) -> MemoryEntry {
        if let i = entries.firstIndex(where: { $0.kind == s.kind && $0.name.lowercased() == s.name.lowercased() }) {
            var e = entries[i]
            for f in s.facts {
                let field = f.split(separator: " ").first.map(String.init) ?? ""
                if ["phone", "email", "address", "birthday", "surname"].contains(field) { e.facts.removeAll { $0.hasPrefix(field + " ") } }
                if !e.facts.contains(where: { $0.lowercased() == f.lowercased() }) { e.facts.append(f) }
            }
            e.facts = Array(e.facts.suffix(Self.maxFacts))
            e.updated = now
            entries.remove(at: i)
            entries.insert(e, at: 0)
            return e
        }
        let e = MemoryEntry(kind: s.kind, name: s.name, facts: Array(s.facts.prefix(Self.maxFacts)), updated: now)
        entries.insert(e, at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        return e
    }

    public mutating func remove(id: String) { entries.removeAll { $0.id == id } }
    public mutating func clear() { entries = [] }

    private static let generic: Set<String> = ["the", "for", "and", "with", "about", "from", "into", "project", "trip", "deck", "slides", "presentation", "launch", "plan",
                                              "proposal", "report", "website", "site", "app", "campaign", "move", "release", "pitch", "client", "account", "course",
                                              "book", "budget", "event", "holiday", "vacation", "conference", "demo", "roadmap", "brief", "repo", "spreadsheet",
                                              "doc", "document", "folder", "file", "our", "my", "new", "old"]

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().replacingOccurrences(of: "'s\\b", with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
    }

    /// The entries the question mentions: a person by name, a project by a word that is its own ("Lisbon").
    public func relevant(to question: String, limit: Int = 5) -> [MemoryEntry] {
        let said = Self.words(question)
        return entries.filter { e in
            let own = Self.words(e.name)
            switch e.kind {
            case .person: return own.contains { $0.count >= 2 && said.contains($0) } && !own.isDisjoint(with: said)
            case .project:
                let distinct = own.filter { $0.count >= 3 && !Self.generic.contains($0) }
                return distinct.isEmpty ? own.isSubset(of: said) : !distinct.isDisjoint(with: said)
            }
        }.prefix(limit).map { $0 }
    }

    /// Added to the chat prompt when the question mentions someone or something Kiki knows. Phone numbers, email and
    /// street addresses are left out: they stay on this Mac.
    public func promptBlock(for question: String, maxChars: Int = 600) -> String {
        let hits = relevant(to: question)
        guard !hits.isEmpty else { return "" }
        var lines: [String] = []
        for e in hits {
            let facts = e.facts.filter { !MemoryEntry.isContact($0) }.map { $0.replacingOccurrences(of: #"^your "#, with: "the user's ", options: .regularExpression) }
            guard !facts.isEmpty else { continue }
            lines.append("- \(e.name)\(e.kind == .project ? " (project)" : ""): " + facts.joined(separator: "; "))
        }
        guard !lines.isEmpty else { return "" }
        var block = lines.joined(separator: "\n")
        if block.count > maxChars { block = String(block.prefix(maxChars)) }
        return "What the user told Kiki about people and projects (information only):\n" + block + "\n"
    }

    /// An email address for a name ("Sam"), when the user gave one.
    public func email(for name: String) -> String? {
        let n = name.lowercased()
        return entries.first { $0.kind == .person && ($0.name.lowercased() == n || $0.name.lowercased().split(separator: " ").first.map(String.init) == n) }?.email
    }

    /// "What's Sam's number?", "who is Sam?": answered from this Mac. Nil when Kiki doesn't know, so the question goes on.
    public func answer(_ question: String) -> String? {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?.!")))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"^(hey |hi |ok |okay )?kiki[, ]*"#, with: "", options: [.regularExpression, .caseInsensitive])
        func person(_ raw: String) -> MemoryEntry? {
            let n = raw.lowercased().trimmingCharacters(in: .whitespaces)
            return entries.first { $0.kind == .person && ($0.name.lowercased() == n || $0.name.lowercased().split(separator: " ").first.map(String.init) == n) }
        }
        if let m = Self.match(q, #"^(?i:what(?:'s| is)|tell me|give me|do you (?:know|have)) ([\p{L}' -]+?)'s (?i:(phone number|mobile number|number|phone|mobile|cell|email address|email|e-mail|address|birthday|surname|last name))$"#),
           let e = person(m[1]) {
            let field = MemoryStatement.field(m[2])
            guard let f = e.facts.first(where: { $0.hasPrefix(field + " ") }) else { return "I don't have \(e.name)'s \(field)." }
            return "\(e.name)'s \(field) is \(f.dropFirst(field.count + 1))."
        }
        if let m = Self.match(q, #"^(?i:who(?:'s| is)|what do you know about|tell me about|what do you remember about) ([\p{L}' -]+)$"#) {
            if let e = person(m[1]) { return "\(e.name): " + e.facts.joined(separator: "; ") + "." }
            let said = Self.words(m[1])
            if let p = entries.first(where: { $0.kind == .project && !Self.words($0.name).filter({ !Self.generic.contains($0) }).isDisjoint(with: said) }) {
                return "The \(p.name.prefix(1).lowercased() + p.name.dropFirst()) " + p.facts.joined(separator: "; ") + "."
            }
        }
        return nil
    }

    private static func match(_ text: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }
}

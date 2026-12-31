import Foundation

// Which requests Apple's on-device model takes (free, never counted) and which go to HeyKiki's server (OpenAI,
// counted against the plan's daily and monthly limits). Pure, so it can be tested without any model.

public enum ChatRouting {
    public struct Route: Equatable, Sendable {
        /// Ask the on-device classifier whether this is a command, and do it on this Mac if so.
        public var classify: Bool
        /// Small talk: let the on-device model answer. The server is used if it can't.
        public var answerOnDevice: Bool
        public init(classify: Bool, answerOnDevice: Bool) { self.classify = classify; self.answerOnDevice = answerOnDevice }
        /// Everything goes to the server.
        public static let cloud = Route(classify: false, answerOnDevice: false)
    }

    /// `onDeviceAvailable` is false on macOS 14 and 15, on Intel, with Apple Intelligence off, in an unsupported region
    /// or language, or while the model is still downloading: then everything goes to the server, as it always did.
    public static func route(_ question: String, hasHistory: Bool, onDeviceAvailable: Bool) -> Route {
        guard onDeviceAvailable else { return .cloud }
        return Route(classify: IntentClassifier.mightBeCommand(question), answerOnDevice: isSimple(question, hasHistory: hasHistory))
    }

    // MARK: - Small talk

    /// Said in any conversation: they don't lean on what came before.
    private static let standalone = [
        #"(hi|hello|hey|yo|hiya|howdy)( there)?"#,
        #"(good )?(morning|afternoon|evening)( to you)?"#,
        #"(nice|good|great) to (see|meet) you"#,
        #"how are you( doing)?( today| tonight)?"#, #"how('s| is) it going"#, #"how are things"#, #"what'?s up"#,
        #"how('s| is) your day( going)?"#, #"(are )?you (there|awake)"#,
        #"(ok |okay )?(thanks|thank you|thankyou|thx|ty|cheers)( so much| very much| a lot| a bunch)?( for (that|the help|your help|helping))?"#,
        #"(i )?appreciate (it|that)"#,
        #"(that'?s |that is |that was )?(great|awesome|amazing|perfect|nice|cool|brilliant|lovely|sweet)( job| work| one)?"#,
        #"(good|nice|great) (job|work|one)"#, #"well done"#,
        #"you('re| are) (the best|great|awesome|amazing|cute|sweet|funny|so (cute|sweet|funny))"#, #"i (love|like) you"#,
        #"(ok |okay |alright )?(bye|goodbye|good bye|see you|see ya|see you later|see you tomorrow|talk (to you )?later|good night|night night)( bye)?"#,
    ]

    /// Only as the first thing said: in the middle of a chat these answer or follow up on what came before.
    private static let openers = [
        #"(ok|okay|alright|got it|sounds good|never ?mind|no worries|no problem|you'?re welcome)"#,
        #"(i'?m|i am) (so |really |very |a bit |a little )?(bored|tired|happy|sad|excited|stressed|sleepy|fine|good|great|okay)( today| tonight)?"#,
        #"(can you |could you |will you |please )?(tell me|say|got|do you know) (a |another )?(funny |quick |short )?joke( please)?"#,
        #"make me (laugh|smile)( please)?"#, #"say something (funny|nice|cute|sweet)( please)?"#,
    ]

    public static let maxSimpleLength = 80

    /// Short one-line chit-chat: greetings, thanks, goodbyes, a joke. Never knowledge, how-to, code or writing, never
    /// anything needing live data, and in a running chat only what stands on its own. Deliberately narrow: whatever
    /// doesn't match goes to the server.
    public static func isSimple(_ question: String, hasHistory: Bool) -> Bool {
        let text = question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxSimpleLength, !text.contains("\n"), !ChatPrompt.needsLiveData(text) else { return false }
        // Every part between punctuation has to be small talk: "thanks, and what is DNS?" is not.
        let parts = text.components(separatedBy: CharacterSet(charactersIn: ",.!?;:-()\u{2013}\u{2014}\""))
            .map { $0.replacingOccurrences(of: #"(^|\s)(hey ?kiki|kiki)(?=\s|$)"#, with: " ", options: .regularExpression)
                    .split(separator: " ").joined(separator: " ") }
            .filter { !$0.isEmpty }
        // Just her name ("Hey Kiki!") is a greeting.
        guard !parts.isEmpty else { return text.contains("kiki") }
        let patterns = hasHistory ? standalone : standalone + openers
        return parts.allSatisfy { part in patterns.contains { part.range(of: "^(?:\($0))$", options: .regularExpression) != nil } }
    }

    // MARK: - What the on-device models said

    /// An on-device reply that is no answer: empty, or the model declining. The server gets the question instead.
    public static func isNoAnswer(_ reply: String) -> Bool {
        let r = reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        if r.isEmpty { return true }
        return ["i can't", "i cannot", "i am unable", "i'm unable", "i'm not able", "i am not able", "i won't", "sorry, i can't", "sorry, but i",
                "i'm sorry, but", "i'm sorry, i can't", "i'm sorry, i cannot", "i apologize", "as an ai", "as a language model", "as a chatbot"]
            .contains { r.hasPrefix($0) }
    }

    /// The classifier is a small model, and here it runs before the server sees the request, so what it wants done must
    /// show in the words: "thanks!" must never open an app or save a note.
    public static func classifierMayAct(_ intent: ProIntent, utterance: String) -> Bool {
        let u = utterance.lowercased()
        func says(_ pattern: String) -> Bool { u.range(of: pattern, options: .regularExpression) != nil }
        switch intent {
        case .timer:
            return says(#"\b(timer|minutes?|mins?|seconds?|hours?|focus|pomodoro|time me)\b"#)
        case .capture(let c):
            switch c.kind {
            case .note: return says(#"\b(note|jot|write (this|that|it)? ?down|remember|save)\b"#)
            case .reminder: return says(#"\b(remind|reminder|ring|wake|ping|alert|alarm|forget|call|text)\b"#)
            case .promise: return says(#"\b(promise|promised|i'll|i will|i owe|told)\b"#)
            }
        case .control(let actions):
            return !actions.isEmpty && actions.allSatisfy { action in
                switch action {
                case .openApp(let name), .quitApp(let name): return u.contains(name.lowercased()) || u.replacingOccurrences(of: " ", with: "").contains(name.lowercased().replacingOccurrences(of: " ", with: ""))
                case .openSite(let site, _): return u.contains(site.lowercased())
                case .volume: return says(#"\b(volume|sound|loud|louder|quiet|quieter|mute|unmute|hear)\b"#)
                case .media: return says(#"\b(play|pause|stop|resume|skip|next|previous|back|song|track|music)\b"#)
                default: return false
                }
            }
        default:
            return false
        }
    }
}

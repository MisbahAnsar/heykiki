import Foundation

// MARK: - "What can I say?" (shown in Settings › Ask Kiki and rotated on the listening card)

public struct KikiExample: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case chat, pro, rule, control, needsSelection }
    public var id: String { text }
    public var text: String
    public var kind: Kind
    public init(_ text: String, _ kind: Kind) { self.text = text; self.kind = kind }
    /// "Try" can run it as is (examples about your selected text need a selection first).
    public var tryable: Bool { kind != .needsSelection }
}

public struct KikiExampleGroup: Equatable, Sendable, Identifiable {
    public var id: String { title }
    public var title: String
    public var symbol: String
    public var blurb: String
    public var items: [KikiExample]
}

public enum KikiExamples {
    public static let groups: [KikiExampleGroup] = [
        KikiExampleGroup(title: "Ask anything", symbol: "bubble.left.and.text.bubble.right.fill", blurb: "Kiki answers out loud, in a few sentences. Follow-ups work.", items: [
            KikiExample("What's the difference between a mutex and a semaphore?", .chat),
            KikiExample("How do I undo my last git commit but keep my changes?", .chat),
            KikiExample("What's the weather tomorrow?", .chat),
            KikiExample("Give me a regex that matches an email address", .chat),
            KikiExample("And what about Spain?", .chat),
        ]),
        KikiExampleGroup(title: "Your text, anywhere", symbol: "text.cursor", blurb: "Select text in any app first. Kiki shows the change and replaces it when you allow.", items: [
            KikiExample("Make this more polite", .needsSelection),
            KikiExample("Make this shorter", .needsSelection),
            KikiExample("Fix the grammar", .needsSelection),
            KikiExample("Write a commit message for this", .needsSelection),
        ]),
        KikiExampleGroup(title: "Type and copy", symbol: "keyboard.fill", blurb: "Kiki types into the field you were using. She never presses Return.", items: [
            KikiExample("Type LGTM, shipping now", .pro),
            KikiExample("Paste that into the box", .pro),
            KikiExample("Copy that", .pro),
            KikiExample("Say that again", .pro),
        ]),
        KikiExampleGroup(title: "Reminders and notes", symbol: "bell.badge.fill", blurb: "Reminders pop up in the notch when they're due.", items: [
            KikiExample("Remind me to call mom in 10 minutes", .pro),
            KikiExample("Take a note that the wifi password is on the fridge", .pro),
            KikiExample("I promised Priya the deck by Friday", .pro),
        ]),
        KikiExampleGroup(title: "Rules: say it once, it runs forever", symbol: "bolt.fill", blurb: "Kiki repeats the rule back and asks before saving. Manage them in Settings › Rules.", items: [
            KikiExample("When my battery hits 30%, tell me to plug in", .rule),
            KikiExample("Every weekday at 6pm, remind me to stretch", .rule),
            KikiExample("When my AirPods connect, play music", .rule),
            KikiExample("What rules do I have?", .pro),
        ]),
        KikiExampleGroup(title: "Control your Mac", symbol: "slider.horizontal.3", blurb: "Music, volume and timers are free. Opening apps, links and Shortcuts are Pro.", items: [
            KikiExample("Pause the music", .control),
            KikiExample("Set the volume to 30", .control),
            KikiExample("Set a timer for 25 minutes", .control),
            KikiExample("Open Xcode", .control),
            KikiExample("Run my morning setup shortcut", .control),
        ]),
        KikiExampleGroup(title: "Your day", symbol: "sun.max.fill", blurb: "Briefs, memory and focus.", items: [
            KikiExample("Give me my morning brief", .pro),
            KikiExample("What did I copy earlier?", .pro),
            KikiExample("Start deep work", .pro),
            KikiExample("What's my streak?", .pro),
        ]),
    ]

    /// Short lines rotated on the listening card.
    public static let listening: [String] = [
        "“Remind me to call mom in 10 minutes”",
        "“Make this more polite” (select text first)",
        "“When my battery hits 30%, tell me to plug in”",
        "“Pause the music”",
        "“What did I copy earlier?”",
        "“Type LGTM, shipping now”",
        "“Give me my morning brief”",
        "“Set a timer for 25 minutes”",
    ]
}

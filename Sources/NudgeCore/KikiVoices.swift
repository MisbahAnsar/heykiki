import Foundation

/// Spoken voices Kiki can use. Previews are bundled clips (no network). Changing the voice is Pro.
public struct KikiVoiceOption: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var blurb: String
    /// Cartesia voice id used by /api/speak for Pro replies.
    public var cartesiaID: String
    public var previewResource: String

    public init(id: String, name: String, blurb: String, cartesiaID: String, previewResource: String) {
        self.id = id; self.name = name; self.blurb = blurb; self.cartesiaID = cartesiaID; self.previewResource = previewResource
    }
}

public enum KikiVoices {
    /// Default Kiki (Cartesia sonic-3 voice used for the first-launch intro).
    public static let kikiID = "9626c31c-bec5-4cca-baa8-f8ba9e84c8bc"
    public static let defaultVoiceID = "kiki"

    public static let all: [KikiVoiceOption] = [
        KikiVoiceOption(id: "kiki", name: "Kiki", blurb: "Warm and clear", cartesiaID: kikiID, previewResource: "voice-kiki"),
        KikiVoiceOption(id: "ember", name: "Ember", blurb: "Bright and quick", cartesiaID: kikiID, previewResource: "voice-ember"),
        KikiVoiceOption(id: "harbor", name: "Harbor", blurb: "Low and calm", cartesiaID: kikiID, previewResource: "voice-harbor"),
    ]

    public static func option(id: String?) -> KikiVoiceOption {
        all.first { $0.id == id } ?? all[0]
    }

    public static let introResource = "kiki-intro"
    public static let introCaptions = [
        "Hi, I\u{2019}m Kiki.",
        "I live in your notch.",
        "Ask me to search, play a song, start a timer, or save a note \u{2014} and I\u{2019}ll do it.",
    ]
    public static let introTranscript = introCaptions.joined(separator: " ")
}

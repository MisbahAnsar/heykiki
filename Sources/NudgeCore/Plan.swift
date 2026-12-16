import Foundation

/// HeyKiki plan: none until a license is active, then Basic or Pro.
/// Existing `license.json` records with no `plan` field stay Pro (the old $9.99 product).
public enum PlanTier: String, Codable, Sendable, CaseIterable {
    case none, basic, pro

    public var isPaid: Bool { self == .basic || self == .pro }
    public var isPro: Bool { self == .pro }
    public var isBasic: Bool { self == .basic }

    public var label: String {
        switch self {
        case .none: return "No plan"
        case .basic: return "Basic"
        case .pro: return "Pro"
        }
    }
}

/// Dodo product IDs and how a key becomes Basic or Pro.
public enum PlanCatalog {
    public static let basicMonthly = "pdt_0Ns1MTt5XGrsmK02e81s3"
    public static let basicYearly = "pdt_0Nthf27v3iIZqCRtOWf8F"
    public static let proMonthly = "pdt_0NthfeIYMGTVp3hghWQPH"
    public static let proYearly = "pdt_0Nthfy6Cny4S9YY1TIStk"
    /// Historical live Pro product id. That listing is now Basic monthly; old keys stay Pro via
    /// the "HeyKiki Pro License Key" entitlement and `LicenseRecord.plan == nil`.
    public static let legacyPro = "pdt_0Ns1MTt5XGrsmK02e81s3"

    public static let basicIDs: Set<String> = [basicMonthly, basicYearly]
    public static let proIDs: Set<String> = [proMonthly, proYearly]

    public static let basicMonthlyPrice = "9"
    public static let basicYearlyPrice = "86"
    public static let proMonthlyPrice = "14.99"
    public static let proYearlyPrice = "144"

    /// The limits the server enforces, a day and a month, counted in UTC (website/lib/limits.ts holds the same numbers;
    /// its tests compare the two). Chats are cloud requests; look-ups are the chats Kiki searched the web for; voice is
    /// characters spoken. Requests answered on the Mac are never counted.
    public static let basicChatPerDay = 80
    public static let basicChatPerMonth = 1_500
    public static let proChatPerDay = 250
    public static let proChatPerMonth = 3_000
    public static let trialChatPerDay = 60
    public static let trialChatPerMonth = 420
    public static let basicLookUpsPerDay = 5
    public static let basicLookUpsPerMonth = 60
    public static let proLookUpsPerDay = 15
    public static let proLookUpsPerMonth = 150
    public static let trialLookUpsPerDay = 5
    public static let trialLookUpsPerMonth = 30
    public static let proVoicePerDay = 2_000
    public static let proVoicePerMonth = 35_000
    public static let trialVoicePerDay = 1_500
    public static let trialVoicePerMonth = 10_000
    /// Screen vision is paused (`ScreenVision.isEnabled`): no plan has any.
    public static let basicVisionPerDay = 0
    public static let proVisionPerDay = 0

    /// Resolve a tier from Dodo product id, metadata `plan`, entitlement name, and whether this Mac already had Pro.
    public static func resolve(productID: String?, metadataPlan: String?, entitlement: String?,
                               existing: PlanTier? = nil) -> PlanTier {
        let meta = (metadataPlan ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if meta == "pro" { return .pro }
        if meta == "basic" {
            if looksLikeProEntitlement(entitlement) { return .pro }
            return .basic
        }
        if looksLikeProEntitlement(entitlement) { return .pro }
        if looksLikeBasicEntitlement(entitlement) { return .basic }
        if let id = productID, proIDs.contains(id) { return .pro }
        if let id = productID, basicIDs.contains(id) {
            if existing == .pro { return .pro }
            return .basic
        }
        if existing == .pro || existing == .basic { return existing! }
        return .pro
    }

    public static func looksLikeProEntitlement(_ name: String?) -> Bool {
        let n = (name ?? "").lowercased()
        return n.contains("pro license") || n.contains("heykiki pro")
    }

    public static func looksLikeBasicEntitlement(_ name: String?) -> Bool {
        let n = (name ?? "").lowercased()
        return n.contains("basic license") || n.contains("heykiki basic")
    }

    /// Checkout URL on Dodo's live host.
    public static func checkoutURL(productID: String, yearly: Bool = false) -> String {
        "https://checkout.dodopayments.com/buy/\(productID)?quantity=1"
    }
}

/// What each plan may do in the app. Pro keeps every current feature.
public enum PlanGate: String, Sendable {
    case commandPanel, typedChat, smartActions, musicControls, timers, savedNotes, browserTabs
    case voiceIn, voiceOut, voiceChoice, spokenAlerts, higherLimits
    case rules, rewrite, appControl, clipboardMemory, briefs

    public var minTier: PlanTier {
        switch self {
        case .commandPanel, .typedChat, .smartActions, .musicControls, .timers, .savedNotes, .browserTabs:
            return .basic
        case .voiceIn, .voiceOut, .voiceChoice, .spokenAlerts, .higherLimits,
             .rules, .rewrite, .appControl, .clipboardMemory, .briefs:
            return .pro
        }
    }

    public static func allows(_ gate: PlanGate, tier: PlanTier) -> Bool {
        switch gate.minTier {
        case .none: return true
        case .basic: return tier.isPaid
        case .pro: return tier.isPro
        }
    }
}

/// The "that's a Pro feature" reply: shown as an invitation, not as something going wrong.
public enum ProLock {
    public static func message(_ what: String, basic: Bool) -> String {
        basic ? "\(what) is in HeyKiki Pro. Upgrade at heykiki.lol, then paste your license key in Settings \u{203A} Pro."
              : "\(what) is part of HeyKiki Pro. Start your 7-day free trial at heykiki.lol, then paste your license key in Settings \u{203A} Pro."
    }
    public static func isLock(_ message: String) -> Bool {
        message.contains(" is in HeyKiki Pro.") || message.contains(" is part of HeyKiki Pro.")
    }
}

/// What the notch itself shows for a plan. Voice chrome is Pro-only; Basic is typed.
public enum PlanChrome {
    /// Ghost and Island in the notch (any paid plan). No plan: Kiki stays out.
    public static func showsIsland(_ tier: PlanTier) -> Bool { tier.isPaid }
    /// “Ask Kiki” mic, Speak, menu-bar voice. Basic never sees these.
    public static func showsVoiceAsk(_ tier: PlanTier) -> Bool { PlanGate.allows(.voiceIn, tier: tier) }
}

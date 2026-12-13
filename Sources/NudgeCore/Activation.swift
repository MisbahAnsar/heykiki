import Foundation

/// The unpaid state: what HeyKiki shows until a Basic or Pro license key is active, and what happens the moment
/// one is. Pure, so the rules that keep a new user from landing in a silent, empty app are tested.
public enum Activation {
    public static let accountURL = URL(string: "https://heykiki.lol/account")!
    public static let bannerTitle = "Activate HeyKiki to enable the notch"
    public static let bannerText = "The notch stays hidden until a Basic or Pro license is active on this Mac."
    public static let menuStatus = "Activation required"
    public static let menuAction = "Activate HeyKiki\u{2026}"

    /// No plan: the notch is hidden and every way into it leads to activation instead.
    public static func isRequired(_ tier: PlanTier) -> Bool { !PlanChrome.showsIsland(tier) }

    // MARK: Where the app leads

    public enum Destination: Equatable, Sendable {
        /// The welcome tour (first launch, not finished yet).
        case tour
        /// Settings › Pro with the activation banner.
        case activation
        /// Settings, as usual.
        case settings
    }

    /// What launching the app starts with: the welcome tour until it has been seen, and again for as long as
    /// this Mac has neither a saved license nor a plan. Preferences outlive a reinstall, so "seen" alone would
    /// drop someone who downloads HeyKiki again straight onto the activation screen.
    public static func tourAtLaunch(tourPending: Bool, hasSavedLicense: Bool, tier: PlanTier) -> Bool {
        tourPending || (!hasSavedLicense && isRequired(tier))
    }

    /// After the tour closes, and on a Dock click or a second open while HeyKiki is running.
    public static func destination(tourPending: Bool, tier: PlanTier) -> Destination {
        if tourPending { return .tour }
        return isRequired(tier) ? .activation : .settings
    }

    // MARK: The tour's plan step

    public enum Action: String, CaseIterable, Sendable { case startTrial, getBasic, enterKey, done }

    /// Without a plan the step offers the three ways to get one and no "Continue".
    public static func planStepActions(_ tier: PlanTier) -> [Action] {
        isRequired(tier) ? [.startTrial, .getBasic, .enterKey] : [.done]
    }

    /// Return and the default button may finish the tour only once there is a plan.
    public static func canFinishTour(_ tier: PlanTier) -> Bool { planStepActions(tier).contains(.done) }

    public static func title(_ action: Action, yearly: Bool = false) -> String {
        switch action {
        case .startTrial: return "Start 7-day free Pro trial"
        case .getBasic:
            return yearly ? "Get Basic ($\(PlanCatalog.basicYearlyPrice)/yr)" : "Get Basic ($\(PlanCatalog.basicMonthlyPrice)/mo)"
        case .enterKey: return "I have a license key"
        case .done: return "Done"
        }
    }

    /// The checkout page a buy button opens; nil for buttons that stay in the app.
    public static func checkoutURL(_ action: Action, yearly: Bool = false) -> URL? {
        let product: String
        switch action {
        case .startTrial: product = yearly ? PlanCatalog.proYearly : PlanCatalog.proMonthly
        case .getBasic: product = yearly ? PlanCatalog.basicYearly : PlanCatalog.basicMonthly
        case .enterKey, .done: return nil
        }
        return URL(string: PlanCatalog.checkoutURL(productID: product))
    }

    // MARK: Unlocking

    /// True when a plan has just become active while the app is running. `from` is nil for the first reading at
    /// launch, which is not an unlock.
    public static func justUnlocked(from: PlanTier?, to: PlanTier) -> Bool {
        guard let from else { return false }
        return isRequired(from) && !isRequired(to)
    }

    public static func unlockedTitle(_ tier: PlanTier) -> String { "HeyKiki \(tier.label) is unlocked" }
    public static let unlockedText = "Kiki is in your notch."
}

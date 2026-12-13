import Foundation

/// The unpaid state: what HeyKiki shows until a Basic or Pro license key is active, and what happens the moment
/// one is. Pure, so the rules that keep a new user from landing in a silent, empty app are tested.
public enum Activation {
    public static let accountURL = URL(string: "https://heykiki.lol/account")!
    public static let bannerTitle = "Activate HeyKiki to enable the notch"
    public static let bannerText = "The notch stays hidden until a Basic or Pro license is active on this Mac."
    public static let menuStatus = "Activation required"
    public static let menuAction = "Activate HeyKiki\u{2026}"

    /// No plan: the notch is hidden, Settings stays closed, and every way in leads to the welcome tour.
    public static func isRequired(_ tier: PlanTier) -> Bool { !PlanChrome.showsIsland(tier) }

    // MARK: Where the app leads

    public enum Destination: Equatable, Sendable {
        /// The welcome tour (first launch, not finished yet).
        case tour
        /// The welcome tour's plan step, where a license key is entered.
        case activation
        /// Settings, as usual.
        case settings
    }

    /// Settings is the app: it opens only with an active plan.
    public static func settingsAllowed(_ tier: PlanTier) -> Bool { !isRequired(tier) }

    /// The tour page launching the app opens, or nil for none. Without a plan it is always the tour, even if it has
    /// been seen (preferences outlive a reinstall). A Mac with a saved license that stopped working starts where the
    /// key goes.
    public static func launchPage(tourPending: Bool, hasSavedLicense: Bool, tier: PlanTier) -> OnboardingStep? {
        if isRequired(tier) { return hasSavedLicense ? .plan : .meet }
        return tourPending ? .meet : nil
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

import Foundation
import CoreGraphics
import NudgeCore

/// The unpaid tour and activation rules, and the unlock that follows a valid license answer.
func activationTests() {
    check(Activation.isRequired(.none) && !Activation.isRequired(.basic) && !Activation.isRequired(.pro), "activation: only no plan needs it")
    for tier in PlanTier.allCases {
        check(Activation.isRequired(tier) == !PlanChrome.showsIsland(tier), "activation: matches the notch gate (\(tier.rawValue))")
    }
    check(Activation.planStepActions(.none) == [.startTrial, .getBasic, .enterKey], "activation: unpaid plan step offers trial, Basic and key")
    check(!Activation.planStepActions(.none).contains(.done) && !Activation.canFinishTour(.none), "activation: unpaid cannot Continue")
    check(Activation.planStepActions(.basic) == [.done] && Activation.canFinishTour(.pro), "activation: paid just finishes")
    check(Activation.title(.startTrial) == "Start 7-day free Pro trial", "activation: trial title")
    check(Activation.title(.getBasic) == "Get Basic ($9/mo)" && Activation.title(.getBasic, yearly: true) == "Get Basic ($86/yr)", "activation: basic title")
    check(Activation.title(.enterKey) == "I have a license key", "activation: key title")
    check(Activation.checkoutURL(.startTrial)?.absoluteString.contains(PlanCatalog.proMonthly) == true, "activation: trial opens Pro checkout")
    check(Activation.checkoutURL(.startTrial, yearly: true)?.absoluteString.contains(PlanCatalog.proYearly) == true, "activation: yearly trial")
    check(Activation.checkoutURL(.getBasic)?.absoluteString.contains(PlanCatalog.basicMonthly) == true, "activation: Basic opens Basic checkout")
    check(Activation.checkoutURL(.enterKey) == nil && Activation.checkoutURL(.done) == nil, "activation: in-app actions open nothing")
    check(Activation.accountURL.absoluteString == "https://heykiki.lol/account", "activation: account page")
    check(Activation.destination(tourPending: true, tier: .none) == .tour, "activation: unfinished tour comes first")
    check(Activation.destination(tourPending: false, tier: .none) == .activation, "activation: reopening unpaid leads to the plan step")
    check(Activation.destination(tourPending: false, tier: .basic) == .settings, "activation: paid reopen is Settings")
    for tier in PlanTier.allCases {
        check(Activation.settingsAllowed(tier) == !Activation.isRequired(tier), "activation: Settings needs a plan (\(tier.rawValue))")
    }
    check(!Activation.settingsAllowed(.none), "activation: no Settings without a license")
    check(Activation.launchPage(tourPending: true, hasSavedLicense: false, tier: .none) == .meet, "launch: a new user starts with the tour")
    check(Activation.launchPage(tourPending: false, hasSavedLicense: false, tier: .none) == .meet, "launch: reinstalled without a license starts with the tour")
    check(Activation.launchPage(tourPending: false, hasSavedLicense: true, tier: .none) == .plan, "launch: a lapsed license starts where the key goes")
    check(Activation.launchPage(tourPending: false, hasSavedLicense: true, tier: .basic) == nil, "launch: a paid user is not shown the tour again")
    check(Activation.launchPage(tourPending: true, hasSavedLicense: true, tier: .pro) == .meet, "launch: a paid user still sees a new tour once")
    check(SettingsPage.resolve("pro") == .pro, "activation: the plan page is reachable by URL")

    // A valid answer from the license server unlocks at once: record → entitlement → notch.
    let now = Date()
    for (json, tier) in [(#"{"instance_id":"lki_1","plan":"basic","email":"a@b.co"}"#, PlanTier.basic),
                         (#"{"instance_id":"lki_2","plan":"pro"}"#, PlanTier.pro)] {
        guard case .success(let a) = LicenseAPI.parseActivation(status: 201, data: Data(json.utf8)) else {
            check(false, "activation: parse \(tier.rawValue)"); continue
        }
        let record = LicenseAPI.record(key: "TEST-KEY-0001", activation: a, now: now)
        let status = ProEntitlement.status(licenseActive: LicensePolicy.isActive(record, now: now), plan: record.tier)
        check(record.tier == tier && record.instanceID == a.instanceID && record.email == a.email, "activation: record for \(tier.rawValue)")
        check(status.tier == tier && PlanChrome.showsIsland(status.tier), "activation: \(tier.rawValue) key shows the notch at once")
        check(Activation.justUnlocked(from: PlanTier.none, to: status.tier), "activation: \(tier.rawValue) unlock is confirmed")
    }
    check(!Activation.justUnlocked(from: nil, to: .pro), "activation: launching already paid is not an unlock")
    check(!Activation.justUnlocked(from: .basic, to: .pro), "activation: an upgrade is not an unlock")
    check(!Activation.justUnlocked(from: .pro, to: PlanTier.none), "activation: losing a plan is not an unlock")
    check(ProEntitlement.status(licenseActive: false, plan: .pro).tier == .none, "activation: an inactive record stays locked")
    check(Activation.unlockedTitle(.basic) == "HeyKiki Basic is unlocked", "activation: unlock title")

    // Windows open exactly in the middle of the usable screen.
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let mid = WindowPlacement.centered(size: CGSize(width: 880, height: 652), in: screen)
    check(mid.midX == screen.midX && mid.midY == screen.midY, "window: centred both ways")
    let second = WindowPlacement.centered(size: CGSize(width: 880, height: 652), in: CGRect(x: -1920, y: 0, width: 1920, height: 1055))
    check(second.minX >= -1920 && second.maxX <= 0 && abs(second.midX + 960) <= 1, "window: centred on the screen it is on")
    let small = WindowPlacement.centered(size: CGSize(width: 2000, height: 1200), in: screen)
    check(small == screen, "window: never larger than the screen")

    iconTests()
    layoutScaleTests()
}

/// The windows grow from the size they open at, and no further than stays readable.
private func layoutScaleTests() {
    let base = LayoutScale.base, full = CGSize(width: 1512, height: 949), huge = CGSize(width: 3000, height: 1900)
    check(LayoutScale.settings(base) == 1 && LayoutScale.tour(base) == 1, "layout: nothing grows at the opening size")
    check(LayoutScale.columns(base) == 1 && !LayoutScale.isRoomy(base), "layout: one column at the opening size")
    check(LayoutScale.columns(full) == 2 && LayoutScale.isRoomy(full), "layout: two columns full screen")
    check(abs(LayoutScale.settings(full) - 1.25) < 0.001, "layout: settings full screen (\(LayoutScale.settings(full)))")
    check(abs(LayoutScale.tour(full) - 1.45) < 0.001, "layout: tour full screen (\(LayoutScale.tour(full)))")
    check(LayoutScale.settings(huge) == 1.3 && LayoutScale.tour(huge) == 1.5, "layout: growth is capped")
    check(LayoutScale.tour(CGSize(width: 1600, height: 652)) == 1, "layout: a wide, short window doesn't overflow")
    check(LayoutScale.settings(CGSize(width: 400, height: 300)) == 1, "layout: never shrinks")
}

/// Every icon the app asks for has a drawing that stays inside its grid.
private func iconTests() {
    var symbols = SettingsPage.allCases.map(\.symbol) + PermissionKind.allCases.map(\.symbol)
    symbols += ProFeature.allCases.map(\.symbol) + KikiExamples.groups.map(\.symbol)
    symbols += CommandPanelTab.allCases.map(\.symbol) + CommandTile.allCases.map(\.symbol)
    symbols += ["power", "folder.fill", "lock.fill", "checkmark.seal.fill", "battery.25", "play.fill", "arrow.down.circle.fill"]
    let grid = CGRect(x: 0, y: 0, width: IconArt.grid, height: IconArt.grid).insetBy(dx: -0.05, dy: -0.05)
    for symbol in Set(symbols).sorted() {
        guard let art = IconArt.named(symbol) else { check(false, "icon: \(symbol) is drawn"); continue }
        let box = IconArt.path(art.lines + art.tone + art.solid).boundingBoxOfPath
        check(!box.isNull && box.width > 6 && box.height > 6 && grid.contains(box), "icon: \(symbol) fits the grid (\(box))")
    }
    // The path reader: relative lines, touching numbers and arcs.
    let square = SVGPath.parse("M2 2h10v5H2z").boundingBoxOfPath
    check(square == CGRect(x: 2, y: 2, width: 10, height: 5), "svg: lines")
    check(SVGPath.parse("M0 0l1.5.5").boundingBoxOfPath == CGRect(x: 0, y: 0, width: 1.5, height: 0.5), "svg: touching numbers")
    let circle = SVGPath.parse("M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0").boundingBoxOfPath
    check(abs(circle.minX - 4) < 0.01 && abs(circle.maxX - 20) < 0.01 && abs(circle.minY - 4) < 0.01 && abs(circle.maxY - 20) < 0.01,
          "svg: two half arcs make a circle (\(circle))")
}

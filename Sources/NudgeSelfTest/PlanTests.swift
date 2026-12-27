import Foundation
import NudgeCore

func planTests() {
    check(PlanCatalog.basicMonthly == "pdt_0Ns1MTt5XGrsmK02e81s3", "plan: basic monthly id")
    check(PlanCatalog.proYearly == "pdt_0Nthfy6Cny4S9YY1TIStk", "plan: pro yearly id")
    check(PlanCatalog.resolve(productID: PlanCatalog.proMonthly, metadataPlan: "pro", entitlement: nil) == .pro, "plan: metadata pro")
    check(PlanCatalog.resolve(productID: PlanCatalog.basicMonthly, metadataPlan: "basic", entitlement: nil) == .basic, "plan: metadata basic")
    check(PlanCatalog.resolve(productID: PlanCatalog.basicMonthly, metadataPlan: "basic",
                              entitlement: "HeyKiki Pro License Key") == .pro, "plan: Pro entitlement wins over Basic product")
    check(PlanCatalog.resolve(productID: nil, metadataPlan: nil, entitlement: nil, existing: nil) == .pro, "plan: unknown defaults to Pro")
    let old = LicenseRecord(key: "k", instanceID: "i", activatedAt: Date(), lastValidAt: Date())
    check(old.tier == .pro, "plan: missing plan field stays Pro")
    check(LicenseRecord(key: "k", instanceID: "i", activatedAt: Date(), lastValidAt: Date(), plan: "basic").tier == .basic, "plan: stored basic")
    check(PlanGate.allows(.commandPanel, tier: .basic) && PlanGate.allows(.typedChat, tier: .basic), "plan: basic has panel and chat")
    check(!PlanGate.allows(.voiceIn, tier: .basic) && PlanGate.allows(.voiceIn, tier: .pro), "plan: voice is Pro")
    check(!PlanGate.allows(.commandPanel, tier: .none), "plan: no plan has no panel")
    check(PlanChrome.showsIsland(.basic) && PlanChrome.showsIsland(.pro) && !PlanChrome.showsIsland(.none),
          "chrome: island needs a plan")
    check(!PlanChrome.showsVoiceAsk(.basic) && !PlanChrome.showsVoiceAsk(.none) && PlanChrome.showsVoiceAsk(.pro),
          "chrome: voice Ask Kiki is Pro")
    check(!IslandDismiss.hoverLeaveCollapses(expanded: true) && IslandDismiss.hoverLeaveCollapses(expanded: false),
          "dismiss: leaving the cursor open keeps the Island")
    check(!IslandDismiss.islandClickCollapsesExpanded(), "dismiss: a click on the Island stays open")
    check(IslandDismiss.outsideClickCollapses(expanded: true) && !IslandDismiss.outsideClickCollapses(expanded: false),
          "dismiss: a click outside closes the expanded Island")
    check(CommandPanelTab.allCases.map(\.title) == ["Commands", "Music", "Timer", "Saved", "Files", "Ask"], "panel: tabs")
    check(CommandPanelKeys.openMs >= 350 && CommandPanelKeys.openMs <= 450, "panel: open/close is a morph, not a snap")
    check(CommandTile.matching("").count == CommandTile.allCases.count, "panel: all tiles")
    check(ProLock.isLock(ProLock.message("Spoken alerts", basic: true)) && ProLock.isLock(ProLock.message("Spoken alerts", basic: false)), "lock: both wordings are recognised")
    check(!ProLock.isLock("I couldn't open the app."), "lock: an ordinary failure isn't a lock")
    check(ProIntentRouter.route("every weekday at 6pm remind me to stretch")?.lockName == "Making your own rules", "lock: rules are called rules")
    check(CommandTile.allCases.allSatisfy { !$0.hint.isEmpty && $0.hint.count <= 24 }, "panel: every row says what it does, in one line")
    check(CommandPanelKeys.hints(for: .commands).contains("select") && !CommandPanelKeys.hints(for: .music).contains("select"), "panel: key hints match the tab")
    check(CommandTile.matching("search").contains(.searchWeb) && CommandTile.matching("zzz").isEmpty, "panel: tile search")
    check(CommandPanelTab.commands.next(1) == .music && CommandPanelTab.ask.next(1) == .commands, "panel: wrap tabs")
    check(PreferredMusicApp.resolved(preference: .automatic, spotifyPresent: false, musicPresent: true,
                                     spotifyRunning: false, musicRunning: false) == .music, "music: automatic Music")
    check(PreferredMusicApp.resolved(preference: .automatic, spotifyPresent: true, musicPresent: true,
                                     spotifyRunning: false, musicRunning: true) == .music, "music: running wins")
    check(MoveOffer.shouldOffer(bundlePath: "/Volumes/HeyKiki/HeyKiki.app"), "move: DMG")
    check(MoveOffer.shouldOffer(bundlePath: "/Users/me/Downloads/HeyKiki.app"), "move: Downloads")
    check(!MoveOffer.shouldOffer(bundlePath: "/Applications/HeyKiki.app"), "move: already in Applications")
    check(KikiVoices.option(id: nil).id == "kiki" && KikiVoices.all.count == 3, "voices: default Kiki")
    check(OnboardingStep.allCases.count == 5 && OnboardingStep.setup.usesPermissions, "tour: five steps")
}

func themeAppearanceTests() {
    check(ThemeAppearance(stored: "light").colorSchemeName == "light", "theme: light scheme")
    check(ThemeAppearance(stored: "dark").colorSchemeName == "dark", "theme: dark scheme")
    check(ThemeAppearance(stored: "glass").colorSchemeName == "dark", "theme: glass is dark")
    check(ThemeAppearance(stored: "system").colorSchemeName == nil && ThemeAppearance(stored: "system").followsSystem, "theme: system follows macOS")
    check(ThemeAppearance(stored: "glass").isGlass && ThemeAppearance(stored: "light").notchStaysBlack, "theme: notch stays black")
    check(ThemeAppearance(stored: nil).rawValue == "dark", "theme: missing defaults to dark")
    check(ThemeAppearance(stored: "light").nsAppearanceName(increaseContrast: false) == "NSAppearanceNameAqua", "theme: light appearance")
    check(ThemeAppearance(stored: "dark").nsAppearanceName(increaseContrast: false) == "NSAppearanceNameDarkAqua", "theme: dark appearance")
    check(ThemeAppearance(stored: "system").nsAppearanceName(increaseContrast: false) == nil, "theme: system appearance is nil")
}

import Foundation
import NudgeCore

// Settings pages, factory defaults, Reset to defaults, About text, the welcome tour and Kiki's notch hello.

func settingsTests() {
    settingsPageTests()
    settingsDefaultsTests()
    settingsResetTests()
    settingsVersionTests()
    settingsCopyTests()
    supportLinkTests()
    onboardingStepTests()
    notchIntroTests()
    placementRangeTests()
    appEditMenuTests()
}

private func appEditMenuTests() {
    let paste = AppEditMenu.item(titled: "Paste")
    check(paste?.selector == "paste:" && paste?.keyEquivalent == "v" && paste?.isSeparator == false,
          "edit menu: Paste is ⌘V")
    let selectAll = AppEditMenu.item(titled: "Select All")
    check(selectAll?.selector == "selectAll:" && selectAll?.keyEquivalent == "a",
          "edit menu: Select All is ⌘A")
    check(AppEditMenu.items.filter { !$0.isSeparator }.map(\.title) == ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All"],
          "edit menu: Undo, Redo, Cut, Copy, Paste, Select All")
}

private func settingsPageTests() {
    // Every page is in the sidebar exactly once, and the old URL names still resolve.
    check(Set(SettingsPage.ordered).count == SettingsPage.allCases.count && SettingsPage.ordered.count == SettingsPage.allCases.count,
          "settings: every page in the sidebar once")
    for old in ["general", "permissions", "activities", "media", "assistant", "pro", "rules", "askKiki"] {
        check(SettingsPage(rawValue: old) != nil && SettingsPage.resolve(old)?.rawValue == old, "settings: old tab name \(old) still opens")
    }
    check(SettingsPage.resolve("voice") == .assistant && SettingsPage.resolve("Music") == .media, "settings: aliases voice / music")
    check(SettingsPage.resolve("hands-free") == .handsFree && SettingsPage.resolve("HandsFree") == .handsFree, "settings: hands-free alias")
    check(SettingsPage.resolve("logs") == .about && SettingsPage.resolve("reset") == .about && SettingsPage.resolve("look") == .notch,
          "settings: about / notch aliases")
    check(SettingsPage.resolve("") == nil && SettingsPage.resolve("bogus") == nil, "settings: unknown names don't resolve")
    // The brief's tabs, and nothing removed.
    let titles = Set(SettingsPage.allCases.map(\.title))
    for t in ["General", "Notch", "Kiki voice", "Hands-free", "Activities", "Music", "Permissions", "Pro", "Rules", "Ask Kiki", "About"] {
        check(titles.contains(t), "settings: has the \(t) page")
    }
    check(SettingsPage.ordered.first == .general && SettingsPage.ordered.last == .about, "settings: General first, About last")
    // Groups are contiguous in the sidebar.
    let groups = SettingsPage.ordered.map(\.group.rawValue)
    check(groups == groups.sorted(), "settings: groups stay together")
    // Keyboard: next/previous wrap, ⌘1…⌘9.
    check(SettingsPage.general.step(1) == SettingsPage.ordered[1] && SettingsPage.general.step(-1) == .about, "settings: step wraps")
    check(SettingsPage.about.step(1) == .general && SettingsPage.general.step(SettingsPage.ordered.count) == .general, "settings: step full circle")
    check(SettingsPage.forShortcut(1) == .general && SettingsPage.forShortcut(0) == nil && SettingsPage.forShortcut(10) == nil,
          "settings: number shortcuts")
    for p in SettingsPage.allCases {
        check(!p.symbol.isEmpty && !p.subtitle.isEmpty && p.subtitle.hasSuffix("."), "settings: \(p) has a symbol and a sentence")
    }
}

private func settingsDefaultsTests() {
    let d = SettingsDefaults.values
    check(d[SettingsKeys.handsFree] == .bool(false), "defaults: hands-free is off")
    check(d[SettingsKeys.showKikiInClosedNotch] == .bool(true), "defaults: Kiki shows in the closed notch")
    check(d[SettingsKeys.aiVoiceShortcut] == .bool(true), "defaults: ⌃Space shortcut on")
    check(d[SettingsKeys.aiRemoteEnabled] == .bool(false) && d[SettingsKeys.aiProvider] == .string(ProviderKind.appleOnDevice.rawValue),
          "defaults: on-device model, remote off")
    check(d[SettingsKeys.volumeHUD] == .bool(false), "defaults: volume HUD off")
    check(d[SettingsKeys.theme] == .string("dark") && d[SettingsKeys.style] == .string("automatic"), "defaults: dark theme, automatic style")
    check(NotchStyleSetting.resolved("side") == "automatic" && NotchStyleSetting.resolved(nil) == "automatic"
          && NotchStyleSetting.resolved("dock") == "dock" && !NotchStyleSetting.allowed.contains("side"),
          "style: left/right side pill is not a choice")
    check(d[SettingsKeys.showInDock] == .bool(true) && d[SettingsKeys.appleMusic] == .bool(true), "defaults: Dock on, Apple Music on")
    check(d[SettingsKeys.calendarLead]?.int.map(CalendarLogic.leadChoices.contains) == true, "defaults: calendar lead is a valid choice")
    check(d[SettingsKeys.autoAllowCopy] == .bool(false) && d[SettingsKeys.autoAllowReplace] == .bool(false)
          && d[SettingsKeys.autoAllowShortcut] == .bool(false) && d[SettingsKeys.autoAllowAppControl] == .bool(false),
          "defaults: nothing is always-allowed")
    // Data keys are not settings, so they have no factory value.
    check(d[SettingsKeys.onboardingVersion] == nil && d[SettingsKeys.developerMode] == nil && d[SettingsKeys.aiLastProject] == nil,
          "defaults: tour progress, developer mode and last folder are not settings")
    // Registration round-trips into UserDefaults with the right types.
    let suite = "lol.heykiki.selftest.settings.\(UUID().uuidString)"
    if let ud = UserDefaults(suiteName: suite) {
        ud.register(defaults: SettingsDefaults.registration)
        check(ud.bool(forKey: SettingsKeys.expandOnHover) && !ud.bool(forKey: SettingsKeys.handsFree), "defaults: registered bools")
        check(abs(ud.double(forKey: SettingsKeys.hoverDelay) - 0.32) < 0.0001 && ud.integer(forKey: SettingsKeys.customTimerMinutes) == 15,
              "defaults: registered numbers")
        check(ud.string(forKey: SettingsKeys.ollamaModel) == "llama3.2", "defaults: registered strings")
        UserDefaults().removePersistentDomain(forName: suite)
    }
    check(SettingValue.bool(true).bool == true && SettingValue.int(3).int == 3 && SettingValue.double(1).double == 1
          && SettingValue.string("a").string == "a" && SettingValue.bool(true).int == nil, "defaults: value accessors")
}

private func settingsResetTests() {
    let keys = SettingsReset.defaultKeysToReset
    check(Set(keys) == Set(SettingsDefaults.values.keys), "reset: clears every setting that has a factory value")
    check(keys == keys.sorted(), "reset: stable order")
    for kept in [SettingsKeys.onboardingVersion, SettingsKeys.developerMode, SettingsKeys.aiLastProject] {
        check(!SettingsReset.keysToReset(registered: SettingsDefaults.values.keys.map { $0 } + [kept]).contains(kept), "reset: keeps \(kept)")
    }
    for data in ["LicenseKey", "license.json", "ProLicence", "RulesStore", "memory.json", "OpenAIAPIKey", "AuthToken"] {
        check(SettingsReset.isProtected(data) && !SettingsReset.keysToReset(registered: [data]).contains(data), "reset: never touches \(data)")
    }
    check(SettingsReset.keysToReset(registered: ["Theme", "Theme"]) == ["Theme"], "reset: duplicates collapse")

    // End to end on a scratch defaults suite: changed settings return to factory values, data stays.
    let folder = testFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    guard let ud = UserDefaults(suiteName: folder.appendingPathComponent("settings").path) else { return }
    ud.register(defaults: SettingsDefaults.registration)
    ud.set(true, forKey: SettingsKeys.handsFree)
    ud.set("light", forKey: SettingsKeys.theme)
    ud.set(false, forKey: SettingsKeys.showKikiInClosedNotch)
    ud.set(1, forKey: SettingsKeys.onboardingVersion)
    ud.set(true, forKey: SettingsKeys.developerMode)
    ud.set("/Users/x/project", forKey: SettingsKeys.aiLastProject)
    for k in SettingsReset.defaultKeysToReset { ud.removeObject(forKey: k) }
    check(!ud.bool(forKey: SettingsKeys.handsFree) && ud.string(forKey: SettingsKeys.theme) == "dark"
          && ud.bool(forKey: SettingsKeys.showKikiInClosedNotch), "reset: settings back to factory values")
    check(ud.integer(forKey: SettingsKeys.onboardingVersion) == 1 && ud.bool(forKey: SettingsKeys.developerMode)
          && ud.string(forKey: SettingsKeys.aiLastProject) == "/Users/x/project", "reset: tour progress, developer mode, folder kept")
}

private func settingsVersionTests() {
    check(AppVersionText.display(short: "0.1.0", build: "1") == "Version 0.1.0 (1)", "version: short and build")
    check(AppVersionText.display(short: "1.2", build: "1.2") == "Version 1.2", "version: same build not repeated")
    check(AppVersionText.display(short: "1.2", build: nil) == "Version 1.2" && AppVersionText.display(short: nil, build: "7") == "Build 7",
          "version: one part missing")
    check(AppVersionText.display(short: nil, build: nil) == "Development build" && AppVersionText.display(short: " ", build: "") == "Development build",
          "version: none")
    check(AppVersionText.short("0.1.0") == "v0.1.0" && AppVersionText.short(nil) == "dev", "version: sidebar form")
}

private func supportLinkTests() {
    check(SupportLinks.xHandle == "Misbahtwts" && !SupportLinks.xHandle.hasPrefix("@"), "support: handle has no @")
    check(SupportLinks.xDM != nil && SupportLinks.contactURL() == SupportLinks.xDM, "support: filled id opens the DM")
    check(SupportLinks.contactURL()?.absoluteString == "https://x.com/messages/compose?recipient_id=1740615395642421248",
          "support: compose link")
    let placeholder = URL(string: "https://x.com/messages/compose?recipient_id=REPLACE_WITH_MY_X_NUMERIC_ID")
    check(SupportLinks.contactURL(handle: "Misbahtwts", directMessage: placeholder)?.absoluteString == "https://x.com/Misbahtwts",
          "support: placeholder id opens the profile")
    check(SupportLinks.contactURL(handle: "@Misbahtwts", directMessage: nil)?.absoluteString == "https://x.com/Misbahtwts",
          "support: missing DM opens the profile")
    check(SupportLinks.contactURL(handle: "REPLACE_WITH_MY_X_HANDLE", directMessage: nil) == nil, "support: placeholder handle opens nothing")
    check(SupportLinks.contactURL(handle: "", directMessage: nil) == nil, "support: empty handle opens nothing")
    check(SupportLinks.contactURL(handle: "bad handle", directMessage: nil) == nil, "support: unsafe handle opens nothing")
    let foreign = URL(string: "https://evil.example/messages/compose?recipient_id=1740615395642421248")
    check(SupportLinks.contactURL(handle: "Misbahtwts", directMessage: foreign)?.absoluteString == "https://x.com/Misbahtwts",
          "support: another host opens the profile")

    let text = SupportLinks.diagnostic(version: "Version 0.1.0 (1)", macOS: "Version 15.1 (Build 24B83)", model: "Mac14,6",
                                       handsFree: true)
    check(text == "HeyKiki Version 0.1.0 (1)\nmacOS Version 15.1 (Build 24B83)\nModel Mac14,6\nHands-free: on",
          "support: diagnostic lines")
    let flags = SupportLinks.diagnostic(version: "Version 1 (2)", macOS: "Version 14.0", model: "MacBookPro18,3",
                                        handsFree: false)
    check(flags.contains("Hands-free: off"), "support: hands-free flag")
    let hostile = SupportLinks.diagnostic(
        version: "Version 1.0 (1) /Users/ada/license.json transcript",
        macOS: "ada@example.com clipboard sk-live-secret",
        model: "Mac14,6 calendar ~/Desktop/notes.txt",
        handsFree: false)
    for banned in ["/Users/", "@", "sk-", "sk-live", "transcript", "clipboard", "license", "licence", ".json", "calendar", "~/"] {
        check(!text.localizedCaseInsensitiveContains(banned) && !flags.localizedCaseInsensitiveContains(banned)
              && !hostile.localizedCaseInsensitiveContains(banned), "support: diagnostic has no \(banned)")
    }
    check(hostile.contains("Model Mac14,6") && hostile.contains("Hands-free: off"),
          "support: model and flags stay after cleaning")
    check(!UICopy.containsEmoji(text) && !UICopy.containsEmoji(SupportLinks.copiedNotice), "support: no emoji in the diagnostic or notice")
    check(SupportLinks.copiedNotice == "Details copied, paste them in the DM", "support: paste notice")
}

private func settingsCopyTests() {
    check(UICopy.containsEmoji("Careful \u{26A0}\u{FE0F}") && UICopy.containsEmoji("Done \u{2705}") && UICopy.containsEmoji("hi \u{1F44B}")
          && UICopy.containsEmoji("\u{2728}"), "copy: emojis are caught")
    check(!UICopy.containsEmoji("Hold \u{2303}Space \u{00B7} Esc \u{2192} close \u{203A} Settings \u{201C}Hey Kiki\u{201D} \u{2014} \u{2318}1 \u{2325}"),
          "copy: keyboard symbols and punctuation are fine")
    check(!UICopy.containsEmoji("Allowed \u{2713}"), "copy: a plain check mark is fine")
    var strings: [String] = []
    for p in SettingsPage.allCases { strings += [p.title, p.subtitle] }
    for k in PermissionKind.allCases { strings += [k.title, k.reason, k.withoutIt, k.usedBy] }
    for s in OnboardingStep.allCases { strings += [s.label, s.primaryTitle, s.progressText] }
    strings += NotchIntroScript.defaultLines
    check(!strings.contains(where: UICopy.containsEmoji), "copy: no emojis in Settings, permission or tour text")
    for k in PermissionKind.allCases {
        check(k.withoutIt.hasPrefix("Without it") && !k.usedBy.isEmpty, "copy: \(k) says what happens without it")
    }
}

private func onboardingStepTests() {
    let steps = OnboardingStep.allCases
    check(steps.first == .meet && steps.last == .plan, "tour: meet first, plan last")
    check(steps.firstIndex(of: .voice)! < steps.firstIndex(of: .setup)! && steps.firstIndex(of: .setup)! < steps.firstIndex(of: .plan)!,
          "tour: voice, then setup, then plan")
    check(OnboardingStep.setup.isSkippable && OnboardingStep.voice.isSkippable && !OnboardingStep.meet.isSkippable, "tour: setup and voice can be skipped")
    check(!OnboardingStep.meet.showsBack && OnboardingStep.plan.showsBack && OnboardingStep.ask.showsBack, "tour: back button")
    check(OnboardingStep.meet.moved(-1) == nil && OnboardingStep.plan.moved(1) == nil && OnboardingStep.meet.moved(1) == .ask,
          "tour: moving stays in range")
    check(OnboardingStep.meet.primaryTitle == "Continue" && OnboardingStep.plan.primaryTitle == "Continue"
          && OnboardingStep.setup.skipTitle == "Skip for now", "tour: button titles")
    check(OnboardingStep.setup.progressText == "4 of 5 \u{00B7} Set up", "tour: progress text")
    check(OnboardingPlan.version == 2, "tour: revision 2 so existing users see the new tour once")
}

private func notchIntroTests() {
    let s = NotchIntroScript()
    check(s.phase(at: 0) == .opening && s.phase(at: s.talkStart + 0.01) == .talking && s.phase(at: s.holdStart + 0.01) == .holding
          && s.phase(at: s.closeStart + 0.01) == .closing && s.phase(at: s.totalDuration) == .finished, "intro: phases in order")
    check(s.totalDuration > 3 && s.totalDuration < 7, "intro: a few seconds, not a wait")
    check(s.openness(at: 0) == 0 && s.openness(at: s.talkStart) == 1 && s.openness(at: s.closeStart) == 1 && s.openness(at: s.totalDuration) == 0,
          "intro: opens then closes back into the notch")
    var monotonic = true, prev = -1.0
    for i in 0...60 { let o = s.openness(at: s.talkStart * Double(i) / 60); if o < prev { monotonic = false }; prev = o }
    check(monotonic, "intro: opening never jumps back")
    check(stride(from: 0.0, through: s.totalDuration + 1, by: 0.05).allSatisfy { (0...1).contains(s.openness(at: $0)) }, "intro: openness in 0…1")
    check(s.visibleLines(at: 0) == ["", ""], "intro: nothing typed before it opens")
    let mid = s.visibleLines(at: s.talkStart + 0.2)
    check(!mid[0].isEmpty && mid[0].count < s.lines[0].count && mid[1].isEmpty, "intro: first line types out first")
    let firstDone = s.talkStart + Double(s.lines[0].count) / s.charactersPerSecond
    check(s.visibleLines(at: firstDone + s.linePause / 2) == [s.lines[0], ""], "intro: short pause between lines")
    check(s.visibleLines(at: s.holdStart) == s.lines && s.visibleLines(at: s.holdStart - 0.01)[1].count < s.lines[1].count + 1,
          "intro: whole text by the hold")
    var growing = true, last = 0
    for i in 0...80 {
        let n = s.visibleLines(at: s.talkStart + s.talkDuration * Double(i) / 80).reduce(0) { $0 + $1.count }
        if n < last { growing = false }; last = n
    }
    check(growing, "intro: typed text only grows")
    // Reduce Motion: no typing, no grow, quick fades, longer to read.
    let r = NotchIntroScript(reduceMotion: true)
    check(r.talkDuration == 0 && r.openDuration <= 0.25 && r.closeDuration <= 0.25 && r.holdDuration > s.holdDuration, "intro: Reduce Motion timing")
    check(r.visibleLines(at: r.talkStart) == r.lines && r.visibleLines(at: 0) == ["", ""], "intro: Reduce Motion shows the text whole")
    check(r.totalDuration < s.totalDuration + 1, "intro: Reduce Motion isn't slower overall")
    let one = NotchIntroScript(lines: ["Hello"], reduceMotion: false)
    check(one.talkDuration == 5 / one.charactersPerSecond && one.visibleLines(at: one.holdStart) == ["Hello"], "intro: single line")
}

private func placementRangeTests() {
    // 14" (1512), 13" (1470), 16" (1728), external 2560 and a small 1280.
    for w in [1280.0, 1470, 1512, 1728, 2560] {
        let l = PlacementRange.horizontalLimit(screenWidth: w)
        let half = w / 2
        // A 200 pt closed pill at the far right: its outer edge reaches at least 80% of the way from centre to the edge.
        check((l + 100) / half >= 0.8, "placement: pill reaches 80% of the way to the edge at \(Int(w))")
        // The narrowest expanded card still fits inside the screen with the margin.
        check(half + l + PlacementRange.minCardWidth / 2 <= w - PlacementRange.edgeMargin + 0.5, "placement: card stays on screen at \(Int(w))")
        check(PlacementRange.clampOffset(9999, screenWidth: w) == l && PlacementRange.clampOffset(-9999, screenWidth: w) == -l,
              "placement: clamp to the screen at \(Int(w))")
        // Expanded width near the edge never pushes the card past the margin.
        let b = PlacementRange.expandedWidthBound(islandCenterX: half + l, screenMinX: 0, screenMaxX: w)
        check(half + l + b / 2 <= w - PlacementRange.edgeMargin + 0.5 && b >= PlacementRange.minCardWidth, "placement: card bound at the edge \(Int(w))")
    }
    check(PlacementRange.horizontalLimit(screenWidth: 1512) == 564 && PlacementRange.horizontalLimit(screenWidth: 1512) > 400,
          "placement: wider than the old ±400 on a 14-inch screen")
    check(PlacementRange.horizontalLimit(screenWidth: 0) == 0 && PlacementRange.horizontalLimit(screenWidth: .nan) == 0
          && PlacementRange.horizontalLimit(screenWidth: 300) == 0, "placement: tiny or broken screens")
    check(PlacementRange.clampOffset(250, screenWidth: 1512) == 250 && PlacementRange.clampOffset(-400, screenWidth: 1512) == -400,
          "placement: old saved values keep working")
    check(PlacementRange.clampOffset(.infinity, screenWidth: 1512) == 0, "placement: bad saved value -> centre")
    check(PlacementRange.snapped(15, limit: 564) == 0 && PlacementRange.snapped(-20, limit: 564) == 0 && PlacementRange.snapped(40, limit: 564) == 40,
          "placement: snaps to centre near 0")
    check(PlacementRange.snapped(123.6, limit: 564) == 124 && PlacementRange.snapped(900, limit: 564) == 564, "placement: whole points, clamped")
    check(PlacementRange.expandedWidthBound(islandCenterX: 756, screenMinX: 0, screenMaxX: 1512) == 1488, "placement: centred card is not narrowed")
    check(PlacementRange.offsetLabel(0) == "Centred" && PlacementRange.offsetLabel(120) == "120 pt right" && PlacementRange.offsetLabel(-80.4) == "80 pt left",
          "placement: value labels")
    check(PlacementRange.gapLabel(6) == "6 pt", "placement: gap label")
    check(Set(PlacementRange.resetKeys) == [SettingsKeys.floatingGap, SettingsKeys.horizontalOffset, SettingsKeys.edgeGap, SettingsKeys.sideVerticalOffset]
          && !PlacementRange.resetKeys.contains(SettingsKeys.style) && !PlacementRange.resetKeys.contains(SettingsKeys.display),
          "placement: reset leaves Style and Display alone")
    check(NotchStyleSetting.resolved("left") == "automatic" && NotchStyleSetting.resolved("right") == "automatic",
          "style: leftover side-edge values are not styles")
    check(PlacementRange.resetKeys.allSatisfy { SettingsDefaults.values[$0] != nil } && SettingsDefaults.values[SettingsKeys.horizontalOffset] == .double(0),
          "placement: reset keys have defaults, offset default is centred")
    check(PlacementRange.gapRange.contains(SettingsDefaults.values[SettingsKeys.floatingGap]?.double ?? -1), "placement: default gap in range")
}

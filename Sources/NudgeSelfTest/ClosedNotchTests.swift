import Foundation
import CoreGraphics
import NudgeCore

// The closed notch: which signal wins, and how big the Island is.

func closedNotchTests() {
    closedPriorityTests()
    closedVoiceTests()
    closedMeetingTests()
    closedGeometryTests()
}

private func closedPriorityTests() {
    let now = Date()
    let running = FocusTimerState.start(.focus, duration: 24 * 60 + 12, now: now)
    let paused = running.paused(at: now)
    let soon = now.addingTimeInterval(8 * 60)

    // Every combination of the seven things that can be going on: the first one in priority order wins.
    var wrong: [Int] = []
    var cases = 0
    for mask in 0..<128 {
        for pausedInstead in [false, true] {
            let has = (0..<7).map { mask & (1 << $0) != 0 }
            if pausedInstead && (has[2] || !has[6]) { continue }          // a timer is either running or paused
            if !pausedInstead && has[6] { continue }
            cases += 1
            var i = ClosedNotchInputs()
            if has[0] { i.claudeWaiting = 2 }
            if has[1] { i.kiki = .listening }
            if has[2] { i.timer = running }
            if has[3] { i.meetingStart = soon }
            if has[4] { i.music = .spotify }
            if has[5] { i.lowBattery = 12 }
            if has[6] { i.timer = paused }
            let order: [(Bool, ClosedSignal)] = [(has[0], .permission(count: 2)), (has[1], .kiki(.listening)), (has[2], .timer(running)),
                                                 (has[3], .meeting(minutes: 8)), (has[4], .music(.spotify)), (has[5], .lowBattery(percent: 12)),
                                                 (has[6], .pausedTimer(paused))]
            let expected = order.first { $0.0 }?.1 ?? .ready
            if ClosedNotch.signal(i, now: now) != expected { wrong.append(mask) }
        }
    }
    check(cases == 96 && wrong.isEmpty, "closed notch: priority holds for all \(cases) combinations (wrong: \(wrong.prefix(5)))")
    check(ClosedNotch.signal(ClosedNotchInputs(), now: now) == .ready, "closed notch: nothing going on shows the ready dot")
    for mood in [KikiMood.idle, .listening, .thinking, .speaking] {
        check(ClosedNotch.signal(ClosedNotchInputs(kiki: mood, timer: running, music: .spotify), now: now) == .kiki(mood), "closed notch: Kiki \(mood) beats timer and music")
    }
    check(ClosedNotch.signal(ClosedNotchInputs(music: .spotify, lowBattery: 21), now: now) == .music(.spotify), "closed notch: music over battery")
    check(ClosedNotch.signal(ClosedNotchInputs(lowBattery: 21), now: now) == .ready, "closed notch: 21% is not low")
    check(ClosedNotch.signal(ClosedNotchInputs(lowBattery: 20), now: now) == .lowBattery(percent: 20), "closed notch: 20% is low")
    check(ClosedNotch.signal(ClosedNotchInputs(meetingStart: now.addingTimeInterval(20 * 60), music: .spotifyWeb), now: now) == .music(.spotifyWeb),
          "closed notch: a meeting 20 minutes away doesn't show yet")
}

/// Hands-free and Kiki's voice in the closed notch (contract 5.1): permission > active voice (listening / thinking /
/// speaking / error) > running timer > meeting > music > low battery > paused timer > armed > ready dot.
private func closedVoiceTests() {
    let now = Date()
    let running = FocusTimerState.start(.focus, duration: 20 * 60, now: now)
    let paused = running.paused(at: now)
    let soon = now.addingTimeInterval(5 * 60)

    // Armed against every combination of the other signals: it only shows when nothing else does.
    var wrong: [Int] = []
    for mask in 0..<64 {
        let has = (0..<6).map { mask & (1 << $0) != 0 }
        if has[1] && has[5] { continue }   // one timer: running or paused
        var i = ClosedNotchInputs(voice: .wakeWordArmed)
        if has[0] { i.claudeWaiting = 1 }
        if has[1] { i.timer = running }
        if has[2] { i.meetingStart = soon }
        if has[3] { i.music = .spotify }
        if has[4] { i.lowBattery = 10 }
        if has[5] { i.timer = paused }
        let order: [(Bool, ClosedSignal)] = [(has[0], .permission(count: 1)), (has[1], .timer(running)), (has[2], .meeting(minutes: 5)),
                                             (has[3], .music(.spotify)), (has[4], .lowBattery(percent: 10)), (has[5], .pausedTimer(paused))]
        let expected = order.first { $0.0 }?.1 ?? .armed
        if ClosedNotch.signal(i, now: now) != expected { wrong.append(mask) }
    }
    check(wrong.isEmpty, "closed voice: armed sits below everything but the ready dot (wrong masks: \(wrong.prefix(5)))")
    check(ClosedNotch.signal(ClosedNotchInputs(voice: .wakeWordArmed), now: now) == .armed, "closed voice: armed replaces the ready dot")
    check(ClosedNotch.signal(ClosedNotchInputs(voice: .idle), now: now) == .ready, "closed voice: hands-free off keeps the ready dot")

    // Active voice beats timer, meeting, music and battery; permission still beats it.
    for (v, signal) in [(VoiceState.listening, ClosedSignal.kiki(.listening)), (.thinking, .kiki(.thinking)), (.speaking, .kiki(.speaking)), (.error, .voiceError)] {
        let busy = ClosedNotchInputs(timer: running, meetingStart: soon, music: .spotify, lowBattery: 5, voice: v)
        check(ClosedNotch.signal(busy, now: now) == signal, "closed voice: \(v.rawValue) beats timer, meeting, music and battery")
        var asked = busy; asked.claudeWaiting = 2
        check(ClosedNotch.signal(asked, now: now) == .permission(count: 2), "closed voice: a Claude Code question beats \(v.rawValue)")
    }
    // A session already on screen wins over the coordinator's view (it's the same event, seen first).
    check(ClosedNotch.signal(ClosedNotchInputs(kiki: .thinking, voice: .listening), now: now) == .kiki(.thinking), "closed voice: the session's own mood wins")
    check(ClosedNotch.signal(ClosedNotchInputs(kiki: .idle, voice: .error), now: now) == .kiki(.idle), "closed voice: a finished session shows its own badge")
    // Unchanged without voice: the old inputs give the old answers.
    check(ClosedNotchInputs().voice == .idle, "closed voice: voice defaults to idle (existing callers unchanged)")
}

private func closedMeetingTests() {
    let now = Date()
    func minutes(_ s: TimeInterval) -> Int? { ClosedNotch.meetingMinutes(start: now.addingTimeInterval(s), now: now) }
    check(minutes(15 * 60) == 15 && minutes(15 * 60 + 1) == nil, "closed notch: window is 15 minutes")
    check(minutes(8 * 60) == 8 && minutes(7 * 60 + 1) == 8 && minutes(7 * 60) == 7, "closed notch: minutes round up")
    check(minutes(1) == 1 && minutes(0) == nil && minutes(-60) == nil, "closed notch: gone once it starts")
    func next(_ s: TimeInterval) -> TimeInterval? { ClosedNotch.nextMeetingChange(start: now.addingTimeInterval(s), now: now).map { $0.timeIntervalSince(now) } }
    check(abs((next(3600) ?? 0) - 2700) < 0.01, "closed notch: wakes when the window opens")
    check(abs((next(8 * 60) ?? 0) - 60) < 0.01, "closed notch: wakes at the next minute")
    check(abs((next(7 * 60 + 30) ?? 0) - 30) < 0.01, "closed notch: part minute")
    check(abs((next(40) ?? 0) - 40) < 0.01 && next(-1) == nil, "closed notch: wakes at the start, then stops")
}

private func closedGeometryTests() {
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
    let none = NotchInfo(hasNotch: false, width: 0, height: 24)
    for info in [notch, none] {
        for style in IslandStyle.allCases where !style.isSide {   // the side pill has its own checks below
            func size(_ p: IslandPresentation, _ c: IslandContentKind) -> CGSize {   // as shown with Kiki on
                IslandGeometry.layout(presentation: p, content: c, notch: info, style: style, floatingTopOffset: 30, compactWing: IslandGeometry.liveWing).size
            }
            func today(_ p: IslandPresentation, _ c: IslandContentKind) -> CGSize {
                IslandGeometry.layout(presentation: p, content: c, notch: info, style: style, floatingTopOffset: 30).size
            }
            let name = "\(style) notch=\(info.hasNotch)"
            let onKind = ClosedNotch.idleContent(showKiki: true, presentation: .compact)
            let offKind = ClosedNotch.idleContent(showKiki: false, presentation: .compact)
            check(size(.compact, onKind) == size(.compact, .media) && size(.compact, onKind) == size(.compact, .timer), "closed notch: idle is as big as a live activity (\(name))")
            check(offKind == .idle && today(.compact, offKind) == today(.compact, .idle) && today(.compact, .idle) != size(.compact, onKind), "closed notch: off keeps today's idle (\(name))")
            check(size(.compact, onKind).width < today(.compact, .media).width && size(.compact, onKind).height == today(.compact, .media).height, "closed notch: a little narrower, same height (\(name))")
            check(size(.expanded, .media) == today(.expanded, .media) && size(.compact, .notice) == today(.compact, .notice) && size(.compact, .mediaBump) == today(.compact, .mediaBump), "closed notch: expanded, notices and the track banner keep their size (\(name))")
            let hovered = ClosedNotch.idleContent(showKiki: true, presentation: .hovered)
            check(size(.hovered, hovered).width >= size(.compact, onKind).width && size(.hovered, hovered).height >= size(.compact, onKind).height,
                  "closed notch: hovering never shrinks it (\(name))")
            check(ClosedNotch.idleContent(showKiki: true, presentation: .expanded) == .idle, "closed notch: expanded idle is unchanged (\(name))")
            check(size(.expanded, .idleLive) == size(.expanded, .idle), "closed notch: expanded size is unchanged (\(name))")
            check(size(.hovered, hovered).width <= IslandGeometry.windowSize(for: style).width, "closed notch: fits the panel (\(name))")
        }
    }
    let live = IslandGeometry.layout(presentation: .compact, content: .idleLive, notch: notch, style: .attached, floatingTopOffset: 0, compactWing: IslandGeometry.liveWing)
    check(live.bodyWidth == notch.width + 2 * IslandGeometry.liveWing && live.size.height == notch.height && live.wingWidth == IslandGeometry.liveWing, "closed notch: notch plus two wings, notch height")
    check(IslandGeometry.layout(presentation: .compact, content: .media, notch: notch, style: .attached, floatingTopOffset: 0).bodyWidth == notch.width + 2 * IslandGeometry.wing,
          "closed notch: with Kiki off, music keeps its width")
    let off = IslandGeometry.layout(presentation: .compact, content: .idle, notch: notch, style: .attached, floatingTopOffset: 0)
    check(off.bodyWidth == notch.width, "closed notch: off is the hardware width")
    for c in [IslandContentKind.idleLive, .media, .timer, .assistant, .aiSession] {
        check(ClosedNotch.usesLiveView(showKiki: true, presentation: .compact, content: c) && ClosedNotch.usesLiveView(showKiki: true, presentation: .hovered, content: c),
              "closed notch: \(c) uses the ghost layout")
        check(!ClosedNotch.usesLiveView(showKiki: false, presentation: .compact, content: c) && !ClosedNotch.usesLiveView(showKiki: true, presentation: .expanded, content: c),
              "closed notch: \(c) unchanged when off or expanded")
    }
    check(!ClosedNotch.usesLiveView(showKiki: true, presentation: .compact, content: .notice) && !ClosedNotch.usesLiveView(showKiki: true, presentation: .compact, content: .mediaBump),
          "closed notch: notices and the track banner are unchanged")
}

// MARK: - Above-Dock and side placements

func placementTests() {
    let notch = NotchInfo(hasNotch: true, width: 185, height: 32)
    // A 1512 × 982 notch display: menu bar 33 pt on top, a 54 pt Dock (80 pt) at the bottom.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let visible = CGRect(x: 0, y: 80, width: 1512, height: 869)
    let shown = DockInfo(position: .bottom, autoHide: false, tileSize: 54)
    let hidden = DockInfo(position: .bottom, autoHide: true, tileSize: 54)

    // Dock parsing, with the Dock's own defaults for anything missing.
    check(DockInfo.parse(position: nil, autoHide: nil, tileSize: nil) == DockInfo(), "placement: Dock defaults")
    check(DockInfo.parse(position: "left", autoHide: true, tileSize: 80) == DockInfo(position: .left, autoHide: true, tileSize: 80), "placement: Dock parse")
    check(DockInfo.parse(position: "sideways", autoHide: nil, tileSize: 9000).tileSize == 128 && DockInfo.parse(position: "x", autoHide: nil, tileSize: 1).tileSize == 16, "placement: Dock size is clamped")

    // Above the Dock: bottom of the visible area, centred; follows a bigger Dock.
    let d1 = IslandGeometry.dockWindowFrame(screen: screen, visible: visible, dock: shown, horizontalOffset: 0)
    check(d1.minY == 80 && d1.midX == screen.midX && d1.size == IslandGeometry.windowSize, "placement: above the Dock, centred")
    let big = IslandGeometry.dockWindowFrame(screen: screen, visible: CGRect(x: 0, y: 120, width: 1512, height: 829), dock: shown, horizontalOffset: 0)
    check(big.minY == 120, "placement: follows a bigger Dock")
    // Auto-hide: visibleFrame reaches the screen bottom, so room is kept for the Dock sliding in.
    let h1 = IslandGeometry.dockWindowFrame(screen: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 949), dock: hidden, horizontalOffset: 0)
    check(h1.minY == hidden.shownThickness && hidden.shownThickness == 80, "placement: auto-hidden Dock keeps its room")
    check(IslandGeometry.dockWindowFrame(screen: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 949), dock: shown, horizontalOffset: 0).minY == 0, "placement: no Dock, no reserve")
    // A Dock on the side: the bottom stays at the screen bottom, centred in what is left.
    let leftDock = DockInfo(position: .left, autoHide: false, tileSize: 54)
    let d2 = IslandGeometry.dockWindowFrame(screen: screen, visible: CGRect(x: 80, y: 0, width: 1432, height: 949), dock: leftDock, horizontalOffset: 0)
    check(d2.minY == 0 && d2.midX == 80 + 1432 / 2, "placement: Dock on the left")
    check(IslandGeometry.dockWindowFrame(screen: screen, visible: visible, dock: shown, horizontalOffset: 60).midX == screen.midX + 60, "placement: horizontal offset")
    check(IslandGeometry.dockWindowFrame(screen: screen, visible: visible, dock: shown, horizontalOffset: 9999).midX < screen.maxX, "placement: offset never leaves the screen")

    // Side: flush with the edge, centred in the usable height, offset moves it up.
    let sl = IslandGeometry.sideWindowFrame(.sideLeft, screen: screen, visible: visible, dock: shown, verticalOffset: 0)
    let sr = IslandGeometry.sideWindowFrame(.sideRight, screen: screen, visible: visible, dock: shown, verticalOffset: 0)
    check(sl.minX == 0 && sr.maxX == screen.maxX && sl.size == IslandGeometry.sideWindowSize, "placement: side hugs its edge")
    check(abs(sl.midY - visible.midY) <= 1, "placement: side is vertically centred between menu bar and Dock")
    check(IslandGeometry.sideWindowFrame(.sideLeft, screen: screen, visible: visible, dock: shown, verticalOffset: 40).midY > sl.midY, "placement: positive offset moves up")
    let top = IslandGeometry.sideWindowFrame(.sideRight, screen: screen, visible: visible, dock: shown, verticalOffset: 5000)
    check(top.maxY <= visible.maxY && top.minY >= visible.minY, "placement: side stays inside the usable height")
    let low = IslandGeometry.sideWindowFrame(.sideRight, screen: screen, visible: visible, dock: shown, verticalOffset: -5000)
    check(low.minY >= visible.minY, "placement: side stays above the Dock")
    // The Dock on the same edge (shown or auto-hidden) is never covered.
    let dockRight = DockInfo(position: .right, autoHide: false, tileSize: 54)
    check(IslandGeometry.sideWindowFrame(.sideRight, screen: screen, visible: CGRect(x: 0, y: 0, width: 1432, height: 949), dock: dockRight, verticalOffset: 0).maxX == 1432, "placement: side pill sits beside a right Dock")
    let dockRightHidden = DockInfo(position: .right, autoHide: true, tileSize: 54)
    check(IslandGeometry.sideWindowFrame(.sideRight, screen: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 949), dock: dockRightHidden, verticalOffset: 0).maxX == 1512 - 80, "placement: side pill keeps room for a hidden right Dock")
    check(IslandGeometry.sideWindowFrame(.sideLeft, screen: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 949), dock: shown, verticalOffset: 0).minX == 0, "placement: a bottom Dock does not push the left pill")
    // A short screen: the panel never claims more than there is.
    let short = CGRect(x: 0, y: 40, width: 1024, height: 400)
    let sh = IslandGeometry.sideWindowFrame(.sideLeft, screen: CGRect(x: 0, y: 0, width: 1024, height: 480), visible: short, dock: shown, verticalOffset: 100)
    check(abs(sh.midY - short.midY) <= 1, "placement: short screen stays centred")

    // Layouts: the pill's rect is anchored to its edge and never leaves the panel.
    for style in [IslandStyle.dock, .sideLeft, .sideRight] {
        for p in [IslandPresentation.compact, .hovered, .expanded] {
            for c in [IslandContentKind.idle, .idleLive, .media, .mediaBump, .assistant, .aiSession, .aiApproval, .timer, .notice] {
                for gap in [CGFloat(0), 8, 40] {
                    let l = IslandGeometry.layout(presentation: p, content: c, notch: notch, style: style, floatingTopOffset: gap)
                    let r = IslandGeometry.islandRect(l, style: style), ws = IslandGeometry.windowSize(for: style)
                    check(r.minX >= 0 && r.minY >= 0 && r.maxX <= ws.width && r.maxY <= ws.height, "placement: \(style) \(p) \(c) gap \(gap) fits the panel")
                    switch style {
                    case .dock: check(r.maxY == ws.height - gap && abs(r.midX - ws.width / 2) < 0.01, "placement: dock pill sits on the bottom edge")
                    case .sideLeft: check(r.minX == gap && abs(r.midY - ws.height / 2) < 0.01, "placement: left pill sits on the left edge")
                    default: check(r.maxX == ws.width - gap && abs(r.midY - ws.height / 2) < 0.01, "placement: right pill sits on the right edge")
                    }
                }
            }
        }
    }
    // Above the Dock it is today's floating pill.
    for p in [IslandPresentation.compact, .hovered, .expanded] {
        for c in [IslandContentKind.idle, .media, .timer, .notice] {
            check(IslandGeometry.layout(presentation: p, content: c, notch: notch, style: .dock, floatingTopOffset: 8).size
                  == IslandGeometry.layout(presentation: p, content: c, notch: notch, style: .floating, floatingTopOffset: 8).size, "placement: dock pill is the floating pill (\(p) \(c))")
        }
    }
    // Side pill: a slim vertical capsule closed, a card when open; the same in both edges.
    func side(_ p: IslandPresentation, _ c: IslandContentKind, _ s: IslandStyle = .sideLeft, ai: AISizeHint? = nil) -> IslandLayout {
        IslandGeometry.layout(presentation: p, content: c, notch: notch, style: s, floatingTopOffset: 8, ai: ai)
    }
    let closed = side(.compact, .idleLive)
    check(closed.size.height > closed.size.width * 2 && closed.size.width <= 46, "placement: closed side pill is slim and tall")
    check(closed.size == side(.compact, .media).size && closed.size == side(.compact, .timer).size && closed.size == side(.compact, .aiSession).size, "placement: closed side pill keeps one size across activities")
    check(closed.bottomRadius == closed.size.width / 2, "placement: closed side pill is a capsule")
    check(side(.compact, .idle).size.height < closed.size.height, "placement: Kiki off, an idle side pill is smaller")
    check(side(.hovered, .idleLive).size.width > closed.size.width && side(.hovered, .idleLive).size.height > closed.size.height, "placement: hover grows the side pill")
    for c in [IslandContentKind.idle, .media, .timer, .assistant, .aiSession, .aiApproval] {
        let e = side(.expanded, c)
        check(e.size.width >= 200 && e.size.height >= 140 && e.size.height > side(.compact, c).size.height, "placement: expanded side card is a real card (\(c))")
        check(side(.expanded, c, .sideRight).size == e.size, "placement: both edges match (\(c))")
        check(e.bottomRadius <= e.size.width / 2, "placement: radius fits (\(c))")
    }
    check(side(.expanded, .notice).size == side(.compact, .notice).size && side(.expanded, .mediaBump).size == side(.compact, .mediaBump).size, "placement: notices keep their size")
    let tall = AISizeHint(contentHeight: 200, width: 500), small = AISizeHint(contentHeight: 24, width: 400)
    check(side(.expanded, .aiSession, ai: tall).size.height > side(.expanded, .aiSession, ai: small).size.height, "placement: side Kiki card grows with its text")
    check(side(.expanded, .aiApproval, ai: tall).size.height <= IslandGeometry.sideWindowSize.height - 40, "placement: side card is capped")
    // Style helpers
    check(IslandStyle.sideLeft.anchorEdge == .left && IslandStyle.sideRight.anchorEdge == .right && IslandStyle.dock.anchorEdge == .bottom
          && IslandStyle.attached.anchorEdge == .top && IslandStyle.floating.anchorEdge == .top, "placement: animation edges")
    check(IslandStyle.sideLeft.isSide && IslandStyle.sideRight.isSide && !IslandStyle.dock.isSide && !IslandStyle.attached.isFree && IslandStyle.dock.isFree, "placement: style helpers")
    // Existing placements keep their panel.
    check(IslandGeometry.windowSize(for: .attached) == IslandGeometry.windowSize && IslandGeometry.windowSize(for: .floating) == IslandGeometry.windowSize
          && IslandGeometry.windowSize(for: .dock) == IslandGeometry.windowSize, "placement: top and dock panels are unchanged")
}

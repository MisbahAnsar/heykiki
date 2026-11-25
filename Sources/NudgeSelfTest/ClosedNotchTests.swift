import Foundation
import CoreGraphics
import NudgeCore

// The closed notch: which signal wins, and how big the Island is.

func closedNotchTests() {
    closedPriorityTests()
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
        for style in IslandStyle.allCases {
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
            check(size(.hovered, hovered).width <= IslandGeometry.windowSize.width, "closed notch: fits the panel (\(name))")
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

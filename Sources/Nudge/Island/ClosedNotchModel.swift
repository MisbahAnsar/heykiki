import Foundation
import Combine
import NudgeCore

/// What the closed notch needs beyond the current activity: whether Kiki is speaking, a meeting that is about to
/// start, and a low Bluetooth battery. Fed by existing events; the only timer is a single one-shot for the countdown.
@MainActor
final class ClosedNotchModel: ObservableObject {
    @Published private(set) var speaking = false
    /// Start of the next meeting while it is within the closed notch's window.
    @Published private(set) var meetingStart: Date?
    /// Changes once a minute during the countdown so the view redraws.
    @Published private(set) var meetingMinutes: Int?
    /// Lowest level among connected devices that reported a low battery.
    @Published private(set) var lowBattery: Int?
    /// Kiki's voice as the hands-free coordinator sees it (armed, listening, thinking, speaking, error).
    @Published private(set) var voice: VoiceState = .idle
    /// Brief expressive mood after a completed turn (clears automatically).
    @Published private(set) var reaction: KikiReaction?
    /// Kiki's current output loudness, 0…1 (nil before her audio starts). Pulled by the speaking bars only while they
    /// are on screen, so nothing is metered while the notch is hidden, expanded or the screen sleeps.
    var outputLevel: () -> Double? = { nil }

    private var upcoming: Date?
    private var timer: Timer?
    private var reactionTimer: Timer?
    private var batteries: [String: Int] = [:]

    func setSpeaking(_ on: Bool) {
        if speaking != on { speaking = on }
    }

    func setVoice(_ v: VoiceState) {
        if voice != v { voice = v }
    }

    func setReaction(_ r: KikiReaction) {
        reaction = r
        reactionTimer?.invalidate()
        let t = Timer(timeInterval: 4.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reactionTimer = nil
                self?.reaction = nil
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        reactionTimer = t
    }

    /// Call whenever the next meeting may have changed (calendar refresh, setting switched).
    func setMeeting(start: Date?) {
        upcoming = start
        tick()
    }

    private func tick(now: Date = Date()) {
        timer?.invalidate(); timer = nil
        let minutes = upcoming.flatMap { ClosedNotch.meetingMinutes(start: $0, now: now) }
        let shown = minutes == nil ? nil : upcoming
        if shown != meetingStart { meetingStart = shown }
        if minutes != meetingMinutes { meetingMinutes = minutes }
        guard let start = upcoming, let next = ClosedNotch.nextMeetingChange(start: start, now: now) else { return }
        let t = Timer(fire: max(next, now.addingTimeInterval(0.5)), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// `percent` nil: the device disconnected (or its level is unknown).
    func setBattery(device: String, percent: Int?) {
        batteries[device] = percent
        publishBattery()
    }

    func clearBatteries() {
        batteries.removeAll()
        publishBattery()
    }

    private func publishBattery() {
        let low = batteries.values.filter { $0 <= ClosedNotch.lowBatteryPercent }.min()
        if low != lowBattery { lowBattery = low }
    }
}

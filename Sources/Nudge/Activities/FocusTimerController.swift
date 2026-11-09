import AppKit
import Combine
import NudgeCore

/// Owns the focus timer. Publishes only on start/pause/resume/stop/finish (never every second);
/// a single one-shot Timer fires at the end.
@MainActor
final class FocusTimerController: ObservableObject {
    @Published private(set) var state: FocusTimerState?
    var onFinish: ((FocusTimerState) -> Void)?
    private var endTimer: Timer?

    func start(_ kind: FocusTimerState.Kind, minutes: Double) {
        state = .start(kind, duration: minutes * 60)
        scheduleEnd()
    }

    func pause() { guard let s = state, s.isRunning else { return }; state = s.paused(); endTimer?.invalidate() }
    func resume() { guard let s = state, !s.isRunning else { return }; state = s.resumed(); scheduleEnd() }
    func togglePause() { if state?.isRunning == true { pause() } else { resume() } }

    /// Add minutes to the active timer (running or paused).
    func extend(minutes: Double) {
        guard let s = state else { return }
        state = s.extended(by: minutes * 60)
        if state?.isRunning == true { scheduleEnd() }
    }

    func stop() {
        endTimer?.invalidate(); endTimer = nil
        state = nil
    }

    private func scheduleEnd() {
        endTimer?.invalidate()
        guard let s = state, s.isRunning else { return }
        let t = Timer(timeInterval: max(0.05, s.remaining()), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        endTimer = t
    }

    /// Developer trigger: jump to the end.
    func finishNow() { if state != nil { finish() } }

    private func finish() {
        guard let s = state else { return }
        endTimer?.invalidate(); endTimer = nil
        state = nil
        onFinish?(s)
    }
}

import AppKit
import NudgeCore

// Developer mode only: `heykiki://dev/voice/...` puts the voice UI into each state for screenshots and checks.
// Nothing here writes user data (no settings, logs or memory); `voice/reset` returns everything to live.
//
//   voice/hold/<idle|wakeWordArmed|listening|thinking|speaking|error>   hold the closed notch's voice state
//   voice/listen/<empty|short|long>[/closed]   a listening session with live words (expanded, or closed with /closed)
//   voice/think[/closed]                       Kiki thinking about "what time is it"
//   voice/speak[/off]                          the speaking bars (synthetic level; no audio plays)
//   voice/reset                                back to live: session dismissed, hold released
extension AppDelegate {
    func devVoice(_ parts: [String], _ url: URL) {
        guard developerMode, parts.first == "voice" else { return }
        let args = Array(parts.dropFirst())
        let closedView = args.contains("closed")
        func show(_ m: TaskMachine) {
            ai.showDeveloperState(m)
            if closedView { island.model.collapse() } else { island.model.expand(pinned: true, wantsKeyFocus: false) }
        }
        switch args.first {
        case "hold":
            let v = args.dropFirst().first.flatMap(VoiceState.init(rawValue:))
            HandsFreeCoordinator.shared?.devHold(v)
            if v != nil { island.model.collapse() }
        case "listen":
            var m = TaskMachine()
            try? m.apply(.startListening(activeApp: "Notes"))
            try? m.apply(.level(0.62))
            switch args.dropFirst().first {
            case "short": try? m.apply(.partialTranscript("What time is it"))
            case "long": try? m.apply(.partialTranscript("Remind me to send the slides to Priya after the design review tomorrow morning, and make it sound friendly"))
            default: break
            }
            show(m)
        case "think":
            var m = TaskMachine()
            try? m.apply(.startListening(activeApp: "Notes"))
            try? m.apply(.finalTranscript("What time is it"))
            show(m)
        case "speak":
            let on = args.dropFirst().first != "off"
            closedNotch.setSpeaking(on)
            HandsFreeCoordinator.shared?.devHold(on ? .speaking : nil)
            if on { island.model.collapse() }
        case "reset":
            ai.dismiss()
            closedNotch.setSpeaking(pro.voice.isSpeaking)
            HandsFreeCoordinator.shared?.devHold(nil)
            island.model.collapse()
        default:
            break
        }
    }
}

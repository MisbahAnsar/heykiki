# Nudge

A native macOS Dynamic Island (SwiftUI + AppKit). It wraps the MacBook notch with a black pill that
grows on hover and expands into a now-playing card with Spotify controls. It can also render AI
assistant activity (listening, thinking, speaking, agent task progress).

- Notch-aware: placement uses `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`.
  On Macs or displays without a notch it becomes a floating capsule below the menu bar.
- Never steals focus. Clicks outside the pill go straight to the apps underneath. The Island only
  takes keyboard focus after you click it or press the hotkey.
- Uses no CPU when idle: no polling, and nothing redraws until something changes.

## Requirements
- macOS 14 or later. Apple Silicon or Intel.
- Swift 5.10+ toolchain. The Xcode Command Line Tools are enough; full Xcode is not required.

## Build and run
```bash
cd ~/100xdevs/nudge-mac
./scripts/build-app.sh        # swift build -c release + assemble build/Nudge.app (ad-hoc signed)
./scripts/run.sh              # (re)launch build/Nudge.app; passes variables from .env if present
open build/Nudge.app          # or launch directly
swift build && .build/debug/NudgeSelfTest   # core logic self-tests (geometry, arbiter, parsing, config)
./scripts/smoke-test.sh       # visual smoke test -> screenshots/ (temporarily enables developer mode)
```
Nudge is a menu-bar accessory (`LSUIElement`), so it has no Dock icon. Use the capsule icon in the
menu bar for Settings and Quit.

## Using it
| Action | Result |
|---|---|
| Hover the notch | The Island grows; after a short delay it expands (can be turned off in Settings) |
| Click the Island | Pins it open (click again or click outside to close) |
| ⌃⌥N | Toggle the Island from anywhere |
| Esc / Space / ← → (while open) | Close / play-pause / previous / next |
| Right-click | Context menu (controls, Settings, Quit) |

URL scheme: `nudge://toggle`, `nudge://expand`, `nudge://collapse`, `nudge://preferences`,
`nudge://control/toggle|next|previous`.

## Media sources
**Spotify** is the only real source:
- It listens for `com.spotify.client.PlaybackStateChanged` distributed notifications.
- It reads and controls the player through Spotify's AppleScript dictionary.
- It polls position lightly (every 20 s) and only while a track is playing.
- Nudge never launches Spotify. When Spotify is not installed or not running, Nudge simply shows
  nothing and does not prompt.

Other sources can be added by implementing the `MediaSource` protocol (see `docs/PLAN.md`).

### Permissions
The first time Nudge talks to Spotify, macOS shows an **Automation** prompt: "Nudge wants access to
control Spotify". Click **OK**.

If you denied it, the Island shows a notice. You can re-enable it in System Settings → Privacy &
Security → Automation → Nudge → Spotify. No other permissions are needed (no Accessibility, no
Screen Recording).

## Configuration (placeholders only)
Nothing is required to run. For later use:
- `.env.example`: copy it to `.env` (git-ignored). `scripts/run.sh` passes the values to the app.
- `Config/config.example.json`: copy it to `~/Library/Application Support/Nudge/config.json`.

| Variable | Purpose |
|---|---|
| `NUDGE_SPOTIFY_CLIENT_ID` | Reserved for a future Spotify Web API integration (unused today) |
| `NUDGE_AI_PROVIDER`, `NUDGE_AI_MODEL`, `NUDGE_AI_API_KEY` | Assistant scaffolding. No live AI service is connected yet |
| `NUDGE_DEVELOPER_MODE` | `1` enables `nudge://dev/...` URLs and the Developer menu |

Values that look like placeholders (`YOUR_…`, `<…>`, `changeme`) are ignored. Never commit real keys.

### Developer mode (testing only; hidden in production)
```bash
defaults write com.misbah.nudge NudgeDeveloperMode -bool YES && ./scripts/run.sh
open nudge://dev/mock-media        # fake tracks to exercise animations (…/off to stop)
open nudge://dev/assistant-demo    # listening → thinking → task progress → speaking
open nudge://dev/notice            # sample notification
open nudge://dev/state             # writes ~/Library/Application Support/Nudge/debug-state.json
defaults delete com.misbah.nudge NudgeDeveloperMode && ./scripts/run.sh   # back to production
```

## What was tested (MacBook Pro 14", notch, macOS 27.0.1, Command Line Tools Swift 6.4)
- `swift build -c release` compiles with no errors. `NudgeSelfTest` passes 49 of 49 checks.
- `build/Nudge.app` launches as a menu-bar accessory app (no Dock icon).
- The pill sits flush to the top edge and is centered on the notch. The detected notch is 185×32 pt.
  Screenshots cover compact, hovered, the track-change banner, compact and expanded media, the next
  track (long title truncation), the assistant phases, a notice, expanded idle, and the transparent
  surroundings.
- Click-through: `ignoresMouseEvents` is `true` when the pointer is outside the pill and `false`
  over it (read from the debug state).
- CPU, sampled with `ps` over 5 s:
  - 0.0% idle with the pointer still, about 53 MB RSS.
  - About 6% while the mock track plays (equalizer at 15 fps).
  - Short spikes only while the mouse moves over the Island.

## Not verified / limitations
- **Spotify is built but unverified.** Spotify was not installed on the test Mac, so the live
  metadata, controls and Automation prompt have not been exercised.
- Not verified by hand:
  - Real mouse clicks and the outside-click collapse.
  - The ⌃⌥N hotkey and the keyboard shortcuts.
  - External or multiple displays.
  - Full-screen Spaces.
  - Reduce Motion.
  - VoiceOver labels.
  - Launch at login.
- The assistant is scaffolding only. `NoopAssistantService` is used in production and
  `MockAssistantService` in developer mode.
- The app is ad-hoc signed, not notarized. That is fine for local use; Gatekeeper will complain if you
  copy it to another Mac.
- With the Command Line Tools only, SwiftUI's `@State` macro plugin is unavailable, so the project
  uses a small `LocalState` wrapper instead. Its behavior is identical.

## Layout
```
Package.swift            NudgeCore (library), Nudge (app), NudgeSelfTest (test runner)
Sources/NudgeCore/       models, arbiter, geometry, parsing, assistant protocol, config
Sources/Nudge/           App/ Window/ Island/ Media/ Preferences/ Support/
Sources/NudgeSelfTest/   dependency-free tests
Resources/Info.plist     bundle id com.misbah.nudge, LSUIElement, NSAppleEventsUsageDescription, nudge:// scheme
scripts/                 build-app.sh, run.sh, smoke-test.sh, make-icon.swift
docs/PLAN.md             stages and architecture
```

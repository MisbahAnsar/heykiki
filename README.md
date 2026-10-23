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
Two real sources sit behind the same `MediaSource` protocol. When both report, the one that is
actually playing wins; if both play, the one that started most recently wins (repeated updates
don't count as a new start, so it doesn't flip-flop).

**Spotify (desktop app):**
- It listens for `com.spotify.client.PlaybackStateChanged` distributed notifications.
- It reads and controls the player through Spotify's AppleScript dictionary.
- It polls position lightly (every 20 s) and only while a track is playing.
- Nudge never launches Spotify. When Spotify is not installed or not running, Nudge simply shows
  nothing and does not prompt.

**Spotify Web (Brave)**: open.spotify.com in Brave. There is no extension, nothing to install, no
Spotify login and no Spotify API:
- Reads tab titles and URLs (all windows) through Brave's AppleScript dictionary, and only while
  Brave is already running. Nudge never launches Brave.
- Polls every 2 s while a Spotify tab exists and every 8 s while Brave runs without one. Nothing
  runs when Brave is closed, because launch and quit are observed through NSWorkspace.
- The title is the signal. While a track plays, the tab title is `Track • Artist`. Any other
  title means paused: the last-known track stays on the Island, paused. Closing the tab removes it.
- Controls (play/pause, next, previous) are sent as system media keys, and only when the web
  player is the source shown. This needs **Accessibility** permission (see below).
- Artwork is a clean placeholder by default.
- **Enhanced** is optional and off by default. If you turn it on in Settings › Media and
  enable Brave › View › Developer › **Allow JavaScript from Apple Events**, Nudge reads the page's
  `navigator.mediaSession` (artwork, album, play state) and the player's position and duration
  labels. Controls then click the player's own buttons, which needs no Accessibility. If the
  Brave setting is off, Nudge silently falls back to the tab title and retries once a minute.

Other sources can be added by implementing the `MediaSource` protocol (see `docs/PLAN.md`).

### Permissions
The first time Nudge talks to Spotify, macOS shows an **Automation** prompt: "Nudge wants access to
control Spotify". Click **OK**.

If you denied it, the Island shows a notice. You can re-enable it in System Settings → Privacy &
Security → Automation → Nudge → Spotify.

For Spotify Web (Brave), you may see:
- **Automation › Brave Browser**, the first time Nudge reads Brave's tabs. If you deny it, the
  Island shows one notice and Nudge checks only every 30 s after that.
- **Accessibility** ("Device Control and Data Access (Events)"), the first time you press a web
  player control. Nudge asks at most once per launch and shows one notice. Settings › Media shows
  the status and has a **Grant…** button. Without it, controls do nothing; metadata still works.
  Rebuilt copies are ad-hoc signed with a new signature, so after a rebuild you may need to toggle
  Nudge off and on again under Accessibility.
- Media keys go to whatever macOS considers the current Now Playing app. If another app took over
  Now Playing, the key goes there.

Screen Recording is never needed by the app itself (only `smoke-test.sh` screenshots use it).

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
- `swift build -c release` compiles with no errors. `NudgeSelfTest` passes 59 of 59 checks
  (10 new ones for web title and tab parsing, the clock parser, Enhanced JSON and arbitration).
- **Spotify Web (Brave), live:** with open.spotify.com playing in Brave, the production build showed
  the real track, `Ik Vaari Aa (From "Raabta")` by `Pritam, Arijit Singh`, with the web badge and
  the playing equalizer, within about 2 s of launch. No Automation prompt appeared on this Mac.
- **Web controls without Accessibility, live:** `nudge://control/toggle` did not change Brave's
  playback. Nudge showed one "Allow Nudge to send media keys" notice and the system Accessibility
  prompt, as designed.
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
- **Spotify Web, not verified live:**
  - Play/pause, next and previous via media keys, because Accessibility was not granted during
    testing.
  - The paused tab-title format. It is expected to be a page title without " • ", but was not
    observed, to avoid pausing your music.
  - Enhanced mode (JavaScript from Apple Events was off in Brave). The `data-testid` selectors
    it uses (`control-button-playpause`, `control-button-skip-forward`, `control-button-skip-back`,
    `playback-position`, `playback-duration`) may change whenever Spotify updates its web player.
  - Without Enhanced there is no artwork or progress bar, only the title, artist and play state.
- Other web limitations:
  - Only Brave is supported.
  - When several Spotify tabs are open, the one with a `Track • Artist` title wins.
  - Ads and podcasts show whatever the tab title says.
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

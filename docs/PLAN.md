# Nudge — plan & architecture

## Goal
A premium Dynamic-Island-style overlay for macOS that hugs the MacBook notch, shows what is playing
in Spotify with controls, and is ready to render AI-assistant activity (listening / thinking /
speaking / agent task progress) once a live assistant service is connected.

## Stages
| # | Stage | Status |
|---|-------|--------|
| 1 | Window: borderless non-activating `NSPanel`, transparent, top-center, notch geometry (`safeAreaInsets` + `auxiliaryTopLeft/RightArea`), floating fallback, multi-display, click-through outside the pill | Done |
| 2 | Interactions: hover grow → expand after delay, click to pin, outside-click collapse, spring animations, Reduce Motion, ⌃⌥N hotkey, Esc / Space / ← → when open | Done |
| 3 | Mock media source (developer mode only) for animation testing | Done |
| 4 | Spotify source: distributed notifications + AppleScript, position polling only while playing | Built, **unverified** (Spotify not installed on the test Mac) |
| 4b | Spotify Web (Brave): tab-title polling via AppleScript (2 s / 8 s / off), media keys, optional Enhanced JS | Metadata **verified live**; controls need Accessibility (unverified) |
| 5 | Polish: preferences window, menu-bar item, artwork cache + crossfade, accessibility labels, no debug UI in production, error notices | Done |
| 6 | AI scaffolding: `AssistantPhase`, `AssistantService` protocol, `NoopAssistantService`, `MockAssistantService`, Island views | Done (no live service, by design) |
| 8 | Activities: focus timer, battery (IOPS events), downloads (kqueue), calendar (EventKit, opt-in) with Settings toggles and notice holding while expanded | Done; real charger/calendar events not exercised live |
| 7 | Packaging: `scripts/build-app.sh` → `build/Nudge.app`, ad-hoc signed, `LSUIElement` | Done |

## Architecture
```
NudgeCore (pure Swift, unit-tested by NudgeSelfTest)
  MediaModels       NowPlaying, MediaCommand, MediaSourceKind (spotify, mock)
  NowPlayingArbiter picks the item to show (playing > paused, most recent wins, stale demotion)
  Activity          IslandActivity = media | assistant | timer | notice, resolved by priority
                    (notice > assistant > timer > media; transient notices wait while expanded)
  Activities        FocusTimerState, BatteryLogic, DownloadFilter, MeetingLinks (pure, self-tested)
  IslandGeometry    NotchInfo detection + layout table for every presentation/content/style
  ScriptParsing     parses AppleScript player output (locale-safe numbers)
  AssistantService  protocol + Noop + Mock
  NudgeConfig       env > config.json > defaults, placeholders ignored

Nudge (AppKit + SwiftUI app)
  App/       NudgeMain (@main, single instance), AppDelegate (wiring, nudge:// URLs), StatusItemController
  Window/    IslandPanel (NSPanel), IslandController (placement, mouse monitors, key focus)
  Island/    IslandViewModel (state machine), IslandView, IslandShape, components, ActivityCenter
  Media/     MediaSource protocol, MediaCenter, SpotifySource, SpotifyWebSource, MediaKeys, MockMediaSource, AppleScriptRunner
  Activities/ FocusTimerController (one-shot end timer), BatteryMonitor (IOPS run-loop source),
             DownloadsWatcher (kqueue DispatchSource), CalendarWatcher (EventKit, one timer)
  Preferences/ PreferencesView (General / Media / Activities / Assistant)
  Support/   NudgePreferences, ArtworkStore, HotKey (Carbon), LocalState, Log
```

### Adding a media source later
Implement `MediaSource` (`start`, `stop`, `owns`, `perform`, emit `MediaSourceEvent`s) and register it
in `AppDelegate.applySourcePreferences()`. The arbiter, UI and controls need no changes.

### Connecting a real assistant later
Implement `AssistantService` (emit `AssistantPhase` changes through `onPhaseChange`) and construct it
in `AppDelegate` when `NudgeConfig.assistant.isConfigured`. The Island already renders every phase.

## Performance rules
- No timers while idle: hover/click-through use event monitors; housekeeping runs only while media exists.
- Spotify drift refresh every 20 s only while playing; the equalizer TimelineView pauses when not playing.
- AppleScript is never sent unless Spotify / Brave is already running (Nudge never launches either).
- The Brave tab poll is 2 events per window every 2 s with a Spotify tab, every 8 s without, and nothing when Brave is closed.

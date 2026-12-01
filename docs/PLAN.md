# HeyKiki — plan & architecture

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
| 4b | Spotify Web (Brave): tab-title polling (2 s / 8 s / off), JS button clicks first, media keys second, optimistic UI with ~1 s confirm/revert + hint, mediaSession / iTunes artwork | Metadata, artwork lookup, revert + hint **verified live**; reaching Brave needs the user to enable Brave JS or Accessibility |
| 5 | Polish: preferences window, menu-bar item, artwork cache + crossfade, accessibility labels, no debug UI in production, error notices | Done |
| 6 | AI scaffolding: `AssistantPhase`, `AssistantService` protocol, `NoopAssistantService`, `MockAssistantService`, Island views | Done (no live service, by design) |
| 8 | Activities: focus timer, battery (IOPS events), downloads (kqueue), calendar (EventKit, opt-in) with Settings toggles and notice holding while expanded | Done; real charger/calendar events not exercised live |
| 7 | Packaging: `scripts/build-app.sh` → `build/HeyKiki.app`, stable local signing identity (TCC grants survive rebuilds), `LSUIElement` | Done |
| 9 | Kiki Actions: on-device STT + FoundationModels, typed actions validated by the app, approval diffs, timeline, cancel/retry, optional Ollama / OpenAI-compatible (Keychain) | Done; summarize, diagnose + approved write, speech-from-file verified live |
| 10 | Island pinning: own SkyLight space at absolute level + stationary behaviours, no-animation re-pin on Space/screen changes | Done; full-screen transition verified, multi-Space swipe not (single Space) |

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
  AIActions         ActionKind, ActionProposal, ActionValidator (typed, allow-listed actions)
  AITask            TaskMachine: stages, steps, approval, cancel, retry-failed-step
  AISafety          FolderScanner (skips + secrets), Redactor, LineDiff
  AIProviders       ProviderKind, prompts, JSON reply parsing
  ArtworkMatching   iTunes result normalisation / scoring / upscaling
  NudgeConfig       env > config.json > defaults, placeholders ignored
  More core files   Pro*, Rules/RuleParser, ClaudeCode/, ClosedNotch, WakeWord, VolumePhrases, AppCommands, SiteDirectory, StringExtensions

HeyKiki (AppKit + SwiftUI app)
  App/       NudgeMain (@main, single instance), AppDelegate +Developer (wiring, heykiki:// URLs), StatusItemController
  Window/    IslandPanel (NSPanel), IslandController (placement, mouse monitors, key focus), StickySpace
  AI/        AISessionController (+Actions, +Pro, +Chat, +Developer), FileWriter, Providers, VoiceCapture, ContextReader, ResultPanel
  Island/    IslandViewModel (state machine), IslandView, IslandMediaViews, IslandTimerViews, IslandNoticeView, IslandIdleView, IslandAssistantDemoViews, IslandShape, components, ActivityCenter
  Media/     MediaSource protocol, MediaCenter, ScriptablePlayerSource (SpotifySource), SpotifyWebSource, ArtworkLookup, MediaKeys, MockMediaSource, AppleScriptRunner
  Activities/ FocusTimerController (one-shot end timer), BatteryMonitor (IOPS run-loop source),
             DownloadsWatcher (kqueue DispatchSource), CalendarWatcher, VolumeWatcher, ClipboardWatcher, BluetoothWatcher
  Pro/       ProController, LicenseManager, RuleEngine, KikiVoice, MacControl, TextInjector, settings tabs
  ClaudeCode/ ClaudeCodeController, ClaudeCodeViews
  Onboarding/ OnboardingView, OnboardingWindowController, PermissionCenter
  Preferences/ PreferencesView
  Design/    KikiTheme
  Support/   NudgePreferences, ArtworkStore, HotKey (Carbon), LocalState, Log, Pasteboard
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
- AppleScript is never sent unless Spotify / Brave is already running (HeyKiki never launches either).
- The Brave tab poll is 2 events per window every 2 s with a Spotify tab, every 8 s without, and nothing when Brave is closed
  (0.35 s only for the ~1 s after a control press).
- Artwork lookup: at most one request per song, cached on disk; misses remembered for 24 h.
- AI: the mic and speech recognizer run only while listening; nothing polls while idle.

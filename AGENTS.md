# Notes for coding agents

## Build and verify
- `swift build` (all targets) and `swift run NudgeSelfTest` (over 14,700 checks, must report `0 failed`).
- Incremental builds only re-show warnings for files they recompile. For a full warning check without touching
  `.build`, use a separate scratch dir: `swift build --scratch-path /tmp/hk-clean` (expect 0 compiler warnings;
  the `ld: warning: search path ... not found` lines come from the Command Line Tools setup, not the code).
- App bundle: `./scripts/build-app.sh` → `build/HeyKiki.app`.
- Website: `cd website && npx tsc --noEmit -p . && npm run build`. `npm run lint` isn't set up (`next lint`
  asks to create an ESLint config). `next build` may rewrite the tracked `website/next-env.d.ts`; restore it.

## Checking the running app
- Developer mode (`defaults write lol.heykiki.app NudgeDeveloperMode -bool YES`) enables `heykiki://dev/...` hooks in a
  local build only: any website can open such an address, so a release (`HEYKIKI_RELEASE=1`) never takes them, and a
  local build only takes one with the key from this Mac. Open them with `./scripts/dev.sh state`, which adds the key
  (see `AppDelegate+Developer.swift`). `heykiki://dev/state` writes
  `~/Library/Application Support/HeyKiki/debug-state.json`; `heykiki://dev/snapshot/<name>` draws HeyKiki's own
  windows to PNGs in `.../HeyKiki/snapshots/` (no Screen Recording permission needed).
- More dev hooks: `heykiki://dev/expand` (`/off`) opens or closes the Island pinned, `heykiki://dev/track` re-checks hover
  and click-through from the cursor's real position (synthetic mouse moves don't reach the monitors). Placements:
  `-Style automatic|attached|floating|dock` as launch arguments.
- Launch arguments override settings for one run without saving them, e.g.
  `open -a build/HeyKiki.app --args -HandsFreeWake NO -ProVoice NO -FocusTimerSound NO --skip-onboarding`.
- Several dev hooks write real user data (focus log, promises, rules, clipboard memory, settings). Back up
  `~/Library/Application Support/HeyKiki` and `defaults export lol.heykiki.app` first and restore afterwards.
- The licence is re-checked against the host in `config.json`'s `voiceURL`. Only the server's own rejection
  (`{"valid":false}`, or a 403/404 with `{"error":"rejected"}`) turns Pro off; the key stays in `license.json`
  (marked rejected) so a later check can restore it. Any other 403/404 counts as "couldn't check".

# Releasing HeyKiki

What it takes to turn this checkout into a build people can download, and what is still missing. Nothing below is set
up yet: there is no Apple Developer account, no Developer ID certificate, no notarization credentials and no update
feed in this repo, and none should be committed. Every secret named here lives in the Keychain or in CI secrets, never in
the repository.

## 1. What exists today

- `./scripts/build-app.sh` builds a **Release** binary (`swift build -c release`) and assembles `build/HeyKiki.app`
  (main app, `Contents/Helpers/heykiki-hook` for Claude Code, menu bar and app icons, `Resources/Info.plist`).
- It prints `Build warnings: 0 (release)` when the build is clean. The linker's
  `ld: warning: search path '/Library/Developer/CommandLineTools/...' not found` lines are ignored: they come from SwiftPM
  running on the Command Line Tools without Xcode, not from the code. Any other warning is listed; `STRICT=1` makes it fail.
  For a full check, build once in a fresh folder: `swift build -c release --scratch-path /tmp/hk-release-check`
  (incremental builds only show warnings for files they recompile).
- Signing is **local only**: `scripts/signing-identity.sh` creates a self-signed "HeyKiki Local Signing" identity in a
  private keychain so macOS privacy grants survive rebuilds on this Mac. That signature means nothing to other Macs:
  Gatekeeper will block the app there. `HEYKIKI_ADHOC=1` signs ad hoc instead.
- Version: `Resources/Info.plist` has `CFBundleShortVersionString` 0.1.0 and `CFBundleVersion` 1. For a release, stamp the
  bundle without editing the plist: `HEYKIKI_VERSION=1.0.0 HEYKIKI_BUILD=42 ./scripts/build-app.sh`.
  `CFBundleVersion` must go up on every release (Sparkle compares it).
- Settings › About shows "Version x (build)" and has Copy version for bug reports.

## 2. Release checklist (in order)

1. `swift run NudgeSelfTest` reports `0 failed`.
2. Clean warning check (above) shows 0 compiler warnings.
3. Bump the version and build number.
4. Build: `HEYKIKI_VERSION=… HEYKIKI_BUILD=… ./scripts/build-app.sh`.
5. Re-sign with Developer ID and the hardened runtime (section 3).
6. Package as a DMG or zip, notarize, staple (section 4).
7. Test the stapled build on a second Mac (or a fresh user account) with no prior permissions: first launch, Kiki's hello
   from the notch, the welcome tour, every Allow button, ⌃Space, hands-free.
8. Publish the download and the update feed entry (section 5).

## 3. Developer ID signing (needs the Apple Developer Program)

Needed: an Apple Developer Program membership and a **Developer ID Application** certificate in the login keychain.

- Sign nested code first, then the app, with the hardened runtime (`--options runtime`) and a secure timestamp
  (`--timestamp`, not `--timestamp=none` as the local script uses):
  ```bash
  codesign --force --options runtime --timestamp --sign "Developer ID Application: <Name> (<TEAMID>)" \
    --identifier lol.heykiki.app.hook build/HeyKiki.app/Contents/Helpers/heykiki-hook
  codesign --force --options runtime --timestamp --entitlements Config/HeyKiki.entitlements \
    --sign "Developer ID Application: <Name> (<TEAMID>)" build/HeyKiki.app
  codesign --verify --deep --strict --verbose=2 build/HeyKiki.app
  ```
- The hardened runtime blocks protected resources unless the app declares them. A `Config/HeyKiki.entitlements` file
  (not created yet) would need:
  - `com.apple.security.device.audio-input` (microphone: ⌃Space and hands-free "Hey Kiki")
  - `com.apple.security.automation.apple-events` (Spotify, Brave, Music, Notes)
  - `com.apple.security.personal-information.calendars` (Calendar activity; Reminders for Pro capture)
  - No App Sandbox: HeyKiki reads other apps' state and posts media keys, which the sandbox doesn't allow.
- `Info.plist` already has every usage string (microphone, speech, calendars, reminders, Apple Events, Bluetooth,
  Downloads). Check they still match what the app does before each release.
- Moving from the local identity to Developer ID changes the code signature, so users of local builds are asked for
  permissions again once. That is expected.

## 4. Notarization

Needed: an app-specific password or an App Store Connect API key for `notarytool`, stored in the Keychain with
`xcrun notarytool store-credentials heykiki-notary …`. `notarytool` and `stapler` ship with Xcode (not with the Command
Line Tools alone), so release builds need Xcode installed.

```bash
ditto -c -k --keepParent build/HeyKiki.app build/HeyKiki.zip      # or build a DMG with hdiutil
xcrun notarytool submit build/HeyKiki.zip --keychain-profile heykiki-notary --wait
xcrun stapler staple build/HeyKiki.app                              # staple the app (and the DMG, if you ship one)
spctl --assess --type execute --verbose build/HeyKiki.app           # should say "Notarized Developer ID"
```

If notarization fails, `xcrun notarytool log <id> --keychain-profile heykiki-notary` lists the reasons (usually a
missing `--options runtime`, a missing timestamp, or an unsigned nested binary such as `heykiki-hook`).

A DMG is friendlier than a zip: `hdiutil create -volname HeyKiki -srcfolder build/HeyKiki.app -ov -format UDZO build/HeyKiki.dmg`,
then sign the DMG with the same Developer ID, notarize it and staple it.

## 5. Auto-updates (Sparkle, not added)

[Sparkle 2](https://sparkle-project.org) is the usual choice for apps outside the Mac App Store. It would be HeyKiki's
first third-party dependency, so per the project rules it has not been added; this is what adding it involves:

1. Add the Sparkle Swift package to `Package.swift` and link `Sparkle.framework` into `Contents/Frameworks`
   (`build-app.sh` would copy and sign it before signing the app; Sparkle's XPC services and `Autoupdate` helper must be
   signed too, inside-out).
2. Generate an **EdDSA** key pair with Sparkle's `generate_keys`. The private key stays in the release Mac's Keychain
   (or a CI secret); only the public key goes into `Info.plist` as `SUPublicEDKey`. Never commit the private key.
3. Add `SUFeedURL` to `Info.plist`, pointing at an HTTPS appcast, e.g. `https://heykiki.lol/appcast.xml`.
4. Start an `SPUStandardUpdaterController` in `AppDelegate`, add "Check for Updates…" to the menu bar menu and a
   "Check for updates automatically" switch to Settings › About (Sparkle stores that choice itself).
5. For each release, run `generate_appcast` on the folder of notarized, stapled archives. It signs each one with the
   EdDSA key and writes the appcast entries (version, build number, minimum macOS 14.0, release notes link).
6. Host the archives and `appcast.xml` on HTTPS (the website's `public/` folder or a storage bucket).

Rule of thumb: every update must be Developer ID signed **and** notarized, or Gatekeeper rejects it after Sparkle
installs it.

Until Sparkle is in, updates mean downloading a new DMG; Settings › About shows the version so users can tell which
one they have.

## 6. Things to decide before the first public release

- The Free build still contains Pro, licence and Spotify-in-Brave code (see `COORDINATION.md` §8). Decide whether to hide
  those tabs before shipping.
- The licence re-check calls the host in `config.json`'s `voiceURL`; make sure that host is live, because a 404 from it
  removes a local licence.
- The website's download button is a placeholder until a notarized DMG exists.

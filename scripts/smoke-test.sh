#!/usr/bin/env bash
# Visual smoke test: drives HeyKiki through its states via heykiki:// developer URLs and captures
# the top-center of the built-in display into screenshots/. Restores production mode at the end.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="screenshots"; mkdir -p "$OUT"
STATE="$HOME/Library/Application Support/HeyKiki/debug-state.json"
pid() { pgrep -f "HeyKiki.app/Contents/MacOS/HeyKiki" | head -1; }
shot() { sleep "${2:-0.9}"; screencapture -x -R 306,0,900,260 "$OUT/$1.png"; echo "captured $1"; }
cpu() { local p; p=$(pid); for i in 1 2 3 4 5; do ps -o %cpu=,rss= -p "$p"; sleep 1; done | awk -v l="$1" '{c+=$1; r=$2} END {printf "CPU %s: avg %.2f%% over 5s, RSS %.1f MB\n", l, c/NR, r/1024}'; }

defaults write lol.heykiki.app NudgeDeveloperMode -bool YES
./scripts/run.sh; sleep 2.5
open "heykiki://dev/state"; sleep 0.6; echo "--- debug state (idle)"; cat "$STATE"; echo
shot 01-compact-idle 0.3
cpu "idle (dev mode)"
open "heykiki://dev/hover"; shot 02-hovered 0.5
open "heykiki://dev/hover/off"; sleep 0.6
open "heykiki://dev/mock-media"; shot 03-media-bump 0.7
sleep 3; shot 04-compact-media 0.1
cpu "mock media playing, compact"
open "heykiki://expand"; shot 05-expanded-media 1.0
open "heykiki://dev/state"; sleep 0.5; echo "--- debug state (expanded)"; cat "$STATE"; echo
cpu "mock media playing, expanded"
open "heykiki://control/next"; shot 06-expanded-next-track 0.8
open "heykiki://collapse"; sleep 0.8
open "heykiki://dev/assistant-demo"; shot 07-assistant-listening 0.9
shot 08-assistant-thinking 1.6
shot 09-assistant-working 1.6
shot 10-assistant-later 3.0
sleep 4
open "heykiki://dev/notice"; shot 11-notice 0.8
sleep 4
open "heykiki://dev/volume/62"; shot 11b-volume-hud 0.5
sleep 2.2
open "heykiki://dev/calendar"; shot 11c-calendar-countdown 1.2
sleep 12
open "heykiki://dev/bluetooth"; shot 11d-bluetooth 0.8
sleep 4
open "heykiki://dev/mock-media/off"; sleep 1
open "heykiki://expand"; shot 12-expanded-idle 1.0
screencapture -x "$OUT/13-fullscreen-expanded.png"; echo "captured 13-fullscreen-expanded"
open "heykiki://collapse"; sleep 1

# Production mode: no developer menu / URLs, then measure idle CPU.
defaults delete lol.heykiki.app NudgeDeveloperMode 2>/dev/null || true
./scripts/run.sh; sleep 4
shot 14-production-compact 0.2
cpu "idle (production)"
echo "HeyKiki PID $(pid)"
